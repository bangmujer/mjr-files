# Browser Remote (VPS Chromium)

Browser gabungan MJR Files punya dua mode di sheet Browser (tombol
kompas di samping Plan): **Lokal** (WebView di HP) dan **Remote VPS**
(Chromium headless di servermu, dikendalikan app + AI lewat HTTP API
kecil). Dokumen ini untuk sisi server mode Remote: satu file Python
stdlib-only, `backend/browser_server.py`, tanpa dependensi pip. Server
meluncurkan Chromium headless dengan profil persisten dan
mengendalikannya lewat Chrome DevTools Protocol (CDP).

> **Belum ter-deploy = belum jalan.** File ini tidak menginstall apa
> pun sendiri. Kamu yang menjalankan servernya di VPS (langkah di
> bawah), lalu memasukkan URL + tokennya ke app. Green build bukan
> bukti; mode Remote terbukti sesudah tes dari HP ke VPS-mu sendiri.

## Keamanan dulu (baca sebelum deploy)

- API ini mengendalikan browser dengan **profil persisten**: cookie
  login yang tersimpan di profil sama berharganya dengan password.
  Siapa pun yang bisa memanggil API + tahu token = mengendalikan
  browser itu.
- **Jangan pernah mengekspos HTTP polos + token langsung ke
  internet.** Token di HTTP polos bisa disadap di tengah jalan.
  Pilihan aman, urut dari paling sederhana:
  1. **SSH tunnel** (server tetap bind `127.0.0.1`):
     `ssh -L 8792:127.0.0.1:8792 user@vps` — cocok untuk tes dari
     laptop; dari HP pakai app SSH dengan port forwarding, atau
     pilihan 2/3.
  2. **Tailscale / WireGuard**: bind ke IP tailnet/VPN saja
     (`--host 100.x.y.z`), app mengakses lewat VPN yang sama.
  3. **Reverse proxy + TLS** (Caddy/nginx/Cloudflare Tunnel) di depan
     `127.0.0.1:8792`, app mengakses `https://...`. Token tetap wajib
     di atas TLS.
- Port CDP Chromium selalu bind `127.0.0.1` dan tidak pernah perlu
  diekspos. Jangan forward port itu ke mana pun: CDP tanpa auth =
  kendali penuh browser.
- Token: acak panjang (lihat bawah), simpan di file env `chmod 600`,
  jangan commit ke repo, jangan tempel di chat/log.
- **HAR dan script hasil generate mengandung rahasia**: cookie,
  header `Authorization`, dan `postData` (termasuk kredensial yang
  terkirim form) ikut terekam apa adanya. Di app, rahasia hanya masuk
  script Python/PHP sesudah approval-mu dan diredaksi di chat; file HAR /
  script-nya sendiri perlakukan seperti file password, jangan
  dibagikan tanpa redaksi.
- Kolom password/kartu/OTP **ditolak diisi** server (403), sama
  seperti browser lokal. Captcha/OTP/login tetap urusanmu manual.

## Install

Butuh Python 3.9+ dan Chromium (atau Chrome):

```bash
# Debian / Ubuntu (paket chromium; di sebagian rilis Ubuntu namanya
# chromium-browser dan berupa snap — snap di VPS/container sering
# bermasalah, utamakan paket chromium biasa bila tersedia)
sudo apt update
sudo apt install -y python3 chromium || sudo apt install -y python3 chromium-browser

# Fedora
sudo dnf install -y python3 chromium

# Arch
sudo pacman -S python chromium
```

Cek nama binary yang terpasang: `which chromium chromium-browser
google-chrome google-chrome-stable`. Nama/path itu yang diberikan ke
`--chromium`.

## Token

```bash
python3 -c 'import secrets; print(secrets.token_urlsafe(32))'
```

Simpan hasilnya; token yang sama dimasukkan ke app (sheet Browser →
Remote VPS). Server menolak start bila `BROWSER_TOKEN` kosong/pendek
(< 16 karakter).

## Menjalankan

```bash
BROWSER_TOKEN=<token-acak-panjang> \
    python3 backend/browser_server.py --port 8792 --chromium chromium
```

Opsi:

| Opsi | Default | Keterangan |
| --- | --- | --- |
| `--host` | `127.0.0.1` | Alamat bind. Non-loopback mencetak peringatan keras; lihat Keamanan |
| `--port` | `8792` | Port API |
| `--chromium` | `chromium` | Nama/path binary Chromium/Chrome |
| `--profile-dir` | `~/.mjr-files/browser-profile` | Profil persisten (cookie/login awet antar-restart) |
| `--debug-port` | `0` (pilih bebas) | Port CDP di `127.0.0.1` |
| `--no-sandbox` | mati | Teruskan `--no-sandbox` ke Chromium; perlu bila jalan sebagai root/di sebagian container, melemahkan isolasi Chromium — utamakan user biasa tanpa flag ini |

Environment: `BROWSER_TOKEN` (wajib; alias `MJR_BROWSER_TOKEN`),
`BROWSER_NO_SANDBOX=1` setara `--no-sandbox`.

Chromium diluncurkan saat server start; bila binary tidak ketemu,
server tetap jalan dan `GET /health` melaporkan
`chromium_running: false` apa adanya, aksi berikutnya mencoba
meluncurkan lagi.

Tes cepat dari server itu sendiri:

```bash
curl -s -H "X-MJR-Token: <token>" http://127.0.0.1:8792/health
curl -s -H "X-MJR-Token: <token>" -H 'Content-Type: application/json' \
  -d '{"url":"https://example.com"}' http://127.0.0.1:8792/open
```

## systemd (contoh)

File token terpisah, jangan tulis token langsung di unit:

