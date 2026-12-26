# MJR Agent (desktop)

Agent kecil Python 3 stdlib-only yang jalan di Mac/Windows kamu dengan
dua mode yang bisa jalan sendiri-sendiri atau barengan:

- **Langsung (direct, default ON, tanpa VPS)** — agent membuka server
  HTTP bertoken di desktop ini, default port **8794**. App MJR Files
  bicara langsung ke `http://<IP-LAN-atau-Tailscale>:8794`. Mode ini
  tidak butuh relay/VPS sama sekali dan **tetap jalan kalau VPS-mu
  habis masa / mati**.
- **Relay (opsional)** — agent **dial keluar** (WebSocket) ke relay di
  VPS (`backend/agent_relay.py`); tidak ada port masuk yang dibuka
  untuk mode ini. Berguna kalau HP dan desktop tidak satu jaringan
  dan tidak pakai Tailscale.

Di app, mode koneksinya **Relay | Langsung | Otomatis** (Otomatis =
coba Langsung dulu, jatuh ke Relay kalau direct tidak terjangkau).
Lewat kedua mode itu app bisa menjalankan perintah shell dengan
output streaming dan list/baca/tulis file di mana pun yang bisa
diakses user desktop. **Tidak ada batasan folder.**

> **Belum ter-install = belum jalan.** File-file ini tidak menginstall
> apa pun sendiri dan relay tidak ter-deploy otomatis. Panduan
> lengkap ada di [../docs/agent-desktop.md](../docs/agent-desktop.md).

## Keamanan, blak-blakan

Siapa pun yang pegang **token** bisa menjalankan perintah shell apa
pun sebagai user yang menjalankan agent ini — setara duduk di depan
terminalmu. Operasi file pun akses penuh setingkat user desktop,
tanpa batas folder dan tanpa sandbox; agent sendiri tidak pernah
naik ke root/admin, jadi batasnya hanya izin OS user itu. Pasang
hanya di mesinmu sendiri dan pakai token acak panjang. Setiap
perintah dan operasi file tercatat di `~/.mjr-agent/audit.log`.

Khusus mode Langsung: servernya **HTTP polos + token**. Pakai hanya
di **LAN atau Tailscale**. **Jangan pernah port-forward 8794 ke
internet publik tanpa TLS di depannya** — token dan output perintah
akan melintas sebagai teks polos dan siapa pun di internet bisa
mencoba menebak tokennya. Token wajib di semua endpoint (termasuk
`/health`), dibandingkan constant-time, dan tidak pernah ditulis ke
log/audit.

Token yang dipakai:

| Mode | Token di app | Token di desktop/relay |
| --- | --- | --- |
| Langsung | token yang sama dengan config agent | `token` di config agent |
| Relay (satu token, pairing utama) | token yang sama di mana-mana | `MJR_RELAY_TOKEN` + config agent |
| Relay (dua token, hardening) | app token | agent token di config agent |

## Install macOS

Butuh Python 3.9+ (`python3 --version`). Dari folder `desktop/`:

```bash
sh install-macos.sh
```

Installer menyalin agent ke `~/.mjr-agent/`, menanyakan URL relay
(**boleh dikosongkan = mode Langsung saja, tanpa VPS**) + token
(input token disembunyikan), menulis `~/.mjr-agent/config.json`
(chmod 600, direct mode ON port 8794), dan memasang LaunchAgent
`com.bangmujer.mjr-agent` (jalan saat login, restart kalau crash).
Log agent: `~/.mjr-agent/agent.log` — saat start, log mencetak URL
yang bisa dijangkau (localhost, IP LAN, dan IP Tailscale 100.x kalau
ada).

**Firewall macOS:** kalau muncul prompt, **izinkan koneksi masuk**
untuk python3/agent di jaringan privat (System Settings > Network >
Firewall > Options). Tanpa itu HP tidak bisa menjangkau port 8794.

## Install Windows

Butuh Python 3.9+ dari python.org (centang *Add python.exe to PATH*;
stub Microsoft Store tidak dihitung). Dari folder `desktop\` di
PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File install-windows.ps1
```

