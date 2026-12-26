#!/usr/bin/env python3
"""MJR Files desktop agent (v0.3.73).

Runs on the user's Mac or Windows PC in two modes at once (either or
both):

  * DIRECT (default ON, no VPS needed): a token-authenticated HTTP
    server on this machine (default 0.0.0.0:8794) that the MJR Files
    app talks to straight over the LAN or Tailscale. This mode keeps
    working when there is no relay/VPS at all, and survives the VPS
    expiring.
  * RELAY (optional): the agent dials OUT to the MJR relay
    (backend/agent_relay.py) over a WebSocket; no inbound port is
    needed for this mode. If no relay URL is configured the dial-out
    is simply skipped -- direct-only is a fully supported setup.

Both modes share one command/file execution core: shell commands with
streaming output and list/read/write files anywhere the desktop user
can access. There is no folder restriction. Direct endpoint shapes
deliberately match the relay HTTP API (same JSON fields) so the app
can reuse one parser for both.

Python 3.9+ standard library only. The stdlib has no WebSocket client,
so this file contains a minimal RFC 6455 client (masked frames,
fragmentation, ping/pong, TLS via ssl for wss://), following the same
patterns as backend/browser_server.py (v0.3.72). The direct server is
http.server.ThreadingHTTPServer.

Config: ~/.mjr-agent/config.json
        (Windows: %USERPROFILE%\\.mjr-agent\\config.json)
    {
      "relay_url": "wss://relay.example.com/agent",   (optional)
      "token": "<token, never logged>",
      "name": "MacBook Mujer",
      "device_id": "<generated once, persisted>",
      "direct_enabled": true,
      "direct_port": 8794,
      "direct_host": "0.0.0.0"
    }
Environment overrides: MJR_AGENT_RELAY, MJR_AGENT_TOKEN,
MJR_AGENT_NAME, MJR_AGENT_DIRECT (1/0), MJR_AGENT_DIRECT_PORT,
MJR_AGENT_DIRECT_HOST. Flags: --direct/--no-direct, --direct-port,
--direct-host. (A legacy "allowed_roots" config key or
MJR_AGENT_ROOTS env var is ignored: it restricts nothing.)

SECURITY, plainly: whoever holds the token can run arbitrary shell
commands and list/read/write any file the user running this agent can
access -- full user-level access, no folder restriction, no sandbox.
The agent itself never elevates to root/admin; OS permissions of the
agent's user are the only limit. The direct server is plain HTTP +
token: use it on your LAN or Tailscale only, and NEVER port-forward
it to the public internet without TLS in front. Only run this on
your own machines and use a long random token. See
docs/agent-desktop.md.
"""
import argparse
import base64
import codecs
import hashlib
import hmac
import json
import os
import platform
import secrets
import shutil
import signal
import socket
import ssl
import struct
import subprocess
import sys
import threading
import time
import urllib.parse
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

VERSION = "0.3.73"
HEARTBEAT_SECONDS = 20
MAX_FRAME_BYTES = 16 * 1024 * 1024     # refuse absurd WS frames
MAX_READ_BYTES = 5 * 1024 * 1024       # file_read cap
MAX_WRITE_BYTES = 5 * 1024 * 1024      # file_write cap
MAX_LIST_ENTRIES = 1000
CHUNK_CHARS = 16384                    # max chars per streamed chunk
DEFAULT_TIMEOUT = 120
MAX_TIMEOUT = 3600
AUDIT_MAX_BYTES = 5 * 1024 * 1024
DEFAULT_DIRECT_PORT = 8794
DEFAULT_DIRECT_HOST = "0.0.0.0"
MAX_BODY_BYTES = 8 * 1024 * 1024       # direct POST body cap (relay parity)
MAX_JOB_CHUNK_BYTES = 4 * 1024 * 1024  # stored output cap per direct job
MAX_JOBS_KEPT = 100
JOB_RETENTION_SECONDS = 3600
IS_WINDOWS = sys.platform.startswith("win")


def _iso(ts=None):
    return datetime.fromtimestamp(
        time.time() if ts is None else ts, tz=timezone.utc
    ).isoformat().replace("+00:00", "Z")


# --------------------------------------------------------------------------
# Minimal RFC 6455 WebSocket framing (pure helpers, unit-testable).
# Same design as backend/browser_server.py; duplicated on purpose so
# each side stays a single self-contained file.
# --------------------------------------------------------------------------

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
OP_CONT, OP_TEXT, OP_BINARY, OP_CLOSE, OP_PING, OP_PONG = 0, 1, 2, 8, 9, 10


def ws_accept_key(client_key):
    """Sec-WebSocket-Accept value for a client's Sec-WebSocket-Key."""
    digest = hashlib.sha1((client_key + WS_GUID).encode("ascii")).digest()
    return base64.b64encode(digest).decode("ascii")


def ws_encode_frame(payload, opcode=OP_TEXT, mask_key=None, fin=True,
                    mask=True):
    """Encode one frame. Client frames MUST be masked (RFC 6455);
    server frames must not be. mask_key is injectable for tests."""
    if isinstance(payload, str):
        payload = payload.encode("utf-8")
    first = (0x80 if fin else 0x00) | (opcode & 0x0F)
    length = len(payload)
    mask_bit = 0x80 if mask else 0x00
    if length < 126:
        header = struct.pack("!BB", first, mask_bit | length)
    elif length < 65536:
        header = struct.pack("!BBH", first, mask_bit | 126, length)
    else:
        header = struct.pack("!BBQ", first, mask_bit | 127, length)
    if not mask:
        return header + payload
    if mask_key is None:
        mask_key = secrets.token_bytes(4)
    masked = bytes(b ^ mask_key[i % 4] for i, b in enumerate(payload))
    return header + mask_key + masked


def ws_try_decode_frame(buf, max_payload=MAX_FRAME_BYTES):
    """Decode one frame from ``buf`` (bytes).

    Returns ``((fin, opcode, payload_bytes, masked), consumed)`` or
    ``None`` when the buffer does not yet hold a complete frame.
    Raises ValueError on a frame larger than max_payload.
    """
    if len(buf) < 2:
        return None
    b0, b1 = buf[0], buf[1]
    fin = bool(b0 & 0x80)
    opcode = b0 & 0x0F
    masked = bool(b1 & 0x80)
    length = b1 & 0x7F
    pos = 2
    if length == 126:
        if len(buf) < pos + 2:
            return None
        length = struct.unpack("!H", buf[pos:pos + 2])[0]
        pos += 2
    elif length == 127:
        if len(buf) < pos + 8:
            return None
        length = struct.unpack("!Q", buf[pos:pos + 8])[0]
        pos += 8
    if length > max_payload:
        raise ValueError("websocket frame too large: %d bytes" % length)
    mask_key = None
    if masked:
        if len(buf) < pos + 4:
            return None
        mask_key = buf[pos:pos + 4]
        pos += 4
    if len(buf) < pos + length:
        return None
    payload = bytes(buf[pos:pos + length])
    if mask_key is not None:
        payload = bytes(b ^ mask_key[i % 4] for i, b in enumerate(payload))
    return (fin, opcode, payload, masked), pos + length


