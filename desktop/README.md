# MJR Agent (desktop)

Agent kecil Python 3 stdlib-only yang jalan di Mac/Windows kamu dan
**dial keluar** ke relay di VPS (`backend/agent_relay.py`). Tidak ada
port masuk yang dibuka di desktop. Lewat koneksi itu, app MJR Files
(via HTTP API relay) bisa menjalankan perintah shell dengan output
streaming dan list/baca/tulis file di mana pun yang bisa diakses
user desktop. **Tidak ada batasan folder.**

> **Belum ter-install = belum jalan.** File-file ini tidak menginstall
> apa pun sendiri dan relay tidak ter-deploy otomatis. Urutan pairing
> lengkap (relay di VPS dulu, baru agent, baru app) ada di
> [../docs/agent-desktop.md](../docs/agent-desktop.md).

## Keamanan, blak-blakan

Siapa pun yang pegang **app token** relay bisa menjalankan perintah
shell apa pun sebagai user yang menjalankan agent ini — setara duduk
di depan terminalmu. Operasi file pun akses penuh setingkat user
desktop, tanpa batas folder dan tanpa sandbox; agent sendiri tidak
pernah naik ke root/admin, jadi batasnya hanya izin OS user itu.
Pasang hanya
di mesinmu sendiri, pakai token acak panjang, dan relay harus diakses
lewat TLS (`wss://`/`https://`) atau tunnel privat. Setiap perintah
dan operasi file tercatat di `~/.mjr-agent/audit.log` di desktop.

Dua token, jangan tertukar:

| Token | Dipakai oleh | Dimasukkan ke |
| --- | --- | --- |
| Agent token | agent ini (WebSocket ke relay) | installer/config agent |
| App token | app MJR Files (HTTP API relay) | app di HP |

## Install macOS

Butuh Python 3.9+ (`python3 --version`). Dari folder `desktop/`:

```bash
sh install-macos.sh
```

Installer menyalin agent ke `~/.mjr-agent/`, menanyakan URL relay +
agent token (input token disembunyikan), menulis
`~/.mjr-agent/config.json` (chmod 600), dan memasang LaunchAgent
`com.bangmujer.mjr-agent` (jalan saat login, restart kalau crash).
Log agent: `~/.mjr-agent/agent.log`.

## Install Windows

Butuh Python 3.9+ dari python.org (centang *Add python.exe to PATH*;
stub Microsoft Store tidak dihitung). Dari folder `desktop\` di
PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File install-windows.ps1
```

Installer menyalin agent ke `%USERPROFILE%\.mjr-agent\`, menanyakan
URL relay + agent token, dan mendaftarkan task Task Scheduler
"MJR Agent" (jalan saat logon, restart kalau gagal). Agent jalan di
sesi logon kamu, bukan Windows service — online hanya saat kamu
login, dan perintah jalan dengan hak user normalmu. Itu disengaja.

Shell yang terdeteksi otomatis: `powershell`, `pwsh` (kalau ada),
`cmd`, dan satu entri per distro WSL (`wsl:<Distro>`, dari
`wsl -l -q`). Di Mac: `zsh`, `bash`, `sh` yang terpasang.

## Pairing (ringkas)

1. Relay jalan di VPS dengan dua token (lihat docs) dan terakses via
   `https://`/`wss://` (reverse proxy TLS / Cloudflare Tunnel) atau
   jaringan privat (Tailscale).
2. Jalankan installer di desktop, isi URL relay bentuk
   `wss://host/agent` + **agent token**.
3. Di app MJR Files, tambahkan relay dengan URL `https://host` +
   **app token**. Desktop muncul di daftar Devices kalau online.

Tes tanpa app: `python3 ~/.mjr-agent/mjr_agent.py --check` mencetak
info perangkat + shell terdeteksi (tanpa token).

## Config

`~/.mjr-agent/config.json`
(Windows: `%USERPROFILE%\.mjr-agent\config.json`):

```json
{
  "relay_url": "wss://relay.example.com/agent",
  "token": "<agent token>",
  "name": "MacBook Mujer",
  "device_id": "dev-xxxxxxxxxxxx"
}
```

- Tidak ada pengaturan folder: operasi file dan `cwd` perintah boleh
  path mana pun yang bisa diakses user desktop (path relatif dan
  path kosong dihitung dari folder home; `..` dan symlink diikuti).
  Batas yang tetap ada: list maks 1000 entri, read/write maks 5 MB,
  write atomik, audit log.
- Kunci lama `allowed_roots` di config (atau env `MJR_AGENT_ROOTS`)
  sudah deprecated dan **diabaikan** — tidak membatasi apa pun.
- Override lewat environment: `MJR_AGENT_RELAY`, `MJR_AGENT_TOKEN`,
  `MJR_AGENT_NAME`.
- Token tidak pernah ditulis ke log/audit.

## Uninstall

macOS:

```bash
launchctl bootout gui/$(id -u)/com.bangmujer.mjr-agent
rm ~/Library/LaunchAgents/com.bangmujer.mjr-agent.plist
rm -rf ~/.mjr-agent
```

Windows (PowerShell):

```powershell
Unregister-ScheduledTask -TaskName "MJR Agent" -Confirm:$false
Remove-Item -Recurse -Force "$env:USERPROFILE\.mjr-agent"
```

Mencabut akses tanpa uninstall: ganti agent token di relay (agent
lama langsung tidak bisa connect) atau ganti app token (app lama
langsung ditolak).
