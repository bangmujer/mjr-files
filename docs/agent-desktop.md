# Agent Desktop (Mac/Windows) via Relay

Fitur v0.3.73: AI chat / app MJR Files bisa berkomunikasi dengan
terminal Mac dan Windows kamu. Desktop **tidak membuka port masuk**:
agent kecil di desktop dial keluar (WebSocket) ke relay di VPS, app
berbicara ke relay lewat HTTP API bertoken, relay meneruskan perintah
ke agent dan men-stream output balik untuk di-poll app.

> **Belum ter-deploy = belum jalan.** Dokumen ini tidak menginstall
> apa pun. Kamu yang menjalankan relay di VPS dan installer di
> desktop (langkah di bawah), lalu memasukkan URL + app token ke app.
> Green build bukan bukti; fitur terbukti sesudah tes dari HP ke
> desktopmu sendiri.

## Arsitektur

```text
+-------------------+        outbound WSS         +--------------------+
| Mac / Windows     |  -------------------------> | VPS                |
| desktop/mjr_agent |   hello / heartbeat         | backend/           |
| .py (stdlib only) |   chunk / exit / file_result| agent_relay.py     |
| - shell runner    |  <------------------------- | (stdlib only)      |
| - file ops (full)|   run / kill / file_*       | - device registry  |
| - audit.log lokal |                             | - job + chunk store|
+-------------------+                             +---------+----------+
                                                            ^  |
                                              HTTPS +       |  | JSON
                                              X-MJR-Token   |  v
                                                  +---------+----------+
                                                  | MJR Files app      |
                                                  | (iOS / Android)    |
                                                  | AI chat tools + UI |
                                                  +--------------------+
```

Tiga komponen, tiga file utama, semuanya Python 3.9+ stdlib-only
(tanpa pip) kecuali app:

| Komponen | File | Jalan di |
| --- | --- | --- |
| Agent | `desktop/mjr_agent.py` | Mac / Windows kamu |
| Relay | `backend/agent_relay.py` | VPS (bind `127.0.0.1:8793`) |
| App | iOS/Android MJR Files | HP (HTTP API di bawah) |

Relay dan agent masing-masing membawa implementasi WebSocket RFC 6455
sendiri (pola yang sama dengan `backend/browser_server.py` v0.3.72),
jadi tiap sisi tetap satu file mandiri.

## Keamanan dulu (baca sebelum deploy)

- **App token = kendali terminal.** Siapa pun yang bisa memanggil
  HTTP API relay + tahu app token bisa menjalankan perintah shell
  apa pun sebagai user yang menjalankan agent, di semua desktop yang
  online. Perlakukan app token seperti password SSH.
- **Pairing utama satu token** (sesuai teks di app): token hasil
  Generate di app dipasang sebagai `MJR_RELAY_TOKEN` di relay dan
  `MJR_AGENT_TOKEN` di desktop — token yang sama di HP, relay, dan
  agent. Relay mencetak peringatan mode satu token saat start.
- **Hardening opsional dua token terpisah**:
  `MJR_RELAY_APP_TOKEN` untuk app (token ini yang diisi di HP),
  `MJR_RELAY_AGENT_TOKEN` untuk agent (token ini yang dipasang di
  desktop). Bocor satu tidak memberi peran satunya: app token tidak
  bisa menyamar jadi desktop, agent token tidak bisa memanggil API.
- **Tidak ada batasan folder, tidak ada sandbox.** Operasi file
  list/read/write dan perintah shell sama-sama punya akses penuh
  setingkat user yang menjalankan agent: path mana pun yang bisa
  diakses user itu boleh, termasuk traversal `..` dan symlink.
  Agent sendiri tidak pernah naik ke root/admin; batasnya hanya
  izin OS user tersebut.
- **Jangan ekspos HTTP/WS polos + token ke internet.** Token dan
  output perintah akan melintas sebagai teks polos. Urutan pilihan
  aman:
  1. **Reverse proxy TLS** (Caddy/nginx) atau **Cloudflare Tunnel**
     di depan `127.0.0.1:8793`; app pakai `https://`, agent pakai
     `wss://` (upgrade WebSocket harus diteruskan proxy, contoh di
     bawah).
  2. **Tailscale / WireGuard**: bind relay ke IP tailnet/VPN saja
     (`--host 100.x.y.z`), app dan desktop di jaringan yang sama.
     Di dalam tunnel terenkripsi, `ws://`/`http://` bisa diterima.
  3. **SSH tunnel** untuk tes sesaat dari laptop:
     `ssh -L 8793:127.0.0.1:8793 user@vps`.
- Agent hanya menerima perintah dari relay yang ia dial sendiri;
  tidak ada listener di desktop sama sekali.
