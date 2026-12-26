#!/usr/bin/env python3
"""MJR Files agent relay (v0.3.73).

The meeting point between desktop agents and the MJR Files app:

    Mac/Windows agent  --(outbound WebSocket)-->  this relay (VPS)
    MJR Files app      --(HTTP API + token)---->  this relay

Agents dial OUT, so no inbound port is ever opened on the desktop.
The app dispatches shell commands and file operations through the
HTTP API; the relay forwards them over the agent's WebSocket and
streams output chunks back for the app to poll.

Python 3.9+ standard library only, including a minimal RFC 6455
WebSocket server (same framing design as backend/browser_server.py,
v0.3.72, duplicated so each side stays one self-contained file).

Tokens (constant-time compare, header X-MJR-Token everywhere):
  * MJR_RELAY_APP_TOKEN    - used by the app's HTTP API
  * MJR_RELAY_AGENT_TOKEN  - used by desktop agents' WebSocket upgrade
  * MJR_RELAY_TOKEN        - single-token fallback: sets both roles.
Separate tokens are strongly preferred: an app token leak then does
not let anyone impersonate a desktop, and vice versa. Role is decided
by endpoint (HTTP API = app role, WS /agent = agent role), so even in
single-token mode an agent connection cannot call the HTTP API with a
different credential than the app uses -- they are simply the same.

Binds 127.0.0.1:8793 by default. NEVER expose plain HTTP/WS + token
directly to the internet: put TLS in front (Caddy/nginx reverse proxy
or Cloudflare Tunnel) or use Tailscale/WireGuard/SSH tunnel. Whoever
holds the app token can run shell commands on every online desktop.
See docs/agent-desktop.md.

State is in memory only: restarting the relay drops device registry,
jobs and chunks; agents reconnect on their own within a minute.
"""
import argparse
import base64
import hashlib
import hmac
import json
import os
import secrets
import socket
import struct
import sys
import threading
import time
import urllib.parse
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

VERSION = "0.3.73"
MAX_BODY_BYTES = 8 * 1024 * 1024       # file write base64 headroom
MAX_FRAME_BYTES = 16 * 1024 * 1024
MAX_JOB_CHUNK_BYTES = 4 * 1024 * 1024  # stored output cap per job
MAX_JOBS_KEPT = 100
JOB_RETENTION_SECONDS = 3600
FILE_OP_TIMEOUT = 30
HEARTBEAT_STALE_SECONDS = 75           # agent heartbeats every 20s
DEFAULT_TIMEOUT = 120
MAX_TIMEOUT = 3600


def _iso(ts=None):
    return datetime.fromtimestamp(
        time.time() if ts is None else ts, tz=timezone.utc
    ).isoformat().replace("+00:00", "Z")


# --------------------------------------------------------------------------
# Minimal RFC 6455 framing (pure helpers, unit-testable)
# --------------------------------------------------------------------------

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
OP_CONT, OP_TEXT, OP_BINARY, OP_CLOSE, OP_PING, OP_PONG = 0, 1, 2, 8, 9, 10


def ws_accept_key(client_key):
    digest = hashlib.sha1((client_key + WS_GUID).encode("ascii")).digest()
    return base64.b64encode(digest).decode("ascii")


def ws_encode_frame(payload, opcode=OP_TEXT, mask_key=None, fin=True,
                    mask=False):
    """Encode one frame. Server frames are unmasked (default here);
    mask=True produces client-style frames (used by tests)."""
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
    """Returns ``((fin, opcode, payload, masked), consumed)`` or None
    when incomplete. Raises ValueError on oversized frames."""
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


# --------------------------------------------------------------------------
# Auth (pure)
# --------------------------------------------------------------------------

def token_ok(provided, expected):
    """Constant-time token check. Empty expected never authorises."""
    if not provided or not expected:
        return False
    return hmac.compare_digest(
        str(provided).encode("utf-8"), str(expected).encode("utf-8"))


def authorise(role, provided, app_token, agent_token):
    """role is "app" (HTTP API) or "agent" (WebSocket upgrade)."""
    if role == "app":
        return token_ok(provided, app_token)
    if role == "agent":
        return token_ok(provided, agent_token)
    return False


def clamp_timeout(value):
    try:
        timeout = int(value)
    except (TypeError, ValueError):
        timeout = DEFAULT_TIMEOUT
    return max(1, min(timeout, MAX_TIMEOUT))