```bash
mkdir -p ~/.config/mjr-files
printf 'BROWSER_TOKEN=%s\n' '<token-acak-panjang>' \
  > ~/.config/mjr-files/browser.env
chmod 600 ~/.config/mjr-files/browser.env
```

`~/.config/systemd/user/mjr-browser.service`:

```ini
[Unit]
Description=MJR Files remote browser (Chromium headless)
After=network.target

[Service]
Type=simple
EnvironmentFile=%h/.config/mjr-files/browser.env
ExecStart=/usr/bin/python3 %h/mjr-files/backend/browser_server.py --port 8792 --chromium chromium
Restart=always
RestartSec=3

[Install]
WantedBy=default.target
```

```bash
systemctl --user daemon-reload
systemctl --user enable --now mjr-browser
loginctl enable-linger "$USER"   # tetap jalan sesudah logout SSH
```

Sesuaikan path `browser_server.py` dan nama binary Chromium. Unit
sistem (`/etc/systemd/system/`, `User=<user-biasa>`,
`WantedBy=multi-user.target`) juga bisa; jangan jalankan sebagai root
kecuali terpaksa (dan sadar `--no-sandbox` mungkin ikut terpaksa).

## Di app

Sheet Browser → segmented **Lokal | Remote VPS** → isi URL server
(mis. `https://browser.example.com` di belakang TLS, atau alamat
tailnet) + token yang sama. AI memakai tool browser yang sama di
kedua mode; langkah-langkah tugas AI tampil dari `GET /task` dan
tombol Stop memanggil `POST /stop`.

## API

Semua endpoint butuh header `X-MJR-Token: <token>` (dibandingkan
constant-time; tanpa/salah token = `401`). Body request/response JSON.
Sukses: `{"ok": true, ...}`. Gagal: `{"ok": false, "error": "..."}`
dengan status jujur (`400` request salah, `401` token, `403` kolom
sensitif / tugas dihentikan, `502` Chromium/CDP bermasalah).
Aksi menerima `tab_id` opsional; tanpa itu tab aktif yang dipakai.
Viewport tetap 1280×800; koordinat `tap`/`click` adalah koordinat
viewport itu.

| Method & path | Body | Hasil |
| --- | --- | --- |
| `GET /health` | — | `version`, `chromium_running`, jumlah `tabs`, `har_recording`, `stopped`, `uptime_seconds` |
| `GET /tabs` | — | `tabs: [{id, title, url, active}]`, `active_tab_id` |
| `POST /open` | `{url, new_tab?}` | Buka URL http/https (atau `about:blank`); `new_tab: true` = tab baru. Memulai tugas AI baru: flag stop + log langkah direset. Hasil `tab: {id, title, url, loaded}` |
| `POST /close` | `{tab_id}` | Tutup tab; hasil daftar tab tersisa |
| `POST /click` | `{text}` atau `{selector}` atau `{x, y}` / `{xy}` | Klik elemen terlihat yang teksnya cocok / selector CSS / koordinat. Hasil `clicked: {x, y}`, `tab` |
| `POST /type` | `{selector, value}` | Isi kolom. Kolom password/kartu/OTP ditolak `403`. Nilai tidak di-log, hasil hanya `length` |
| `POST /scroll` | `{direction: up/down/left/right, amount?}` | Scroll (default 600px); hasil posisi `scroll: {x, y}` |
| `POST /extract` | `{}` | `title`, `url`, `description`, `text` (maks 200rb karakter), `headings`, `links: [{text, href}]` |
| `POST /screenshot` | `{}` | `png_base64` (+ alias `image_base64`/`screenshot_base64`), `viewport: {width, height, devicePixelRatio}`, `width`, `height` |
| `POST /tap` | `{x, y}` | Sentuh/klik di koordinat viewport (untuk tap manual dari screenshot di app) |
| `POST /key` | `{text}` atau `{key: "Enter"}` | Ketik teks ke elemen fokus (ditolak bila fokus kolom sensitif), atau kirim tombol bernama |
| `POST /har/start` | `{}` | Mulai rekam HAR (rekaman lama dibuang) |
| `POST /har/stop` | `{}` | Berhenti rekam; hasil jumlah `entries`. Body respons diambil saat ini juga |
| `GET /har` | — | `har`: dokumen HAR 1.2 (request/response header, `postData`, body, timing), `recording` |
| `POST /stop` | `{}` | Set flag berhenti: aksi berikutnya ditolak `403` sampai `POST /open` memulai tugas baru |
| `GET /task` | — | `stopped`, `started_at`, `steps: [{ts, action, detail, ok}]` log langkah tugas AI saat ini |

Catatan HAR: dibangun dari event CDP Network (termasuk hop redirect
sebagai entri sendiri dan request gagal dengan komentar error). Body
respons diambil lewat `Network.getResponseBody`, dibatasi 512 KB per
respons dan 8 MB total; yang terpotong/tidak tersedia ditandai di
`content.comment`, tidak dikarang. Request yang masih jalan saat
`GET /har` ikut masuk dengan penanda "still in flight".

## Batasan jujur

- Headless Chromium bisa terdeteksi sebagian situs (bot check,
  captcha). Itu bukan bug server; selesaikan manual atau pakai mode
  Lokal. Server tidak menyelesaikan captcha/OTP dan tidak login
  otomatis.
- Satu tugas AI dalam satu waktu (aksi diserialkan); ini browser
  pribadi satu user, bukan layanan multi-tenant.
- Profil persisten berarti sesi login awet — nyaman, sekaligus alasan
  token + jalur aksesnya wajib dijaga seperti password.
- Screenshot/extract/click bergantung halaman selesai render; halaman
  sangat dinamis bisa butuh scroll/tunggu manual lewat aksi berikutnya.