Installer menyalin agent ke `%USERPROFILE%\.mjr-agent\`, menanyakan
URL relay (boleh dikosongkan = Langsung saja) + token, dan
mendaftarkan task Task Scheduler "MJR Agent" (jalan saat logon,
restart kalau gagal). Agent jalan di sesi logon kamu, bukan Windows
service — online hanya saat kamu login, dan perintah jalan dengan
hak user normalmu. Itu disengaja.

**Firewall Windows:** kalau muncul prompt, **izinkan `python.exe`
hanya di jaringan Private** (hilangkan centang Public). Kalau prompt
terlewat: Windows Security > Firewall & network protection > Allow an
app through firewall > python.exe > Private.

Shell yang terdeteksi otomatis: `powershell`, `pwsh` (kalau ada),
`cmd`, dan satu entri per distro WSL (`wsl:<Distro>`, dari
`wsl -l -q`). Di Mac: `zsh`, `bash`, `sh` yang terpasang.

## Pairing

### Langsung saja (tanpa VPS) — jalur paling sederhana

1. Jalankan installer di desktop, **kosongkan URL relay**, isi token
   acak panjang (atau generate dari app lalu tempel di sini).
2. Izinkan firewall seperti di atas (privat saja).
3. Di app MJR Files pilih mode **Langsung** (atau **Otomatis**),
   isi `http://<IP-LAN-desktop>:8794` + token yang sama. Desktop
   muncul sebagai device. IP LAN bisa dilihat di log agent
   (`~/.mjr-agent/agent.log`) atau pengaturan jaringan desktop.
4. Untuk akses dari luar rumah: pasang **Tailscale** di desktop +
   HP, lalu pakai alamat `http://100.x.y.z:8794` dari Tailscale.
   Tetap tanpa VPS dan tanpa port-forward.

### Relay (opsional, lewat VPS)

1. Relay jalan di VPS dengan token dan terakses via
   `https://`/`wss://` (reverse proxy TLS / Cloudflare Tunnel) atau
   jaringan privat (Tailscale). Lihat docs.
2. Jalankan installer di desktop, isi URL relay bentuk
   `wss://host/agent` + token agent. Direct mode tetap ON di
   sampingnya kecuali kamu mematikannya di config.
3. Di app pilih mode **Relay** (atau **Otomatis**), tambahkan relay
   dengan URL `https://host` + app token.

Tes tanpa app: `python3 ~/.mjr-agent/mjr_agent.py --check` mencetak
info perangkat, shell terdeteksi, dan URL direct (tanpa token).
Tes direct dari desktop sendiri:
`curl -H "X-MJR-Token: <token>" http://127.0.0.1:8794/device`
(token di curl masuk shell history — pakai `read -s` kalau peduli).

## Config

`~/.mjr-agent/config.json`
(Windows: `%USERPROFILE%\.mjr-agent\config.json`):

```json
{
  "relay_url": "wss://relay.example.com/agent",
  "token": "<token>",
  "name": "MacBook Mujer",
  "device_id": "dev-xxxxxxxxxxxx",
  "direct_enabled": true,
  "direct_port": 8794,
  "direct_host": "0.0.0.0"
}
```

- `relay_url` **opsional**: hapus/kosongkan untuk direct-only; agent
  tidak akan dial keluar dan tidak error karenanya.
- `direct_enabled` default `true` (juga untuk config lama yang belum
  punya kunci ini), `direct_port` default `8794`, `direct_host`
  default `0.0.0.0` (semua interface). Persempit `direct_host` ke IP
  LAN/Tailscale tertentu kalau mau bind lebih sempit.
- Tidak ada pengaturan folder: operasi file dan `cwd` perintah boleh
  path mana pun yang bisa diakses user desktop (path relatif dan
  path kosong dihitung dari folder home; `..` dan symlink diikuti).
  Batas yang tetap ada: list maks 1000 entri, read/write maks 5 MB,
  output tersimpan maks 4 MB per job, write atomik, audit log.
- Kunci lama `allowed_roots` di config (atau env `MJR_AGENT_ROOTS`)
  sudah deprecated dan **diabaikan** — tidak membatasi apa pun.
- Override lewat environment: `MJR_AGENT_RELAY`, `MJR_AGENT_TOKEN`,
  `MJR_AGENT_NAME`, `MJR_AGENT_DIRECT` (`1`/`0`),
  `MJR_AGENT_DIRECT_PORT`, `MJR_AGENT_DIRECT_HOST`.
  Flag CLI: `--direct` / `--no-direct`, `--direct-port`,
  `--direct-host`, `--relay ""` (direct-only).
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

Mencabut akses tanpa uninstall: ganti `token` di config agent lalu
restart agent (app dengan token lama langsung ditolak 401 di mode
Langsung); untuk relay, ganti juga token di relay.