class WebSocketClient:
    """Blocking-send / threaded-receive RFC 6455 client (ws + wss)."""

    def __init__(self, url, token, on_message, timeout=15):
        parsed = urllib.parse.urlparse(url)
        if parsed.scheme not in ("ws", "wss"):
            raise ValueError(
                "relay URL must start with ws:// or wss://: %r" % url)
        self.scheme = parsed.scheme
        self.host = parsed.hostname or "127.0.0.1"
        self.port = parsed.port or (443 if self.scheme == "wss" else 80)
        self.path = parsed.path or "/agent"
        if parsed.query:
            self.path += "?" + parsed.query
        self.on_message = on_message
        self._send_lock = threading.Lock()
        self._closed = False
        raw = socket.create_connection((self.host, self.port),
                                       timeout=timeout)
        if self.scheme == "wss":
            context = ssl.create_default_context()
            raw = context.wrap_socket(raw, server_hostname=self.host)
        self.sock = raw
        self.sock.settimeout(timeout)
        try:
            self._handshake(token)
        except Exception:
            try:
                self.sock.close()
            except OSError:
                pass
            raise
        self.sock.settimeout(None)
        self._thread = threading.Thread(target=self._recv_loop, daemon=True)
        self._thread.start()

    def _handshake(self, token):
        key = base64.b64encode(secrets.token_bytes(16)).decode("ascii")
        host_header = self.host
        if ":" in host_header and not host_header.startswith("["):
            host_header = "[%s]" % host_header       # IPv6 literal
        request = (
            "GET %s HTTP/1.1\r\n"
            "Host: %s:%d\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            "Sec-WebSocket-Key: %s\r\n"
            "Sec-WebSocket-Version: 13\r\n"
            "X-MJR-Token: %s\r\n"
            "User-Agent: MJR-Agent/%s\r\n"
            "\r\n" % (self.path, host_header, self.port, key, token,
                      VERSION))
        self.sock.sendall(request.encode("ascii"))
        buf = b""
        while b"\r\n\r\n" not in buf:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise ConnectionError("relay handshake: EOF")
            buf += chunk
            if len(buf) > 65536:
                raise ConnectionError("relay handshake: oversized response")
        head, _, rest = buf.partition(b"\r\n\r\n")
        status_line = head.split(b"\r\n", 1)[0].decode("latin-1")
        if " 101" not in status_line:
            # 401 here almost always means a wrong agent token.
            raise ConnectionError(
                "relay handshake failed: %s" % status_line.strip())
        accept = None
        for line in head.decode("latin-1").split("\r\n")[1:]:
            if line.lower().startswith("sec-websocket-accept:"):
                accept = line.split(":", 1)[1].strip()
        if accept != ws_accept_key(key):
            raise ConnectionError("relay handshake: bad accept key")
        self._leftover = rest

    @property
    def closed(self):
        return self._closed

    def send_text(self, text):
        frame = ws_encode_frame(text, OP_TEXT)
        with self._send_lock:
            if self._closed:
                raise ConnectionError("websocket closed")
            self.sock.sendall(frame)

    def send_json(self, payload):
        self.send_text(json.dumps(payload))

    def _send_pong(self, payload):
        frame = ws_encode_frame(payload, OP_PONG)
        with self._send_lock:
            try:
                self.sock.sendall(frame)
            except OSError:
                pass

    def _recv_loop(self):
        buf = bytearray(self._leftover)
        frag_parts = []
        try:
            while not self._closed:
                decoded = ws_try_decode_frame(bytes(buf))
                if decoded is None:
                    chunk = self.sock.recv(65536)
                    if not chunk:
                        break
                    buf.extend(chunk)
                    continue
                (fin, opcode, payload, _masked), consumed = decoded
                del buf[:consumed]
                if opcode == OP_PING:
                    self._send_pong(payload)
                elif opcode == OP_PONG:
                    continue
                elif opcode == OP_CLOSE:
                    break
                elif opcode in (OP_TEXT, OP_BINARY):
                    if fin:
                        self._deliver(payload)
                    else:
                        frag_parts = [payload]
                elif opcode == OP_CONT:
                    frag_parts.append(payload)
                    if fin:
                        self._deliver(b"".join(frag_parts))
                        frag_parts = []
        except (OSError, ConnectionError, ValueError):
            pass
        finally:
            self._closed = True
            try:
                self.on_message(None)   # signal disconnect
            except Exception:
                pass

    def _deliver(self, payload):
        try:
            self.on_message(payload.decode("utf-8", "replace"))
        except Exception:
            pass

    def close(self):
        was_closed = self._closed
        self._closed = True
        if not was_closed:
            try:
                with self._send_lock:
                    self.sock.sendall(ws_encode_frame(b"", OP_CLOSE))
            except OSError:
                pass
        try:
            self.sock.close()
        except OSError:
            pass


# --------------------------------------------------------------------------
# Config
# --------------------------------------------------------------------------

def default_config_dir():
    return Path.home() / ".mjr-agent"


def default_config_path():
    return default_config_dir() / "config.json"


def _parse_bool(value, default=True):
    if value is None:
        return default
    if isinstance(value, bool):
        return value
    text = str(value).strip().lower()
    if text in ("1", "true", "yes", "on"):
        return True
    if text in ("0", "false", "no", "off", ""):
        return False
    raise ValueError("expected a boolean (1/0/true/false), got %r" % value)


def _parse_port(value, default=DEFAULT_DIRECT_PORT):
    if value is None or value == "":
        return default
    try:
        port = int(value)
    except (TypeError, ValueError):
        raise ValueError("direct_port must be an integer, got %r" % value)
    if not 0 <= port <= 65535:
        raise ValueError("direct_port out of range: %d" % port)
    return port


def token_ok(provided, expected):
    """Constant-time token check. Empty expected never authorises."""
    if not provided or not expected:
        return False
    return hmac.compare_digest(
        str(provided).encode("utf-8"), str(expected).encode("utf-8"))


def load_config(config_path=None, env=None):
    """Load config JSON, then apply env overrides. Pure-ish: env is
    injectable for tests. The token is returned, never printed here."""
    env = os.environ if env is None else env
    path = Path(config_path) if config_path else default_config_path()
    config = {}
    if path.is_file():
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError) as exc:
            raise ValueError("cannot read config %s: %s" % (path, exc))
        if not isinstance(data, dict):
            raise ValueError("config %s must contain a JSON object" % path)
        config = data
    config = dict(config)
    if env.get("MJR_AGENT_RELAY"):
        config["relay_url"] = env["MJR_AGENT_RELAY"]
    if env.get("MJR_AGENT_TOKEN"):
        config["token"] = env["MJR_AGENT_TOKEN"]
    if env.get("MJR_AGENT_NAME"):
        config["name"] = env["MJR_AGENT_NAME"]
    if env.get("MJR_AGENT_DIRECT") not in (None, ""):
        config["direct_enabled"] = env["MJR_AGENT_DIRECT"]
    if env.get("MJR_AGENT_DIRECT_PORT"):
        config["direct_port"] = env["MJR_AGENT_DIRECT_PORT"]
    if env.get("MJR_AGENT_DIRECT_HOST"):
        config["direct_host"] = env["MJR_AGENT_DIRECT_HOST"]
    # Direct mode defaults ON; relay stays optional (absent relay_url
    # means direct-only, never an error by itself).
    config["direct_enabled"] = _parse_bool(
        config.get("direct_enabled"), default=True)
    config["direct_port"] = _parse_port(config.get("direct_port"))
    config["direct_host"] = str(
        config.get("direct_host") or DEFAULT_DIRECT_HOST).strip() \
        or DEFAULT_DIRECT_HOST
    # Legacy allowed_roots / MJR_AGENT_ROOTS: deprecated and ignored.
    # The agent is not folder-restricted; drop the key so nothing
    # downstream can mistake it for a restriction.
    config.pop("allowed_roots", None)
    config.setdefault("name", socket.gethostname() or "desktop")
    config["_config_path"] = str(path)
    return config


