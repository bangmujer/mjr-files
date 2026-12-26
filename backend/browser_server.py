#!/usr/bin/env python3
"""MJR Files remote browser server (v0.3.72).

Python stdlib only. Launches headless Chromium with a persistent profile
and drives it over the Chrome DevTools Protocol (CDP). The stdlib has no
WebSocket client, so this file contains a minimal RFC 6455 client
(masked client frames, fragmentation, ping/pong) sufficient for CDP.

Run:
    BROWSER_TOKEN=<long-random-token> \\
        python3 browser_server.py --port 8792 --chromium chromium

Every endpoint requires header ``X-MJR-Token: <token>`` (constant-time
compare). Binds 127.0.0.1 by default. NEVER expose this plain-HTTP +
token service directly to the internet: put it behind TLS, an SSH
tunnel, Tailscale, or an equivalent private channel. See
docs/browser-remote.md.

Author: Bodhi
"""
import argparse
import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import shutil
import signal
import socket
import struct
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

VERSION = "0.3.72"
MAX_BODY_BYTES = 1024 * 1024          # incoming JSON request cap
HAR_BODY_CAP = 512 * 1024             # per-response body cap in HAR
HAR_TOTAL_BODY_CAP = 8 * 1024 * 1024  # total captured bodies cap
EXTRACT_TEXT_CAP = 200_000
VIEWPORT_W = 1280
VIEWPORT_H = 800

# --------------------------------------------------------------------------
# Minimal RFC 6455 WebSocket client framing (pure helpers, unit-testable)
# --------------------------------------------------------------------------

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
OP_CONT, OP_TEXT, OP_BINARY, OP_CLOSE, OP_PING, OP_PONG = 0, 1, 2, 8, 9, 10


def ws_encode_frame(payload, opcode=OP_TEXT, mask_key=None, fin=True):
    """Encode one client frame. Client frames MUST be masked (RFC 6455)."""
    if isinstance(payload, str):
        payload = payload.encode("utf-8")
    if mask_key is None:
        mask_key = secrets.token_bytes(4)
    first = (0x80 if fin else 0x00) | (opcode & 0x0F)
    length = len(payload)
    if length < 126:
        header = struct.pack("!BB", first, 0x80 | length)
    elif length < 65536:
        header = struct.pack("!BBH", first, 0x80 | 126, length)
    else:
        header = struct.pack("!BBQ", first, 0x80 | 127, length)
    masked = bytes(b ^ mask_key[i % 4] for i, b in enumerate(payload))
    return header + mask_key + masked


