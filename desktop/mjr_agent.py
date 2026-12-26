#!/usr/bin/env python3
"""MJR Files desktop agent (v0.3.73).

Runs on the user's Mac or Windows PC and connects OUT to the MJR relay
(backend/agent_relay.py) over a WebSocket. No inbound port is opened on
the desktop: the relay can only reach this machine through the
connection the agent itself dialled. Through that connection the MJR
Files app (via the relay's HTTP API) can run shell commands with
streaming output and list/read/write files anywhere the desktop
user can access. There is no folder restriction.

Python 3.9+ standard library only. The stdlib has no WebSocket client,
so this file contains a minimal RFC 6455 client (masked frames,
fragmentation, ping/pong, TLS via ssl for wss://), following the same
patterns as backend/browser_server.py (v0.3.72).

Config: ~/.mjr-agent/config.json
        (Windows: %USERPROFILE%\\.mjr-agent\\config.json)
    {
      "relay_url": "wss://relay.example.com/agent",
      "token": "<agent token, never logged>",
      "name": "MacBook Mujer",
      "device_id": "<generated once, persisted>"
    }
Environment overrides: MJR_AGENT_RELAY, MJR_AGENT_TOKEN,
MJR_AGENT_NAME. (A legacy "allowed_roots" config key or
MJR_AGENT_ROOTS env var is ignored: it restricts nothing.)

SECURITY, plainly: whoever holds the relay app token can run arbitrary
shell commands and list/read/write any file the user running this
agent can access -- full user-level access, no folder restriction,
no sandbox. The agent itself never elevates to root/admin; OS
permissions of the agent's user are the only limit. Only run this
on your own machines, use a long random token, and reach the relay
over TLS (wss://) or a private tunnel. See docs/agent-desktop.md.
"""
import argparse
import base64
import codecs
import hashlib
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