- Token dibandingkan constant-time, tidak pernah ditulis ke log
  relay/agent/audit. Perintah yang dijalankan tercatat di audit log
  lokal desktop (`~/.mjr-agent/audit.log`, JSON lines, terpotong
  2000 karakter, rotasi 5 MB) — itu catatan pemilik desktop.
- Mencabut akses: ganti token terkait di relay lalu restart relay.
  Agent/app dengan token lama langsung ditolak (401).

## Protokol

### HTTP API (app -> relay)

Semua endpoint wajib header `X-MJR-Token: <app token>`
(`Authorization: Bearer <token>` juga diterima). Respons JSON selalu
berisi `ok: true/false`; gagal berisi `error` dan status HTTP yang
masuk akal (401 token salah, 404 device/job tidak ada, 409 device
offline, 403 operasi file ditolak agent, 502/504 agent tak menjawab).
Endpoint persis ini yang dipakai app iOS/Android:

| Method + path | Body / query | Respons (selain `ok`) |
| --- | --- | --- |
| `GET /devices` | — | `devices: [{id, name, os, os_version, arch, shells: [{id, label}], agent_version, online, last_seen}]` |
| `POST /devices/{id}/run` | `{shell, command, timeout}` (`shell` kosong = shell pertama; `cwd` opsional, path mana pun yang bisa diakses user desktop; kosong/relatif = dari folder home) | `{job_id, device_id, status: "running"}` |
| `GET /jobs/{id}/chunks?after=N` | `after` = jumlah chunk yang sudah diterima; `wait` opsional 0–10 detik long-poll | `{job_id, device_id, status, chunks: [{seq, stream, text}], next_after, done, exit_code, killed, timed_out, truncated, error}` |
| `POST /jobs/{id}/kill` | — | `{job_id, killed, done, exit_code?}` |
| `GET /devices/{id}/files?path=` | `path` kosong = folder home; relatif = dari home; absolut = path mana pun yang bisa diakses user desktop | `{device_id, path, entries: [{name, path, is_dir, size, modified}], truncated}` |
| `GET /devices/{id}/file?path=` | — | `{device_id, path, size, content_base64}` |
| `POST /devices/{id}/file` | `{path, content_base64}` | `{device_id, path, size}` |

Semantik polling chunk: chunk disimpan relay urut kedatangan, `seq`
adalah indeks 1-based di job itu. App mulai `after=0`, lalu memakai
`next_after` dari respons sebagai `after` berikutnya sampai
`done: true`; tidak ada chunk yang terlewat/terduplikasi. Output
tersimpan dibatasi 4 MB per job — lewat itu satu penanda truncasi
ditambahkan dan output berikutnya dibuang (perintah tetap jalan,
`truncated: true`). Job selesai disimpan maks 1 jam / 100 job.

Shell id yang dikenal agent: Mac `zsh`/`bash`/`sh`; Windows
`powershell`/`pwsh`/`cmd`/`wsl:<Distro>` (mis. `wsl:Ubuntu`). Daftar
persis per perangkat ada di field `shells` dari `GET /devices`;
shell yang tidak ada menghasilkan chunk stderr + `exit_code 127`.
`timeout` detik, di-clamp 1–3600, default 120; lewat timeout proses
dibunuh dan `timed_out: true`.

Batas operasi file (ditegakkan agent): tidak ada batasan folder —
path absolut/relatif (relatif dari home), traversal `..`, dan
symlink semuanya diikuti sebagaimana user desktop sendiri; yang
membatasi hanya izin OS user itu. Tetap berlaku: list maks 1000
entri, read/write maks 5 MB, write atomik (temp file + replace di
folder yang sama), audit log lokal.

### WebSocket (agent <-> relay)

Agent connect ke `ws(s)://host/agent` dengan header
`X-MJR-Token: <agent token>` pada upgrade; token salah = 401 sebelum
upgrade. Semua pesan JSON teks, field `type` menentukan jenis:

Agent -> relay:

| `type` | Field | Keterangan |
| --- | --- | --- |
| `hello` | `device_id, name, os, os_version, arch, shells, agent_version` | Wajib pesan pertama (maks 15 dtk); mendaftarkan perangkat. Connect ulang device_id sama menggantikan koneksi lama. |
| `heartbeat` | `ts` | Tiap 20 dtk; relay menandai offline bila >75 dtk senyap atau socket putus. |
| `chunk` | `job_id, seq, stream (stdout\|stderr), text` | Potongan output; `seq` per job dari agent, relay menomori ulang urut simpan. |
| `exit` | `job_id, exit_code, killed, timed_out` | Job selesai. |
| `file_result` | `request_id, path, entries?/size?/content_base64?/truncated?` | Jawaban operasi file. |
| `pong` | `ts` | Jawaban `ping` level aplikasi. |
| `error` | `request_id?/job_id?, error` | Operasi file ditolak / job gagal di agent. |