def ensure_device_id(config):
    """Stable device id: from config, else generated and persisted next
    to the config file (device_id file) so reinstalls keep identity
    even when the token/relay come only from the environment."""
    device_id = str(config.get("device_id") or "").strip()
    if device_id:
        return device_id
    config_dir = Path(config["_config_path"]).parent
    id_file = config_dir / "device_id"
    try:
        if id_file.is_file():
            existing = id_file.read_text(encoding="utf-8").strip()
            if existing:
                return existing
    except OSError:
        pass
    device_id = "dev-" + secrets.token_hex(6)
    try:
        config_dir.mkdir(parents=True, exist_ok=True)
        id_file.write_text(device_id + "\n", encoding="utf-8")
    except OSError:
        pass            # identity just won't survive a restart
    return device_id


def write_config(config_path, relay_url, token, name,
                 direct_enabled=None, direct_port=None, direct_host=None):
    """Write config.json with owner-only permissions where supported.

    ``relay_url`` may be empty/None for a direct-only setup; the key
    is then omitted entirely. Direct settings default to enabled on
    port 8794 unless the existing config (or the caller) says else."""
    path = Path(config_path)
    path.parent.mkdir(parents=True, exist_ok=True)
    existing = {}
    if path.is_file():
        try:
            existing = json.loads(path.read_text(encoding="utf-8")) or {}
        except (OSError, ValueError):
            existing = {}
    data = {
        "token": token,
        "name": name or socket.gethostname() or "desktop",
        "device_id": existing.get("device_id")
        or ("dev-" + secrets.token_hex(6)),
        "direct_enabled": _parse_bool(
            existing.get("direct_enabled")
            if direct_enabled is None else direct_enabled, default=True),
        "direct_port": _parse_port(
            existing.get("direct_port")
            if direct_port is None else direct_port),
        "direct_host": str(
            (existing.get("direct_host")
             if direct_host is None else direct_host)
            or DEFAULT_DIRECT_HOST),
    }
    if str(relay_url or "").strip():
        data = {"relay_url": str(relay_url).strip(), **data}
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    if not IS_WINDOWS:
        try:
            os.chmod(path, 0o600)
            os.chmod(path.parent, 0o700)
        except OSError:
            pass
    return data


class AuditLog:
    """Local JSON-lines audit log. Records every command and file op
    the relay asked for, with exit codes. The token is never written;
    command text is truncated. This is the desktop owner's record."""

    def __init__(self, path=None):
        self.path = Path(path) if path else \
            default_config_dir() / "audit.log"
        self._lock = threading.Lock()

    def write(self, event, **fields):
        record = {"ts": _iso(), "event": event}
        record.update(fields)
        line = json.dumps(record, ensure_ascii=False)
        with self._lock:
            try:
                self.path.parent.mkdir(parents=True, exist_ok=True)
                try:
                    if self.path.stat().st_size > AUDIT_MAX_BYTES:
                        rotated = self.path.with_suffix(".log.1")
                        os.replace(self.path, rotated)
                except OSError:
                    pass
                with open(self.path, "a", encoding="utf-8") as handle:
                    handle.write(line + "\n")
            except OSError:
                pass            # auditing must never break the agent


# --------------------------------------------------------------------------
# Shell detection (pure core, injectable for tests)
# --------------------------------------------------------------------------

def parse_wsl_distros(output):
    """Parse `wsl -l -q` output. wsl.exe prints UTF-16LE (with NULs
    when captured as bytes); accept bytes or str, return distro names."""
    if output is None:
        return []
    if isinstance(output, bytes):
        if b"\x00" in output:
            text = output.decode("utf-16-le", "replace")
        else:
            text = output.decode("utf-8", "replace")
    else:
        text = str(output).replace("\x00", "")
    distros = []
    for line in text.splitlines():
        name = line.strip().strip("\ufeff")
        # Skip wsl's own notices if the tool printed prose instead.
        if name and " " not in name:
            distros.append(name)
    return distros


def detect_shells(system=None, which=None, wsl_distros=None):
    """Return [{id, label, path}] for shells present on this machine.

    macOS/Linux: zsh, bash, sh (in that preference order).
    Windows: powershell, pwsh, cmd, plus one entry per WSL distro
    (id "wsl:<Distro>"). ``which``/``wsl_distros`` injectable for tests.
    """
    system = (system or platform.system() or "").lower()
    which = shutil.which if which is None else which
    shells = []
    if system.startswith("win"):
        for shell_id, label, exe in (
                ("powershell", "Windows PowerShell", "powershell.exe"),
                ("pwsh", "PowerShell 7+", "pwsh.exe"),
                ("cmd", "Command Prompt", "cmd.exe")):
            path = which(exe) or which(shell_id)
            if path:
                shells.append({"id": shell_id, "label": label,
                               "path": path})
        wsl_path = which("wsl.exe") or which("wsl")
        if wsl_path:
            for distro in (wsl_distros or []):
                shells.append({
                    "id": "wsl:%s" % distro,
                    "label": "WSL: %s" % distro,
                    "path": wsl_path,
                })
    else:
        for shell_id, label in (("zsh", "zsh"), ("bash", "bash"),
                                ("sh", "sh")):
            path = which(shell_id)
            if path:
                shells.append({"id": shell_id, "label": label,
                               "path": path})
    return shells