def write_config(config_path, relay_url, token, name):
    """Write config.json with owner-only permissions where supported."""
    path = Path(config_path)
    path.parent.mkdir(parents=True, exist_ok=True)
    existing = {}
    if path.is_file():
        try:
            existing = json.loads(path.read_text(encoding="utf-8")) or {}
        except (OSError, ValueError):
            existing = {}
    data = {
        "relay_url": relay_url,
        "token": token,
        "name": name or socket.gethostname() or "desktop",
        "device_id": existing.get("device_id")
        or ("dev-" + secrets.token_hex(6)),
    }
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

    def start(self, job_id, shell_id, command, timeout, cwd=None):
        thread = threading.Thread(
            target=self._run,
            args=(job_id, shell_id, command, clamp_timeout(timeout), cwd),
            daemon=True)
        thread.start()

    def kill(self, job_id):
        with self._lock:
            job = self._jobs.get(job_id)
        if job is None:
            return False
        job["killed"] = True
        proc = job.get("proc")
        if proc is not None:
            kill_process_tree(proc)
        self._audit.write("kill", job_id=job_id)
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

    def _run(self, job_id, shell_id, command, timeout, cwd):
        job = {"proc": None, "killed": False, "timed_out": False,
               "seq": 0, "seq_lock": threading.Lock()}
        with self._lock:
            self._jobs[job_id] = job
        exit_code = None
        self._audit.write("run", job_id=job_id, shell=shell_id,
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
            self._audit.write("exit", job_id=job_id,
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
# Agent: connect, hello, heartbeat, dispatch, reconnect with backoff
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
        self.runner = JobRunner(self._send, self.audit, self.shells)

    def _send(self, payload):
        ws = self.ws
        if ws is None or ws.closed:
            raise ConnectionError("not connected to relay")
        ws.send_json(payload)

    def _log(self, message):
        # Never include the token or the full relay URL query here.
        sys.stderr.write("[mjr-agent] %s %s\n" % (_iso(), message))
        sys.stderr.flush()

    def run_forever(self):
        relay_url = str(self.config.get("relay_url") or "").strip()
        token = str(self.config.get("token") or "")
        if not relay_url:
            raise SystemExit(
                "relay_url missing: set it in config or MJR_AGENT_RELAY")
        if len(token) < 16:
            raise SystemExit(
                "token missing/too short (<16 chars): set it in config "
                "or MJR_AGENT_TOKEN")
        if relay_url.startswith("ws://"):
            self._log("WARNING: ws:// is unencrypted; the token and all "
                      "command output cross the network in plain text. "
                      "Use wss:// or a private tunnel outside your LAN.")
        attempt = 0
        while not self._stop.is_set():
            try:
                self._connect_once(relay_url, token)
                attempt = 0             # clean session: reset backoff
            except (OSError, ConnectionError, ValueError) as exc:
                self._log("connection failed: %s" % exc)
            if self._stop.is_set():
                break
            attempt += 1
            delay = backoff_delay(attempt)
            self._log("reconnecting in %.1fs (attempt %d)"
                      % (delay, attempt))
            self._stop.wait(delay)

    def _connect_once(self, relay_url, token):
        self._disconnected.clear()
        # Refresh shells each connect: WSL distros / pwsh may appear.
        self.shells = detect_shells(wsl_distros=collect_wsl_distros())
        self.runner = JobRunner(self._send, self.audit, self.shells)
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
            self.runner.kill_all()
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
                self.runner.start(
                    str(msg.get("job_id") or ""),
                    str(msg.get("shell") or ""),
                    str(msg.get("command") or ""),
                    msg.get("timeout"),
                    cwd=msg.get("cwd"))
            elif kind == "kill":
                self.runner.kill(str(msg.get("job_id") or ""))
            elif kind in ("file_list", "file_read", "file_write"):
                self._handle_file_op(kind, msg)
            elif kind == "error":
                self._log("relay error: %s" % str(msg.get("error"))[:300])
        except Exception as exc:
            self._log("error handling %s: %s" % (kind, exc))

    def _handle_file_op(self, kind, msg):
        request_id = str(msg.get("request_id") or "")
        path = msg.get("path") or ""
        try:
            if kind == "file_list":
                result = file_list(path)
            elif kind == "file_read":
                result = file_read(path)
            else:
                result = file_write(path, msg.get("content_base64"))
            self.audit.write(kind, path=str(result.get("path", path))[:500],
                             size=result.get("size"))
            reply = {"type": "file_result", "request_id": request_id,
                     "ok": True}
            reply.update(result)
            self._send(reply)
        except Exception as exc:
            self.audit.write(kind + "_rejected",
                             path=str(path)[:500],
                             error=str(exc)[:300])
            self._send({
                "type": "error", "request_id": request_id,
                "error": "%s: %s" % (type(exc).__name__, exc),
            })


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="MJR Files desktop agent (outbound-only).")
    parser.add_argument("--config", default=None,
                        help="config path (default ~/.mjr-agent/config.json)")
    parser.add_argument("--relay", default=None,
                        help="relay ws/wss URL (overrides config/env)")
    parser.add_argument("--name", default=None,
                        help="device name shown in the app")
    parser.add_argument("--init", action="store_true",
                        help="write config from --relay/--name and the "
                             "MJR_AGENT_TOKEN env var, then exit. The "
                             "token is read from the environment so it "
                             "does not land in shell history.")
    parser.add_argument("--check", action="store_true",
                        help="print device info (no token) and exit")
    args = parser.parse_args(argv)

    env = dict(os.environ)
    if args.relay:
        env["MJR_AGENT_RELAY"] = args.relay
    if args.name:
        env["MJR_AGENT_NAME"] = args.name
    config = load_config(args.config, env=env)

    if args.init:
        relay_url = str(config.get("relay_url") or "").strip()
        token = str(config.get("token") or "")
        if not relay_url:
            parser.error("--init needs --relay or MJR_AGENT_RELAY")
        if len(token) < 16:
            parser.error("--init needs MJR_AGENT_TOKEN (>=16 chars) "
                         "in the environment")
        data = write_config(config["_config_path"], relay_url, token,
                            config.get("name"))
        print("config written: %s" % config["_config_path"])
        print("device_id: %s" % data["device_id"])
        print("name: %s" % data["name"])
        print("access: full user-level, no folder restriction")
        return 0

    config["device_id"] = ensure_device_id(config)
    if args.check:
        shells = detect_shells(wsl_distros=collect_wsl_distros())
        info = device_info(config, shells)
        info["relay_url_set"] = bool(config.get("relay_url"))
        info["token_set"] = len(str(config.get("token") or "")) >= 16
        print(json.dumps(info, indent=2))
        return 0

    agent = Agent(config)
    try:
        agent.run_forever()
    except KeyboardInterrupt:
        agent.stop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