Relay -> agent:

| `type` | Field | Keterangan |
| --- | --- | --- |
| `hello_ack` | `device_id, relay_version` | Hello diterima. |
| `run` | `job_id, shell, command, timeout, cwd?` | Jalankan perintah, stream chunk, akhiri `exit`. |
| `kill` | `job_id` | Bunuh pohon proses job itu. |
| `file_list` / `file_read` / `file_write` | `request_id, path, content_base64?` | Operasi file; jawab `file_result`/`error` dengan `request_id` sama. |
| `ping` | — | Agent jawab `pong`. |
| `error` | `error` | Hello rusak dsb.; agent mencatatnya. |

Ping/pong frame WebSocket (RFC 6455) juga ditangani kedua sisi.
Frame >16 MB ditolak dan koneksi diputus. Agent reconnect otomatis
dengan exponential backoff + jitter (maks ~60 dtk) selamanya;
heartbeat dan `hello` diulang tiap connect, daftar shell dideteksi
ulang (distro WSL/pwsh yang baru muncul ikut terdaftar).

## Install relay di VPS

Butuh Python 3.9+ saja:

```bash
mkdir -p ~/mjr-relay
cp backend/agent_relay.py ~/mjr-relay/
python3 -c 'import secrets; print(secrets.token_urlsafe(32))'  # app token
python3 -c 'import secrets; print(secrets.token_urlsafe(32))'  # agent token
```

Simpan token di file env `chmod 600`, jangan di unit/chat/log:

```bash
mkdir -p ~/.config/mjr-files
cat > ~/.config/mjr-files/relay.env <<'EOF'
MJR_RELAY_APP_TOKEN=<app-token>
MJR_RELAY_AGENT_TOKEN=<agent-token>
EOF
chmod 600 ~/.config/mjr-files/relay.env
set -a; . ~/.config/mjr-files/relay.env; set +a
python3 ~/mjr-relay/agent_relay.py            # 127.0.0.1:8793
```

Opsi/env relay:

| Opsi / env | Default | Keterangan |
| --- | --- | --- |
| `--host` / `MJR_RELAY_HOST` | `127.0.0.1` | Non-loopback mencetak peringatan keras |
| `--port` / `MJR_RELAY_PORT` | `8793` | Port API + WS `/agent` (satu port) |
| `MJR_RELAY_APP_TOKEN` | wajib* | Token HTTP API app |
| `MJR_RELAY_AGENT_TOKEN` | wajib* | Token WebSocket agent |
| `MJR_RELAY_TOKEN` | — | *Fallback satu token untuk kedua peran |

Relay menolak start bila token kosong/<16 karakter. State relay
murni di memori: restart mengosongkan registry/job/chunk; agent
connect ulang sendiri <1 menit, job yang sedang jalan saat restart
dianggap hilang (app akan dapat 404 saat polling — jujur, bukan
sukses palsu).

### systemd (contoh)

```ini
# ~/.config/systemd/user/mjr-relay.service
[Unit]
Description=MJR Files agent relay
After=network.target

[Service]
EnvironmentFile=%h/.config/mjr-files/relay.env
ExecStart=/usr/bin/python3 %h/mjr-relay/agent_relay.py
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
```

```bash
systemctl --user daemon-reload
systemctl --user enable --now mjr-relay
loginctl enable-linger "$USER"   # tetap jalan tanpa sesi login
```

### TLS reverse proxy / tunnel

Caddy (otomatis HTTPS + upgrade WebSocket diteruskan):

```caddyfile
relay.example.com {
    reverse_proxy 127.0.0.1:8793
}
```

nginx:

```nginx
server {
    listen 443 ssl;
    server_name relay.example.com;
    # ssl_certificate ...; ssl_certificate_key ...;
    location / {
        proxy_pass http://127.0.0.1:8793;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_read_timeout 3600s;   # WebSocket agent berumur panjang
    }
}
```

Cloudflare Tunnel: arahkan hostname publik ke
`http://127.0.0.1:8793` (ingress biasa; upgrade WebSocket didukung).
Jangan tambahkan Cloudflare Access di hostname ini kecuali app/agent
memang mengirim header Access — auth di sini adalah `X-MJR-Token`.
Apa pun proxynya: timeout baca harus panjang, koneksi agent memang
berumur jam/hari, dan heartbeat 20 dtk menjaga proxy tidak memutus
koneksi idle.

Sesudah TLS jalan: app memakai `https://relay.example.com`, agent
memakai `wss://relay.example.com/agent`.

