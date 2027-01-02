# MJR Files

<img src="ios-native/MJRFiles/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png" alt="MJR Files icon" width="96">

**File manager, terminal, panel hosting, dan AI agent untuk server kamu — native iOS, macOS, dan Android, tanpa akun perantara.**

[![Latest release](https://img.shields.io/github/v/release/bangmujer/mjr-files)](https://github.com/bangmujer/mjr-files/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![iOS 17.0 or later](https://img.shields.io/badge/iOS-17.0%2B-black?logo=apple&logoColor=white)
![Android 8.0 or later](https://img.shields.io/badge/Android-8.0%2B-3DDC84?logo=android&logoColor=white)
![macOS 14.0 or later](https://img.shields.io/badge/macOS-14.0%2B-black?logo=apple&logoColor=white)
[![Build](https://github.com/bangmujer/mjr-files/actions/workflows/build.yml/badge.svg)](https://github.com/bangmujer/mjr-files/actions/workflows/build.yml)

MJR Files adalah aplikasi native (SwiftUI di iOS dan macOS native, Kotlin/Compose di Android) untuk mengelola server dari HP atau Mac: browse dan edit file lewat SFTP/SSH atau Backend API, terminal PTY, metrics dan container, panel hosting (cPanel, DirectAdmin, Plesk, FTP, WebDAV, S3, Cloudflare), perpustakaan script multi-server, dan AI Chat agent yang bisa menjalankan perintah di server pilihanmu dengan persetujuan per alat. Semua kredensial tersimpan di perangkat (Keychain iOS/macOS / EncryptedSharedPreferences Android) dan hanya dikirim ke server tujuanmu sendiri.

## Fitur Utama

### File Manager & Server

- Profil satu tempat: **SFTP/SSH** (password atau private key, fingerprint host key TOFU), **Backend API** (pairing sekali pakai kode, token perangkat; di server hanya hash-nya), **VPS**, plus panel hosting di bawah. Setiap profil punya Tes Koneksi.
- Browse folder, cari nama file dan isi teks rekursif, urut nama/ukuran, file tersembunyi on/off, bookmark global antar-akun.
- Edit teks/kode langsung dengan deteksi konflik, cari & ganti, legenda keamanan edit per file/folder (hijau aman, kuning hati-hati, merah jangan edit manual), preview gambar.
- Buat file/folder, rename, hapus, upload/download/bagikan, duplikat, chmod, compress (tar.gz/zip) dan decompress — hasil langsung muncul ter-highlight di folder yang sedang dibuka, tanpa back dulu. Folder read-only (EROFS) fallback ke folder backup writable dan pesannya menyebut path tujuan.
- Private key manager: generate/import kunci, pasang public key ke server.

### Panel Hosting

- **cPanel** (UAPI token): status & kuota, File Manager `public_html`, MySQL, domain/subdomain/redirect, DNS Zone Editor, SSL/AutoSSL, email & forwarder, FTP, cron, backup, PHP, log & statistik, IP blocker, SSH keys.
- **DirectAdmin** (login key): domain/subdomain/pointer/DNS, database, email, kuota, cron, SSL Let's Encrypt, backup, FTP.
- **Plesk** (REST API v2): domain, server, client, service plan, database & email per domain, ekstensi, sertifikat.
- **FTP/FTPS, WebDAV, S3-compatible** (SigV4 path-style: R2, MinIO, B2, AWS): browse, upload, download, edit teks, buat/rename/hapus.
- **Cloudflare** (API token, sejauh izin token): zone, DNS CRUD + proxy/TTL, purge cache, Development Mode, Under Attack, SSL/keamanan/kecepatan, Page/Redirect Rules, WAF custom, IP Access, Rate Limiting, Email Routing, Workers, R2, KV, Analytics, registrar.

### AI Chat

- Provider: **ArxPays** (default), **ChatGPT/OpenAI**, **Gemini**, **Claude** (Messages API native), dan **Custom** OpenAI-compatible. Base URL/model bisa diubah, daftar model dari API provider bila tersedia, API key terpisah per provider dan tidak pernah ditampilkan lagi. Langganan ChatGPT tidak bisa dipakai — perlu API key platform.
- Agent tools dengan persetujuan per alat (sekali / selalu izinkan / batal): `run_script` di server target, `web_search`, `web_fetch` dan `browser_action` (WebView asli ber-JavaScript, tanpa login otomatis; captcha/OTP urusanmu, kolom password/kartu/OTP ditolak diisi), alat panel cPanel/DirectAdmin/Plesk/Cloudflare. Mode Plan hanya menyusun rencana. Stop membatalkan.
- **Browser gabungan Lokal + Remote VPS**: tombol kompas di samping Plan membuka sheet Browser (tab, Open in new tab) dengan segmented Lokal (WebView di HP) | Remote VPS (Chromium headless di servermu lewat `backend/browser_server.py` stdlib-only + token `X-MJR-Token`; kamu deploy sendiri, jangan ekspos HTTP polos tanpa TLS/tunnel — lihat [docs/browser-remote.md](docs/browser-remote.md)). Tool browser AI lengkap di kedua mode (open/click/type/scroll/extract/screenshot/tap/key/stop + log langkah), kolom password/kartu/OTP tetap ditolak diisi. Rekaman **HAR 1.2** bisa diubah jadi script Python (`requests`) atau PHP (cURL) yang bisa dijalankan dan disimpan ke menu Script (PHP grup PHP shell heredoc `php` + file `.php`) (rahasia hanya masuk script sesudah approval, diredaksi di chat). Target **Tanpa Target (Chat Saja)**: chat tanpa VM/server, tool browser/web/simpan jalan, `run_script` jujur tidak tersedia dan tidak dialihkan diam-diam.
- Lampiran file/foto/video/kamera diupload ke `~/workspace/ai-workdir/` di server target; foto dikirim sebagai vision bila model mendukung.
- Markdown penuh (tabel geser, blok kode + Copy, gambar inline zoom/simpan), reasoning sebagai pill "Thinking" terpisah, pesan panjang dilipat "Lihat selengkapnya".
- Bar aksi gaya ChatGPT: salin, like/dislike, speaker TTS bahasa Indonesia, bagikan, titik 3 (reaksi emoji, buat ulang, salin markdown, ekspor .md). Bubble error: **Coba lagi** + **Edit pesan**; pesanmu bisa diedit dan dikirim ulang, jawaban sesudahnya dipotong.
- Token usage per chat dari angka resmi server saja (input/cached/output/total/request); chip composer menampilkan total chat ini, "—" bila provider tidak melaporkan. Tanpa estimasi lokal.
- Skills per chat bisa di-toggle/ditambah, riwayat tersimpan, tema mengikuti sistem.

### Script, Safety Templates & Timpa

- Perpustakaan **Script / Group**: jalankan ke banyak server, log live, preflight path, variabel path (`SRC=`/`ARCHIVE=`/`TARGET=`) dengan isian + Browse VM, sumber Dari VM / Dari Files HP.
- Template **Shell** dan **Python** (heredoc `python3` siap isi); impor `.sh`, `.py` (otomatis dibungkus heredoc, grup Python), dan `.md`.
- Impor `.md` jadi script Timpa dengan **path target otomatis**: komentar `<!-- target: /path/absolut/file.md -->` di awal file langsung dipakai; tanpa komentar, app mencari nama file persis sama di server profile aktif (`/opt/hatch-private`, `~/workspace`, `/opt`; folder copy/backup dikecualikan) — ketemu satu langsung terisi, ketemu banyak muncul pemilih path + ukuran + tanggal, tidak ketemu isi manual. Editor tetap dibuka untuk konfirmasi.
- Impor folder Restore/Timpa utuh; script VM bawaan (terapkan Timpa, restore VM, backup folder, cek kesehatan).
- **Safety Templates** di tab SFTP dan Backend: impor dari Files, cache lokal, Apply/Timpa menulis copy ke `~/workspace/bindmount/` lalu bind-mount menimpa target read-only, dengan diagnostik path + ukuran.

### Terminal, Metrics & Container

- Terminal PTY per server, sesi aktif bisa ditutup dari daftar, quick commands.
- Metrics server (CPU, RAM, disk, uptime) dan container Docker.
- Opening Shell bertahap jelas, bukan spinner membisu.
- **Local Terminal**: di macOS shell lokalnya **zsh native** sebagai user Mac kamu (lihat [docs/macos.md](docs/macos.md)); di iOS mode Native/Alpine dan Root Shell persona tetap khusus iOS.

## Kompatibilitas Platform

| Platform | OS minimum | Distribusi | Status |
| --- | --- | --- | --- |
| iOS / iPadOS | iOS 17.0 | IPA unsigned | Tersedia |
| Android | Android 8.0 (API 26) | APK release | Tersedia |
| macOS (native) | macOS 14.0 | DMG unsigned/ad-hoc, drag ke Applications | Native sejak v0.3.75 (Catalyst di v0.3.74) |
| Backend (opsional) | Python 3, stdlib saja | `backend/server.py` | Tersedia |
| Remote Browser (opsional) | Python 3 stdlib + Chromium di VPS | `backend/browser_server.py` | Tersedia, deploy sendiri |

Build oleh GitHub Actions tiap push ke `main`; rilis berversi dari build hijau.

## Instalasi

Unduh dari [halaman releases](https://github.com/bangmujer/mjr-files/releases):

- **iOS** — `MJR-Files.ipa` (unsigned), pasang dengan **TrollStore** bila mendukung, atau AltStore/Sideloadly/ESign. Bukan App Store, tanpa akun developer berbayar.

  ```bash
  curl -L -o MJR-Files.ipa https://github.com/bangmujer/mjr-files/releases/download/v0.3.75/MJR-Files.ipa
  ```

- **Android** — `MJR-Files.apk`, pasang langsung.

  ```bash
  curl -L -o MJR-Files.apk https://github.com/bangmujer/mjr-files/releases/download/v0.3.75/MJR-Files.apk
  ```

- **macOS** — `MJR-Files-macOS.dmg` (unsigned/ad-hoc, belum dinotarisasi Apple), macOS 14.0 atau lebih baru, universal Intel + Apple Silicon. Buka DMG-nya, seret **MJRFiles.app** ke folder **Applications**, lalu keluarkan (eject) DMG. Peluncuran pertama: klik kanan app di Applications > **Open** > **Open** lagi — jangan dobel-klik dulu, karena Gatekeeper akan memblokir app unsigned yang diunduh dari internet. Kalau tetap diblokir, buka Terminal dan jalankan:

  ```bash
  xattr -dr com.apple.quarantine "/Applications/MJRFiles.app"
  ```

  Perintah itu hanya menghapus flag quarantine hasil unduhan pada app ini; jalankan hanya untuk DMG dari halaman releases resmi repo ini. Panduan lengkap: [docs/macos.md](docs/macos.md).

  ```bash
  curl -L -o MJR-Files-macOS.dmg https://github.com/bangmujer/mjr-files/releases/download/v0.3.75/MJR-Files-macOS.dmg
  ```

Lalu tambah profil pertama: SFTP/SSH, Backend API, atau panel hosting yang kamu punya.

### macOS: paritas fitur

App Mac adalah target macOS native terpisah (sejak v0.3.75 menggantikan Mac Catalyst v0.3.74) dengan navigasi sidebar khusus Mac (konsep A), berbagi inti Swift yang sama dengan iOS, jadi fitur intinya sama: profil SFTP/SSH dan Backend API, file manager, panel hosting (cPanel/DirectAdmin/Plesk/FTP/WebDAV/S3/Cloudflare), Script/Timpa, terminal SSH, Metrics/Container, Forward, AI Chat (termasuk Browser Lokal/Remote VPS dan menu Agent untuk mengendalikan desktop lain), dan Pembaruan dari GitHub. Yang beda jujur:

- **Local Terminal = zsh native** sebagai user Mac kamu, bukan shell sandbox HP. `sudo` bisa kamu ketik sendiri di terminal itu (password diketik manual, tidak disimpan); tidak ada Root Shell persona uid 0 — itu khusus iOS TrollStore/jailbreak.
- **Jaga Background audio senyap khusus iOS.** Di Mac tidak dibutuhkan: macOS tidak men-suspend app seperti iOS, kerja latar berjalan selama app terbuka (tidurnya Mac tetap memutus jaringan).
- Lampiran kamera di AI Chat mengikuti picker kamera/foto macOS yang terbatas; memilih file dari Finder selalu jadi jalur aman.
- App Mac ini **bukan** MJR Agent Desktop: untuk mengendalikan Mac ini dari HP tetap pasang agent di `desktop/`; dari app Mac kamu bisa mengendalikan desktop lain lewat menu Agent seperti dari HP.

Detail install, peluncuran pertama, dan batasnya: [docs/macos.md](docs/macos.md).

### Menjalankan Backend (opsional)

Satu file Python stdlib-only, bind `127.0.0.1:8791`, dimaksudkan di belakang Cloudflare Tunnel. Halaman `/pair` wajib dilindungi Cloudflare Access (One-time PIN); `/api/*` memakai token perangkat.

```bash
MJR_FILES_ROOT=/ \
MJR_FILES_OWNER_EMAIL=email-pemilik@example.com \
python3 backend/server.py
```

Selain operasi file dan bind mount, backend menyediakan `POST /api/exec` untuk shell dari app mode Backend API (Bearer token perangkat; respons teks stdout+stderr diakhiri `[exit N]`, ada timeout + batas output). Detail: [backend/README.md](backend/README.md).

## Build dari Source

Build resmi di GitHub Actions (`.github/workflows/build.yml` + `build-ipa.yml`): APK di Ubuntu (JDK 17, Gradle 8.9), IPA di runner macOS (XcodeGen + `xcodebuild` unsigned), release menerbitkan `MJR-Files.ipa` + `MJR-Files.apk` + `MJR-Files-macOS.dmg` (target macOS native `MJRFilesMac` dari proyek XcodeGen yang sama, dikemas DMG berisi `MJRFiles.app` untuk drag ke Applications).

```bash
# Android
cd android-native && gradle assembleRelease

# iOS (Mac + Xcode + XcodeGen)
cd ios-native && xcodegen generate
xcodebuild -project MJRFiles.xcodeproj -scheme MJRFiles \
  -configuration Release -sdk iphoneos \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
```

## Batasan

- IPA unsigned butuh TrollStore/sideloading; APK manual di luar Play Store; DMG macOS unsigned/ad-hoc belum dinotarisasi, jadi Gatekeeper memblokir peluncuran pertama sampai dibuka lewat klik kanan > Open atau flag quarantine-nya dihapus (lihat [docs/macos.md](docs/macos.md)).
- Root Shell persona dan Jaga Background audio senyap khusus iOS; di macOS Local Terminal adalah zsh user biasa (`sudo` manual) dan keepalive audio tidak dibutuhkan. Picker kamera/foto di macOS terbatas dibanding iOS.
- Fitur panel bergantung API + izin token hosting: sebagian aksi (WordPress/Softaculous cPanel, File Manager DirectAdmin, file domain Plesk, sebagian Analytics/Registrar/R2/KV/Workers Cloudflare) bisa membalas error API/izin asli — app menampilkannya apa adanya.
- FTP eksplisit AUTH TLS belum didukung (implicit FTPS 990 jalan). Biner besar cPanel File Manager lebih cocok FTP/SFTP; objek R2 lewat profil S3.
- AI Chat sebaik provider/model yang dipasang: streaming/tool/vision mengikuti provider, token hanya bila server melaporkan. Browser agent tidak login otomatis, tidak menyelesaikan captcha/OTP.
- Pencarian path `.md` hanya area + kedalaman terbatas di profile shell aktif; di luar itu isi manual. Profile panel non-shell tidak dipakai mencari.
- Backend hanya seaman deployment-mu: jangan expose `server.py` langsung tanpa Cloudflare Access/Tunnel atau setara, karena `/api/exec` menjalankan shell sebagai user backend.
- Green build bukan bukti; fitur terbukti sesudah tes perangkat asli.

## Privasi & Keamanan

- Kredensial + API key di Keychain (iOS/macOS) / EncryptedSharedPreferences (Android), tidak ditampilkan lagi, tidak masuk log.
- Host key SSH di-pin koneksi pertama (TOFU), ditolak bila berubah; pin bisa dihapus di Settings.
- Token Backend API acak per perangkat, server hanya menyimpan hash, request tanpa token sah ditolak.
- Tanpa akun MJR, tanpa telemetri, tanpa perantara: app bicara langsung ke server/provider konfigurasimu. Web tool AI tidak membawa Authorization/cookie akunmu.
- Alat AI yang mengubah sesuatu minta persetujuan per alat, kecuali kamu memilih "selalu izinkan" (bisa dicabut di Chat Settings).

## Dokumentasi

- [CHANGELOG.md](CHANGELOG.md) — catatan tiap versi.
- [FEATURES.md](FEATURES.md) — daftar fitur rinci.
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — desain koneksi.
- [backend/README.md](backend/README.md) — deployment backend.
- [docs/browser-remote.md](docs/browser-remote.md) — browser Remote VPS (install, token, systemd, API).
- [docs/macos.md](docs/macos.md) — app macOS native (install DMG, Gatekeeper, Local Terminal zsh, batas jujur).
- [docs/agent-desktop.md](docs/agent-desktop.md) — MJR Agent Desktop Mac/Windows (Langsung + Relay).

## Struktur Repo

- `ios-native/` — app iOS SwiftUI + target macOS native `MJRFilesMac` (XcodeGen `project.yml`).
- `android-native/` — app Android Kotlin/Compose.
- `backend/` — Backend API Python stdlib-only.
- `.github/workflows/` — CI APK + IPA + rilis berversi.

## Lisensi & Kredit

[MIT](LICENSE) © 2026 Bodhi. Dibangun untuk mengelola VM dan server sendiri dari HP; pakai dan fork dengan risiko masing-masing — terutama fitur yang menjalankan perintah di servermu.


## MJR Agent Desktop (v0.3.73)

AI Chat bisa berkomunikasi dengan terminal Mac/Windows lewat agent
Python stdlib (`desktop/mjr_agent.py`) dengan mode koneksi
**Relay | Langsung | Otomatis** di app. **Langsung** (default ON,
port 8794, HTTP bertoken) bicara langsung ke desktop lewat
LAN/Tailscale — **tanpa VPS**, dan tetap jalan kalau VPS habis
masa/mati. **Relay** (opsional, `backend/agent_relay.py` di VPS)
adalah jalur outbound WebSocket bertoken untuk beda jaringan tanpa
Tailscale; **Otomatis** mencoba Langsung dulu lalu jatuh ke Relay.
Target per device muncul di picker AI Chat (shell zsh/bash di Mac;
PowerShell/cmd/WSL di Windows), output streaming, Stop membunuh
proses remote, approval tetap. Akses file dan shell penuh setingkat
user desktop, tanpa batas folder dan tanpa elevasi root/admin
otomatis. Mode Langsung hanya untuk LAN/Tailscale — jangan
port-forward 8794 ke internet publik tanpa TLS. Panduan:
`docs/agent-desktop.md`.
