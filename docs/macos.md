# MJR Files di macOS (native)

Sejak v0.3.75 MJR Files jalan sebagai app **macOS native** —
target macOS terpisah (`MJRFilesMac`) dengan navigasi sidebar
khusus Mac (konsep A), menggantikan build Mac Catalyst v0.3.74.
Bukan app Electron/web, dan bukan app iPad yang dijalankan di Mac.
Fitur intinya paritas
dengan iOS: profil SFTP/SSH dan Backend API, file manager, panel
hosting, Script/Timpa, terminal SSH, Metrics/Container, Forward,
AI Chat, dan menu Agent. Yang beda disebut jujur di
[Batas jujur](#batas-jujur) di bawah.

> **Bukan MJR Agent Desktop.** App Mac ini adalah MJR Files itu
> sendiri di Mac kamu. Untuk mengendalikan Mac ini dari HP tetap
> pasang agent Python di `desktop/` (lihat
> [agent-desktop.md](agent-desktop.md)). Sebaliknya, dari app Mac
> ini menu **Agent** bisa mengendalikan desktop lain (Mac/Windows)
> persis seperti dari HP.

## Syarat

- macOS **14.0** atau lebih baru.
- Universal **Intel + Apple Silicon** — satu DMG yang sama untuk
  keduanya.
- Tanpa akun MJR dan tanpa akun developer Apple: app-nya
  **unsigned/ad-hoc, belum dinotarisasi**, sama seperti IPA iOS
  yang unsigned. Konsekuensinya Gatekeeper, dijelaskan di bawah.

## Install dari DMG

1. Unduh **`MJR-Files-macOS.dmg`** dari
   [halaman releases](https://github.com/bangmujer/mjr-files/releases)
   (atau `curl`):

   ```bash
   curl -L -o MJR-Files-macOS.dmg https://github.com/bangmujer/mjr-files/releases/download/v0.3.75/MJR-Files-macOS.dmg
   ```

2. Buka file DMG-nya (dobel-klik di Finder).
3. Seret **MJRFiles.app** ke folder **Applications** di jendela
   DMG itu.
4. Keluarkan (eject) DMG, lalu hapus file `.dmg`-nya bila mau —
   app yang jalan adalah salinan di Applications, bukan yang di
   dalam DMG. Jangan menjalankan app langsung dari dalam DMG.

Sudah pernah pasang build Catalyst v0.3.74? Seret app native ini
menimpa yang lama di Applications seperti update biasa: bundle ID
sama persis (`com.bangmujer.mjrFiles`), jadi profil, Keychain, dan
pengaturan yang tersimpan terbawa.

## Peluncuran pertama (Gatekeeper)

Karena app belum dinotarisasi dan diunduh dari internet, macOS
menandai file-nya dengan flag quarantine dan Gatekeeper akan
memblokir dobel-klik pertama ("tidak bisa dibuka karena
pengembangnya tidak terverifikasi" atau sejenisnya). Itu perilaku
normal untuk app unsigned, bukan tanda file rusak. Dua cara resmi
melewatinya, pilih satu:

**Cara 1 — klik kanan Open (disarankan):**

1. Di Finder buka folder **Applications**.
2. **Klik kanan** (atau Control-klik) **MJRFiles.app** > **Open**.
3. Di dialog peringatan klik **Open** lagi.

Sesudah sekali dibuka dengan cara ini, peluncuran berikutnya
dobel-klik biasa. Di sebagian versi macOS tombolnya muncul di
**System Settings > Privacy & Security** sebagai **Open Anyway**
sesudah percobaan buka pertama yang diblokir.

**Cara 2 — hapus flag quarantine lewat Terminal:**

Kalau cara 1 tetap diblokir, buka Terminal dan jalankan:

```bash
xattr -dr com.apple.quarantine "/Applications/MJRFiles.app"
```

Perintah itu hanya menghapus atribut quarantine hasil unduhan pada
app ini, tidak mengubah izin apa pun yang lain. Jalankan hanya
untuk DMG yang kamu unduh sendiri dari halaman releases resmi
`bangmujer/mjr-files` — untuk file dari sumber lain, peringatan
Gatekeeper memang seharusnya didengarkan.

## Sesudah terbuka pertama kali

- Tambah profil pertama seperti di HP: SFTP/SSH, Backend API, atau
  panel hosting. Kredensial dan API key tersimpan di **Keychain
  macOS**, tidak ditampilkan lagi, tidak masuk log.
- macOS mungkin meminta izin saat fitur pertama kali dipakai,
  misalnya akses folder (lampiran/simpan file), kamera/mikrofon
  (lampiran AI Chat), atau jaringan lokal (profil/agent di LAN).
  Izin yang ditolak bisa diubah belakangan di **System Settings >
  Privacy & Security**.
- Kalau memakai Forward atau agent mode Langsung yang membuka
  port dengar, firewall macOS bisa bertanya apakah app boleh
  menerima koneksi masuk — izinkan hanya di jaringan yang kamu
  percaya, sama seperti peringatan mode Langsung di
  [agent-desktop.md](agent-desktop.md).

## Local Terminal: zsh native

Di Mac, **Local Terminal** membuka shell login user kamu sendiri —
default **zsh**, PATH dan profil shell kamu berlaku — sebagai user
Mac biasa. Ini beda kelas dari Local Terminal iOS: bukan shell
sandbox, bukan interpreter in-process, dan bukan emulasi Alpine.
Perintahnya nyata di Mac ini, dengan hak persis user yang sedang
login.

- `sudo` boleh kamu ketik sendiri bila memang perlu; password
  diketik manual di terminal dan tidak pernah disimpan app.
- AI Chat menjalankan perintah lewat `run_script` di server
  target terpilih dengan approval per alat (perintah tampil
  sebelum jalan, Stop membatalkan); target terminal lokal Mac
  untuk AI belum diport. AI tidak pernah menaikkan hak sendiri
  dan tidak menjalankan `sudo` atas inisiatifnya.
- **Tidak ada Root Shell persona uid 0 di Mac.** Fitur itu khusus
  iOS (TrollStore Unsandboxed/Full Jailbreak, persona private
  API); di macOS jalur root yang jujur ya `sudo` manual di atas.

## Browser, AI, SFTP, dan Agent di Mac

- **Browser Lokal** adalah WKWebView asli di Mac (tab, Open in new
  tab), **Remote VPS** tetap Chromium headless di servermu sendiri
  lewat `backend/browser_server.py` — sama persis seperti di HP,
  termasuk tool browser AI dengan approval, penolakan mengisi
  kolom password/kartu/OTP, dan rekaman HAR menjadi script.
  Captcha/OTP/login tetap urusanmu, tidak ada login otomatis.
- **AI Chat** provider/model/API key sama seperti iOS (ArxPays,
  OpenAI, Gemini, Claude, Custom), key di Keychain. Semua tool
  AI iOS tersedia di Mac dengan persetujuan per tool (sekali /
  selalu izinkan tool ini / batal, mode otomatis dan cabut
  izin di Settings > Persetujuan Tool AI): `run_script` di
  server SSH/Backend terpilih, `web_search`/`web_fetch`,
  `browser_*` lengkap (tab, klik, isi field non-password,
  scroll, extract, screenshot, rekam/ekspor HAR, buat script
  Python/PHP dari HAR), `save_file` ke
  `Documents/MJR Files/AI`, `save_script` ke menu Script, dan
  tool panel `cpanel_action`/`directadmin_action`/
  `plesk_action`/`cloudflare_action` bila profil panel yang
  cocok jadi target. Mode **Plan** tidak mengeksekusi apa pun;
  **Tanpa Target** tetap bisa web/browser/save, `run_script`
  dan tool panel ditolak jujur. Tool yang terputus di tengah
  (app mati/Stop) bisa dilanjutkan dari banner checkpoint,
  tool mutasi yang hasilnya tidak diketahui minta
  persetujuan lagi. Batas jujur: output `run_script` tampil
  setelah perintah selesai (tidak streaming per baris),
  target device Agent/terminal lokal untuk AI, Multi Agent,
  dan lampiran AI belum diport ke chat Mac; script Timpa dari
  AI masuk menu Script Mac sebagai shell berisi markdown
  (menu Mac tidak punya konsep Timpa).
- **SFTP/SSH, Backend API, panel hosting, Script/Timpa, Metrics,
  Container, Forward** berjalan seperti di iOS, termasuk bastion/
  ProxyJump, proxy SOCKS5/HTTP CONNECT, dan pin host key TOFU.
- **Menu Agent** (Relay | Langsung | Otomatis) mengendalikan
  desktop lain dari Mac ini. Mengendalikan Mac ini dari HP adalah
  tugas agent `desktop/` yang terpisah, bukan app ini.

## Batas jujur

- **Unsigned/ad-hoc, belum dinotarisasi.** Tidak ada akun
  developer Apple berbayar di belakang rilis ini, jadi Gatekeeper
  memblokir peluncuran pertama (solusinya di atas) dan tidak ada
  update otomatis ala App Store. Unduh hanya dari releases resmi.
- **Tidak ada Root Shell persona** — khusus iOS, lihat Local
  Terminal di atas.
- **Tidak ada Jaga Background audio senyap, dan memang tidak
  dibutuhkan.** Itu trik khusus iOS supaya app tidak di-suspend;
  macOS tidak men-suspend app seperti itu, jadi generasi AI,
  tunnel Forward, dan transfer berjalan selama app terbuka. Mac
  yang tidur (sleep) tetap memutus jaringan dan menghentikan
  kerja itu sampai dibangunkan — itu batas mesinnya, bukan app.
- **Picker kamera/foto macOS terbatas** dibanding iOS: lampiran
  kamera di AI Chat mengikuti kemampuan picker macOS dan
  izin kamera Mac kamu, dan bisa saja tidak selengkap di HP.
  Memilih file/foto dari Finder selalu tersedia dan jadi jalur
  aman untuk lampiran.
- Tampilan native Mac (sidebar konsep A): jendela bisa di-resize
  dan dipakai mouse/trackpad + keyboard. Ini UI khusus Mac, bukan
  pola iPad/Catalyst — tapi sebagian layar fitur masih berbagi
  komponen dengan iOS, jadi belum semua detailnya sekelas app
  AppKit yang ditulis ulang penuh.
- Green build bukan bukti: app Mac terbukti sesudah tes di Mac
  asli, Intel maupun Apple Silicon.

## Update lewat menu Pembaruan

1. Di app buka **More > Pembaruan** — app mengecek rilis terbaru
   `bangmujer/mjr-files` di GitHub dan membandingkannya dengan
   versi yang sedang jalan, sama seperti di HP.
2. Bila ada versi baru, **Unduh Pembaruan** mengunduh asset
   platform Mac, yaitu `MJR-Files-macOS.dmg` versi itu. macOS
   tidak mengizinkan app unsigned mengganti dirinya sendiri,
   jadi tidak ada tombol pasang palsu.
3. Tutup MJR Files, buka DMG hasil unduhan, seret
   **MJRFiles.app** ke **Applications** dan setujui **Replace**
   menimpa versi lama.
4. Buka lagi app-nya. Profil, Keychain, riwayat chat, dan
   pengaturan tersimpan di luar bundle app (folder Library user
   dan Keychain), jadi tidak ikut tertimpa. Kalau Gatekeeper
   memblokir lagi sesudah update, ulangi klik kanan > **Open**
   atau perintah `xattr` di atas.

## Uninstall

Tutup app, lalu seret **MJRFiles.app** dari Applications ke
Trash. Data app (profil, pengaturan, file di Documents/MJR Files)
dan entri Keychain tidak otomatis ikut terhapus; hapus manual
bila memang mau bersih total.

## v0.3.76 — AI lengkap di Mac

- Streaming output `run_script` per chunk untuk SSH, Local Mac, dan Agent Desktop (profil API tetap sekali di akhir).
- Target AI: Server, Tanpa Target, Local Mac (zsh, approval, tanpa sudo otomatis), Agent Desktop Relay/Langsung/Otomatis + pilihan shell.
- Multi Agent Planner/Executor/Reviewer per chat, hanya Executor menjalankan tool.
- Lampiran AI Chat: picker + drag-drop gambar/teks/PDF; lampiran tetap di Mac ini, tidak diupload ke server/agent target.