## Install agent di desktop

Mac dan Windows: lihat [../desktop/README.md](../desktop/README.md).
Ringkasnya `sh desktop/install-macos.sh` (LaunchAgent saat login)
atau `powershell -ExecutionPolicy Bypass -File
desktop\install-windows.ps1` (Task Scheduler saat logon). Installer
menanyakan URL relay (`wss://host/agent`) + **agent token**, menulis
config `~/.mjr-agent/config.json` (Windows
`%USERPROFILE%\.mjr-agent\config.json`):

```json
{
  "relay_url": "wss://relay.example.com/agent",
  "token": "<agent token>",
  "name": "MacBook Mujer",
  "device_id": "dev-xxxxxxxxxxxx"
}
```

Tidak ada pengaturan folder yang ditanyakan installer/`--init`:
aksesnya penuh setingkat user desktop. Kunci lama `allowed_roots`
di config (atau env `MJR_AGENT_ROOTS`) deprecated dan diabaikan,
tidak membatasi apa pun.
Override environment: `MJR_AGENT_RELAY`, `MJR_AGENT_TOKEN`,
`MJR_AGENT_NAME`.
`python3 mjr_agent.py --check` mencetak info perangkat + shell tanpa
token; `--init` menulis config dari `--relay/--name` +
`MJR_AGENT_TOKEN` di environment (token tidak masuk shell history).

Deteksi shell: Mac `zsh`/`bash`/`sh` yang ada di PATH (dijalankan
sebagai login shell `-lc` untuk zsh/bash agar PATH profil berlaku);
Windows `powershell`/`pwsh`/`cmd` + distro WSL dari `wsl -l -q`
(id `wsl:<Distro>`, dijalankan `wsl -d <Distro> -- bash -lc ...`).

## Pairing langkah demi langkah

1. Jalankan relay di VPS dengan dua token; pasang TLS/tunnel.
2. Tes relay dari VPS sendiri:
   `curl -s -H "X-MJR-Token: <app-token>" http://127.0.0.1:8793/devices`
   harus membalas `{"ok": true, "devices": []}`.
3. Install agent di desktop, isi `wss://host/agent` + agent token.
4. Ulangi curl di atas: desktop muncul, `online: true`, shell
   terdaftar. (Token di curl masuk shell history VPS — pakai file
   env/`read -s` kalau peduli, atau hapus history sesudahnya.)
5. Di app MJR Files tambahkan relay: URL `https://host` + app token.
   Pilih perangkat, jalankan perintah tes (`echo halo` /
   `whoami`), lihat output streaming dan exit code.
6. Tes file: list folder home, baca file kecil, tulis file tes,
   lalu list path di luar home (mis. `/tmp` atau `D:\`) untuk
   membuktikan tidak ada batas folder; cek
   `~/.mjr-agent/audit.log` di desktop mencatat semuanya.
7. Tes negatif: app token salah = 401; path yang memang tidak
   bisa diakses user desktop membalas error izin OS apa adanya;
   matikan agent = perangkat `offline` dan run membalas 409.

## Batas jujur

- **Bukan terminal interaktif.** stdin perintah ditutup
  (`DEVNULL`); program yang menunggu input (prompt password, REPL,
  editor, `ssh` interaktif) akan gagal/hang sampai timeout. Tidak
  ada PTY, jadi output program yang mendeteksi TTY bisa berbeda
  (warna/progress bar biasanya mati; `TERM=dumb` disetel).
- **Satu perintah = satu proses shell baru.** `cd`/variabel
  environment tidak awet antar-`run`; gabungkan dalam satu perintah
  (`cd proyek && make`) atau pakai `cwd`.
- Kill: POSIX membunuh process group (SIGTERM, SIGKILL sesudah
  timeout); Windows `taskkill /T /F` menelusuri pohon proses —
  bukan Job Object, cucu proses yang sudah reparent bisa lolos.
- Output disimpan relay maks 4 MB/job (lihat truncasi di atas);
  file read/write maks 5 MB — ini untuk file config/script, bukan
  transfer file besar (itu tugas fitur file MJR Files yang lain).
- Relay satu proses, state di memori, tanpa database/HA. Cukup untuk
  pemakaian pribadi satu user; bukan layanan multi-tenant.
- Agent Windows jalan di sesi logon user (Task Scheduler), bukan
  service: logout = offline. Mac LaunchAgent sama: per-user, saat
  login. Keduanya disengaja agar perintah berjalan dengan hak user
  normal, bukan root/SYSTEM.
- Enkripsi ujung-ke-ujung tidak ada di luar TLS ke relay: relay
  melihat perintah dan output apa adanya. Relay harus mesinmu
  sendiri.
