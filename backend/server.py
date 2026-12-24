#!/usr/bin/env python3
"""MJR Files backend API.

Stdlib-only file API for the MJR Files mobile app.

Security model:
- The pairing page (GET /pair) is meant to sit behind Cloudflare Access
  (One-time PIN, owner email only). It shows a short-lived pairing code.
- The app exchanges the code once for a random device token. Only the
  SHA-256 hash of the token is stored on disk.
- Every /api/* endpoint except /api/health and /api/pair requires
  `Authorization: Bearer <device token>`.
- MJR_FILES_ROOT defaults to "/" — the whole filesystem, like an SSH
  login. The owner can set it to a narrower folder to restrict the API;
  paths are then jailed under that root and escapes are rejected.
- Deletes move files into the state dir's trash folder, not unlink.

Environment:
  MJR_FILES_ROOT          root folder to expose (default / = whole filesystem)
  MJR_FILES_HOST          bind host (default 127.0.0.1)
  MJR_FILES_PORT          bind port (default 8791)
  MJR_FILES_STATE         state dir for device tokens
                          (default ~/.mjr-files)
  MJR_FILES_REQUIRE_ACCESS  "1" to require the Cloudflare Access email
                          header on /pair (default 1). Set to "0" only
                          for local development.
  MJR_FILES_OWNER_EMAIL   if set, /pair only accepts this Access email.

Author: Bodhi
"""
import base64
import fcntl
import hashlib
import hmac
import json
import mimetypes
import os
import pty
import secrets
import select
import signal
import struct
import termios
import threading
import shutil
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, quote, unquote, urlparse

ROOT = Path(os.environ.get("MJR_FILES_ROOT", "/")).resolve()
HOST = os.environ.get("MJR_FILES_HOST", "127.0.0.1")
PORT = int(os.environ.get("MJR_FILES_PORT", "8791"))
STATE_DIR = Path(os.environ.get(
    "MJR_FILES_STATE", str(Path.home() / ".mjr-files")))
REQUIRE_ACCESS = os.environ.get("MJR_FILES_REQUIRE_ACCESS", "1") == "1"
OWNER_EMAIL = os.environ.get("MJR_FILES_OWNER_EMAIL", "").strip().lower()

MAX_TEXT_BYTES = 4 * 1024 * 1024        # editor read/write limit
MAX_UPLOAD_BYTES = 512 * 1024 * 1024    # single raw upload limit
PAIR_CODE_TTL = 300                     # seconds
TRASH_NAME = ".mjr-trash"

# pairing code -> {"expires": float, "used": bool}
_pair_codes = {}
# terminal ticket -> expiry (one-time, short-lived)
_terminal_tickets = {}
_terminal_lock = threading.Lock()
_pair_attempts = []  # timestamps, for rate limiting


# ---------------------------------------------------------------- state

def _devices_path():
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    return STATE_DIR / "devices.json"


def load_devices():
    p = _devices_path()
    if not p.exists():
        return {}
    try:
        return json.loads(p.read_text())
    except (ValueError, OSError):
        return {}


def save_devices(devices):
    p = _devices_path()
    tmp = p.with_suffix(".tmp")
    tmp.write_text(json.dumps(devices, indent=2))
    os.chmod(tmp, 0o600)
    tmp.replace(p)


def token_hash(token):
    return hashlib.sha256(token.encode()).hexdigest()


def device_for_token(token):
    if not token:
        return None
    h = token_hash(token)
    for device_id, rec in load_devices().items():
        if hmac.compare_digest(rec.get("token_hash", ""), h):
            return device_id, rec
    return None


# ---------------------------------------------------------------- paths

