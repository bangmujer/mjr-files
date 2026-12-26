# Backend MJR Files

Satu file Python stdlib-only: `server.py`. Tidak ada dependensi pip.

Selain itu ada `browser_server.py` (juga stdlib-only) untuk mode
**Remote VPS** pada browser gabungan: Chromium headless di servermu,
dikendalikan app/AI lewat HTTP API bertoken `X-MJR-Token`, bind
`127.0.0.1:8792` default. Itu layanan terpisah dari `server.py` dan
tidak ter-deploy otomatis — install, token, systemd, peringatan
TLS/tunnel, dan tabel API lengkapnya di
[../docs/browser-remote.md](../docs/browser-remote.md).

## Konfigurasi (environment)

| Variabel | Default | Keterangan |
| --- | --- | --- |
| `MJR_FILES_ROOT` | `/` | Folder yang diekspos; default seluruh filesystem, bisa dipersempit |
| `MJR_FILES_HOST` | `127.0.0.1` | Alamat bind |
| `MJR_FILES_PORT` | `8791` | Port bind |
| `MJR_FILES_STATE` | `~/.mjr-files` | Folder token perangkat (hash saja) |
| `MJR_FILES_REQUIRE_ACCESS` | `1` | Wajibkan header email Cloudflare Access di `/pair` |
| `MJR_FILES_OWNER_EMAIL` | kosong | Bila diisi, `/pair` hanya untuk email ini |

## Deployment yang dimaksud

1. Jalankan backend di server (systemd user service, contoh di
   `mjr-files-backend.service`).
2. Ekspos lewat Cloudflare Tunnel, misalnya
   `files.example.com -> http://127.0.0.1:8791`.
3. Lindungi **hanya path `/pair`** dengan Cloudflare Access
   (One-time PIN, email pemilik). Endpoint `/api/*` memakai token
   perangkat dan tidak boleh kena Access, karena app tidak punya
   cookie Access.
4. Di app, pilih Backend API, buka `https://files.example.com/pair`
   di browser, masukkan kode yang tampil.

## Mencabut perangkat

Hapus entri perangkat dari `~/.mjr-files/devices.json`, tokennya
langsung tidak berlaku.

## Pengembangan lokal

```bash
MJR_FILES_ROOT=/tmp/contoh MJR_FILES_REQUIRE_ACCESS=0 python3 server.py
```

`MJR_FILES_REQUIRE_ACCESS=0` hanya untuk lokal; jangan dipakai di
server yang terekspos.


## agent_relay.py (v0.3.73, opsional)

Relay MJR Agent Desktop untuk mode **Relay**: WebSocket untuk agent
Mac/Windows + HTTP API untuk app, token `X-MJR-Token`, bind loopback
default `127.0.0.1:8793`. Relay/VPS ini **opsional** — mode
**Langsung** (default ON di agent, port 8794) menghubungkan app
langsung ke desktop lewat LAN/Tailscale tanpa VPS dan tetap jalan
kalau VPS habis masa; di app modenya **Relay | Langsung | Otomatis**.
Deploy + pairing: `docs/agent-desktop.md`.
