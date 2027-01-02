# Fitur MJR Files

## Platform

| Platform | OS minimum | Distribusi | Catatan |
| --- | --- | --- | --- |
| iOS / iPadOS | iOS 17.0 | IPA unsigned (TrollStore/sideload) | Root Shell persona + audio senyap khusus di sini |
| Android | Android 8.0 (API 26) | APK release | Local Terminal Normal/Tertanam/F-Droid |
| macOS (native) | macOS 14.0 | `MJR-Files-macOS.dmg` unsigned/ad-hoc, drag ke Applications | Native sejak v0.3.75 (Catalyst di v0.3.74); sidebar konsep A, Local Terminal zsh native, lihat `docs/macos.md` |

## Jalur koneksi (dipilih saat masuk)

- **Backend API**: pairing kode 6 digit dari halaman `/pair` yang
  dilindungi Cloudflare Access One-time PIN; token perangkat acak
  256-bit, di server hanya hash-nya yang disimpan.
- **SFTP**: host/port/user, password atau private key PEM, folder awal;
  fingerprint host key TOFU (disimpan pertama kali, ditolak bila berubah).

## File manager (sama di kedua jalur)

- Daftar file/folder dengan ikon vektor lingkaran pastel per jenis file
- Navigasi folder, tombol kembali mengikuti hierarki folder
- Cari nama file (API: pencarian di server; SFTP: rekursif terbatas)
- Cari isi teks di semua file secara rekursif (mode Isi teks): hasil
  berisi nama file, nomor baris, cuplikan; API lewat /api/grep,
  SFTP dipindai dari aplikasi dengan batas jumlah file
- Urut berdasarkan nama, tanggal, atau ukuran
- Saklar file tersembunyi (dotfile) on/off lewat tombol mata di app bar
  atau menu, pilihan tersimpan di HP, berlaku di kedua jalur
- Editor teks/kode monospace, termasuk file config tanpa ekstensi
  (sshd_config, passwd, hosts, dan sejenisnya) lewat pengenalan nama
  dan deteksi isi teks, simpan dengan deteksi konflik mtime
- Legenda keamanan edit: titik HIJAU/KUNING/MERAH di tiap file/folder
  (aman diedit / sebaiknya lewat Muse / jangan edit manual), tombol
  perisai membuka penjelasan, banner peringatan di editor
- Cari & ganti teks di editor: hitungan hasil, sebelumnya/berikutnya,
  saklar huruf besar/kecil, ganti satu, ganti semua (replace all)
- Preview gambar dengan zoom
- Buat file, buat folder, ganti nama
- Hapus: API memindah ke folder trash di state dir server; SFTP permanen
  (dengan peringatan di aplikasi)
- Unggah file dari HP, unduh dan bagikan file
- Light/dark mengikuti sistem

## Backend API

- Python stdlib-only, satu file `backend/server.py`
- Root default `/` (seluruh filesystem); bisa dipersempit lewat `MJR_FILES_ROOT`, path di luar root ditolak
- Tulis atomik (file sementara + rename)
- Rate limit percobaan pairing, kode sekali pakai berlaku 5 menit
- Simpan/upload yang ditolak permission mengembalikan pesan jelas;
  file inti Muse yang dilindungi runtime dijelaskan apa adanya dan
  file sementara .mjr-tmp dibersihkan saat gagal
- Endpoint: `/api/health`, `/api/pair`, `/api/list`, `/api/read`,
  `/api/write`, `/api/download`, `/api/upload`, `/api/mkdir`, `/api/grep`,
  `/api/create`, `/api/rename`, `/api/delete`, `/api/search`

## Browser gabungan & AI (v0.3.72)

- Sheet Browser (tombol kompas di samping Plan): Close All / Browser /
  Done, Open in new tab, keadaan kosong "No Browser Tabs", segmented
  **Lokal** (WebView di HP) | **Remote VPS** (Chromium headless di
  server sendiri lewat `backend/browser_server.py`, Python
  stdlib-only, token `X-MJR-Token`, bind 127.0.0.1:8792; deploy
  sendiri, wajib TLS/tunnel/Tailscale bila diakses dari luar —
  `docs/browser-remote.md`)
- Tool browser AI lengkap di kedua mode dengan approval per alat:
  open/close tab, click teks/selector/koordinat, type, scroll,
  extract, screenshot, tap koordinat viewport, key ke elemen fokus,
  stop, log langkah tugas; kolom password/kartu/OTP ditolak diisi,
  captcha/OTP/login manual
- Rekam HAR 1.2 (header, postData, body dibatasi, timing) lalu ubah
  jadi script Python (`requests`) atau PHP (cURL) yang bisa dijalankan, simpan ke menu Script;
  rahasia hanya masuk script sesudah approval dan diredaksi di chat
- Target AI "Tanpa Target (Chat Saja)": tanpa VM/server, tool
  browser/web/simpan jalan, `run_script` tidak tersedia apa adanya