class ApiError(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status
        self.message = message


PROTECTED_CORE = {"MEMORY.md", "SOUL.md", "AGENTS.md", "USER.md",
                  "IDENTITY.md"}


def permission_message(target):
    name = Path(target).name
    if name in PROTECTED_CORE:
        return ("File inti Muse (%s) dilindungi runtime, tidak bisa "
                "ditimpa dari MJR Files. Simpan salinan di workspace "
                "lalu minta Muse memasangnya." % name)
    return ("Tidak bisa menyimpan ke %s: permission ditolak, file atau "
            "folder ini dilindungi sistem." % name)


def _cleanup_tmp(tmp):
    try:
        tmp.unlink(missing_ok=True)
    except OSError:
        pass


def atomic_write(target, raw):
    """Write via temp file + rename; clean the temp file on failure
    and turn permission failures into a clear ApiError."""
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_name(target.name + ".mjr-tmp")
    try:
        tmp.write_bytes(raw)
        tmp.replace(target)  # atomic on same filesystem
    except PermissionError:
        _cleanup_tmp(tmp)
        raise ApiError(403, permission_message(target))
    except OSError as e:
        _cleanup_tmp(tmp)
        if e.errno in (1, 13, 30):  # EPERM, EACCES, EROFS
            raise ApiError(403, permission_message(target))
        raise


def jail(rel):
    """Resolve a client-supplied relative path inside ROOT or raise."""
    rel = (rel or "").replace("\\", "/").strip()
    if rel.startswith("/"):
        rel = rel.lstrip("/")
    target = (ROOT / rel).resolve() if rel else ROOT
    if target != ROOT and ROOT not in target.parents:
        raise ApiError(403, "path di luar root")
    return target


def rel_of(path):
    return "" if path == ROOT else str(path.relative_to(ROOT))


def entry_info(path):
    st = path.lstat()
    is_dir = path.is_dir() and not path.is_symlink()
    return {
        "name": path.name,
        "path": rel_of(path),
        "is_dir": is_dir,
        "is_symlink": path.is_symlink(),
        "size": 0 if is_dir else st.st_size,
        "mtime": int(st.st_mtime),
    }


# ---------------------------------------------------------------- handler

class Handler(BaseHTTPRequestHandler):
    server_version = "MJRFiles/1.0"
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):  # keep logs terse, no query secrets
        sys.stderr.write("%s %s\n" % (self.command, urlparse(self.path).path))

    # -- helpers ------------------------------------------------------
    def send_json(self, status, obj):
        body = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def send_bytes(self, status, data, content_type, filename=None):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        if filename:
            self.send_header(
                "Content-Disposition",
                "attachment; filename*=UTF-8''" + quote(filename))
        self.end_headers()
        self.wfile.write(data)

    def read_body(self, limit):
        length = int(self.headers.get("Content-Length") or 0)
        if length > limit:
            raise ApiError(413, "body terlalu besar")
        return self.rfile.read(length) if length else b""

    def read_json(self):
        raw = self.read_body(8 * 1024 * 1024)
        try:
            return json.loads(raw or b"{}")
        except ValueError:
            raise ApiError(400, "JSON tidak valid")

    def require_device(self):
        auth = self.headers.get("Authorization", "")
        token = auth[7:] if auth.startswith("Bearer ") else ""
        found = device_for_token(token)
        if not found:
            raise ApiError(401, "token perangkat tidak valid")
        return found

    # -- routing ------------------------------------------------------
    def do_GET(self):
        self._dispatch("GET")

    def do_POST(self):
        self._dispatch("POST")

    def do_PUT(self):
        self._dispatch("PUT")

    def do_DELETE(self):
        self._dispatch("DELETE")

    def _dispatch(self, method):
        parsed = urlparse(self.path)
        path = parsed.path.rstrip("/") or "/"
        query = {k: v[0] for k, v in parse_qs(parsed.query).items()}
        try:
            if method == "GET" and path == "/pair":
                return self.handle_pair_page()
            if method == "GET" and path == "/api/health":
                return self.send_json(200, {"ok": True, "app": "mjr-files",
                                            "root_name": ROOT.name})
            if method == "POST" and path == "/api/pair":
                return self.handle_pair_exchange()
            if method == "GET" and path == "/api/terminal":
                return self.handle_terminal_ws(query)
            # everything below needs a device token
            self.require_device()
            routes = {
                ("GET", "/api/list"): lambda: self.handle_list(query),
                ("GET", "/api/read"): lambda: self.handle_read(query),
                ("GET", "/api/download"): lambda: self.handle_download(query),
                ("GET", "/api/search"): lambda: self.handle_search(query),
                ("GET", "/api/grep"): lambda: self.handle_grep(query),
                ("PUT", "/api/write"): self.handle_write,
                ("PUT", "/api/upload"): lambda: self.handle_upload(query),
                ("POST", "/api/mkdir"): self.handle_mkdir,
                ("POST", "/api/create"): self.handle_create,
                ("POST", "/api/rename"): self.handle_rename,
                ("POST", "/api/compress"): self.handle_compress,
                ("POST", "/api/extract"): self.handle_extract,
                ("POST", "/api/move"): self.handle_move,
                ("POST", "/api/copy"): self.handle_copy,
                ("GET", "/api/info"): lambda: self.handle_info(query),
                ("POST", "/api/chmod"): self.handle_chmod,
                ("POST", "/api/bindmount"): self.handle_bindmount,
                ("POST", "/api/unbind"): self.handle_unbind,
                ("GET", "/api/bindmounts"): self.handle_bindmounts,
                ("DELETE", "/api/delete"): lambda: self.handle_delete(query),
                ("POST", "/api/terminal/ticket"):
                    self.handle_terminal_ticket,
                ("POST", "/api/exec"): self.handle_exec,
            }
            handler = routes.get((method, path))
            if not handler:
                raise ApiError(404, "endpoint tidak ditemukan")
            return handler()
        except ApiError as e:
            self.send_json(e.status, {"error": e.message})
        except BrokenPipeError:
            pass
        except PermissionError:
            self.send_json(403, {"error": "Permission ditolak: file atau "
                                           "folder ini dilindungi sistem."})
        except OSError as e:
            if e.errno in (1, 13, 30):  # EPERM, EACCES, EROFS
                self.send_json(403, {"error": "Permission ditolak: file "
                                               "atau folder ini dilindungi "
                                               "sistem."})
            else:
                self.send_json(500, {"error": "internal: %s" % e})
        except Exception as e:  # noqa: BLE001 - report, never crash thread
            self.send_json(500, {"error": "internal: %s" % e})

    # -- pairing ------------------------------------------------------
    def handle_pair_page(self):
        email = (self.headers.get(
            "Cf-Access-Authenticated-User-Email", "") or "").strip().lower()
        if REQUIRE_ACCESS:
            if not email:
                raise ApiError(403, "halaman ini harus lewat Cloudflare Access")
            if OWNER_EMAIL and email != OWNER_EMAIL:
                raise ApiError(403, "email tidak diizinkan")
        now = time.time()
        for code in [c for c, r in _pair_codes.items()
                     if r["expires"] < now]:
            del _pair_codes[code]
        code = "%06d" % secrets.randbelow(1000000)
        _pair_codes[code] = {"expires": now + PAIR_CODE_TTL, "used": False}
        html = (
            "<!doctype html><html lang=\"id\"><head><meta charset=\"utf-8\">"
            "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">"
            "<title>MJR Files - Pairing</title><style>"
            "body{font-family:-apple-system,system-ui,sans-serif;margin:0;"
            "min-height:100vh;display:grid;place-items:center;"
            "background:#f5f5f7;color:#1d1d1f}"
            "@media(prefers-color-scheme:dark){body{background:#000;color:#f5f5f7}}"
            ".card{text-align:center;padding:32px}"
            ".code{font-size:56px;font-weight:700;letter-spacing:10px;"
            "font-variant-numeric:tabular-nums;margin:16px 0}"
            "p{opacity:.7;max-width:320px;margin:8px auto;line-height:1.5}"
            "</style></head><body><div class=\"card\">"
            "<h1>MJR Files</h1><p>Kode pairing perangkat baru. "
            "Masukkan kode ini di aplikasi, berlaku 5 menit dan hanya "
            "sekali pakai.</p>"
            "<div class=\"code\">%s</div>"
            "<p>Muat ulang halaman ini untuk kode baru.</p>"
            "</div></body></html>" % code)
        self.send_bytes(200, html.encode(), "text/html; charset=utf-8")

    def handle_pair_exchange(self):
        now = time.time()
        _pair_attempts[:] = [t for t in _pair_attempts if now - t < 600]
        if len(_pair_attempts) >= 20:
            raise ApiError(429, "terlalu banyak percobaan, coba lagi nanti")
        _pair_attempts.append(now)
        data = self.read_json()
        code = str(data.get("code", "")).strip()
        rec = _pair_codes.get(code)
        if not rec or rec["used"] or rec["expires"] < now:
            raise ApiError(401, "kode pairing salah atau kedaluwarsa")
        rec["used"] = True
        token = secrets.token_urlsafe(32)
        device_id = secrets.token_hex(8)
        devices = load_devices()
        devices[device_id] = {
            "name": str(data.get("device_name", "Perangkat"))[:80],
            "token_hash": token_hash(token),
            "created_at": int(now),
        }
        save_devices(devices)
        self.send_json(200, {"token": token, "device_id": device_id,
                             "root_name": ROOT.name})


    # -- exec ---------------------------------------------------------
    def handle_exec(self):
        """POST /api/exec {"command": "..."} -> teks output mentah.

        Formatnya disamakan dengan jalur SSH di app: stdout+stderr
        gabungan diakhiri baris "[exit N]". App (iOS/Android) membaca
        respons sebagai teks biasa dan mencari marker di dalamnya
        (MJR_PATCH_OK, MJR_PATHCHECK, RESTORE OK, dst), jadi respons
        TIDAK dibungkus JSON. Auth: token perangkat yang sama seperti
        /api/* lain (require_device di _dispatch sebelum routing).
        """
        import subprocess
        import tempfile

        data = self.read_json()
        command = (data.get("command") or data.get("script")
                   or data.get("cmd") or "")
        if not isinstance(command, str) or not command.strip():
            raise ApiError(400, "command kosong")
        if len(command.encode("utf-8")) > 1024 * 1024:
            raise ApiError(413, "command terlalu besar")
        try:
            timeout = int(data.get("timeout") or 120)
        except (TypeError, ValueError):
            timeout = 120
        timeout = max(1, min(timeout, 600))
        max_out = 2 * 1024 * 1024
        timed_out = False
        with tempfile.TemporaryFile() as sink:
            proc = subprocess.Popen(
                ["/bin/sh", "-c", command],
                stdin=subprocess.DEVNULL, stdout=sink,
                stderr=subprocess.STDOUT,
                cwd=str(ROOT) if ROOT.is_dir() else "/",
                start_new_session=True)
            try:
                proc.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                timed_out = True
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except (ProcessLookupError, PermissionError):
                    proc.kill()
                proc.wait()
            size = sink.tell()
            if size <= max_out:
                sink.seek(0)
                raw = sink.read()
            else:
                # Simpan kepala + ekor: marker hasil biasanya di ekor.
                half = max_out // 2
                sink.seek(0)
                head = sink.read(half)
                sink.seek(size - half)
                tail = sink.read(half)
                raw = (head + b"\n...[output dipotong, total %d byte]...\n"
                       % size + tail)
        text = raw.decode("utf-8", errors="replace")
        if text and not text.endswith("\n"):
            text += "\n"
        if timed_out:
            text += "[timeout %ds, proses dihentikan]\n" % timeout
            text += "[exit 124]\n"
        else:
            text += "[exit %d]\n" % proc.returncode
        self.send_bytes(200, text.encode("utf-8"),
                        "text/plain; charset=utf-8")

    # -- file operations ----------------------------------------------
    def handle_list(self, query):
        target = jail(query.get("path", ""))
        if not target.exists():
            raise ApiError(404, "folder tidak ditemukan")
        if not target.is_dir():
            raise ApiError(400, "bukan folder")
        entries = []
        for child in target.iterdir():
            if child.name == TRASH_NAME and target == ROOT:
                continue
            try:
                entries.append(entry_info(child))
            except OSError:
                continue
        entries.sort(key=lambda e: (not e["is_dir"], e["name"].lower()))
        self.send_json(200, {"path": rel_of(target), "entries": entries})

    def handle_read(self, query):
        target = jail(query.get("path", ""))
        if not target.is_file():
            raise ApiError(404, "file tidak ditemukan")
        if target.stat().st_size > MAX_TEXT_BYTES:
            raise ApiError(413, "file terlalu besar untuk editor")
        raw = target.read_bytes()
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError:
            raise ApiError(415, "file biner, tidak bisa diedit sebagai teks")
        self.send_json(200, {"path": rel_of(target), "content": text,
                             "mtime": int(target.stat().st_mtime),
                             "size": len(raw)})

    def handle_write(self):
        data = self.read_json()
        target = jail(data.get("path", ""))
        content = data.get("content")
        if not isinstance(content, str):
            raise ApiError(400, "content harus teks")
        raw = content.encode("utf-8")
        if len(raw) > MAX_TEXT_BYTES:
            raise ApiError(413, "isi terlalu besar")
        base_mtime = data.get("base_mtime")
        if (base_mtime is not None and target.exists()
                and int(target.stat().st_mtime) != int(base_mtime)):
            raise ApiError(409, "file berubah di server sejak dibuka")
        atomic_write(target, raw)
        self.send_json(200, {"path": rel_of(target),
                             "mtime": int(target.stat().st_mtime),
                             "size": len(raw)})

    def handle_download(self, query):
        target = jail(query.get("path", ""))
        if not target.is_file():
            raise ApiError(404, "file tidak ditemukan")
        ctype = mimetypes.guess_type(target.name)[0] or \
            "application/octet-stream"
        self.send_bytes(200, target.read_bytes(), ctype, target.name)

    def handle_upload(self, query):
        target = jail(query.get("path", ""))
        if not target.name:
            raise ApiError(400, "path tujuan kosong")
        raw = self.read_body(MAX_UPLOAD_BYTES)
        atomic_write(target, raw)
        self.send_json(200, {"path": rel_of(target), "size": len(raw)})

    def handle_mkdir(self):
        data = self.read_json()
        target = jail(data.get("path", ""))
        if target.exists():
            raise ApiError(409, "sudah ada")
        target.mkdir(parents=True)
        self.send_json(200, {"path": rel_of(target)})

    def handle_create(self):
        data = self.read_json()
        target = jail(data.get("path", ""))
        if target.exists():
            raise ApiError(409, "sudah ada")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(b"")
        self.send_json(200, {"path": rel_of(target)})

    def handle_rename(self):
        data = self.read_json()
        src = jail(data.get("from", ""))
        dst = jail(data.get("to", ""))
        if not src.exists():
            raise ApiError(404, "sumber tidak ditemukan")
        if dst.exists():
            raise ApiError(409, "tujuan sudah ada")
        dst.parent.mkdir(parents=True, exist_ok=True)
        src.rename(dst)
        self.send_json(200, {"path": rel_of(dst)})

    def handle_compress(self):
        import tarfile
        import zipfile

        data = self.read_json()
        target = jail(data.get("path", ""))
        fmt = data.get("format", "tar.gz")
        if not target.exists():
            raise ApiError(404, "tidak ditemukan")
        if fmt not in ("tar.gz", "zip"):
            raise ApiError(400, "format harus tar.gz atau zip")
        dest = target.parent / (target.name + "." + fmt)
        n = 1
        while dest.exists():
            dest = target.parent / ("%s.%d.%s" % (target.name, n, fmt))
            n += 1
        if fmt == "tar.gz":
            with tarfile.open(dest, "w:gz") as tar:
                tar.add(target, arcname=target.name)
        else:
            with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED) as zf:
                if target.is_dir():
                    for child in sorted(target.rglob("*")):
                        zf.write(child, target.name + "/" + str(child.relative_to(target)))
                else:
                    zf.write(target, target.name)
        self.send_json(200, {"path": rel_of(dest), "size": dest.stat().st_size})

    def handle_extract(self):
        import subprocess

        data = self.read_json()
        target = jail(data.get("path", ""))
        if not target.is_file():
            raise ApiError(404, "arsip tidak ditemukan")
        parent = str(target.parent)
        name = target.name.lower()
        if name.endswith(".zip"):
            cmd = ["unzip", "-o", str(target), "-d", parent]
        elif name.endswith((".tar.gz", ".tgz")):
            cmd = ["tar", "-xzf", str(target), "-C", parent]
        elif name.endswith(".tar"):
            cmd = ["tar", "-xf", str(target), "-C", parent]
        else:
            raise ApiError(400, "format arsip tidak didukung")
        result = subprocess.run(cmd, capture_output=True, text=True)
        if result.returncode != 0:
            raise ApiError(500, "ekstrak gagal: "
                           + (result.stderr or result.stdout).strip()[:300])
        self.send_json(200, {"path": parent})

    def handle_move(self):
        data = self.read_json()
        src = jail(data.get("path", ""))
        dest_dir = jail(data.get("dest", ""))
        if not src.exists() or not dest_dir.is_dir():
            raise ApiError(404, "sumber atau folder tujuan tidak ditemukan")
        dest = dest_dir / src.name
        shutil.move(str(src), str(dest))
        self.send_json(200, {"path": str(dest)})

    def handle_copy(self):
        data = self.read_json()
        src = jail(data.get("path", ""))
        dest_dir = jail(data.get("dest", ""))
        if not src.exists() or not dest_dir.is_dir():
            raise ApiError(404, "sumber atau folder tujuan tidak ditemukan")
        dest = dest_dir / src.name
        if src.is_dir():
            shutil.copytree(src, dest, symlinks=True)
        else:
            shutil.copy2(src, dest)
        self.send_json(200, {"path": str(dest)})

    def handle_info(self, query):
        import grp
        import pwd
        import stat as statmod

        target = jail(unquote(query.get("path", "")))
        if not target.exists():
            raise ApiError(404, "tidak ditemukan")
        st = target.stat()
        try:
            owner = pwd.getpwuid(st.st_uid).pw_name
        except KeyError:
            owner = str(st.st_uid)
        try:
            group = grp.getgrgid(st.st_gid).gr_name
        except KeyError:
            group = str(st.st_gid)
        self.send_json(200, {
            "path": rel_of(target), "name": target.name,
            "is_dir": target.is_dir(), "size": st.st_size,
            "mode": oct(statmod.S_IMODE(st.st_mode))[2:].zfill(3),
            "mode_text": statmod.filemode(st.st_mode),
            "owner": owner, "group": group,
            "modified": int(st.st_mtime)})

    def handle_chmod(self):
        data = self.read_json()
        target = jail(data.get("path", ""))
        mode = str(data.get("mode", "")).strip()
        if not target.exists():
            raise ApiError(404, "tidak ditemukan")
        if len(mode) != 3 or any(c not in "01234567" for c in mode):
            raise ApiError(400, "mode harus 3 digit oktal, mis. 755")
        target.chmod(int(mode, 8))
        self.send_json(200, {"path": rel_of(target), "mode": mode})

    def _bind_allowed(self, target):
        import os
        text = str(target)
        red_prefixes = ("/proc", "/sys", "/dev", "/run", "/usr/lib",
                        "/lib", "/bin", "/sbin", "/boot", "/etc",
                        "/opt/hatch-private", "/opt/hatch/bin",
                        "/var/log", "/var/lib")
        red_segments = {".ssh", ".cloudflared", ".gnupg", ".aws",
                        "hostkeys", ".mjr-files", ".cache", "cache",
                        "logs", "log", "sessions"}
        if any(text == d or text.startswith(d + "/") for d in red_prefixes) \
                or red_segments.intersection(target.parts):
            raise ApiError(403, "ikon merah: folder ini tidak boleh di-bind mount")
        if not target.exists():
            raise ApiError(404, "target bind mount tidak ditemukan")
        return text

    def _record_bind(self, path, copy, add):
        import json
        import os

        home = Path(os.environ.get("HOME", "/home/hatch"))
        state = home / "workspace" / "bindmount" / "active.json"
        state.parent.mkdir(parents=True, exist_ok=True)
        try:
            items = json.loads(state.read_text())
        except Exception:
            items = []
        items = [i for i in items if i.get("path") != path]
        if add:
            items.append({"path": path, "copy": copy})
        state.write_text(json.dumps(items, indent=2))

    def handle_bindmount(self):
        import os
        import shutil
        import subprocess

        data = self.read_json()
        target = jail(data.get("path", ""))
        text = self._bind_allowed(target)
        home = Path(os.environ.get("HOME", "/home/hatch"))
        copy_dir = home / "workspace" / "bindmount" / text.strip("/").replace("/", "_")
        if not copy_dir.exists():
            copy_dir.parent.mkdir(parents=True, exist_ok=True)
            if target.is_dir():
                shutil.copytree(target, copy_dir, symlinks=True)
            else:
                shutil.copy2(target, copy_dir)
        result = subprocess.run(
            ["mount", "--bind", str(copy_dir), text],
            capture_output=True, text=True)
        if result.returncode != 0:
            raise ApiError(500, "mount gagal: " + (result.stderr or result.stdout).strip())
        self._record_bind(text, str(copy_dir), True)
        self.send_json(200, {"path": text, "copy": str(copy_dir)})

    def handle_unbind(self):
        import subprocess

        data = self.read_json()
        target = jail(data.get("path", ""))
        text = self._bind_allowed(target)
        mounted = False
        try:
            for line in Path("/proc/mounts").read_text().splitlines():
                parts = line.split()
                if len(parts) >= 2 and parts[1] == text:
                    mounted = True
        except OSError:
            pass
        if mounted:
            result = subprocess.run(["umount", text],
                                    capture_output=True, text=True)
            if result.returncode != 0:
                raise ApiError(500, "umount gagal: "
                               + (result.stderr or result.stdout).strip())
        self._record_bind(text, "", False)
        self.send_json(200, {"path": text})

    def handle_bindmounts(self):
        mounts = []
        try:
            for line in Path("/proc/mounts").read_text().splitlines():
                parts = line.split()
                if len(parts) >= 2 and "bindmount" in parts[0]:
                    mounts.append({"copy": parts[0], "path": parts[1]})
        except OSError:
            pass
        self.send_json(200, {"mounts": mounts})

    def handle_delete(self, query):
        target = jail(unquote(query.get("path", "")))
        if target == ROOT:
            raise ApiError(400, "root tidak bisa dihapus")
        if not target.exists():
            raise ApiError(404, "tidak ditemukan")
        trash = STATE_DIR / "trash" / time.strftime("%Y%m%d-%H%M%S")
        trash.mkdir(parents=True, exist_ok=True)
        dest = trash / target.name
        n = 1
        while dest.exists():
            dest = trash / ("%s.%d" % (target.name, n))
            n += 1
        shutil.move(str(target), str(dest))
        self.send_json(200, {"trashed": str(dest)})

    def handle_search(self, query):
        needle = (query.get("q", "") or "").strip().lower()
        if not needle:
            raise ApiError(400, "q kosong")
        base = jail(query.get("path", ""))
        results = []
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = [d for d in dirnames
                           if d != TRASH_NAME
                           and not (Path(dirpath) == Path("/")
                                    and d in ("proc", "sys", "dev", "run"))]
            for name in dirnames + filenames:
                if needle in name.lower():
                    p = Path(dirpath) / name
                    try:
                        results.append(entry_info(p))
                    except OSError:
                        continue
                    if len(results) >= 200:
                        break
            if len(results) >= 200:
                break
        self.send_json(200, {"results": results})


    def handle_grep(self, query):
        """Cari teks di isi file secara rekursif dari path."""
        needle = (query.get("q", "") or "").strip().lower()
        if not needle:
            raise ApiError(400, "q kosong")
        base = jail(query.get("path", ""))
        skip_dirs = {TRASH_NAME, ".git", "node_modules", ".cache"}
        results = []
        scanned = 0
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = [d for d in dirnames
                           if d not in skip_dirs
                           and not (Path(dirpath) == Path("/")
                                    and d in ("proc", "sys", "dev", "run"))]
            for name in filenames:
                if len(results) >= 200 or scanned >= 5000:
                    break
                fp = Path(dirpath) / name
                try:
                    if fp.is_symlink() or fp.stat().st_size > 2 * 1024 * 1024:
                        continue
                    raw = fp.read_bytes()
                except OSError:
                    continue
                scanned += 1
                if b"\x00" in raw[:4096]:
                    continue  # biner
                text = raw.decode("utf-8", errors="ignore")
                hits = 0
                for lineno, line in enumerate(text.splitlines(), 1):
                    if needle in line.lower():
                        try:
                            info = entry_info(fp)
                        except OSError:
                            break
                        info["line"] = lineno
                        info["snippet"] = line.strip()[:160]
                        results.append(info)
                        hits += 1
                        if hits >= 5 or len(results) >= 200:
                            break
            if len(results) >= 200 or scanned >= 5000:
                break
        self.send_json(200, {"results": results, "scanned": scanned})


    # -- terminal (WebSocket + PTY) -----------------------------------
    def handle_terminal_ticket(self):
        ticket = secrets.token_urlsafe(32)
        with _terminal_lock:
            now = time.time()
            for old in [t for t, exp in _terminal_tickets.items()
                        if exp < now]:
                del _terminal_tickets[old]
            _terminal_tickets[ticket] = now + 60
        self.send_json(200, {"ticket": ticket, "expires_in": 60})

    def _ws_send(self, opcode, payload):
        if isinstance(payload, str):
            payload = payload.encode("utf-8", errors="replace")
        header = bytearray([0x80 | opcode])
        n = len(payload)
        if n < 126:
            header.append(n)
        elif n < 65536:
            header.append(126)
            header += struct.pack(">H", n)
        else:
            header.append(127)
            header += struct.pack(">Q", n)
        self.connection.sendall(bytes(header) + payload)

    def _ws_recv(self):
        """Return (opcode, payload) or (None, b'') on close/EOF."""
        buf = self.rfile
        head = buf.read(2)
        if len(head) < 2:
            return None, b""
        opcode = head[0] & 0x0F
        masked = head[1] & 0x80
        length = head[1] & 0x7F
        if length == 126:
            length = struct.unpack(">H", buf.read(2))[0]
        elif length == 127:
            length = struct.unpack(">Q", buf.read(8))[0]
        mask = buf.read(4) if masked else b""
        payload = buf.read(length) if length else b""
        if masked:
            payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        return opcode, payload

    def handle_terminal_ws(self, query):
        ticket = query.get("ticket", "")
        with _terminal_lock:
            expiry = _terminal_tickets.pop(ticket, 0)
        if not ticket or expiry < time.time():
            raise ApiError(401, "tiket terminal tidak valid atau kedaluwarsa")
        key = self.headers.get("Sec-WebSocket-Key", "")
        if self.headers.get("Upgrade", "").lower() != "websocket" or not key:
            raise ApiError(400, "butuh upgrade WebSocket")
        accept = base64.b64encode(hashlib.sha1(
            (key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()
        ).digest()).decode()
        self.send_response(101, "Switching Protocols")
        self.send_header("Upgrade", "websocket")
        self.send_header("Connection", "Upgrade")
        self.send_header("Sec-WebSocket-Accept", accept)
        self.end_headers()
        self.close_connection = True

        pid, master = pty.fork()
        if pid == 0:
            os.environ["TERM"] = "xterm-256color"
            os.environ["HOME"] = str(Path.home())
            try:
                os.chdir(str(Path.home()))
            except OSError:
                pass
            os.execv("/bin/bash", ["/bin/bash", "-i"])
            os._exit(127)

        def set_winsize(cols, rows):
            try:
                fcntl.ioctl(master, termios.TIOCSWINSZ,
                            struct.pack("HHHH", rows, cols, 0, 0))
            except OSError:
                pass

        set_winsize(80, 24)
        sock = self.connection
        sock.setblocking(False)
        # rfile buffering would hide bytes from select; use raw socket
        # for frames from here on by reading through a small buffer.
        pending = b""

        def recv_frame():
            nonlocal pending
            while len(pending) < 2:
                chunk = sock.recv(65536)
                if not chunk:
                    return None, b""
                pending += chunk
            opcode = pending[0] & 0x0F
            masked = pending[1] & 0x80
            length = pending[1] & 0x7F
            offset = 2
            if length == 126:
                while len(pending) < offset + 2:
                    pending += sock.recv(65536)
                length = struct.unpack(">H", pending[offset:offset + 2])[0]
                offset += 2
            elif length == 127:
                while len(pending) < offset + 8:
                    pending += sock.recv(65536)
                length = struct.unpack(">Q", pending[offset:offset + 8])[0]
                offset += 8
            mask = b""
            if masked:
                while len(pending) < offset + 4:
                    pending += sock.recv(65536)
                mask = pending[offset:offset + 4]
                offset += 4
            while len(pending) < offset + length:
                chunk = sock.recv(65536)
                if not chunk:
                    return None, b""
                pending += chunk
            payload = pending[offset:offset + length]
            pending = pending[offset + length:]
            if masked:
                payload = bytes(b ^ mask[i % 4]
                                for i, b in enumerate(payload))
            return opcode, payload

        try:
            while True:
                ready, _, _ = select.select([master, sock], [], [], 30)
                if master in ready:
                    try:
                        data = os.read(master, 65536)
                    except OSError:
                        break
                    if not data:
                        break
                    self._ws_send(0x1, data.decode("utf-8", errors="replace"))
                if sock in ready:
                    opcode, payload = recv_frame()
                    if opcode is None or opcode == 0x8:
                        break
                    if opcode == 0x9:
                        self._ws_send(0xA, payload)
                        continue
                    if opcode not in (0x1, 0x2):
                        continue
                    try:
                        msg = json.loads(payload.decode("utf-8"))
                    except (ValueError, UnicodeDecodeError):
                        os.write(master, payload)
                        continue
                    if msg.get("type") == "input":
                        os.write(master, str(msg.get("data", "")).encode())
                    elif msg.get("type") == "resize":
                        set_winsize(int(msg.get("cols", 80)),
                                    int(msg.get("rows", 24)))
        except (OSError, BrokenPipeError):
            pass
        finally:
            try:
                os.kill(pid, signal.SIGHUP)
            except OSError:
                pass
            try:
                os.waitpid(pid, 0)
            except OSError:
                pass
            try:
                os.close(master)
            except OSError:
                pass


def main():
    if not ROOT.is_dir():
        sys.exit("MJR_FILES_ROOT tidak ada: %s" % ROOT)
    server = ThreadingHTTPServer((HOST, PORT), Handler)
    print("MJR Files backend: http://%s:%d root=%s" % (HOST, PORT, ROOT))
    server.serve_forever()


if __name__ == "__main__":
    main()