def ws_try_decode_frame(buf):
    """Decode one frame from ``buf`` (bytes).

    Returns ``((fin, opcode, payload_bytes), consumed)`` or ``None`` when
    the buffer does not yet hold a complete frame. Handles masked and
    unmasked frames (servers send unmasked; tests round-trip masked).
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
    return (fin, opcode, payload), pos + length


class WebSocketClient:
    """Blocking-send / threaded-receive WebSocket client for CDP."""

    def __init__(self, url, on_message, timeout=10):
        parsed = urllib.parse.urlparse(url)
        if parsed.scheme not in ("ws",):
            raise ValueError("only ws:// CDP URLs are supported: %r" % url)
        self.host = parsed.hostname or "127.0.0.1"
        self.port = parsed.port or 80
        self.path = parsed.path or "/"
        if parsed.query:
            self.path += "?" + parsed.query
        self.on_message = on_message
        self.sock = socket.create_connection((self.host, self.port),
                                             timeout=timeout)
        self.sock.settimeout(None)
        self._send_lock = threading.Lock()
        self._closed = False
        self._handshake()
        self._thread = threading.Thread(target=self._recv_loop, daemon=True)
        self._thread.start()

    def _handshake(self):
        key = base64.b64encode(secrets.token_bytes(16)).decode("ascii")
        request = (
            "GET %s HTTP/1.1\r\n"
            "Host: %s:%d\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            "Sec-WebSocket-Key: %s\r\n"
            "Sec-WebSocket-Version: 13\r\n"
            "\r\n" % (self.path, self.host, self.port, key))
        self.sock.sendall(request.encode("ascii"))
        buf = b""
        while b"\r\n\r\n" not in buf:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise ConnectionError("CDP websocket handshake: EOF")
            buf += chunk
            if len(buf) > 65536:
                raise ConnectionError("CDP websocket handshake: oversized")
        head, _, rest = buf.partition(b"\r\n\r\n")
        status_line = head.split(b"\r\n", 1)[0].decode("latin-1")
        if " 101" not in status_line:
            raise ConnectionError(
                "CDP websocket handshake failed: %s" % status_line)
        expected = base64.b64encode(hashlib.sha1(
            (key + WS_GUID).encode("ascii")).digest()).decode("ascii")
        accept = None
        for line in head.decode("latin-1").split("\r\n")[1:]:
            if line.lower().startswith("sec-websocket-accept:"):
                accept = line.split(":", 1)[1].strip()
        if accept != expected:
            raise ConnectionError("CDP websocket handshake: bad accept key")
        self._leftover = rest

    def send_text(self, text):
        frame = ws_encode_frame(text, OP_TEXT)
        with self._send_lock:
            if self._closed:
                raise ConnectionError("websocket closed")
            self.sock.sendall(frame)

    def _send_pong(self, payload):
        frame = ws_encode_frame(payload, OP_PONG)
        with self._send_lock:
            try:
                self.sock.sendall(frame)
            except OSError:
                pass

    def _recv_loop(self):
        buf = bytearray(self._leftover)
        frag_opcode = None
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
                (fin, opcode, payload), consumed = decoded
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
                        frag_opcode = opcode
                        frag_parts = [payload]
                elif opcode == OP_CONT:
                    frag_parts.append(payload)
                    if fin:
                        self._deliver(b"".join(frag_parts))
                        frag_opcode = None
                        frag_parts = []
        except (OSError, ConnectionError):
            pass
        finally:
            self._closed = True
            try:
                self.on_message(None)  # signal disconnect
            except Exception:
                pass

    def _deliver(self, payload):
        try:
            self.on_message(payload.decode("utf-8", "replace"))
        except Exception:
            pass

    def close(self):
        self._closed = True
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
# CDP client (one per tab)
# --------------------------------------------------------------------------

class CDPError(Exception):
    pass


class CDPClient:
    def __init__(self, ws_url, tab_id, on_event):
        self.tab_id = tab_id
        self.on_event = on_event
        self._next_id = 0
        self._pending = {}          # id -> [Event, result, error]
        self._lock = threading.Lock()
        self.ws = WebSocketClient(ws_url, self._on_message)

    def _on_message(self, text):
        if text is None:            # disconnected: fail all pending
            with self._lock:
                pending = list(self._pending.values())
                self._pending.clear()
            for entry in pending:
                entry[2] = "CDP connection closed"
                entry[0].set()
            return
        try:
            msg = json.loads(text)
        except ValueError:
            return
        if "id" in msg:
            with self._lock:
                entry = self._pending.pop(msg["id"], None)
            if entry is not None:
                if "error" in msg:
                    entry[2] = msg["error"].get("message", str(msg["error"]))
                else:
                    entry[1] = msg.get("result", {})
                entry[0].set()
        elif "method" in msg:
            try:
                self.on_event(self.tab_id, msg["method"],
                              msg.get("params", {}))
            except Exception:
                pass

    def call(self, method, params=None, timeout=30):
        with self._lock:
            self._next_id += 1
            msg_id = self._next_id
            entry = [threading.Event(), None, None]
            self._pending[msg_id] = entry
        try:
            self.ws.send_text(json.dumps(
                {"id": msg_id, "method": method, "params": params or {}}))
        except (OSError, ConnectionError) as exc:
            with self._lock:
                self._pending.pop(msg_id, None)
            raise CDPError("%s: %s" % (method, exc))
        if not entry[0].wait(timeout):
            with self._lock:
                self._pending.pop(msg_id, None)
            raise CDPError("%s: timeout after %ss" % (method, timeout))
        if entry[2] is not None:
            raise CDPError("%s: %s" % (method, entry[2]))
        return entry[1]

    def evaluate(self, expression, timeout=30):
        result = self.call("Runtime.evaluate", {
            "expression": expression,
            "returnByValue": True,
            "awaitPromise": True,
        }, timeout=timeout)
        if result.get("exceptionDetails"):
            detail = result["exceptionDetails"]
            text = (detail.get("exception", {}).get("description")
                    or detail.get("text") or "JS exception")
            raise CDPError("evaluate: %s" % str(text)[:500])
        return result.get("result", {}).get("value")

    def close(self):
        self.ws.close()


# --------------------------------------------------------------------------
# Sensitive-field refusal (password / card / OTP are never typed by AI)
# --------------------------------------------------------------------------

_SENSITIVE_RE = re.compile(
    r"(password|passwd|pwd|one[-_ ]?time|otp|totp|2fa|mfa|"
    r"cc[-_ ]?(number|num|csc|cvc|exp)|card[-_ ]?(number|num)|"
    r"credit[-_ ]?card|cvv|cvc|pin\b|secret|token[-_ ]?code)",
    re.IGNORECASE)
_SENSITIVE_AUTOCOMPLETE = {
    "current-password", "new-password", "one-time-code",
    "cc-number", "cc-csc", "cc-exp", "cc-exp-month", "cc-exp-year",
}


def is_sensitive_field(meta):
    """meta: dict with type/name/id/autocomplete/placeholder/ariaLabel."""
    if not isinstance(meta, dict):
        return True                     # unknown field: refuse
    if (meta.get("type") or "").lower() == "password":
        return True
    if (meta.get("autocomplete") or "").strip().lower() \
            in _SENSITIVE_AUTOCOMPLETE:
        return True
    haystack = " ".join(str(meta.get(k) or "") for k in
                        ("name", "id", "placeholder", "ariaLabel",
                         "autocomplete"))
    return bool(_SENSITIVE_RE.search(haystack))


# --------------------------------------------------------------------------
# HAR 1.2 building (pure, unit-testable)
# --------------------------------------------------------------------------

def headers_to_list(headers):
    if isinstance(headers, dict):
        return [{"name": str(k), "value": str(v)}
                for k, v in headers.items()]
    return []


def _parse_cookies(header_value):
    cookies = []
    for part in (header_value or "").split(";"):
        part = part.strip()
        if "=" in part:
            name, value = part.split("=", 1)
            cookies.append({"name": name.strip(), "value": value.strip()})
    return cookies


def _iso(ts):
    return datetime.fromtimestamp(ts, tz=timezone.utc).isoformat() \
        .replace("+00:00", "Z")


def build_har(raw_entries):
    """Build a HAR 1.2 dict from recorder raw entries.

    Each raw entry: {started_wall (epoch s), started_ts, finished_ts,
    request:{method,url,headers,postData}, response:{status,statusText,
    headers,mimeType,timing} | None, error, encoded_bytes,
    body: {text, encoding} | None, body_note}
    """
    entries = []
    for raw in raw_entries:
        req = raw.get("request") or {}
        resp = raw.get("response") or {}
        url = req.get("url", "")
        parsed = urllib.parse.urlparse(url)
        query = [{"name": k, "value": v} for k, v in
                 urllib.parse.parse_qsl(parsed.query, keep_blank_values=True)]
        req_headers = headers_to_list(req.get("headers"))
        resp_headers = headers_to_list(resp.get("headers"))
        post_data = None
        if req.get("postData") is not None:
            mime = ""
            for h in req_headers:
                if h["name"].lower() == "content-type":
                    mime = h["value"]
            post_data = {"mimeType": mime, "text": req["postData"]}
            if "application/x-www-form-urlencoded" in mime:
                post_data["params"] = [
                    {"name": k, "value": v} for k, v in
                    urllib.parse.parse_qsl(req["postData"],
                                           keep_blank_values=True)]
        body = raw.get("body") or {}
        content = {
            "size": raw.get("body_size", len(body.get("text", ""))),
            "mimeType": resp.get("mimeType", ""),
        }
        if body.get("text") is not None:
            content["text"] = body["text"]
            if body.get("encoding"):
                content["encoding"] = body["encoding"]
        if raw.get("body_note"):
            content["comment"] = raw["body_note"]
        # Timings: prefer CDP response.timing (ms offsets), else totals.
        timing = resp.get("timing") or {}
        total_ms = -1
        if raw.get("finished_ts") and raw.get("started_ts"):
            total_ms = max(0.0, (raw["finished_ts"]
                                 - raw["started_ts"]) * 1000.0)

        def span(start_key, end_key):
            start, end = timing.get(start_key, -1), timing.get(end_key, -1)
            if start is None or end is None or start < 0 or end < start:
                return -1
            return round(end - start, 3)

        timings = {
            "blocked": span("requestTime", "dnsStart")
            if timing.get("dnsStart", -1) >= 0 else -1,
            "dns": span("dnsStart", "dnsEnd"),
            "connect": span("connectStart", "connectEnd"),
            "ssl": span("sslStart", "sslEnd"),
            "send": span("sendStart", "sendEnd"),
            "wait": span("sendEnd", "receiveHeadersEnd"),
            "receive": -1,
        }
        if total_ms >= 0 and timings["wait"] >= 0:
            known = sum(v for v in timings.values() if v > 0)
            timings["receive"] = round(max(0.0, total_ms - known), 3)
        redirect = ""
        for h in resp_headers:
            if h["name"].lower() == "location":
                redirect = h["value"]
        entry = {
            "pageref": "page_1",
            "startedDateTime": _iso(raw.get("started_wall")
                                    or time.time()),
            "time": round(total_ms, 3) if total_ms >= 0 else 0,
            "request": {
                "method": req.get("method", "GET"),
                "url": url,
                "httpVersion": "HTTP/1.1",
                "cookies": _parse_cookies(
                    (req.get("headers") or {}).get("Cookie", "")
                    if isinstance(req.get("headers"), dict) else ""),
                "headers": req_headers,
                "queryString": query,
                "headersSize": -1,
                "bodySize": len(req["postData"].encode("utf-8"))
                if req.get("postData") else 0,
            },
            "response": {
                "status": resp.get("status", 0),
                "statusText": resp.get("statusText", ""),
                "httpVersion": resp.get("protocol", "HTTP/1.1"),
                "cookies": [],
                "headers": resp_headers,
                "redirectURL": redirect,
                "headersSize": -1,
                "bodySize": raw.get("encoded_bytes", -1),
                "content": content,
            },
            "cache": {},
            "timings": timings,
        }
        if post_data is not None:
            entry["request"]["postData"] = post_data
        if raw.get("error"):
            entry["comment"] = "loading failed: %s" % raw["error"]
        entries.append(entry)
    started = entries[0]["startedDateTime"] if entries else _iso(time.time())
    return {
        "log": {
            "version": "1.2",
            "creator": {"name": "MJR Files browser_server",
                        "version": VERSION},
            "pages": [{
                "id": "page_1",
                "startedDateTime": started,
                "title": "MJR Files remote browser capture",
                "pageTimings": {},
            }],
            "entries": entries,
        }
    }


class HarRecorder:
    """Collects CDP Network events into raw entries for build_har()."""

    def __init__(self):
        self.lock = threading.Lock()
        self.recording = False
        self.entries = {}       # requestId -> raw entry
        self.order = []

    def start(self):
        with self.lock:
            self.entries = {}
            self.order = []
            self.recording = True

    def stop(self):
        with self.lock:
            self.recording = False
            return len(self.order)

    def handle(self, tab_id, method, params):
        if not self.recording:
            return
        with self.lock:
            if method == "Network.requestWillBeSent":
                request = params.get("request", {})
                rid = params.get("requestId")
                if not rid:
                    return
                # Redirects reuse requestId with redirectResponse set:
                # finalise the previous hop as its own entry.
                if rid in self.entries and params.get("redirectResponse"):
                    prev = self.entries.pop(rid)
                    prev["response"] = _response_dict(
                        params["redirectResponse"])
                    prev["finished_ts"] = params.get("timestamp")
                    prev["body_note"] = "redirect hop; body not captured"
                    self.order.append(prev)
                entry = {
                    "tab_id": tab_id,
                    "request_id": rid,
                    "started_ts": params.get("timestamp"),
                    "started_wall": params.get("wallTime") or time.time(),
                    "request": {
                        "method": request.get("method", "GET"),
                        "url": request.get("url", ""),
                        "headers": request.get("headers", {}),
                        "postData": request.get("postData"),
                    },
                    "response": None,
                    "finished_ts": None,
                    "error": None,
                    "encoded_bytes": -1,
                    "body": None,
                    "body_note": None,
                }
                self.entries[rid] = entry
            elif method == "Network.responseReceived":
                entry = self.entries.get(params.get("requestId"))
                if entry is not None:
                    entry["response"] = _response_dict(
                        params.get("response", {}))
            elif method == "Network.loadingFinished":
                entry = self.entries.pop(params.get("requestId"), None)
                if entry is not None:
                    entry["finished_ts"] = params.get("timestamp")
                    entry["encoded_bytes"] = params.get(
                        "encodedDataLength", -1)
                    self.order.append(entry)
            elif method == "Network.loadingFailed":
                entry = self.entries.pop(params.get("requestId"), None)
                if entry is not None:
                    entry["finished_ts"] = params.get("timestamp")
                    entry["error"] = params.get("errorText", "failed")
                    self.order.append(entry)

    def snapshot(self):
        with self.lock:
            done = list(self.order)
            pending = list(self.entries.values())
            return done, pending


def _response_dict(response):
    return {
        "status": response.get("status", 0),
        "statusText": response.get("statusText", ""),
        "headers": response.get("headers", {}),
        "mimeType": response.get("mimeType", ""),
        "timing": response.get("timing") or {},
        "protocol": response.get("protocol", "HTTP/1.1"),
    }


# --------------------------------------------------------------------------
# Browser manager: Chromium process + tabs + actions
# --------------------------------------------------------------------------

FIELD_META_JS = """
(function(el){
  if(!el) return null;
  return {
    tag: (el.tagName||'').toLowerCase(),
    type: (el.getAttribute && el.getAttribute('type')) || el.type || '',
    name: el.name || (el.getAttribute && el.getAttribute('name')) || '',
    id: el.id || '',
    autocomplete: (el.getAttribute && el.getAttribute('autocomplete')) || '',
    placeholder: (el.getAttribute && el.getAttribute('placeholder')) || '',
    ariaLabel: (el.getAttribute && el.getAttribute('aria-label')) || '',
    contentEditable: !!el.isContentEditable
  };
})
"""


class BrowserManager:
    def __init__(self, chromium, profile_dir, debug_port=0,
                 no_sandbox=False):
        self.chromium = chromium
        self.profile_dir = Path(profile_dir).expanduser()
        self.debug_port = debug_port
        self.no_sandbox = no_sandbox
        self.proc = None
        self.actual_debug_port = None
        self.clients = {}           # tab_id -> CDPClient
        self.active_tab_id = None
        self.lock = threading.RLock()   # serialises actions
        self.har = HarRecorder()
        self.started_at = time.time()
        self.stopped = False
        self.steps = []
        self.task_started_at = None

    # -- task log -------------------------------------------------------
    def log_step(self, action, detail, ok=True):
        self.steps.append({
            "ts": _iso(time.time()),
            "action": action,
            "detail": str(detail)[:300],
            "ok": bool(ok),
        })
        del self.steps[:-500]

    # -- Chromium process ----------------------------------------------
    def _free_port(self):
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            return sock.getsockname()[1]

    def ensure_browser(self):
        if self.proc is not None and self.proc.poll() is None:
            return
        try:
            self._launch_chromium("--headless=new")
        except CDPError:
            # Very old Chromium builds reject --headless=new and exit at
            # once; only then retry with the legacy flag. Missing binary
            # / startup timeout are reported as-is, not retried.
            if self.proc is None or self.proc.poll() is None:
                raise
            self._launch_chromium("--headless")

    def _launch_chromium(self, headless_flag):
        binary = shutil.which(self.chromium) or (
            self.chromium if os.path.isfile(self.chromium) else None)
        if not binary:
            raise CDPError(
                "chromium binary not found: %r (install it, e.g. "
                "'apt install chromium' or 'apt install chromium-browser', "
                "or pass --chromium /path/to/chromium)" % self.chromium)
        self.profile_dir.mkdir(parents=True, exist_ok=True)
        try:
            os.chmod(self.profile_dir, 0o700)
        except OSError:
            pass
        self.actual_debug_port = self.debug_port or self._free_port()
        args = [
            binary,
            headless_flag,
            "--remote-debugging-address=127.0.0.1",
            "--remote-debugging-port=%d" % self.actual_debug_port,
            "--user-data-dir=%s" % self.profile_dir,
            "--window-size=%d,%d" % (VIEWPORT_W, VIEWPORT_H),
            "--no-first-run",
            "--no-default-browser-check",
            "--disable-gpu",
            "--disable-dev-shm-usage",
            "about:blank",
        ]
        if self.no_sandbox:
            args.insert(2, "--no-sandbox")
        self.proc = subprocess.Popen(
            args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        deadline = time.time() + 20
        while time.time() < deadline:
            if self.proc.poll() is not None:
                raise CDPError(
                    "chromium exited during startup (code %s); if running "
                    "as root or in a container, retry with --no-sandbox"
                    % self.proc.returncode)
            try:
                self._debug_http("/json/version")
                return
            except Exception:
                time.sleep(0.25)
        raise CDPError("chromium did not open its debugging port in 20s")

    def shutdown(self):
        for client in list(self.clients.values()):
            client.close()
        self.clients.clear()
        if self.proc is not None and self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.proc.kill()

    def _debug_http(self, path, method="GET"):
        url = "http://127.0.0.1:%d%s" % (self.actual_debug_port, path)
        request = urllib.request.Request(url, method=method)
        with urllib.request.urlopen(request, timeout=10) as response:
            raw = response.read()
        return json.loads(raw.decode("utf-8")) if raw else {}

    # -- tabs ------------------------------------------------------------
    def list_tabs(self):
        self.ensure_browser()
        targets = self._debug_http("/json/list")
        tabs = []
        for target in targets:
            if target.get("type") != "page":
                continue
            tabs.append({
                "id": target.get("id"),
                "title": target.get("title", ""),
                "url": target.get("url", ""),
                "active": target.get("id") == self.active_tab_id,
                "_ws": target.get("webSocketDebuggerUrl"),
            })
        if tabs and self.active_tab_id not in [t["id"] for t in tabs]:
            self.active_tab_id = tabs[0]["id"]
            tabs[0]["active"] = True
        return tabs

    def public_tabs(self):
        return [{k: v for k, v in t.items() if not k.startswith("_")}
                for t in self.list_tabs()]

    def client_for(self, tab_id=None):
        tabs = self.list_tabs()
        if not tabs:
            raise CDPError("no open tabs; POST /open first")
        chosen = None
        for tab in tabs:
            if tab_id and tab["id"] == tab_id:
                chosen = tab
            elif not tab_id and tab["id"] == self.active_tab_id:
                chosen = tab
        if chosen is None:
            if tab_id:
                raise CDPError("tab not found: %s" % tab_id)
            chosen = tabs[0]
        self.active_tab_id = chosen["id"]
        client = self.clients.get(chosen["id"])
        if client is None:
            if not chosen.get("_ws"):
                raise CDPError("tab has no CDP websocket URL")
            client = CDPClient(chosen["_ws"], chosen["id"],
                               self.har.handle)
            self.clients[chosen["id"]] = client
            for domain in ("Page.enable", "Runtime.enable",
                           "Network.enable"):
                try:
                    client.call(domain)
                except CDPError:
                    pass
            try:
                client.call("Emulation.setDeviceMetricsOverride", {
                    "width": VIEWPORT_W, "height": VIEWPORT_H,
                    "deviceScaleFactor": 1, "mobile": False})
            except CDPError:
                pass
        return client, chosen

    def _wait_loaded(self, client, timeout=15):
        deadline = time.time() + timeout
        while time.time() < deadline:
            try:
                state = client.evaluate("document.readyState", timeout=5)
            except CDPError:
                state = None
            if state in ("complete", "interactive"):
                time.sleep(0.3)
                return True
            time.sleep(0.25)
        return False

    def _tab_info(self, client, tab):
        info = {"id": tab["id"], "title": tab.get("title", ""),
                "url": tab.get("url", "")}
        try:
            live = client.evaluate(
                "({title: document.title, url: location.href})",
                timeout=5)
            if isinstance(live, dict):
                info.update(live)
        except CDPError:
            pass
        return info

    # -- actions ---------------------------------------------------------
    def open_url(self, url, new_tab=False):
        if not isinstance(url, str) or not url.strip():
            raise ValueError("url is required")
        url = url.strip()
        scheme = urllib.parse.urlparse(url).scheme.lower()
        if scheme not in ("http", "https") and url != "about:blank":
            raise ValueError(
                "only http/https URLs (or about:blank) can be opened")
        self.ensure_browser()
        # A fresh /open starts a new AI task: clear stop flag + steps.
        self.stopped = False
        self.steps = []
        self.task_started_at = _iso(time.time())
        if new_tab:
            quoted = urllib.parse.quote(url, safe="")
            try:
                target = self._debug_http("/json/new?%s" % quoted,
                                          method="PUT")
            except urllib.error.HTTPError:
                target = self._debug_http("/json/new?%s" % quoted)
            tab_id = target.get("id")
            if tab_id:
                self.active_tab_id = tab_id
            client, tab = self.client_for(tab_id)
        else:
            client, tab = self.client_for()
            client.call("Page.navigate", {"url": url})
        loaded = self._wait_loaded(client)
        info = self._tab_info(client, tab)
        info["loaded"] = loaded
        self.log_step("open", "%s%s" % (url, " (tab baru)" if new_tab
                                        else ""))
        return info

    def close_tab(self, tab_id):
        if not tab_id:
            raise ValueError("tab_id is required")
        self.ensure_browser()
        client = self.clients.pop(tab_id, None)
        if client is not None:
            client.close()
        try:
            self._debug_http("/json/close/%s"
                             % urllib.parse.quote(str(tab_id), safe=""))
        except Exception as exc:
            raise CDPError("close tab failed: %s" % exc)
        if self.active_tab_id == tab_id:
            self.active_tab_id = None
        self.log_step("close", tab_id)
        return {"closed": tab_id, "tabs": self.public_tabs()}

    def _mouse_click(self, client, x, y):
        for kind in ("mousePressed", "mouseReleased"):
            client.call("Input.dispatchMouseEvent", {
                "type": kind, "x": x, "y": y,
                "button": "left", "clickCount": 1})

    def click(self, body):
        client, tab = self.client_for(body.get("tab_id"))
        x = y = None
        detail = ""
        xy = body.get("xy")
        if isinstance(xy, (list, tuple)) and len(xy) == 2:
            x, y = float(xy[0]), float(xy[1])
        elif isinstance(xy, dict):
            x, y = float(xy["x"]), float(xy["y"])
        elif body.get("x") is not None and body.get("y") is not None:
            x, y = float(body["x"]), float(body["y"])
        if x is None:
            selector = body.get("selector")
            text = body.get("text")
            if selector:
                expr = """
                (function(sel){
                  var el = document.querySelector(sel);
                  if(!el) return null;
                  el.scrollIntoView({block:'center'});
                  var r = el.getBoundingClientRect();
                  return {x: r.left + r.width/2, y: r.top + r.height/2,
                          tag: el.tagName.toLowerCase(),
                          text: (el.innerText||el.value||'').trim().slice(0,80)};
                })(%s)""" % json.dumps(selector)
                detail = "selector %s" % selector
            elif text:
                expr = """
                (function(needle){
                  var wanted = needle.trim().toLowerCase();
                  var nodes = document.querySelectorAll(
                    'a,button,[role="button"],input[type="submit"],' +
                    'input[type="button"],summary,label');
                  var best = null;
                  for(var i=0;i<nodes.length;i++){
                    var el = nodes[i];
                    var label = (el.innerText||el.value||'')
                      .trim().toLowerCase();
                    if(!label) continue;
                    var r = el.getBoundingClientRect();
                    if(r.width===0 || r.height===0) continue;
                    if(label === wanted){ best = el; break; }
                    if(!best && label.indexOf(wanted) !== -1) best = el;
                  }
                  if(!best) return null;
                  best.scrollIntoView({block:'center'});
                  var r2 = best.getBoundingClientRect();
                  return {x: r2.left + r2.width/2, y: r2.top + r2.height/2,
                          tag: best.tagName.toLowerCase(),
                          text: (best.innerText||best.value||'')
                            .trim().slice(0,80)};
                })(%s)""" % json.dumps(text)
                detail = "teks %r" % str(text)[:80]
            else:
                raise ValueError("click needs text, selector, or x/y")
            found = client.evaluate(expr)
            if not found:
                raise CDPError("click target not found (%s)" % detail)
            x, y = float(found["x"]), float(found["y"])
            detail = "%s -> <%s> %r" % (detail, found.get("tag"),
                                        found.get("text"))
        else:
            detail = "koordinat (%s,%s)" % (x, y)
        self._mouse_click(client, x, y)
        time.sleep(0.4)
        self._wait_loaded(client, timeout=8)
        info = self._tab_info(client, tab)
        self.log_step("click", detail)
        return {"clicked": {"x": x, "y": y}, "tab": info}

    def tap(self, body):
        if body.get("x") is None or body.get("y") is None:
            raise ValueError("tap needs x and y (viewport coordinates)")
        x, y = float(body["x"]), float(body["y"])
        client, tab = self.client_for(body.get("tab_id"))
        try:
            client.call("Input.dispatchTouchEvent", {
                "type": "touchStart",
                "touchPoints": [{"x": x, "y": y, "id": 1}]})
            client.call("Input.dispatchTouchEvent", {
                "type": "touchEnd", "touchPoints": []})
        except CDPError:
            self._mouse_click(client, x, y)
        time.sleep(0.4)
        self._wait_loaded(client, timeout=8)
        self.log_step("tap", "(%s,%s)" % (x, y))
        return {"tapped": {"x": x, "y": y},
                "tab": self._tab_info(client, tab)}

    def type_text(self, body):
        selector = body.get("selector")
        value = body.get("value")
        if not selector or value is None:
            raise ValueError("type needs selector and value")
        client, tab = self.client_for(body.get("tab_id"))
        meta = client.evaluate(
            "%s(document.querySelector(%s))"
            % (FIELD_META_JS, json.dumps(selector)))
        if meta is None:
            raise CDPError("field not found: %s" % selector)
        if is_sensitive_field(meta):
            self.log_step("type", "DITOLAK kolom sensitif %s" % selector,
                          ok=False)
            raise PermissionError(
                "refusing to type into a password/card/OTP field "
                "(%s); the user must fill it manually" % selector)
        result = client.evaluate("""
        (function(sel, val){
          var el = document.querySelector(sel);
          if(!el) return false;
          el.focus();
          if(el.isContentEditable){
            el.textContent = val;
          } else {
            var proto = el.tagName === 'TEXTAREA'
              ? HTMLTextAreaElement.prototype
              : HTMLInputElement.prototype;
            var setter = Object.getOwnPropertyDescriptor(proto, 'value');
            if(setter && setter.set) setter.set.call(el, val);
            else el.value = val;
          }
          el.dispatchEvent(new Event('input', {bubbles:true}));
          el.dispatchEvent(new Event('change', {bubbles:true}));
          return true;
        })(%s, %s)""" % (json.dumps(selector), json.dumps(str(value))))
        if not result:
            raise CDPError("could not set field value: %s" % selector)
        # Never log the typed value, only its length.
        self.log_step("type", "%s (%d karakter)"
                      % (selector, len(str(value))))
        return {"typed": True, "selector": selector,
                "length": len(str(value)),
                "tab": self._tab_info(client, tab)}

    def key(self, body):
        client, tab = self.client_for(body.get("tab_id"))
        meta = client.evaluate(
            "%s(document.activeElement)" % FIELD_META_JS)
        if meta and meta.get("tag") in ("input", "textarea") \
                and is_sensitive_field(meta):
            self.log_step("key", "DITOLAK kolom sensitif fokus", ok=False)
            raise PermissionError(
                "focused field is password/card/OTP; refusing to type")
        key_name = body.get("key")
        if key_name:
            for kind in ("keyDown", "keyUp"):
                client.call("Input.dispatchKeyEvent",
                            {"type": kind, "key": str(key_name)})
            self.log_step("key", str(key_name))
            return {"key": key_name, "tab": self._tab_info(client, tab)}
        text = body.get("text")
        if text is None:
            raise ValueError("key needs text (or key name)")
        client.call("Input.insertText", {"text": str(text)})
        self.log_step("key", "%d karakter" % len(str(text)))
        return {"typed": True, "length": len(str(text)),
                "tab": self._tab_info(client, tab)}

    def scroll(self, body):
        direction = str(body.get("direction", "down")).lower()
        amount = float(body.get("amount", 600))
        dx = dy = 0.0
        if direction == "down":
            dy = amount
        elif direction == "up":
            dy = -amount
        elif direction == "right":
            dx = amount
        elif direction == "left":
            dx = -amount
        else:
            raise ValueError("direction must be up/down/left/right")
        client, tab = self.client_for(body.get("tab_id"))
        pos = client.evaluate(
            "(function(){window.scrollBy(%r,%r);"
            "return {x: window.scrollX, y: window.scrollY};})()"
            % (dx, dy))
        self.log_step("scroll", "%s %spx" % (direction, amount))
        return {"scroll": pos, "tab": self._tab_info(client, tab)}

    def extract(self, body):
        client, tab = self.client_for(body.get("tab_id"))
        data = client.evaluate("""
        (function(){
          var links = [];
          var nodes = document.querySelectorAll('a[href]');
          for(var i=0;i<nodes.length && links.length<500;i++){
            links.push({text:(nodes[i].innerText||'').trim().slice(0,200),
                        href:nodes[i].href});
          }
          var headings = [];
          var hs = document.querySelectorAll('h1,h2,h3');
          for(var j=0;j<hs.length && headings.length<100;j++){
            headings.push(hs[j].innerText.trim().slice(0,200));
          }
          var meta = document.querySelector('meta[name="description"]');
          return {
            title: document.title,
            url: location.href,
            description: meta ? meta.getAttribute('content') : '',
            text: (document.body ? document.body.innerText : '')
              .slice(0, %d),
            headings: headings,
            links: links
          };
        })()""" % EXTRACT_TEXT_CAP)
        self.log_step("extract", (data or {}).get("url", ""))
        return data or {}

    def screenshot(self, body):
        client, tab = self.client_for(body.get("tab_id"))
        try:
            client.call("Page.bringToFront")
        except CDPError:
            pass
        viewport = client.evaluate(
            "({width: window.innerWidth, height: window.innerHeight,"
            " devicePixelRatio: window.devicePixelRatio || 1})") or {}
        shot = client.call("Page.captureScreenshot",
                           {"format": "png", "fromSurface": True},
                           timeout=30)
        data = shot.get("data", "")
        self.log_step("screenshot", "%sx%s" % (viewport.get("width"),
                                               viewport.get("height")))
        return {
            "png_base64": data,
            "image_base64": data,
            "screenshot_base64": data,
            "mime_type": "image/png",
            "viewport": viewport,
            "width": viewport.get("width"),
            "height": viewport.get("height"),
            "tab": self._tab_info(client, tab),
        }

    # -- HAR -------------------------------------------------------------
    def har_start(self):
        self.ensure_browser()
        # Make sure Network domain is on for every known tab.
        for tab in self.list_tabs():
            try:
                self.client_for(tab["id"])
            except CDPError:
                pass
        self.har.start()
        self.log_step("har/start", "perekaman HAR dimulai")
        return {"recording": True}

    def _fetch_bodies(self, entries):
        total = 0
        for entry in entries:
            if entry.get("body") is not None or entry.get("error"):
                continue
            if total >= HAR_TOTAL_BODY_CAP:
                entry["body_note"] = "body skipped: total HAR cap reached"
                continue
            client = self.clients.get(entry.get("tab_id"))
            if client is None:
                entry["body_note"] = "body unavailable: tab closed"
                continue
            try:
                result = client.call("Network.getResponseBody",
                                     {"requestId": entry["request_id"]},
                                     timeout=10)
            except CDPError as exc:
                entry["body_note"] = "body unavailable: %s" % exc
                continue
            text = result.get("body", "")
            encoding = "base64" if result.get("base64Encoded") else None
            raw_len = len(text)
            if raw_len > HAR_BODY_CAP:
                text = text[:HAR_BODY_CAP]
                entry["body_note"] = (
                    "body truncated at %d bytes (original %d)"
                    % (HAR_BODY_CAP, raw_len))
            entry["body"] = {"text": text, "encoding": encoding}
            entry["body_size"] = raw_len
            total += len(text)

    def har_stop(self):
        count = self.har.stop()
        done, _pending = self.har.snapshot()
        self._fetch_bodies(done)
        self.log_step("har/stop", "%d entri" % len(done))
        return {"recording": False, "entries": len(done)}

    def har_document(self):
        done, pending = self.har.snapshot()
        self._fetch_bodies(done)
        # Pending (unfinished) requests are included honestly, marked.
        for entry in pending:
            if not entry.get("body_note"):
                entry["body_note"] = "request still in flight at capture"
        return build_har(done + pending)


# --------------------------------------------------------------------------
# HTTP layer
# --------------------------------------------------------------------------

class Handler(BaseHTTPRequestHandler):
    server_version = "MJRBrowser/%s" % VERSION
    protocol_version = "HTTP/1.1"

    # set by main()
    manager = None
    token = ""

    def log_message(self, fmt, *args):     # keep logs token-free + quiet
        sys.stderr.write("%s %s\n" % (self.command, self.path))

    def _send_json(self, status, payload):
        raw = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def _authorised(self):
        provided = self.headers.get("X-MJR-Token") or ""
        if not provided:
            auth = self.headers.get("Authorization") or ""
            if auth.lower().startswith("bearer "):
                provided = auth[7:].strip()
        return bool(provided) and hmac.compare_digest(
            provided, self.token)

    def _read_body(self):
        length = int(self.headers.get("Content-Length") or 0)
        if length > MAX_BODY_BYTES:
            raise ValueError("request body too large")
        if length == 0:
            return {}
        raw = self.rfile.read(length)
        if not raw:
            return {}
        try:
            data = json.loads(raw.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            raise ValueError("request body must be JSON")
        if not isinstance(data, dict):
            raise ValueError("request body must be a JSON object")
        return data

    def do_GET(self):
        self._handle("GET")

    def do_POST(self):
        self._handle("POST")

    def _handle(self, method):
        path = urllib.parse.urlparse(self.path).path.rstrip("/") or "/"
        try:
            if not self._authorised():
                return self._send_json(401, {
                    "ok": False,
                    "error": "unauthorised: header X-MJR-Token missing "
                             "or wrong"})
            body = self._read_body() if method == "POST" else {}
            result = self._dispatch(method, path, body)
            payload = {"ok": True}
            payload.update(result)
            self._send_json(200, payload)
        except PermissionError as exc:
            self._send_json(403, {"ok": False, "error": str(exc)})
        except ValueError as exc:
            self._send_json(400, {"ok": False, "error": str(exc)})
        except CDPError as exc:
            self._send_json(502, {"ok": False, "error": str(exc)})
        except Exception as exc:            # honest, never fake success
            self._send_json(500, {"ok": False,
                                  "error": "%s: %s"
                                  % (type(exc).__name__, exc)})

    def _dispatch(self, method, path, body):
        mgr = self.manager
        route = (method, path)
        if route == ("GET", "/health"):
            alive = mgr.proc is not None and mgr.proc.poll() is None
            tabs = []
            if alive:
                try:
                    tabs = mgr.public_tabs()
                except Exception:
                    alive = False
            return {"version": VERSION, "chromium_running": alive,
                    "tabs": len(tabs),
                    "har_recording": mgr.har.recording,
                    "stopped": mgr.stopped,
                    "uptime_seconds": int(time.time() - mgr.started_at)}
        if route == ("GET", "/tabs"):
            with mgr.lock:
                return {"tabs": mgr.public_tabs(),
                        "active_tab_id": mgr.active_tab_id}
        if route == ("GET", "/task"):
            return {"stopped": mgr.stopped,
                    "started_at": mgr.task_started_at,
                    "steps": list(mgr.steps)}
        if route == ("GET", "/har"):
            with mgr.lock:
                return {"har": mgr.har_document(),
                        "recording": mgr.har.recording}
        if method != "POST":
            raise ValueError("unknown endpoint: %s %s" % (method, path))
        with mgr.lock:
            if path == "/stop":
                mgr.stopped = True
                mgr.log_step("stop", "tugas AI dihentikan user")
                return {"stopped": True}
            if path == "/open":
                return {"tab": mgr.open_url(body.get("url"),
                                            bool(body.get("new_tab")))}
            if mgr.stopped:
                # /open (new task) and /stop are the ways out of stopped.
                raise PermissionError(
                    "task stopped by user; POST /open starts a new task")
            if path == "/close":
                return mgr.close_tab(body.get("tab_id")
                                     or body.get("id"))
            if path == "/click":
                return mgr.click(body)
            if path == "/tap":
                return mgr.tap(body)
            if path == "/type":
                return mgr.type_text(body)
            if path == "/key":
                return mgr.key(body)
            if path == "/scroll":
                return mgr.scroll(body)
            if path == "/extract":
                return mgr.extract(body)
            if path == "/screenshot":
                return mgr.screenshot(body)
            if path == "/har/start":
                return mgr.har_start()
            if path == "/har/stop":
                return mgr.har_stop()
        raise ValueError("unknown endpoint: %s %s" % (method, path))


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="MJR Files remote browser server (stdlib only)")
    parser.add_argument("--host", default="127.0.0.1",
                        help="bind address (default 127.0.0.1)")
    parser.add_argument("--port", type=int, default=8792)
    parser.add_argument("--chromium", default="chromium",
                        help="chromium binary name or path "
                             "(e.g. chromium, chromium-browser, "
                             "google-chrome)")
    parser.add_argument("--profile-dir",
                        default=str(Path.home() / ".mjr-files"
                                    / "browser-profile"),
                        help="persistent Chromium profile directory")
    parser.add_argument("--debug-port", type=int, default=0,
                        help="CDP port on 127.0.0.1 (0 = pick free)")
    parser.add_argument("--no-sandbox", action="store_true",
                        help="pass --no-sandbox to Chromium (needed as "
                             "root / in some containers; weakens "
                             "Chromium isolation)")
    args = parser.parse_args(argv)

    token = (os.environ.get("BROWSER_TOKEN")
             or os.environ.get("MJR_BROWSER_TOKEN") or "")
    if len(token) < 16:
        sys.stderr.write(
            "ERROR: set BROWSER_TOKEN to a long random token first, e.g.\n"
            "  BROWSER_TOKEN=$(python3 -c 'import secrets;"
            "print(secrets.token_urlsafe(32))') \\\n"
            "      python3 browser_server.py --port 8792 "
            "--chromium chromium\n")
        return 2
    if args.host not in ("127.0.0.1", "localhost", "::1"):
        sys.stderr.write(
            "WARNING: binding %s exposes plain HTTP + token auth beyond "
            "this machine. Anyone who can reach it and learns the token "
            "controls a logged-in browser. Prefer 127.0.0.1 plus an SSH "
            "tunnel / Tailscale / TLS reverse proxy. "
            "See docs/browser-remote.md.\n" % args.host)

    manager = BrowserManager(args.chromium, args.profile_dir,
                             debug_port=args.debug_port,
                             no_sandbox=args.no_sandbox
                             or os.environ.get("BROWSER_NO_SANDBOX")
                             == "1")
    Handler.manager = manager
    Handler.token = token
    try:
        manager.ensure_browser()
    except CDPError as exc:
        # Keep serving: /health reports chromium_running=false honestly
        # and the next action retries the launch.
        sys.stderr.write("WARNING: chromium not started yet: %s\n" % exc)
    server = ThreadingHTTPServer((args.host, args.port), Handler)

    def _shutdown(signum, frame):
        manager.shutdown()
        threading.Thread(target=server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, _shutdown)
    signal.signal(signal.SIGINT, _shutdown)
    sys.stderr.write(
        "MJR Files browser_server v%s listening on http://%s:%d "
        "(chromium=%s, profile=%s)\n"
        % (VERSION, args.host, args.port, args.chromium,
           args.profile_dir))
    try:
        server.serve_forever()
    finally:
        manager.shutdown()
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