def collect_wsl_distros():
    """Run `wsl -l -q` on Windows; [] anywhere else / on any error."""
    if not IS_WINDOWS:
        return []
    wsl = shutil.which("wsl.exe") or shutil.which("wsl")
    if not wsl:
        return []
    try:
        result = subprocess.run(
            [wsl, "-l", "-q"], stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return []
    return parse_wsl_distros(result.stdout)


def shell_argv(shell_id, command, shells):
    """Build argv to run ``command`` in ``shell_id``.

    Raises ValueError for an unknown/unavailable shell. POSIX shells
    run as login shells (-lc) so PATH from the user's profile applies;
    sh gets -c (not every sh supports -l the same way)."""
    by_id = {s["id"]: s for s in shells}
    entry = by_id.get(shell_id)
    if entry is None:
        raise ValueError(
            "shell not available on this device: %r (available: %s)"
            % (shell_id, ", ".join(sorted(by_id)) or "none"))
    path = entry["path"]
    if shell_id in ("zsh", "bash"):
        return [path, "-lc", command]
    if shell_id == "sh":
        return [path, "-c", command]
    if shell_id in ("powershell", "pwsh"):
        return [path, "-NoProfile", "-NonInteractive",
                "-ExecutionPolicy", "Bypass", "-Command", command]
    if shell_id == "cmd":
        return [path, "/d", "/s", "/c", command]
    if shell_id.startswith("wsl:"):
        distro = shell_id[4:]
        return [path, "-d", distro, "--", "bash", "-lc", command]
    raise ValueError("unknown shell id: %r" % shell_id)


def device_info(config, shells):
    return {
        "device_id": config["device_id"],
        "name": config.get("name") or socket.gethostname(),
        "os": platform.system() or sys.platform,
        "os_version": platform.release(),
        "arch": platform.machine(),
        "shells": [{"id": s["id"], "label": s["label"]} for s in shells],
        "agent_version": VERSION,
    }


# --------------------------------------------------------------------------
# File operations: full user-level access, no folder restriction.
# Size caps + atomic write still apply; OS permissions of the user
# running the agent are the only limit (no root/admin elevation).
# --------------------------------------------------------------------------

def resolve_path(path):
    """Resolve ``path`` to an absolute Path. No restriction: any
    path the desktop user can access is allowed, including ``..``
    traversal and symlinks (both are followed, exactly as the user
    themselves would experience). An empty path means the home
    directory; relative paths are taken relative to home."""
    raw = str(path or "").strip()
    if not raw:
        return Path.home().resolve()
    candidate = Path(raw).expanduser()
    if not candidate.is_absolute():
        candidate = Path.home() / candidate
    try:
        return candidate.resolve()
    except (OSError, RuntimeError) as exc:
        raise ValueError("cannot resolve path %r: %s" % (raw, exc))


def file_list(path):
    target = resolve_path(path)
    if not target.is_dir():
        raise ValueError("not a directory: %s" % target)
    entries = []
    for child in target.iterdir():
        try:
            stat = child.stat()
            is_dir = child.is_dir()
            entries.append({
                "name": child.name,
                "path": str(child),
                "is_dir": is_dir,
                "size": 0 if is_dir else stat.st_size,
                "modified": _iso(stat.st_mtime),
            })
        except OSError:
            continue            # dangling symlink / no permission: skip
    entries.sort(key=lambda e: (not e["is_dir"], e["name"].lower()))
    truncated = len(entries) > MAX_LIST_ENTRIES
    return {
        "path": str(target),
        "entries": entries[:MAX_LIST_ENTRIES],
        "truncated": truncated,
    }


def file_read(path):
    target = resolve_path(path)
    if target.is_dir():
        raise ValueError("path is a directory: %s" % target)
    size = target.stat().st_size
    if size > MAX_READ_BYTES:
        raise ValueError(
            "file too large to read via agent: %d bytes (cap %d)"
            % (size, MAX_READ_BYTES))
    data = target.read_bytes()
    return {
        "path": str(target),
        "size": len(data),
        "content_base64": base64.b64encode(data).decode("ascii"),
    }


def file_write(path, content_base64):
    if not str(path or "").strip():
        raise ValueError("path is required")
    target = resolve_path(path)
    if target.is_dir():
        raise ValueError("path is a directory: %s" % target)
    try:
        data = base64.b64decode(str(content_base64 or ""), validate=True)
    except (ValueError, TypeError):
        raise ValueError("content_base64 is not valid base64")
    if len(data) > MAX_WRITE_BYTES:
        raise ValueError(
            "content too large: %d bytes (cap %d)"
            % (len(data), MAX_WRITE_BYTES))
    target.parent.mkdir(parents=True, exist_ok=True)
    # Resolve again after creating parents so the atomic replace
    # lands on the real target even through a symlinked parent.
    target = resolve_path(str(target))
    tmp = target.with_name(".%s.mjr-tmp-%s"
                           % (target.name, secrets.token_hex(4)))
    try:
        tmp.write_bytes(data)
        os.replace(tmp, target)
    finally:
        try:
            if tmp.exists():
                tmp.unlink()
        except OSError:
            pass
    return {"path": str(target), "size": len(data)}


# --------------------------------------------------------------------------
# Command execution with streaming
# --------------------------------------------------------------------------

def clamp_timeout(value):
    try:
        timeout = int(value)
    except (TypeError, ValueError):
        timeout = DEFAULT_TIMEOUT
    return max(1, min(timeout, MAX_TIMEOUT))


def kill_process_tree(proc):
    """Terminate a process and its children.

    POSIX: the child was started in its own session, so kill the
    whole process group (SIGTERM, then SIGKILL after a grace period
    handled by the caller waiting). Windows: taskkill /T /F walks the
    tree; this is not a Job Object, so a grandchild that reparented
    itself can survive — documented limit."""
    if proc.poll() is not None:
        return
    if IS_WINDOWS:
        try:
            subprocess.run(
                ["taskkill", "/PID", str(proc.pid), "/T", "/F"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                timeout=10)
            return
        except (OSError, subprocess.TimeoutExpired):
            pass
        try:
            proc.kill()
        except OSError:
            pass
        return
    try:
        os.killpg(os.getpgid(proc.pid), signal.SIGTERM)
    except (OSError, ProcessLookupError):
        try:
            proc.terminate()
        except OSError:
            pass


def force_kill_process_tree(proc):
    if proc.poll() is not None:
        return
    if IS_WINDOWS:
        kill_process_tree(proc)
        return
    try:
        os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
    except (OSError, ProcessLookupError):
        try:
            proc.kill()
        except OSError:
            pass


class JobRunner:
    """Runs one command, streaming chunks through ``send`` (a callable
    taking a JSON-able dict). One thread per job; kill() is thread-safe."""

    def __init__(self, send, audit, shells):
        self._send = send
        self._audit = audit
        self._shells = shells
        self._jobs = {}                 # job_id -> {proc, killed, ...}
        self._lock = threading.Lock()

    def update_shells(self, shells):
        self._shells = shells

    def start(self, job_id, shell_id, command, timeout, cwd=None,
              source="relay"):
        thread = threading.Thread(
            target=self._run,
            args=(job_id, shell_id, command, clamp_timeout(timeout), cwd,
                  source),
            daemon=True)
        thread.start()

    def kill(self, job_id, source="relay"):
        with self._lock:
            job = self._jobs.get(job_id)
        if job is None:
            return False
        job["killed"] = True
        proc = job.get("proc")
        if proc is not None:
            kill_process_tree(proc)
        self._audit.write("kill", job_id=job_id, source=source)
        return True

    def kill_all(self):
        with self._lock:
            job_ids = list(self._jobs)
        for job_id in job_ids:
            self.kill(job_id)

    def _emit_chunk(self, job, job_id, stream, text):
        if not text:
            return
        for start in range(0, len(text), CHUNK_CHARS):
            with job["seq_lock"]:
                job["seq"] += 1
                seq = job["seq"]
            self._send({
                "type": "chunk", "job_id": job_id, "seq": seq,
                "stream": stream, "text": text[start:start + CHUNK_CHARS],
            })

    def _pump(self, job, job_id, stream_name, pipe):
        decoder = codecs.getincrementaldecoder("utf-8")("replace")
        try:
            while True:
                data = pipe.read1(8192) if hasattr(pipe, "read1") \
                    else pipe.read(8192)
                if not data:
                    break
                self._emit_chunk(job, job_id, stream_name,
                                 decoder.decode(data))
        except (OSError, ValueError):
            pass
        tail = decoder.decode(b"", final=True)
        if tail:
            self._emit_chunk(job, job_id, stream_name, tail)

    def _run(self, job_id, shell_id, command, timeout, cwd,
             source="relay"):
        job = {"proc": None, "killed": False, "timed_out": False,
               "seq": 0, "seq_lock": threading.Lock()}
        with self._lock:
            self._jobs[job_id] = job
        exit_code = None
        self._audit.write("run", job_id=job_id, shell=shell_id,
                          source=source,
                          command=str(command)[:2000], timeout=timeout)
        try:
            if not self._shells:
                raise ValueError("no shell available on this device")
            chosen = shell_id or self._shells[0]["id"]
            argv = shell_argv(chosen, str(command), self._shells)
            # cwd may be any path the desktop user can access;
            # default (and empty/relative base) is the home dir.
            workdir = str(resolve_path(cwd))
            env = dict(os.environ)
            env.setdefault("TERM", "dumb")
            popen_kwargs = {
                "stdin": subprocess.DEVNULL,
                "stdout": subprocess.PIPE,
                "stderr": subprocess.PIPE,
                "cwd": workdir,
                "env": env,
            }
            if IS_WINDOWS:
                popen_kwargs["creationflags"] = getattr(
                    subprocess, "CREATE_NEW_PROCESS_GROUP", 0)
            else:
                popen_kwargs["start_new_session"] = True
            proc = subprocess.Popen(argv, **popen_kwargs)
            job["proc"] = proc
            if job["killed"]:           # kill raced the spawn
                kill_process_tree(proc)
            pumps = [
                threading.Thread(target=self._pump, daemon=True,
                                 args=(job, job_id, "stdout", proc.stdout)),
                threading.Thread(target=self._pump, daemon=True,
                                 args=(job, job_id, "stderr", proc.stderr)),
            ]
            for pump in pumps:
                pump.start()
            try:
                exit_code = proc.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                job["timed_out"] = True
                self._emit_chunk(
                    job, job_id, "stderr",
                    "\n[mjr-agent] timeout after %ds, killing\n" % timeout)
                kill_process_tree(proc)
                try:
                    exit_code = proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    force_kill_process_tree(proc)
                    exit_code = proc.wait()
            if job["killed"] and proc.poll() is None:
                force_kill_process_tree(proc)
                exit_code = proc.wait()
            for pump in pumps:
                pump.join(timeout=5)
        except Exception as exc:        # spawn/shell/cwd errors: honest
            self._emit_chunk(job, job_id, "stderr",
                             "[mjr-agent] %s: %s\n"
                             % (type(exc).__name__, exc))
            exit_code = 127 if exit_code is None else exit_code
        finally:
            with self._lock:
                self._jobs.pop(job_id, None)
            self._audit.write("exit", job_id=job_id, source=source,
                              exit_code=exit_code,
                              killed=job["killed"],
                              timed_out=job["timed_out"])
            try:
                self._send({
                    "type": "exit", "job_id": job_id,
                    "exit_code": exit_code,
                    "killed": job["killed"],
                    "timed_out": job["timed_out"],
                })
            except Exception:
                pass                    # relay gone; job still audited


# --------------------------------------------------------------------------
# DIRECT mode: token-authenticated HTTP server on this machine (LAN /
# Tailscale, no VPS). Endpoint shapes match the relay HTTP API exactly
# (backend/agent_relay.py) so the app reuses one parser:
#   GET  /health                     {ok, version, mode, device_id, ...}
#   GET  /device                     single device object (relay entry
#                                    shape) + device/devices aliases
#   POST /run                        {shell, command, timeout, cwd?}
#                                    -> {job_id, device_id, status}
#   GET  /jobs/{id}/chunks?after=N   same polling shape as relay
#   POST /jobs/{id}/kill             same shape as relay
#   GET  /files?path=  GET /file?path=  POST /file {path, content_base64}
# Relay-style aliases (/devices, /devices/{id}/run|files|file) are also
# accepted. Every endpoint requires X-MJR-Token (or Bearer), compared
# constant-time. Execution reuses JobRunner + file_list/read/write --
# the same core the relay path uses, no duplicated shell/file logic.
# --------------------------------------------------------------------------

class DirectError(Exception):
    def __init__(self, message, status=400):
        super().__init__(message)
        self.status = status


class DirectJobStore:
    """Jobs started via direct HTTP + their streamed chunks.

    Mirrors the relay's JobStore semantics: chunks stored in arrival
    order, ``seq`` is the 1-based index, the app polls ``after=N`` and
    feeds back ``next_after``; stored output capped at
    MAX_JOB_CHUNK_BYTES with one truncation marker; finished jobs kept
    JOB_RETENTION_SECONDS / MAX_JOBS_KEPT."""

    def __init__(self):
        self._lock = threading.Lock()
        self._jobs = {}
        self._order = []

    def create(self, device_id, shell, command, timeout):
        job_id = "job-" + secrets.token_hex(6)
        job = {
            "id": job_id, "device_id": device_id, "shell": shell,
            "command": command, "timeout": timeout,
            "status": "running", "chunks": [], "stored_bytes": 0,
            "truncated": False, "exit_code": None, "killed": False,
            "timed_out": False, "error": None,
            "created_at": time.time(), "finished_at": None,
        }
        with self._lock:
            self._jobs[job_id] = job
            self._order.append(job_id)
            self._prune_locked()
        return job_id

    def _prune_locked(self):
        now = time.time()
        keep = []
        for job_id in self._order:
            job = self._jobs.get(job_id)
            if job is None:
                continue
            finished = job.get("finished_at")
            if finished and now - finished > JOB_RETENTION_SECONDS:
                del self._jobs[job_id]
                continue
            keep.append(job_id)
        while len(keep) > MAX_JOBS_KEPT:
            victim = None
            for job_id in keep:
                if self._jobs[job_id]["status"] != "running":
                    victim = job_id
                    break
            victim = victim or keep[0]
            keep.remove(victim)
            del self._jobs[victim]
        self._order = keep

    def contains(self, job_id):
        with self._lock:
            return job_id in self._jobs

    def get(self, job_id):
        with self._lock:
            job = self._jobs.get(job_id)
            return dict(job) if job else None

    def handle_event(self, payload):
        """Consume a JobRunner chunk/exit payload for a direct job."""
        kind = payload.get("type")
        job_id = str(payload.get("job_id") or "")
        if kind == "chunk":
            self._append_chunk(job_id, str(payload.get("stream")
                                           or "stdout"),
                               str(payload.get("text") or ""))
        elif kind == "exit":
            with self._lock:
                job = self._jobs.get(job_id)
                if job is not None and job["status"] == "running":
                    job["status"] = "done"
                    job["exit_code"] = payload.get("exit_code")
                    job["killed"] = bool(payload.get("killed"))
                    job["timed_out"] = bool(payload.get("timed_out"))
                    job["finished_at"] = time.time()

    def _append_chunk(self, job_id, stream, text):
        with self._lock:
            job = self._jobs.get(job_id)
            if job is None or job["status"] != "running" \
                    or job["truncated"]:
                return
            if job["stored_bytes"] + len(text) > MAX_JOB_CHUNK_BYTES:
                job["truncated"] = True
                marker = ("\n[mjr-agent] output truncated at %d bytes; "
                          "command keeps running, further output "
                          "dropped\n" % MAX_JOB_CHUNK_BYTES)
                job["chunks"].append({
                    "seq": len(job["chunks"]) + 1,
                    "stream": "stderr", "text": marker})
                job["stored_bytes"] += len(marker)
                return
            job["chunks"].append({
                "seq": len(job["chunks"]) + 1,
                "stream": stream if stream in ("stdout", "stderr")
                else "stdout",
                "text": text,
            })
            job["stored_bytes"] += len(text)

    def chunks_after(self, job_id, after):
        """Polling view identical to the relay's chunks_after."""
        with self._lock:
            job = self._jobs.get(job_id)
            if job is None:
                return None
            after = max(0, int(after))
            return {
                "job_id": job_id,
                "device_id": job["device_id"],
                "status": job["status"],
                "chunks": [dict(c) for c in job["chunks"][after:]],
                "next_after": len(job["chunks"]),
                "done": job["status"] != "running",
                "exit_code": job["exit_code"],
                "killed": job["killed"],
                "timed_out": job["timed_out"],
                "truncated": job["truncated"],
                "error": job["error"],
            }


def is_tailscale_ip(ip):
    """Tailscale hands out 100.64.0.0/10 addresses."""
    parts = str(ip).split(".")
    if len(parts) != 4:
        return False
    try:
        return int(parts[0]) == 100 and 64 <= int(parts[1]) <= 127
    except ValueError:
        return False


def local_ipv4_addresses():
    """Best-effort LAN/Tailscale IPv4 addresses of this machine.

    Stdlib has no portable getifaddrs, so combine hostname resolution
    with the UDP route-lookup trick (connect() on a UDP socket sends
    nothing; it just picks the outbound interface). Loopback and
    link-local are dropped; Tailscale (100.x) sorts last."""
    found = set()
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None,
                                       socket.AF_INET,
                                       socket.SOCK_DGRAM):
            found.add(info[4][0])
    except OSError:
        pass
    try:
        probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            probe.connect(("8.8.8.8", 80))
            found.add(probe.getsockname()[0])
        finally:
            probe.close()
    except OSError:
        pass
    addresses = [ip for ip in found
                 if ip and not ip.startswith(("127.", "169.254."))
                 and ip != "0.0.0.0"]
    addresses.sort(key=lambda ip: (is_tailscale_ip(ip), ip))
    return addresses


def reachable_direct_urls(host, port, addresses=None):
    """[(url, label)] the app can use to reach the direct server."""
    host = str(host or DEFAULT_DIRECT_HOST)
    if host in ("0.0.0.0", "::", ""):
        urls = [("http://127.0.0.1:%d" % port, "localhost")]
        for ip in (local_ipv4_addresses() if addresses is None
                   else addresses):
            label = "Tailscale" if is_tailscale_ip(ip) else "LAN"
            urls.append(("http://%s:%d" % (ip, port), label))
        return urls
    shown = "[%s]" % host if ":" in host else host
    return [("http://%s:%d" % (shown, port), "bind host")]


class DirectHandler(BaseHTTPRequestHandler):
    server_version = "MJRAgentDirect/%s" % VERSION
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass                    # selective logging in _handle instead

    @property
    def agent(self):
        return self.server.agent

    def _send_json(self, status, payload):
        raw = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def _provided_token(self):
        provided = self.headers.get("X-MJR-Token") or ""
        if not provided:
            auth = self.headers.get("Authorization") or ""
            if auth.lower().startswith("bearer "):
                provided = auth[7:].strip()
        return provided

    def _read_body(self):
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            raise DirectError("bad Content-Length")
        if length > MAX_BODY_BYTES:
            raise DirectError("request body too large", 413)
        if length <= 0:
            return {}
        raw = self.rfile.read(length)
        if not raw:
            return {}
        try:
            data = json.loads(raw.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            raise DirectError("request body must be JSON")
        if not isinstance(data, dict):
            raise DirectError("request body must be a JSON object")
        return data

    def do_GET(self):
        self._handle("GET")

    def do_POST(self):
        self._handle("POST")

    def do_PUT(self):
        self._handle("PUT")

    def do_DELETE(self):
        self._handle("DELETE")

    def do_PATCH(self):
        self._handle("PATCH")

    def _handle(self, method):
        agent = self.agent
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path.rstrip("/") or "/"
        query = urllib.parse.parse_qs(parsed.query)
        remote = self.client_address[0] if self.client_address else ""
        # Successful chunk polls / health / device reads are not
        # audited individually (polling would rotate the audit log
        # away); every other direct request, and every auth failure,
        # is. The token itself is never logged anywhere.
        quiet = method == "GET" and (
            path in ("/health", "/device", "/devices")
            or (path.startswith("/jobs/") and path.endswith("/chunks")))
        try:
            if not token_ok(self._provided_token(),
                            str(agent.config.get("token") or "")):
                agent.audit.write("direct_auth_rejected", remote=remote,
                                  method=method, path=path)
                agent._log("direct: rejected unauthenticated %s %s "
                           "from %s" % (method, path, remote))
                return self._send_json(401, {
                    "ok": False,
                    "error": "unauthorised: header X-MJR-Token missing "
                             "or wrong"})
            body = self._read_body() if method == "POST" else {}
            result = self._dispatch(method, path, query, body)
            if not quiet:
                agent.audit.write("direct_request", remote=remote,
                                  method=method, path=path, status=200)
            payload = {"ok": True}
            payload.update(result)
            self._send_json(200, payload)
        except DirectError as exc:
            if not quiet:
                agent.audit.write("direct_request", remote=remote,
                                  method=method, path=path,
                                  status=exc.status,
                                  error=str(exc)[:300])
            self._send_json(exc.status,
                            {"ok": False, "error": str(exc)})
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception as exc:        # honest, never fake success
            try:
                self._send_json(500, {"ok": False,
                                      "error": "%s: %s"
                                      % (type(exc).__name__, exc)})
            except Exception:
                pass

    def _check_device_id(self, device_id):
        if device_id != self.agent.config["device_id"]:
            raise DirectError("device not found: %s" % device_id, 404)

    def _file_result(self, kind, path, content_base64=None):
        try:
            result = self.agent._execute_file_op(
                kind, path, content_base64, source="direct")
        except Exception as exc:
            # Same status + error string the relay surfaces when the
            # agent refuses a file op (403, "Type: message").
            raise DirectError("%s: %s" % (type(exc).__name__, exc), 403)
        result = dict(result)
        result["device_id"] = self.agent.config["device_id"]
        return result

    def _dispatch(self, method, path, query, body):
        agent = self.agent
        parts = [urllib.parse.unquote(p) for p in path.split("/")
                 if p != ""]
        # GET /health (authenticated like everything else)
        if method == "GET" and parts == ["health"]:
            return {
                "version": VERSION,
                "agent_version": VERSION,
                "mode": "direct",
                "device_id": agent.config["device_id"],
                "name": agent.config.get("name"),
                "online": True,
                "direct_port": agent.direct_port_actual,
            }
        # GET /device -- single device object, relay entry shape.
        # Top-level fields, "device" and "devices" aliases are all
        # the same entry so any relay-shaped parser works unchanged.
        if method == "GET" and parts == ["device"]:
            entry = agent.device_entry()
            result = dict(entry)
            result["device"] = entry
            result["devices"] = [entry]
            return result
        # GET /devices (relay alias: one-element list)
        if method == "GET" and parts == ["devices"]:
            return {"devices": [agent.device_entry()]}
        # POST /run  {shell, command, timeout, cwd?}
        if method == "POST" and parts == ["run"]:
            return agent.direct_run(body.get("shell"),
                                    body.get("command"),
                                    body.get("timeout"),
                                    cwd=body.get("cwd"))
        # POST /devices/{id}/run (relay alias)
        if method == "POST" and len(parts) == 3 \
                and parts[0] == "devices" and parts[2] == "run":
            self._check_device_id(parts[1])
            return agent.direct_run(body.get("shell"),
                                    body.get("command"),
                                    body.get("timeout"),
                                    cwd=body.get("cwd"))
        # GET /jobs/{id}/chunks?after=N[&wait=seconds]
        if method == "GET" and len(parts) == 3 \
                and parts[0] == "jobs" and parts[2] == "chunks":
            try:
                after = int((query.get("after") or ["0"])[0])
            except ValueError:
                raise DirectError("after must be an integer")
            try:
                wait = float((query.get("wait") or ["0"])[0])
            except ValueError:
                wait = 0.0
            wait = max(0.0, min(wait, 10.0))
            deadline = time.time() + wait
            while True:
                view = agent.direct_jobs.chunks_after(parts[1], after)
                if view is None:
                    raise DirectError("job not found: %s" % parts[1], 404)
                if view["chunks"] or view["done"] \
                        or time.time() >= deadline:
                    return view
                time.sleep(0.1)
        # POST /jobs/{id}/kill
        if method == "POST" and len(parts) == 3 \
                and parts[0] == "jobs" and parts[2] == "kill":
            return agent.direct_kill(parts[1])
        # GET /files?path=  (+ relay alias /devices/{id}/files)
        if method == "GET" and (parts == ["files"] or (
                len(parts) == 3 and parts[0] == "devices"
                and parts[2] == "files")):
            if len(parts) == 3:
                self._check_device_id(parts[1])
            return self._file_result(
                "file_list", (query.get("path") or [""])[0])
        # GET /file?path=  (+ relay alias)
        if method == "GET" and (parts == ["file"] or (
                len(parts) == 3 and parts[0] == "devices"
                and parts[2] == "file")):
            if len(parts) == 3:
                self._check_device_id(parts[1])
            path_arg = (query.get("path") or [""])[0]
            if not path_arg:
                raise DirectError("path query parameter is required")
            return self._file_result("file_read", path_arg)
        # POST /file {path, content_base64}  (+ relay alias)
        if method == "POST" and (parts == ["file"] or (
                len(parts) == 3 and parts[0] == "devices"
                and parts[2] == "file")):
            if len(parts) == 3:
                self._check_device_id(parts[1])
            if not body.get("path"):
                raise DirectError("path is required")
            if body.get("content_base64") is None:
                raise DirectError("content_base64 is required")
            return self._file_result("file_write", body.get("path"),
                                     body.get("content_base64"))
        raise DirectError("unknown endpoint: %s %s" % (method, path), 404)


def make_direct_server(agent, host, port):
    server = ThreadingHTTPServer((host, port), DirectHandler)
    server.daemon_threads = True
    server.agent = agent
    return server


# --------------------------------------------------------------------------
# Agent: direct HTTP server + relay connect/hello/heartbeat/dispatch
# --------------------------------------------------------------------------

def backoff_delay(attempt):
    """Exponential backoff with jitter, capped at 60s. attempt >= 1."""
    base = min(60.0, float(2 ** min(attempt, 6)))
    return base + secrets.randbelow(1000) / 1000.0


class Agent:
    def __init__(self, config):
        self.config = config
        self.shells = detect_shells(wsl_distros=collect_wsl_distros())
        self.audit = AuditLog(
            Path(config["_config_path"]).parent / "audit.log")
        self.ws = None
        self._disconnected = threading.Event()
        self._stop = threading.Event()
        self.direct_jobs = DirectJobStore()
        self._relay_job_ids = set()
        self._direct_server = None
        self.direct_port_actual = None
        # One shared execution core for both modes; chunk/exit events
        # are routed by job origin in _send_event.
        self.runner = JobRunner(self._send_event, self.audit, self.shells)

    def _send(self, payload):
        ws = self.ws
        if ws is None or ws.closed:
            raise ConnectionError("not connected to relay")
        ws.send_json(payload)

    def _send_event(self, payload):
        job_id = str(payload.get("job_id") or "")
        if job_id and self.direct_jobs.contains(job_id):
            self.direct_jobs.handle_event(payload)
            return
        if payload.get("type") == "exit":
            self._relay_job_ids.discard(job_id)
        self._send(payload)

    # -- direct mode -----------------------------------------------------
    def device_entry(self):
        """This device in the relay GET /devices entry shape."""
        info = device_info(self.config, self.shells)
        return {
            "id": info["device_id"],
            "device_id": info["device_id"],
            "name": info["name"],
            "os": info["os"],
            "os_version": info["os_version"],
            "arch": info["arch"],
            "shells": info["shells"],
            "agent_version": info["agent_version"],
            "online": True,
            "last_seen": _iso(),
        }

    def direct_run(self, shell, command, timeout, cwd=None):
        if not str(command or "").strip():
            raise DirectError("command is required")
        timeout = clamp_timeout(timeout)
        job_id = self.direct_jobs.create(
            self.config["device_id"], shell or "", command, timeout)
        self.runner.start(job_id, str(shell or ""), str(command),
                          timeout, cwd=cwd, source="direct")
        return {"job_id": job_id,
                "device_id": self.config["device_id"],
                "status": "running"}

    def direct_kill(self, job_id):
        job = self.direct_jobs.get(job_id)
        if job is None:
            raise DirectError("job not found: %s" % job_id, 404)
        if job["status"] != "running":
            return {"job_id": job_id, "killed": False,
                    "done": True, "exit_code": job["exit_code"]}
        killed = self.runner.kill(job_id, source="direct")
        return {"job_id": job_id, "killed": killed, "done": False}

    def start_direct(self):
        host = str(self.config.get("direct_host")
                   or DEFAULT_DIRECT_HOST)
        port = _parse_port(self.config.get("direct_port"))
        server = make_direct_server(self, host, port)
        self._direct_server = server
        self.direct_port_actual = server.server_address[1]
        thread = threading.Thread(target=server.serve_forever,
                                  kwargs={"poll_interval": 0.25},
                                  daemon=True)
        thread.start()
        self.audit.write("direct_start", host=host,
                         port=self.direct_port_actual)
        self._log("direct mode ON (HTTP + X-MJR-Token, LAN/Tailscale "
                  "only -- never port-forward this publicly without "
                  "TLS). Reachable at:")
        for url, label in reachable_direct_urls(
                host, self.direct_port_actual):
            note = "  <- use this in the app (Tailscale)" \
                if label == "Tailscale" else ""
            self._log("  %s  (%s)%s" % (url, label, note))
        if not any(is_tailscale_ip(ip)
                   for ip in local_ipv4_addresses()):
            self._log("  (no Tailscale 100.x address seen; install/"
                      "start Tailscale on desktop + phone for access "
                      "away from this LAN)")
        return server

    def stop_direct(self):
        server, self._direct_server = self._direct_server, None
        if server is not None:
            try:
                server.shutdown()
            except Exception:
                pass
            server.server_close()
            self.audit.write("direct_stop",
                             port=self.direct_port_actual)
            self._log("direct mode stopped")

    def _log(self, message):
        # Never include the token or the full relay URL query here.
        sys.stderr.write("[mjr-agent] %s %s\n" % (_iso(), message))
        sys.stderr.flush()

    def run_forever(self):
        relay_url = str(self.config.get("relay_url") or "").strip()
        token = str(self.config.get("token") or "")
        direct_enabled = _parse_bool(
            self.config.get("direct_enabled"), default=True)
        if not direct_enabled and not relay_url:
            raise SystemExit(
                "nothing to run: direct mode is disabled and no "
                "relay_url is configured (set relay_url/"
                "MJR_AGENT_RELAY or re-enable direct mode)")
        if len(token) < 16:
            raise SystemExit(
                "token missing/too short (<16 chars): set it in config "
                "or MJR_AGENT_TOKEN")
        try:
            if direct_enabled:
                try:
                    self.start_direct()
                except OSError as exc:
                    self._log("direct mode FAILED to start: %s "
                              "(port %s busy? firewall?)" % (
                                  exc, self.config.get("direct_port")))
                    self.audit.write("direct_start_failed",
                                     error=str(exc)[:300])
                    if not relay_url:
                        raise SystemExit(
                            "direct mode could not start and no relay "
                            "is configured: %s" % exc)
                    self._log("continuing with relay mode only")
            if not relay_url:
                self._log("direct-only mode: no relay configured, "
                          "not dialling out (no VPS needed)")
                self._stop.wait()
                return
            if relay_url.startswith("ws://"):
                self._log("WARNING: ws:// is unencrypted; the token "
                          "and all command output cross the network "
                          "in plain text. Use wss:// or a private "
                          "tunnel outside your LAN.")
            attempt = 0
            while not self._stop.is_set():
                try:
                    self._connect_once(relay_url, token)
                    attempt = 0         # clean session: reset backoff
                except (OSError, ConnectionError, ValueError) as exc:
                    self._log("connection failed: %s" % exc)
                if self._stop.is_set():
                    break
                attempt += 1
                delay = backoff_delay(attempt)
                self._log("reconnecting in %.1fs (attempt %d)"
                          % (delay, attempt))
                self._stop.wait(delay)
        finally:
            self.runner.kill_all()
            self.stop_direct()

    def _connect_once(self, relay_url, token):
        self._disconnected.clear()
        # Refresh shells each connect: WSL distros / pwsh may appear.
        self.shells = detect_shells(wsl_distros=collect_wsl_distros())
        self.runner.update_shells(self.shells)
        ws = WebSocketClient(relay_url, token, self._on_message)
        self.ws = ws
        try:
            hello = {"type": "hello"}
            hello.update(device_info(self.config, self.shells))
            ws.send_json(hello)
            self._log("connected as %s (%s), shells: %s"
                      % (self.config.get("name"),
                         self.config["device_id"],
                         ", ".join(s["id"] for s in self.shells)
                         or "none"))
            self.audit.write("connect", device_id=self.config["device_id"])
            heartbeat = threading.Thread(target=self._heartbeat_loop,
                                         args=(ws,), daemon=True)
            heartbeat.start()
            self._disconnected.wait()
        finally:
            # Relay jobs die with the relay connection; direct jobs
            # (LAN/Tailscale) keep running -- that is the point of
            # direct mode surviving the VPS.
            for job_id in list(self._relay_job_ids):
                self.runner.kill(job_id)
            self._relay_job_ids.clear()
            ws.close()
            self.ws = None
            self.audit.write("disconnect",
                             device_id=self.config["device_id"])
            self._log("disconnected")

    def _heartbeat_loop(self, ws):
        while not self._disconnected.wait(HEARTBEAT_SECONDS):
            if ws.closed or self._stop.is_set():
                return
            try:
                ws.send_json({"type": "heartbeat", "ts": _iso()})
            except (OSError, ConnectionError):
                ws.close()
                return

    def stop(self):
        self._stop.set()
        self._disconnected.set()
        if self.ws is not None:
            self.ws.close()

    def _on_message(self, text):
        if text is None:
            self._disconnected.set()
            return
        try:
            msg = json.loads(text)
        except ValueError:
            return
        if not isinstance(msg, dict):
            return
        kind = msg.get("type")
        try:
            if kind == "hello_ack":
                self._log("relay accepted hello")
            elif kind == "ping":
                self._send({"type": "pong", "ts": _iso()})
            elif kind == "run":
                job_id = str(msg.get("job_id") or "")
                self._relay_job_ids.add(job_id)
                self.runner.start(
                    job_id,
                    str(msg.get("shell") or ""),
                    str(msg.get("command") or ""),
                    msg.get("timeout"),
                    cwd=msg.get("cwd"),
                    source="relay")
            elif kind == "kill":
                self.runner.kill(str(msg.get("job_id") or ""))
            elif kind in ("file_list", "file_read", "file_write"):
                self._handle_file_op(kind, msg)
            elif kind == "error":
                self._log("relay error: %s" % str(msg.get("error"))[:300])
        except Exception as exc:
            self._log("error handling %s: %s" % (kind, exc))

    def _execute_file_op(self, kind, path, content_base64=None,
                         source="relay"):
        """Shared file-op core for relay + direct. Audits and raises
        on refusal; callers format the error for their transport."""
        try:
            if kind == "file_list":
                result = file_list(path)
            elif kind == "file_read":
                result = file_read(path)
            else:
                result = file_write(path, content_base64)
        except Exception as exc:
            self.audit.write(kind + "_rejected", source=source,
                             path=str(path)[:500],
                             error=str(exc)[:300])
            raise
        self.audit.write(kind, source=source,
                         path=str(result.get("path", path))[:500],
                         size=result.get("size"))
        return result

    def _handle_file_op(self, kind, msg):
        request_id = str(msg.get("request_id") or "")
        path = msg.get("path") or ""
        try:
            result = self._execute_file_op(
                kind, path, msg.get("content_base64"), source="relay")
            reply = {"type": "file_result", "request_id": request_id,
                     "ok": True}
            reply.update(result)
            self._send(reply)
        except Exception as exc:
            self._send({
                "type": "error", "request_id": request_id,
                "error": "%s: %s" % (type(exc).__name__, exc),
            })


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="MJR Files desktop agent (direct HTTP on "
                    "LAN/Tailscale, default port 8794, plus optional "
                    "outbound relay).")
    parser.add_argument("--config", default=None,
                        help="config path (default ~/.mjr-agent/config.json)")
    parser.add_argument("--relay", default=None,
                        help="relay ws/wss URL (overrides config/env; "
                             "empty string = direct-only, no dial-out)")
    parser.add_argument("--name", default=None,
                        help="device name shown in the app")
    parser.add_argument("--direct", dest="direct", action="store_true",
                        default=None,
                        help="enable direct HTTP server (default on)")
    parser.add_argument("--no-direct", dest="direct",
                        action="store_false",
                        help="disable direct HTTP server (relay only)")
    parser.add_argument("--direct-port", type=int, default=None,
                        help="direct HTTP port (default 8794)")
    parser.add_argument("--direct-host", default=None,
                        help="direct bind host (default 0.0.0.0; use a "
                             "LAN/Tailscale IP to bind narrower)")
    parser.add_argument("--init", action="store_true",
                        help="write config from --relay/--name/"
                             "--direct* and the MJR_AGENT_TOKEN env "
                             "var, then exit. Relay is optional "
                             "(omit it for direct-only). The token is "
                             "read from the environment so it does not "
                             "land in shell history.")
    parser.add_argument("--check", action="store_true",
                        help="print device info (no token) and exit")
    args = parser.parse_args(argv)

    try:
        config = load_config(args.config, env=dict(os.environ))
    except ValueError as exc:
        parser.error(str(exc))
    if args.relay is not None:
        config["relay_url"] = args.relay.strip()
    if args.name:
        config["name"] = args.name
    if args.direct is not None:
        config["direct_enabled"] = args.direct
    if args.direct_port is not None:
        try:
            config["direct_port"] = _parse_port(args.direct_port)
        except ValueError as exc:
            parser.error(str(exc))
    if args.direct_host:
        config["direct_host"] = args.direct_host

    if args.init:
        relay_url = str(config.get("relay_url") or "").strip()
        token = str(config.get("token") or "")
        if len(token) < 16:
            parser.error("--init needs MJR_AGENT_TOKEN (>=16 chars) "
                         "in the environment")
        if not relay_url and not config["direct_enabled"]:
            parser.error("--init: direct mode is off and no relay "
                         "URL given; nothing would run")
        data = write_config(
            config["_config_path"], relay_url, token,
            config.get("name"),
            direct_enabled=config["direct_enabled"],
            direct_port=config["direct_port"],
            direct_host=config["direct_host"])
        print("config written: %s" % config["_config_path"])
        print("device_id: %s" % data["device_id"])
        print("name: %s" % data["name"])
        if data["direct_enabled"]:
            print("direct mode: ON, http://<LAN-or-Tailscale-IP>:%d "
                  "(token required; LAN/Tailscale only, never "
                  "port-forward publicly without TLS)"
                  % data["direct_port"])
        else:
            print("direct mode: OFF")
        print("relay: %s" % (relay_url or
                             "none (direct-only, no VPS needed)"))
        print("access: full user-level, no folder restriction")
        return 0

    config["device_id"] = ensure_device_id(config)
    if args.check:
        shells = detect_shells(wsl_distros=collect_wsl_distros())
        info = device_info(config, shells)
        info["relay_url_set"] = bool(
            str(config.get("relay_url") or "").strip())
        info["token_set"] = len(str(config.get("token") or "")) >= 16
        info["direct_enabled"] = config["direct_enabled"]
        info["direct_port"] = config["direct_port"]
        info["direct_host"] = config["direct_host"]
        if config["direct_enabled"]:
            info["direct_urls"] = [
                url for url, _label in reachable_direct_urls(
                    config["direct_host"], config["direct_port"])]
        print(json.dumps(info, indent=2))
        return 0

    agent = Agent(config)

    def _shutdown(signum, _frame):
        agent._log("signal %d: shutting down" % signum)
        agent.stop()

    for sig in (signal.SIGINT, signal.SIGTERM):
        try:
            signal.signal(sig, _shutdown)
        except (ValueError, OSError, AttributeError):
            pass                # not main thread / unsupported (Windows)
    try:
        agent.run_forever()
    except KeyboardInterrupt:
        agent.stop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