# --------------------------------------------------------------------------
# Device registry + job store (pure-ish, unit-testable)
# --------------------------------------------------------------------------

class DeviceRegistry:
    """Online/offline devices. A device is online while its WebSocket
    is connected AND its last hello/heartbeat is fresh."""

    def __init__(self):
        self._lock = threading.Lock()
        self._devices = {}      # device_id -> record dict (incl. conn)

    def register(self, info, conn, now=None):
        """Register/replace a device connection. Returns the previous
        connection for the same device_id (caller closes it), or None."""
        now = time.time() if now is None else now
        device_id = str(info.get("device_id") or "")
        if not device_id:
            raise ValueError("hello without device_id")
        with self._lock:
            previous = self._devices.get(device_id, {}).get("conn")
            self._devices[device_id] = {
                "id": device_id,
                "name": str(info.get("name") or device_id),
                "os": str(info.get("os") or ""),
                "os_version": str(info.get("os_version") or ""),
                "arch": str(info.get("arch") or ""),
                "shells": info.get("shells") or [],
                "agent_version": str(info.get("agent_version") or ""),
                "connected_at": now,
                "last_seen": now,
                "conn": conn,
            }
            return previous if previous is not conn else None

    def touch(self, device_id, now=None):
        with self._lock:
            record = self._devices.get(device_id)
            if record is not None:
                record["last_seen"] = time.time() if now is None else now

    def disconnect(self, device_id, conn):
        """Mark offline only if ``conn`` is still the live connection
        (a replaced stale socket must not offline its replacement)."""
        with self._lock:
            record = self._devices.get(device_id)
            if record is not None and record.get("conn") is conn:
                record["conn"] = None
                record["last_seen"] = time.time()

    def get(self, device_id):
        with self._lock:
            record = self._devices.get(device_id)
            return dict(record) if record else None

    def is_online(self, record, now=None):
        if not record or record.get("conn") is None:
            return False
        now = time.time() if now is None else now
        return (now - record.get("last_seen", 0)) <= HEARTBEAT_STALE_SECONDS

    def public_list(self, now=None):
        now = time.time() if now is None else now
        with self._lock:
            records = [dict(r) for r in self._devices.values()]
        devices = []
        for record in records:
            devices.append({
                "id": record["id"],
                "name": record["name"],
                "os": record["os"],
                "os_version": record["os_version"],
                "arch": record["arch"],
                "shells": record["shells"],
                "agent_version": record["agent_version"],
                "online": self.is_online(record, now),
                "last_seen": _iso(record["last_seen"]),
            })
        devices.sort(key=lambda d: (not d["online"], d["name"].lower()))
        return devices