## Belum ada (rencana)

- Upload chunked untuk file sangat besar lewat API
- Multi-profil server tersimpan
- Editor dengan syntax highlighting

- Terminal shell interaktif di aplikasi (Backend API: WebSocket + PTY
  dengan tiket sekali pakai; SFTP: shell SSH), konfirmasi sebelum
  mulai, tombol perintah siap pakai (status service, restore SSH,
  who, w, last, log audit, disk, memori, uptime), tombol Ctrl+C
- UI ala Termius: navy + aksen teal, daftar Hosts dengan status
  terhubung, detail koneksi monospace, mode terang dan gelap
- Multi akun: banyak host Backend API/SFTP dengan nama sendiri,
  tambah/atur/hapus dari daftar Hosts, migrasi otomatis dari akun lama
- Terminal: ketuk area untuk naik/turun keyboard, 25 perintah siap
  pakai, tombol khusus Esc/Tab/Ctrl/panah/Home/End
- Sistem tab: banyak jendela Files/Terminal lintas akun, sesi tetap
  hidup saat berpindah tab
- Bookmark file/folder per akun dengan lompat langsung dari daftar
- UI iOS native terang (Desain B): kartu berkelompok, aksen biru, terminal kartu gelap
- Support VPS: preset akun, dashboard statistik, kelola service systemd + container Docker
- UI gaya NeoServer: hitam, pil bawah Metrics/Terminal/SFTP/Container/More, ring metrik
- Tema Sistem/Terang/Gelap + tab bar kaca Liquid Glass
- Semua menu Setting bisa diklik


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


## macOS (native, v0.3.75)

- Target macOS native terpisah (`MJRFilesMac`, menggantikan Mac
  Catalyst v0.3.74) dengan navigasi sidebar khusus Mac (konsep A),
  berbagi inti Swift yang sama dengan iOS: profil SFTP/SSH + Backend API, file manager,
  panel hosting cPanel/DirectAdmin/Plesk/FTP/WebDAV/S3/Cloudflare,
  Script/Group/Timpa, terminal SSH, Metrics/Container, Forward,
  Private Key, AI Chat, Browser Lokal (WKWebView) + Remote VPS,
  menu Agent (Relay/Langsung/Otomatis ke desktop lain), dan
  Pembaruan dari GitHub — paritas fitur inti dengan iOS.
- Distribusi `MJR-Files-macOS.dmg`: buka DMG, seret
  **MJRFiles.app** ke **Applications**. Unsigned/ad-hoc, belum
  dinotarisasi: peluncuran pertama klik kanan > **Open**, atau
  hapus quarantine dengan
  `xattr -dr com.apple.quarantine "/Applications/MJRFiles.app"`
  bila Gatekeeper tetap memblokir. macOS 14.0+, universal Intel +
  Apple Silicon. Bundle ID sama dengan build Catalyst lama, jadi
  profil/Keychain/pengaturan tersimpan terbawa. Panduan:
  `docs/macos.md`.
- **Local Terminal zsh native** sebagai user Mac (shell login
  bawaan macOS, PATH profil berlaku), bukan shell sandbox dan
  bukan emulasi. `sudo` diketik manual oleh user bila perlu,
  password tidak disimpan.
- **Tool AI Chat paritas iOS**: `run_script`, `web_search`,
  `web_fetch`, `browser_*` lengkap termasuk HAR ke script
  Python/PHP, `save_file`, `save_script`, dan tool panel
  cPanel/DirectAdmin/Plesk/Cloudflare sesuai profil target,
  dengan persetujuan sekali/selalu/batal, mode Plan tanpa
  eksekusi, Tanpa Target tetap web/browser/save, dan
  checkpoint tool terputus. Output `run_script` tampil
  setelah selesai (tidak streaming); target Agent/lokal,
  Multi Agent, dan lampiran AI belum diport ke Mac.
- Batas jujur khusus Mac: **tidak ada Root Shell persona uid 0**
  (itu khusus iOS TrollStore/jailbreak) dan **tidak ada Jaga
  Background audio senyap** (khusus iOS; di Mac tidak dibutuhkan
  karena macOS tidak men-suspend app, kerja latar jalan selama
  app terbuka). Picker kamera/foto macOS terbatas dibanding
  iOS — lampiran file dari Finder adalah jalur aman. App Mac ini
  bukan MJR Agent Desktop; mengendalikan Mac ini dari HP tetap
  lewat agent `desktop/`.
- Update lewat menu **Pembaruan**: cek rilis GitHub, unduh DMG
  versi baru, tutup app, buka DMG dan seret app menimpa yang di
  Applications. Profil, Keychain, dan pengaturan tidak ikut
  tertimpa karena tersimpan di luar bundle app.

- macOS v0.3.76: streaming run_script, target AI Local Mac/Agent, Multi Agent, lampiran gambar/teks/PDF.