class JobStore:
    """Command jobs and their streamed chunks.

    Chunk sequencing: chunks are stored in arrival order; each chunk's
    ``seq`` is its 1-based index in the job. The app polls with
    ``after=N`` (N chunks already seen) and receives chunks[N:] plus
    ``next_after`` = total stored, so no chunk is skipped or repeated
    as long as the app feeds next_after back in. Stored output is
    capped; past the cap a single truncation marker is appended and
    further output dropped (seq stays contiguous)."""

    def __init__(self):
        self._lock = threading.Lock()
        self._jobs = {}         # job_id -> job dict
        self._order = []

    def create(self, device_id, shell, command, timeout):
        job_id = "job-" + secrets.token_hex(6)
        job = {
            "id": job_id,
            "device_id": device_id,
            "shell": shell,
            "command": command,
            "timeout": timeout,
            "status": "running",        # running|done|error
            "chunks": [],
            "stored_bytes": 0,
            "truncated": False,
            "exit_code": None,
            "killed": False,
            "timed_out": False,
            "error": None,
            "created_at": time.time(),
            "finished_at": None,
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
        # Hard cap: drop oldest finished jobs first, never running ones
        # unless there is nothing else (then oldest overall).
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

    def append_chunk(self, job_id, stream, text):
        """Append one chunk; returns its seq, or None if job unknown
        or output already truncated past the cap."""
        text = str(text)
        with self._lock:
            job = self._jobs.get(job_id)
            if job is None or job["status"] != "running":
                return None
            if job["truncated"]:
                return None
            if job["stored_bytes"] + len(text) > MAX_JOB_CHUNK_BYTES:
                job["truncated"] = True
                marker = ("\n[mjr-relay] output truncated at %d bytes; "
                          "command keeps running, further output "
                          "dropped\n" % MAX_JOB_CHUNK_BYTES)
                job["chunks"].append({
                    "seq": len(job["chunks"]) + 1,
                    "stream": "stderr", "text": marker})
                job["stored_bytes"] += len(marker)
                return len(job["chunks"])
            job["chunks"].append({
                "seq": len(job["chunks"]) + 1,
                "stream": stream if stream in ("stdout", "stderr")
                else "stdout",
                "text": text,
            })
            job["stored_bytes"] += len(text)
            return len(job["chunks"])

    def finish(self, job_id, exit_code=None, killed=False,
               timed_out=False, error=None):
        with self._lock:
            job = self._jobs.get(job_id)
            if job is None or job["status"] != "running":
                return False
            job["status"] = "error" if error else "done"
            job["exit_code"] = exit_code
            job["killed"] = bool(killed)
            job["timed_out"] = bool(timed_out)
            job["error"] = error
            job["finished_at"] = time.time()
            return True

    def get(self, job_id):
        with self._lock:
            job = self._jobs.get(job_id)
            return dict(job) if job else None

    def chunks_after(self, job_id, after):
        """Polling view: chunks after index ``after`` (0-based count)."""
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


# --------------------------------------------------------------------------
# Relay core: dispatch between HTTP API and agent connections
# --------------------------------------------------------------------------

class RelayError(Exception):
    def __init__(self, message, status=400):
        super().__init__(message)
        self.status = status


class AgentConnection:
    """One agent WebSocket. send_json is thread-safe."""

    def __init__(self, sock):
        self.sock = sock
        self.device_id = None
        self._send_lock = threading.Lock()
        self._closed = False

    def send_json(self, payload):
        frame = ws_encode_frame(json.dumps(payload), OP_TEXT)
        with self._send_lock:
            if self._closed:
                raise ConnectionError("agent connection closed")
            self.sock.sendall(frame)

    def send_pong(self, payload):
        frame = ws_encode_frame(payload, OP_PONG)
        with self._send_lock:
            try:
                self.sock.sendall(frame)
            except OSError:
                pass

    def close(self):
        if self._closed:
            return
        self._closed = True
        try:
            with self._send_lock:
                self.sock.sendall(ws_encode_frame(b"", OP_CLOSE))
        except OSError:
            pass
        try:
            self.sock.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        try:
            self.sock.close()
        except OSError:
            pass


class Relay:
    def __init__(self, app_token, agent_token):
        self.app_token = app_token
        self.agent_token = agent_token
        self.registry = DeviceRegistry()
        self.jobs = JobStore()
        self._pending_files = {}    # request_id -> [Event, result, error]
        self._pending_lock = threading.Lock()
        self.started_at = time.time()

    # -- agent side ------------------------------------------------------
    def handle_agent_message(self, conn, msg):
        """Returns the device_id once hello registered it, else None.
        Raises RelayError on a malformed hello."""
        kind = msg.get("type")
        if kind == "hello":
            device_id = str(msg.get("device_id") or "")
            if not device_id:
                raise RelayError("hello without device_id")
            conn.device_id = device_id
            previous = self.registry.register(msg, conn)
            if previous is not None:
                previous.close()    # same device reconnected: newest wins
            conn.send_json({"type": "hello_ack", "device_id": device_id,
                            "relay_version": VERSION})
            self._log("agent online: %s (%s)"
                      % (msg.get("name") or device_id, device_id))
            return device_id
        if conn.device_id is None:
            raise RelayError("first agent message must be hello")
        self.registry.touch(conn.device_id)
        if kind == "heartbeat" or kind == "pong":
            pass
        elif kind == "chunk":
            self.jobs.append_chunk(str(msg.get("job_id") or ""),
                                   str(msg.get("stream") or "stdout"),
                                   str(msg.get("text") or ""))
        elif kind == "exit":
            self.jobs.finish(str(msg.get("job_id") or ""),
                             exit_code=msg.get("exit_code"),
                             killed=bool(msg.get("killed")),
                             timed_out=bool(msg.get("timed_out")))
        elif kind == "file_result":
            self._resolve_file(str(msg.get("request_id") or ""),
                               result=msg)
        elif kind == "error":
            request_id = str(msg.get("request_id") or "")
            job_id = str(msg.get("job_id") or "")
            if request_id:
                self._resolve_file(request_id,
                                   error=str(msg.get("error") or "error"))
            elif job_id:
                self.jobs.finish(job_id,
                                 error=str(msg.get("error") or "error"))
            else:
                self._log("agent %s error: %s"
                          % (conn.device_id,
                             str(msg.get("error"))[:200]))
        return conn.device_id

    def agent_disconnected(self, conn):
        if conn.device_id:
            self.registry.disconnect(conn.device_id, conn)
            self._log("agent offline: %s" % conn.device_id)
            # Running jobs on a vanished agent will never finish; say so
            # honestly instead of leaving the app polling forever.
            for job_id in list(self.jobs._order):
                job = self.jobs.get(job_id)
                if job and job["device_id"] == conn.device_id \
                        and job["status"] == "running":
                    self.jobs.append_chunk(
                        job_id, "stderr",
                        "\n[mjr-relay] agent disconnected\n")
                    self.jobs.finish(job_id,
                                     error="agent disconnected")

    def _resolve_file(self, request_id, result=None, error=None):
        with self._pending_lock:
            entry = self._pending_files.pop(request_id, None)
        if entry is not None:
            entry[1] = result
            entry[2] = error
            entry[0].set()

    def _log(self, message):
        sys.stderr.write("[mjr-relay] %s %s\n" % (_iso(), message))
        sys.stderr.flush()

    # -- app side --------------------------------------------------------
    def _online_conn(self, device_id):
        record = self.registry.get(device_id)
        if record is None:
            raise RelayError("device not found: %s" % device_id, 404)
        if not self.registry.is_online(record):
            raise RelayError(
                "device offline: %s (last seen %s)"
                % (record["name"], _iso(record["last_seen"])), 409)
        return record

    def dispatch_run(self, device_id, shell, command, timeout,
                     cwd=None):
        if not str(command or "").strip():
            raise RelayError("command is required")
        record = self._online_conn(device_id)
        timeout = clamp_timeout(timeout)
        job_id = self.jobs.create(device_id, shell or "", command,
                                  timeout)
        message = {
            "type": "run", "job_id": job_id,
            "shell": shell or "", "command": command,
            "timeout": timeout,
        }
        if cwd:
            message["cwd"] = cwd
        try:
            record["conn"].send_json(message)
        except (OSError, ConnectionError) as exc:
            self.jobs.finish(job_id, error="agent unreachable: %s" % exc)
            raise RelayError("agent unreachable: %s" % exc, 502)
        # Log shell/device only, never the command text itself.
        self._log("run %s on %s shell=%s"
                  % (job_id, device_id, shell or "(default)"))
        return {"job_id": job_id, "device_id": device_id,
                "status": "running"}

    def kill_job(self, job_id):
        job = self.jobs.get(job_id)
        if job is None:
            raise RelayError("job not found: %s" % job_id, 404)
        if job["status"] != "running":
            return {"job_id": job_id, "killed": False,
                    "done": True, "exit_code": job["exit_code"]}
        record = self.registry.get(job["device_id"])
        sent = False
        if record is not None and record.get("conn") is not None:
            try:
                record["conn"].send_json(
                    {"type": "kill", "job_id": job_id})
                sent = True
            except (OSError, ConnectionError):
                sent = False
        self._log("kill %s sent=%s" % (job_id, sent))
        return {"job_id": job_id, "killed": sent, "done": False}

    def file_op(self, device_id, kind, path, content_base64=None):
        record = self._online_conn(device_id)
        request_id = "req-" + secrets.token_hex(6)
        entry = [threading.Event(), None, None]
        with self._pending_lock:
            self._pending_files[request_id] = entry
        message = {"type": kind, "request_id": request_id,
                   "path": path or ""}
        if kind == "file_write":
            message["content_base64"] = content_base64 or ""
        try:
            record["conn"].send_json(message)
        except (OSError, ConnectionError) as exc:
            with self._pending_lock:
                self._pending_files.pop(request_id, None)
            raise RelayError("agent unreachable: %s" % exc, 502)
        if not entry[0].wait(FILE_OP_TIMEOUT):
            with self._pending_lock:
                self._pending_files.pop(request_id, None)
            raise RelayError(
                "agent did not answer %s within %ds"
                % (kind, FILE_OP_TIMEOUT), 504)
        if entry[2] is not None:
            # Agent-side refusal (too large, permission denied, ...).
            raise RelayError(entry[2], 403)
        result = dict(entry[1] or {})
        result.pop("type", None)
        result.pop("request_id", None)
        result.pop("ok", None)
        result["device_id"] = device_id
        return result


# --------------------------------------------------------------------------
# HTTP API + WebSocket upgrade on one port
# --------------------------------------------------------------------------

class Handler(BaseHTTPRequestHandler):
    server_version = "MJRRelay/%s" % VERSION
    protocol_version = "HTTP/1.1"

    relay = None                # set by main()

    def log_message(self, fmt, *args):
        sys.stderr.write("%s %s\n" % (self.command, self.path))

    # -- helpers ---------------------------------------------------------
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
        length = int(self.headers.get("Content-Length") or 0)
        if length > MAX_BODY_BYTES:
            raise RelayError("request body too large", 413)
        if length == 0:
            return {}
        raw = self.rfile.read(length)
        if not raw:
            return {}
        try:
            data = json.loads(raw.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            raise RelayError("request body must be JSON")
        if not isinstance(data, dict):
            raise RelayError("request body must be a JSON object")
        return data

    def do_GET(self):
        self._handle("GET")

    def do_POST(self):
        self._handle("POST")

    def _handle(self, method):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path.rstrip("/") or "/"
        query = urllib.parse.parse_qs(parsed.query)
        # Agent WebSocket upgrade lives on the same port.
        if method == "GET" and path == "/agent" and \
                (self.headers.get("Upgrade") or "").lower() == "websocket":
            self._handle_agent_ws()
            return
        try:
            if not authorise("app", self._provided_token(),
                             self.relay.app_token,
                             self.relay.agent_token):
                return self._send_json(401, {
                    "ok": False,
                    "error": "unauthorised: header X-MJR-Token missing "
                             "or wrong"})
            body = self._read_body() if method == "POST" else {}
            result = self._dispatch(method, path, query, body)
            payload = {"ok": True}
            payload.update(result)
            self._send_json(200, payload)
        except RelayError as exc:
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

    def _dispatch(self, method, path, query, body):
        relay = self.relay
        parts = [urllib.parse.unquote(p) for p in path.split("/")
                 if p != ""]
        # GET /devices
        if method == "GET" and parts == ["devices"]:
            return {"devices": relay.registry.public_list()}
        # POST /devices/{id}/run  {shell, command, timeout}
        if method == "POST" and len(parts) == 3 \
                and parts[0] == "devices" and parts[2] == "run":
            return relay.dispatch_run(
                parts[1], body.get("shell"), body.get("command"),
                body.get("timeout"), cwd=body.get("cwd"))
        # GET /jobs/{id}/chunks?after=N[&wait=seconds]
        if method == "GET" and len(parts) == 3 \
                and parts[0] == "jobs" and parts[2] == "chunks":
            try:
                after = int((query.get("after") or ["0"])[0])
            except ValueError:
                raise RelayError("after must be an integer")
            try:
                wait = float((query.get("wait") or ["0"])[0])
            except ValueError:
                wait = 0.0
            wait = max(0.0, min(wait, 10.0))
            deadline = time.time() + wait
            while True:
                view = relay.jobs.chunks_after(parts[1], after)
                if view is None:
                    raise RelayError("job not found: %s" % parts[1], 404)
                if view["chunks"] or view["done"] \
                        or time.time() >= deadline:
                    return view
                time.sleep(0.1)
        # POST /jobs/{id}/kill
        if method == "POST" and len(parts) == 3 \
                and parts[0] == "jobs" and parts[2] == "kill":
            return relay.kill_job(parts[1])
        # GET /devices/{id}/files?path=
        if method == "GET" and len(parts) == 3 \
                and parts[0] == "devices" and parts[2] == "files":
            path_arg = (query.get("path") or [""])[0]
            return relay.file_op(parts[1], "file_list", path_arg)
        # GET /devices/{id}/file?path=
        if method == "GET" and len(parts) == 3 \
                and parts[0] == "devices" and parts[2] == "file":
            path_arg = (query.get("path") or [""])[0]
            if not path_arg:
                raise RelayError("path query parameter is required")
            return relay.file_op(parts[1], "file_read", path_arg)
        # POST /devices/{id}/file  {path, content_base64}
        if method == "POST" and len(parts) == 3 \
                and parts[0] == "devices" and parts[2] == "file":
            if not body.get("path"):
                raise RelayError("path is required")
            if body.get("content_base64") is None:
                raise RelayError("content_base64 is required")
            return relay.file_op(parts[1], "file_write",
                                 body.get("path"),
                                 body.get("content_base64"))
        raise RelayError("unknown endpoint: %s %s" % (method, path), 404)

    # -- agent WebSocket ---------------------------------------------------
    def _handle_agent_ws(self):
        relay = self.relay
        if not authorise("agent", self._provided_token(),
                         relay.app_token, relay.agent_token):
            return self._send_json(401, {
                "ok": False,
                "error": "unauthorised: agent token missing or wrong"})
        key = self.headers.get("Sec-WebSocket-Key") or ""
        if not key:
            return self._send_json(400, {
                "ok": False, "error": "missing Sec-WebSocket-Key"})
        self.send_response(101, "Switching Protocols")
        self.send_header("Upgrade", "websocket")
        self.send_header("Connection", "Upgrade")
        self.send_header("Sec-WebSocket-Accept", ws_accept_key(key))
        self.end_headers()
        self.close_connection = True
        conn = AgentConnection(self.connection)
        buf = bytearray()
        frag_parts = []
        # First frame (hello) must arrive promptly.
        self.connection.settimeout(15)
        try:
            while True:
                try:
                    decoded = ws_try_decode_frame(bytes(buf))
                except ValueError:
                    break               # oversized frame: drop agent
                if decoded is None:
                    chunk = self.connection.recv(65536)
                    if not chunk:
                        break
                    buf.extend(chunk)
                    continue
                (fin, opcode, payload, masked), consumed = decoded
                del buf[:consumed]
                if not masked:
                    break               # RFC 6455: client frames masked
                if opcode == OP_PING:
                    conn.send_pong(payload)
                elif opcode == OP_PONG:
                    if conn.device_id:
                        relay.registry.touch(conn.device_id)
                elif opcode == OP_CLOSE:
                    break
                elif opcode in (OP_TEXT, OP_BINARY, OP_CONT):
                    if opcode in (OP_TEXT, OP_BINARY):
                        frag_parts = [payload]
                    else:
                        frag_parts.append(payload)
                    if not fin:
                        continue
                    text = b"".join(frag_parts).decode("utf-8", "replace")
                    frag_parts = []
                    try:
                        msg = json.loads(text)
                    except ValueError:
                        continue
                    if not isinstance(msg, dict):
                        continue
                    try:
                        relay.handle_agent_message(conn, msg)
                    except RelayError as exc:
                        try:
                            conn.send_json({"type": "error",
                                            "error": str(exc)})
                        except (OSError, ConnectionError):
                            pass
                        if conn.device_id is None:
                            break       # bad hello: hang up
                    if conn.device_id is not None:
                        self.connection.settimeout(None)
        except (OSError, ConnectionError):
            pass
        finally:
            relay.agent_disconnected(conn)
            conn.close()


def resolve_tokens(env=None):
    env = os.environ if env is None else env
    single = env.get("MJR_RELAY_TOKEN") or ""
    app_token = env.get("MJR_RELAY_APP_TOKEN") or single
    agent_token = env.get("MJR_RELAY_AGENT_TOKEN") or single
    return app_token, agent_token


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="MJR Files agent relay (app HTTP API + agent WS).")
    parser.add_argument("--host",
                        default=os.environ.get("MJR_RELAY_HOST",
                                               "127.0.0.1"))
    parser.add_argument("--port", type=int,
                        default=int(os.environ.get("MJR_RELAY_PORT",
                                                   "8793")))
    args = parser.parse_args(argv)
    app_token, agent_token = resolve_tokens()
    if len(app_token) < 16 or len(agent_token) < 16:
        raise SystemExit(
            "set MJR_RELAY_APP_TOKEN and MJR_RELAY_AGENT_TOKEN "
            "(>=16 chars each), or MJR_RELAY_TOKEN for single-token "
            "mode; refusing to start without tokens")
    if app_token == agent_token:
        sys.stderr.write(
            "[mjr-relay] WARNING: app and agent tokens are identical "
            "(single-token mode). Separate tokens are safer.\n")
    if args.host not in ("127.0.0.1", "localhost", "::1"):
        sys.stderr.write(
            "[mjr-relay] WARNING: binding %s exposes plain HTTP/WS + "
            "token beyond loopback. Only do this behind TLS, a "
            "private VPN/tunnel, or a trusted LAN.\n" % args.host)
    Handler.relay = Relay(app_token, agent_token)
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    server.daemon_threads = True
    sys.stderr.write("[mjr-relay] %s listening on %s:%d "
                     "(app API + ws /agent)\n"
                     % (VERSION, args.host, args.port))
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
