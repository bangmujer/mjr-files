# Changelog

## v0.3.79 (build 114)
- Mac: tinggi baris server diperbesar, teks error merah tidak kepotong.

## v0.3.78 (build 113)
- Mac: semua fitur yang kurang ditambahkan — editor server semua tipe (FTP/R2/cPanel/API dll), failover/proxy, generate+impor private key, opening shell, Wake-on-LAN, tema, pairing Agent Desktop, cek update, favorit server, multi-sesi AI Chat + pin, SFTP compress/decompress/backup/cari, Metrics proses+kill+interval, Script preflight/parameter/import/export.

## v0.3.77 (build 112)
- Mac: tinggi baris daftar server diperbaiki, teks detail di bawah nama server tidak lagi kepotong (sidebar + kolom tengah).

## v0.3.76 (build 111)

- macOS native: streaming output run_script (SSH/Local Mac/Agent), target AI Local Mac + Agent Desktop, Multi Agent Planner/Executor/Reviewer, lampiran AI Chat (gambar/teks/PDF, picker + drag-drop).


## v0.3.75 (build 110)

- **macOS native (konsep A), menggantikan Mac Catalyst** (macOS; iOS/Android ikut nomor versi): app Mac sekarang target **macOS native terpisah** (`MJRFilesMac`) dengan UI sidebar khusus Mac, bukan lagi build Mac Catalyst dari target iOS — Catalyst dimatikan di target iOS. Tetap macOS **14.0+**, universal Intel + Apple Silicon, asset yang sama **`MJR-Files-macOS.dmg`** berisi `MJRFiles.app`: buka DMG, seret app ke **Applications**. Bundle ID sama persis dengan build Catalyst v0.3.74 (`com.bangmujer.mjrFiles`), jadi profil, Keychain, dan pengaturan yang sudah tersimpan di Mac terbawa — tidak perlu pairing/isi ulang. Paritas fitur inti dengan iOS: profil SFTP/SSH + Backend API, file manager, panel hosting (cPanel/DirectAdmin/Plesk/FTP/WebDAV/S3/Cloudflare), Script/Group/Timpa, terminal SSH, Metrics/Container, Forward, Private Key, AI Chat dengan Browser Lokal (WKWebView)/Remote VPS dan menu Agent ke desktop lain, Local Terminal **zsh native** sebagai user Mac kamu (`sudo` diketik manual, password tidak disimpan, AI tidak menaikkan hak sendiri). Menu **Pembaruan** di Mac mengecek rilis GitHub dan mengunduh DMG platform Mac; memasangnya tetap manual (tutup app, buka DMG, seret menimpa app di Applications). Panduan lengkap di `docs/macos.md`.
- **Batas jujur macOS**: app **unsigned/ad-hoc, belum dinotarisasi Apple** (tanpa akun developer berbayar), jadi Gatekeeper memblokir peluncuran pertama hasil unduhan — buka lewat klik kanan **MJRFiles.app** > **Open**, atau bila tetap diblokir jalankan `xattr -dr com.apple.quarantine "/Applications/MJRFiles.app"` di Terminal (hanya untuk DMG dari rilis resmi repo ini). **Root Shell persona uid 0 khusus iOS** (TrollStore/jailbreak) dan tidak ada di Mac. **Jaga Background audio senyap khusus iOS** dan tidak dibutuhkan di Mac: macOS tidak men-suspend app seperti iOS, kerja latar (AI/tunnel/transfer) berjalan selama app terbuka; Mac yang tidur tetap memutus jaringan. Picker kamera/foto di Mac terbatas dibanding iOS, lampiran file dari Finder adalah jalur aman. App Mac ini juga **bukan** MJR Agent Desktop — mengendalikan Mac ini dari HP tetap lewat agent `desktop/`; dari app Mac, menu Agent mengendalikan desktop lain seperti dari HP. Green build bukan bukti; app Mac native terbukti sesudah tes di Mac asli (Intel dan Apple Silicon).

## v0.3.74 (build 109)

- **Port macOS (Mac Catalyst)** (macOS baru; iOS/Android ikut nomor versi): MJR Files sekarang juga jalan sebagai app Mac native dari codebase SwiftUI iOS yang sama, macOS **14.0+**, universal Intel + Apple Silicon mengikuti default Catalyst. Asset rilis baru **`MJR-Files-macOS.dmg`** berisi `MJRFiles.app`: buka DMG, seret app ke **Applications**, selesai — bukan installer dan bukan zip yang harus diekstrak manual. Paritas fitur inti dengan iOS: profil SFTP/SSH + Backend API, file manager, panel hosting (cPanel/DirectAdmin/Plesk/FTP/WebDAV/S3/Cloudflare), Script/Group/Timpa, terminal SSH, Metrics/Container, Forward, Private Key, AI Chat dengan Browser Lokal (WKWebView)/Remote VPS dan menu Agent ke desktop lain, kredensial di Keychain macOS. Menu **Pembaruan** di Mac mengecek rilis GitHub dan mengunduh DMG platform Mac; memasangnya tetap manual (tutup app, buka DMG, seret menimpa app di Applications), profil/Keychain/pengaturan di luar bundle tidak tertimpa. Panduan lengkap di `docs/macos.md`.
- **Local Terminal zsh native di Mac** (macOS): terminal lokal membuka shell login user Mac kamu (default **zsh**, PATH profil berlaku) sebagai user biasa — bukan shell sandbox HP dan bukan emulasi Alpine. AI Chat bisa menjalankan perintah di terminal lokal Mac ini dengan approval per alat yang sama seperti target lain. `sudo` boleh kamu ketik sendiri di terminal itu; password diketik manual dan tidak pernah disimpan, dan AI tidak pernah menaikkan hak sendiri.
- **Batas jujur macOS**: app **unsigned/ad-hoc, belum dinotarisasi Apple** (tanpa akun developer berbayar), jadi Gatekeeper memblokir peluncuran pertama hasil unduhan — buka lewat klik kanan **MJRFiles.app** > **Open**, atau bila tetap diblokir jalankan `xattr -dr com.apple.quarantine "/Applications/MJRFiles.app"` di Terminal (hanya untuk DMG dari rilis resmi repo ini). **Root Shell persona uid 0 khusus iOS** (TrollStore/jailbreak) dan tidak ada di Mac. **Jaga Background audio senyap khusus iOS** dan tidak dibutuhkan di Mac: macOS tidak men-suspend app seperti iOS, kerja latar (AI/tunnel/transfer) berjalan selama app terbuka; Mac yang tidur tetap memutus jaringan. Picker kamera/foto Catalyst terbatas dibanding iOS, lampiran file dari Finder adalah jalur aman. App Mac ini juga **bukan** MJR Agent Desktop — mengendalikan Mac ini dari HP tetap lewat agent `desktop/`; dari app Mac, menu Agent mengendalikan desktop lain seperti dari HP. Green build bukan bukti; app Mac terbukti sesudah tes di Mac asli (Intel dan Apple Silicon).

## v0.3.73 (build 108)

- **MJR Agent mode Langsung (direct, tanpa VPS)** (desktop agent + app): agent Mac/Windows sekarang juga membuka server HTTP bertoken sendiri, default ON port **8794**, dan app bisa bicara langsung ke desktop lewat LAN/Tailscale — **VPS/relay jadi opsional** dan mode Langsung **tetap jalan kalau VPS habis masa/mati**. Di app mode koneksinya **Relay | Langsung | Otomatis** (Otomatis mencoba Langsung dulu, jatuh ke Relay bila direct tidak terjangkau). Endpoint direct (`GET /health`, `GET /device`, `POST /run`, `GET /jobs/{id}/chunks`, `POST /jobs/{id}/kill`, `GET /files`, `GET|POST /file`) bentuk JSON-nya sama persis dengan API relay, token `X-MJR-Token` wajib di semua endpoint dan dibandingkan constant-time, inti eksekusi perintah/file yang sama persis dengan jalur relay (tanpa batas folder, cap ukuran yang sama, audit log lokal termasuk request direct + penolakan auth, token tidak pernah tercatat). Config baru `direct_enabled` (default `true`, termasuk config lama), `direct_port` (8794), `direct_host` (`0.0.0.0`), env `MJR_AGENT_DIRECT`/`MJR_AGENT_DIRECT_PORT`/`MJR_AGENT_DIRECT_HOST`, flag `--direct`/`--no-direct`/`--direct-port`/`--direct-host`; `relay_url` boleh kosong/absen total (direct-only, agent tidak dial keluar dan tidak error), dan putusnya relay tidak membunuh job direct. Saat start agent mencetak URL yang bisa dijangkau (localhost, IP LAN, IP Tailscale 100.x bila ada). Installer Mac/Windows menerima URL relay kosong, menjaga direct tetap ON, dan mengingatkan firewall jaringan privat saja (macOS izinkan python3/agent; Windows izinkan `python.exe` profil Private). Keamanan jujur: direct adalah HTTP polos + token untuk **LAN/Tailscale saja** — jangan port-forward 8794 ke internet publik tanpa TLS.
- **MJR Agent Desktop** (iOS; relay `backend/agent_relay.py` + agent `desktop/mjr_agent.py`): AI Chat bisa menjalankan `run_script` di Mac/Windows kamu lewat agent desktop, via relay outbound ke VPS (mode Relay) atau langsung LAN/Tailscale tanpa VPS (mode Langsung, bullet di atas). Picker target composer menambah entri per device **"〈nama〉 · Agent"** (online/offline apa adanya) di samping Tanpa Target/Local Native/server SFTP/Backend, persisten per chat, dengan pilihan **shell per chat** (zsh/bash/sh di Mac; PowerShell/pwsh/cmd/WSL di Windows, default shell pertama device). Output streaming langsung ke kartu tool (polling chunk relay), approval per alat sama seperti target lain, tombol **Stop** ikut me-kill job di desktop, dan Retry/checkpoint kembali ke device+shell asal persis. Device offline/belum terkonfigurasi/shell tidak ada = error jujur, tidak pernah dialihkan diam-diam ke target lain. Menu **Agent** baru (Tab Menu Order) berisi pengaturan relay (endpoint + token di Keychain, Tes koneksi, generate/salin token pairing, perintah pairing relay/Mac/Windows yang bisa disalin, daftar device online/offline + terakhir terlihat), **terminal live** per device (output streaming, input perintah, pilihan shell, Kill), dan **browse file** device (list/baca/edit teks sederhana, tulis ulang utuh). Aksesnya **penuh level user desktop tanpa batas folder**: perintah (termasuk cwd) dan list/read/write file bisa ke path mana pun yang bisa diakses user yang menjalankan agent, tanpa elevasi root/admin otomatis; pengamannya token relay, approval per alat di app, dan audit log di agent desktop. Siapa pun yang memegang token app bisa menjalankan perintah shell di semua device online — perlakukan seperti password, pakai TLS/tunnel/Tailscale di depan relay, jangan ekspos HTTP polos ke internet. Relay/agent tidak ter-deploy otomatis: kamu menjalankannya sendiri.

## v0.3.72 (build 107)

- **Browser gabungan Lokal + Remote VPS** (iOS + Android + backend): tombol kompas gaya NeoServer di samping Plan membuka sheet Browser (Close All / Browser / Done, Open in new tab, keadaan kosong "No Browser Tabs") dengan segmented **Lokal | Remote VPS**. Lokal adalah WebView asli di HP seperti sebelumnya; Remote adalah Chromium headless di VPS/servermu sendiri lewat `backend/browser_server.py` baru (Python stdlib-only, klien WebSocket RFC 6455 + CDP ditulis sendiri karena stdlib tidak punya klien WebSocket, profil persisten, token header `X-MJR-Token` constant-time, bind `127.0.0.1:8792` default). AI mendapat tool browser lengkap di kedua mode (open/close tab, click teks/selector/koordinat, type, scroll, extract, screenshot, tap koordinat viewport, key ke elemen fokus, stop, log langkah tugas) dengan approval per alat yang sama; kolom password/kartu/OTP ditolak diisi di kedua mode, captcha/OTP/login tetap manual, tidak ada login otomatis. Remote **tidak ter-deploy otomatis**: kamu menjalankan servernya sendiri di VPS dan memasukkan URL + token ke app; jangan ekspos HTTP polos + token ke internet tanpa TLS/tunnel/Tailscale (panduan install, systemd, dan tabel API di `docs/browser-remote.md`). Profil remote menyimpan cookie login, perlakukan tokennya seperti password.
- **Rekam HAR → script Python/PHP jalan** (iOS + Android): dari sheet Browser, perekaman HAR 1.2 (event Network CDP di remote / tangkapan jaringan di lokal: header request/response, `postData`, body respons dibatasi 512 KB per respons, timing) bisa diubah jadi script Python (`requests`) atau PHP (cURL) yang benar-benar bisa dijalankan — pilihan bahasa di sheet Browser atau argumen `language` tool AI (`browser_make_php_script` alias) — dan disimpan ke menu Script (Python grup Python kind python + file `.py`; PHP grup PHP sebagai shell heredoc `php` karena tidak ada kind php + file `.php` mentah). Rahasia (cookie, `Authorization`, kredensial di `postData`) hanya masuk script sesudah approval eksplisitmu dan diredaksi di chat; file HAR/script hasil generate tetap mengandung rahasia itu, jangan dibagikan tanpa redaksi.
- **Target AI "Tanpa Target (Chat Saja)"** (iOS + Android): target chat tanpa VM/server — tool browser, web, dan simpan file tetap jalan, sedangkan `run_script` dinyatakan tidak tersedia apa adanya (tidak pernah dialihkan diam-diam ke target lain).

## v0.3.71

- **Fix compile APK CI run #350** (Android; iOS hanya nomor versi): `DropdownMenuItem` di menu AI Chat memakai parameter `supportingText` yang tidak ada di Compose BOM yang dipakai, memicu error parameter tidak dikenal sekaligus @Composable invocation berantai di baris itu — ringkasan Multi Agent sekarang digabung ke lambda `text` sebagai `Column` judul + teks ringkasan kecil. Helper `shellQuote` privat di `TermuxBridge.kt` bentrok overload dengan `shellQuote` publik di `Models.kt` (package sama) — di-rename jadi `termuxShellQuote` beserta call site-nya, `Models.kt` tidak diubah.

## v0.3.70

- **Termux Tertanam di Local Terminal Android** (Android; iOS tidak berubah untuk ini): segmented Local Terminal sekarang **Normal | Tertanam | F-Droid**. Normal persis sebelumnya (`/system/bin/sh` folder app). **Tertanam** adalah lingkungan Termux beneran di dalam MJR Files sendiri tanpa install app Termux: bootstrap resmi Termux aarch64 pin `bootstrap-2026.12.20-r1+apt.android-7` **diunduh sekali oleh user dari rilis resmi termux-packages** (36.684.317 byte, ±35 MB, SHA-256 `72825dd591bf09d412bc0f0f1f911c2971a121d9aa8c67e4651d4a595f651309` diverifikasi sebelum ekstrak; bootstrap **tidak** dibundel di APK), lalu bash/paketnya (`pkg`/`apt`) dijalankan lewat **proot** (`libproot.so` + `libproot-loader.so`, dibuild CI dari source resmi termux/proot v5.1.107.105 + talloc 2.4.2 statis, atribusi di About + `THIRD_PARTY_NOTICES.md`) dari `nativeLibraryDir`. Unduhan bisa **dibatalkan** di tengah jalan dan diulang; bootstrap tersimpan persisten di folder app dan tidak ditimpa upgrade MJR Files, **upgrade** bootstrap ke pin baru hanya lewat aksi eksplisit user, dan **Reset Termux Tertanam** dengan konfirmasi menghapus lingkungan tertanam saja (mode Normal/F-Droid dan file di luar prefix tidak disentuh). Mode **F-Droid** persis v0.3.69 (integrasi app Termux terpisah lewat `RUN_COMMAND`, untuk yang sudah punya Termux + paketnya). Risiko/batas jujur: Android W^X (targetSdk baru) melarang eksekusi binary dari folder data, jadi executable proot/loader wajib dari `nativeLibraryDir` (legacy packaging + `extractNativeLibs`) dan binary hasil `pkg install` di dalam prefix jalan lewat proot, bukan exec langsung; proot memakai ptrace sehingga **lebih lambat** dari Termux asli dan sebagian program (daemon, syscall eksotis, guest 32-bit bila loader32 tidak tersedia) bisa gagal; uid tetap uid app MJR Files, **bukan root Android**, dan prefix tertanam terpisah dari prefix app Termux F-Droid (paket tidak berbagi).
- **AI Chat terintegrasi ke semua terminal lokal** (iOS + Android): AI sekarang bisa menjalankan perintah bukan hanya di server SSH/Backend, tapi juga di terminal lokal perangkat — iOS **Native** dan **Alpine**, Android **Normal**, **Tertanam**, dan **F-Droid** — dengan approval tool yang sama seperti `run_script` server (perintah tampil sebelum jalan, output + exit code kembali ke model). **AI Root default OFF**: menjalankan perintah AI sebagai root (iOS Root Shell persona uid 0 di mode TrollStore Unsandboxed/Full Jailbreak) wajib dinyalakan eksplisit dan melewati **dialog konfirmasi** sekali per sesi sama seperti toggle Root Shell manual; AI tidak pernah menyalakan root sendiri, mode Local Shell Aman/Alpine (root emulasi)/Android tidak mengklaim root perangkat, dan mematikan toggle/keluar sesi mengembalikan AI ke user biasa.

## v0.3.69

- **Local Terminal gabungan Native + Alpine** (iOS; Alpine khusus iOS, Android lihat mode Termux di bawah): segmented **Native | Alpine** di satu layar. Native persis v0.3.68 (probe Full Jailbreak/TrollStore Unsandboxed/Local Shell Aman + Root Shell persona/sudo uid 0 terverifikasi). **Alpine** adalah Alpine Linux 3.19.1 i386 beneran di atas core emulator iSH (usermode x86 + syscall translation, commit pin `35bf43d`, GPLv3/sebagian GPLv2 + LICENSE.IOS, atribusi di About + `THIRD_PARTY_NOTICES.md`), dibuild Meson di CI untuk iOS arm64 dan rootfs minirootfs resmi (SHA-256 terverifikasi) di-fakefsify di runner lalu ditanam sebagai resource; gagal build core/rootfs = build gagal terlihat, tidak ada Alpine palsu. Alpine jalan juga hasil install eSign/KSign karena hidup di sandbox; **uid 0 di Alpine adalah root emulasi, bukan root iOS**, label UI menyebutnya jelas. Rootfs persisten di Documents/MJR Files/Alpine, disalin sekali dari bundle dan tidak ditimpa upgrade app (paket apk + file awet), tombol **Reset Alpine** dengan konfirmasi (bila kernel sudah boot, reset berlaku sesudah restart app lewat marker, tidak menghapus fakefs yang sedang ter-mount). Folder Documents/MJR Files dimount realfs ke **/mnt/mjr** di dalam Alpine. Sesi `/bin/login -f root` (fallback `/bin/sh -l`), cwd /root, env TERM/HOME/PATH, input/resize/Ctrl-C/exit status lewat bridge tty sendiri ke SwiftTerm; chip tes Alpine `uname -a` (harus Linux i386), `cat /etc/alpine-release`, `apk --version`, `id` (uid 0 emulasi), `ls /mnt/mjr`. Keep-alive audio senyap hanya selama perintah Alpine aktif (holder dilepas 15 detik sesudah output terakhir, shell idle tidak menguras baterai). Batas jujur: emulasi lebih lambat dari shell native, binary ARM/x86_64 tidak jalan, tidak ada kernel Linux/systemd/Docker, init Alpine keluar = restart app untuk boot lagi, dan ukuran IPA naik sebesar rootfs + core (dilaporkan CI di log packaging). Build lokal tanpa langkah CI Alpine tetap compile dengan stub jujur "core Alpine tidak tertanam", mode Native tetap jalan.


- **Local Terminal Android mode Termux F-Droid lengkap** (Android; iOS tidak berubah): segmented **Normal | Termux** di Local Terminal. Normal persis sebelumnya (`/system/bin/sh` folder app, pipe bukan PTY). Termux adalah integrasi resmi app Termux (`com.termux` build F-Droid/GitHub) lewat `RUN_COMMAND` intent ke `RunCommandService`, **bukan bootstrap Termux tempelan** di package MJR Files (prefix `com.termux` hardcoded dan W^X targetSdk membuat tempelan tidak andal). Deteksi Termux terpasang + versi lewat PackageManager (`<queries>` package visibility di manifest); belum terpasang tampil panel penjelasan + tombol **Buka F-Droid** dan **GitHub Releases**, dengan peringatan jangan install Termux Play Store lama karena plugin/paketnya tidak kompatibel F-Droid. Manifest `com.termux.permission.RUN_COMMAND`, status izin tampil di badge, tombol Minta Izin + Pengaturan Izin App (Additional permissions > Run commands in Termux environment). Panduan setup sekali jalan di UI: `termux-setup-storage`, `allow-external-apps=true` di `~/.termux/termux.properties`, restart Termux, grant izin; tombol **Salin Perintah Setup** (satu baris siap tempel) + **Buka Termux**. Perintah dari MJR jalan background di Termux (`sh -lc`), hasil stdout/stderr/exitCode/errmsg kembali lewat PendingIntent ke `TermuxResultService` dan tampil di terminal MJR dengan riwayat, chip tes `uname -a`/`pkg --version`/`bash --version`/`python3 --version` (gagal jujur bila paket belum diinstall, mis. `pkg install python`), timeout menunggu 180 detik (perintah bisa saja masih jalan di Termux dan tidak bisa dibunuh dari MJR, disebut di UI), catatan hasil dipotong Termux sekitar 100KB gabungan + panjang asli ditampilkan, exit nonzero chip amber **selesai · exit N** sama semantik iOS. Perintah interaktif lama/vim/top lewat tombol **Sesi Interaktif Termux** (RUN_COMMAND foreground `sh -l`, membuka app Termux). Folder kerja pilihan **Home Termux** atau bersama `/storage/emulated/0/MJRFiles` (dibuat lewat Termux sendiri karena scoped storage; MJR tidak mengklaim akses bila ditolak dan Termux butuh izin storage-nya), kolom script `.sh` bersama dijalankan sebagai `sh '<path>'` di Termux. Error dibedakan lengkap: Termux tidak ada, izin belum grant, service tidak start, err/errmsg Termux, hasil kosong/timeout dengan diagnosis langkah allow-external-apps/restart/baterai. Atribusi Termux GPLv3 di About Android + `THIRD_PARTY_NOTICES.md` dengan tautan F-Droid/source; bootstrap/paket Termux tidak didistribusikan bersama MJR Files.

## v0.3.68

- **Root Shell di Local Terminal** (iOS; Android hanya nomor versi, tidak root): toggle **Root Shell** default OFF, tidak persisten, hanya aktif di mode TrollStore Unsandboxed/Full Jailbreak; mode Local Shell Aman tombolnya disabled dengan alasan entitlement/root helper tidak tersedia hasil resign eSign/KSign. Menyalakan root wajib dialog konfirmasi keras sekali per sesi (root bisa menghapus/merusak sistem, perintah tidak bisa dibatalkan); batal tetap mobile, keluar layar mematikan proses dan reset root OFF. Jalur TrollStore: entitlement `com.apple.private.persona-mgmt` ditambah (tetap tanpa banned entitlements) dan shell di-spawn sebagai root lewat persona private API via `dlsym` (`posix_spawnattr_set_persona_np` persona 99 override + uid/gid 0); simbol tidak ada/setter gagal = error jujur di log probe dan jatuh kembali ke mobile, tidak crash. Root hanya diklaim aktif sesudah probe internal `id -u` membuktikan uid 0; spawn berhasil tapi uid bukan 0 dilabeli **Gagal root**. Badge merah **ROOT** + status jalur root jelas, mematikan toggle me-restart shell sebagai mobile (uid 501). Jailbreak mencoba persona yang sama, bila gagal dan `/var/jb/usr/bin/sudo` ada menjalankan `sudo -s` sesudah konfirmasi yang sama (password diketik user di terminal bila diminta, tidak pernah disimpan) dan uid 0 diverifikasi dari output `id -u`. Log probe mencatat persona API ada/tidak, root spawn OK/gagal + errno, dan uid terverifikasi. Risiko jujur: `persona-mgmt` menaikkan risiko app crash saat launch di sebagian versi iOS/installer dibanding v0.3.67; bila crash sesudah install TrollStore jangan install ulang berulang, kembali ke v0.3.67 atau install IPA yang sama via eSign/KSign untuk mode aman.

## v0.3.67

- **Local Terminal PoC tiga mode, deteksi otomatis dari kemampuan runtime** (iOS utama + Android): baris **Local Terminal** sejajar daftar Terminal SSH. Installer tidak ditebak dari nama/bundle dan entitlement tidak diklaim bisa dibaca; badge mode murni hasil probe (spawn shell via PTY berhasil/gagal + errno, akses luar container, path shell) dengan **Log probe** yang bisa disalin dan tombol **Cek Ulang Mode**. **Full Jailbreak**: bootstrap jailbreak terdeteksi (`/var/jb/bin/sh` atau apt/dpkg Procursus) dan spawn PTY berhasil, PATH mendahulukan `/var/jb/usr/bin:/var/jb/bin`; konsep full (apt/dpkg, root shell, daemon, tweak hanya jailbreak) dijelaskan di layar bantuan, tapi root tidak pernah otomatis di PoC ini — toggle root terpisah menyusul dengan konfirmasi. **TrollStore Unsandboxed**: build menanam entitlement privat `no-sandbox` + `platform-application` + `AppDataContainers` (ad-hoc sign di CI, tanpa banned entitlements dynamic-codesigning/debugger/skip-library-validation), TrollStore mempertahankannya sehingga `/bin/sh` sistem jalan lewat PTY sebagai user mobile dengan cwd Documents/MJR Files; bukan root dan bukan apt Linux. **Local Shell Aman**: spawn ditolak sandbox — termasuk hasil resign eSign/KSign yang membuang entitlement privat — jatuh otomatis ke interpreter in-process (`help pwd cd ls cat echo mkdir touch cp mv rm grep find head tail wc date whoami id uname env clear exit`, quote sederhana, pipe `|` dan redirect `>`/`>>` dasar, exit code ditampilkan) yang semua path-nya dikurung di Documents/MJR Files dan path traversal/symlink keluar ditolak. Layar terminal: output mono SwiftTerm, command bar + riwayat atas/bawah, ketik langsung di terminal, Ctrl-C, Clear, chip tes cepat `id`/`pwd`/`ls /`/`uname -a`/`help`, resize PTY, proses shell diakhiri saat keluar layar. Android: **Android Local Shell** spawn `/system/bin/sh` di folder app (pipe, bukan PTY, Ctrl-C me-restart shell dan disebut jujur; bukan TrollStore dan bukan Termux penuh). Risiko jujur: entitlement unsandboxed bisa membuat app crash di sebagian versi iOS/installer; bila itu terjadi IPA hasil resign eSign/KSign tetap jalan mode aman, dan log probe di layar adalah bukti penentu mode, bukan label installer.

## v0.3.66

- **Header/sidebar AI Chat persis mockup yang disetujui** (iOS + Android, hanya header/sidebar yang diubah): sidebar riwayat lebih ramping (74% lebar layar, maks 300pt/dp), pencarian **Cari chat** paling atas tanpa judul Chat/Riwayat Chat dan tombol X, grup **Hari ini / Kemarin / Lebih lama** (Android **Disematkan** tetap untuk fungsi pin), baris chat berikon lingkaran di kiri dengan judul + subtitle model · waktu, chat aktif highlight biru muda membulat + titik biru, pin kecil subtil, dan tombol **Chat Baru** biru filled besar di bawah. Footer iOS bukan profil palsu: target aktif + gear yang benar-benar membuka Chat Settings. Android tombol Multi aktif sekarang lingkaran ungu solid ikon putih dan menu titik tiga baris chat dibuat subtil. Urutan header iOS tidak diubah; tampilan chat/kartu/composer/tab bar/settings lain tidak disentuh.

## v0.3.65

- **Tool loop tanpa batas 25 secara default** (iOS + Android): setting **Batas Langkah Tool** di Chat Settings > Hemat Token, pilihan **Tanpa batas** (default, termasuk user lama), 25, 50, atau 100. Mode tanpa batas menjalankan tool sampai model memberi jawaban final atau user menekan **Stop**, berlaku chat satu model dan Eksekutor Multi Agent; checkpoint tetap ditulis tiap langkah, background/audio senyap iOS/foreground service Android tetap jalan, dan banner batas hanya muncul bila user memilih batas finite. Reviewer Multi Agent dalam mode tanpa batas tidak lagi hard-stop di 2 putaran: lanjut sampai **LOLOS**, jawaban akhir, error, atau Stop. Pengulangan batch tool/argumen atau catatan reviewer yang identik persis memicu catatan sistem ke Eksekutor untuk mengubah pendekatan/verifikasi, bukan penghentian paksa. Catatan jujur: loop tanpa batas bisa memakai token terus sampai selesai atau dihentikan user.
- **Exit nonzero bukan lagi "exit gagal" merah** (iOS + Android): perintah `run_script` yang selesai dengan exit code bukan nol sekarang chip amber **selesai · exit N · durasi** dengan ikon peringatan dan exit code nyata dari captured output (kartu lama dibaca dari marker `[exit N]`), karena output seperti `ls`/`cat` file tidak ada tetap berguna untuk model. Output + exit code tetap dikirim ke model dan tombol **Retry** tetap ada. Chip merah X hanya untuk kegagalan transport/timeout/tool tidak jalan; dibatalkan tetap abu-abu.
- **Chip running beranimasi** (iOS + Android): titik/gear berdenyut dan teks memudar halus hanya pada chip tool yang berjalan, dengan durasi berjalan bila waktu mulai tersedia. iOS menghormati Reduce Motion; Android menghormati animator duration scale.
- **Header AI Chat dirapikan** (iOS + Android): ikon petir provider oranye di samping nama model disembunyikan dari header, pill **Multi** yang teksnya membungkus vertikal diganti tombol lingkaran ikon-only ungu saat aktif/abu saat nonaktif dengan label aksesibilitas dan penjelasan di menu/settings. Header akhir: kembali, sidebar/riwayat, judul model satu baris + titik hijau target, Multi, chat baru, ellipsis; nama model/target mendapat ruang maksimal dan tidak lagi terpotong parah.
- **Riwayat chat jadi sidebar gaya macOS** (iOS + Android): drawer dari kiri (blur translucent iOS, surface Android), lebar responsif maks sekitar 340pt/dp, latar redup, tombol sidebar di header dan gesture tepi, pencarian judul/model/target, grup **Hari ini / Kemarin / Lebih lama** (Android juga **Disematkan**), baris terpilih rounded highlight berisi judul + model/target/waktu, aksi ganti nama/sematkan/hapus, dan tombol **Chat Baru**. Memilih chat menutup drawer; ikon jam riwayat terpisah di header dihapus.
- **Tab bar iOS menyusut sisa More saat scroll AI Chat** (khusus iOS 26+): audit menemukan ScrollView pesan terjepit antara header custom dan composer sehingga tidak dikenali sistem sebagai scroll utama tab, jadi `tabBarMinimizeBehavior(.onScrollDown)` native tidak terpicu di AI Chat dan API itu juga tidak membesar lagi saat scroll berhenti. Scroll user ke bawah sekarang menyembunyikan tab bar native dan menyisakan pill kaca **More** (atau AI Chat bila itu tab utama) dengan badge Pembaruan yang sama; scroll ke atas, sampai atas, berhenti sekitar 1,4 detik, tap pill, membuka sidebar, pindah tab, atau keluar AI Chat membesarkan lagi empat tab utama + More dengan animasi spring. Tab Menu Order/destinasi dinamis/badge tidak berubah; iOS <26 tab bar selalu tampil penuh. Android tidak diubah untuk ini.

## v0.3.64

- **Multi Agent beda API, bisa on/off** (iOS + Android): toggle **Multi Agent** di header AI Chat dan Chat Settings, per chat dan persisten; chat baru mengikuti toggle + konfigurasi peran terakhir, chat lama sebelum versi ini tetap OFF. OFF = chat biasa satu model persis perilaku sebelumnya. Toggle bisa diganti di tengah chat dan berlaku pesan/loop berikutnya — checkpoint dan history utuh, tool yang sudah selesai tidak diulang. Tiga peran **Perencana / Eksekutor / Reviewer**, masing-masing memilih provider + model dari provider tersimpan yang sudah ada (ArxPays/OpenAI/Gemini/Claude/Custom, base URL + key per provider seperti sekarang, key tidak pernah ditampilkan), jadi tiap peran bisa beda API; default semua peran mengikuti provider/model chat saat ini supaya langsung bisa dicoba. Perencana dan Reviewer bisa dimatikan sendiri, Eksekutor wajib aktif. Picker Eksekutor memberi peringatan jelas (tidak memblokir) untuk model yang dikenal tidak mendukung tool calling; Perencana/Reviewer boleh model teks biasa. Alur ON: Perencana satu request tanpa tool menghasilkan rencana langkah bernomor, Eksekutor satu-satunya pemegang semua tool + approval user menjalankan rencana, Reviewer satu request tanpa tool memeriksa ringkasan hasil + output tool terakhir dan memberi vonis **LOLOS** atau **PERLU PERBAIKAN** + alasan; perlu perbaikan kembali ke Eksekutor maksimal 2 putaran review, sesudah itu berhenti dan dilaporkan apa adanya. Konteks antar peran berupa ringkasan teks + hasil terakhir mengikuti Pengaturan Hemat Token, bukan history utuh yang dikirim berulang. Tiap segmen jawaban berlabel peran · model. Usage token hanya dari server, dicatat per peran+provider+model dan tampil rinciannya di Token Usage/Chat Settings; request gagal tanpa usage ditandai tidak dilaporkan, tidak ditebak. Checkpoint mencatat peran + putaran review: app mati/terputus di tengah peran, **Lanjutkan** melanjutkan peran itu saja, bukan dari Perencana lagi; error provider menyebut peran+provider yang gagal dan model peran bisa diganti di setting lalu dilanjutkan tanpa kehilangan checkpoint. Checkpoint/background/audio senyap iOS/foreground service Android/retry kartu tool/save_file/save_script/hemat token tetap jalan dalam mode multi. Catatan jujur: mode ini memakai request ekstra Perencana+Reviewer dan konteks rencana dikirim ulang tiap request Eksekutor (dipotong), jadi token lebih boros dari satu model — matikan toggle untuk tugas ringan.

## v0.3.63

- **Jaga Background audio senyap** (khusus iOS; Android tidak berubah selain nomor versi): selama kerja yang user mulai sendiri berjalan — generasi AI + tool loop, tunnel Forward aktif, unduh file, upload >= 1 MB — app memutar loop audio senyap yang digenerate di kode (buffer PCM nol via AVAudioEngine, volume 0, tanpa file aset) dengan `AVAudioSession` kategori playback + `mixWithOthers`, jadi iOS tidak men-suspend app saat keluar dan musik user tidak dimatikan. `UIBackgroundModes: audio` ditambah lewat `info.properties` di project.yml (XcodeGen menulis Info.plist saat generate, `INFOPLIST_KEY_*` tetap digabung Xcode). Audio **hanya** hidup selama ada pemegang aktif (refcount per AI/rule Forward/transfer) dan berhenti otomatis + session dinonaktifkan saat kerja terakhir selesai/stop/error final; tidak jalan sejak app dibuka. Toggle **Jaga Background (audio senyap)** default ON di Chat Settings AI dan Setting umum, dengan penjelasan jujur baterai lebih boros + indikator audio bisa muncul; OFF kembali ke perilaku v0.3.62 (background assertion ±30 detik–3 menit + checkpoint Lanjutkan). Interruption telepon/Siri melepas engine bersih lalu menyalakan lagi sesudah interruption selesai bila kerja masih jalan; route change (headphone dicabut) memastikan loop tetap jalan. Gagal audio session tidak menggagalkan generasi/tunnel/transfer: jatuh ke assertion + checkpoint dan banner AI menyebut keep-alive gagal. Banner AI saat aktif berbunyi "Berjalan di background (audio senyap)"; assertion yang habis saat audio aktif tidak lagi menandai checkpoint terputus, dan checkpoint tetap ditulis tiap langkah sebagai pengaman bila app tetap dibunuh sistem.

## v0.3.62

- **Pengaturan AI > Hemat Token** (iOS + Android, Chat Settings): cara hemat token sekarang setting langsung di AI, persisten dan berlaku request berikutnya tanpa restart. **Batas output tool ke model** pilihan 2.000/4.000/12.000/30.000 karakter (default hemat 4.000, berlaku juga untuk user lama yang belum pernah mengatur, disebut di UI) berlaku untuk run_script/web_fetch/panel/browser extract: kartu tool di layar tetap output utuh, yang dikirim ke model dipotong head+tail (awal+akhir, tengah dibuang) dengan penanda "[output dipotong: X dari Y karakter, pakai head/tail/grep untuk bagian lain]" supaya model minta potongan spesifik, bukan dump ulang. **Toggle Perintah hemat output** default ON: system prompt menyuruh model selalu membatasi output perintah (head/tail/grep -n/wc -l/sed -n rentang, cek ukuran/jumlah baris dulu, hindari cat file besar, journalctl tanpa -n, find tanpa head). **Batas history terkirim** pilihan terakhir 10/20/40 pesan/Semua (default 20; pemotongan mulai di batas aman, tidak meninggalkan pesan tool yatim yang ditolak provider): pesan lebih lama tidak dikirim, diganti ringkasan mekanis lokal sederhana berisi tool yang sudah dijalankan + hasil akhirnya dipotong pendek supaya model tidak mengulang tool — ringkasan dibuat di HP tanpa memanggil model (itu bakar token) dan UI menyebutnya perkiraan lokal. Output tool lama dalam history yang masih terkirim dipotong lebih agresif maks 1.000 karakter kecuali tool terakhir, dan argumen besar tool lama (content/code save_file/save_script) ikut dipotong supaya tidak terkirim ulang utuh tiap request. **Perkiraan request berikutnya** tampil di composer dan di setting: karakter history yang akan terkirim + system prompt dan perkiraan token kasar (karakter/4), selalu diberi label perkiraan lokal bukan angka server; usage resmi tetap hanya dari server. History terkirim melewati 60.000 karakter memunculkan banner halus "Chat sudah panjang, pertimbangkan chat baru" dengan tombol **Chat Baru** dan tombol tutup per sesi, tidak memaksa; tombol Chat Baru cepat di header tetap ada.

## v0.3.61

- **AI Chat tidak mati saat keluar app + checkpoint/Lanjutkan** (iOS + Android): engine AI tidak lagi terikat lifecycle layar — pindah tab/layar atau app background tidak membatalkan Task/URLSession/SSH tool yang jalan. iOS memakai background task assertion selama generasi + tool loop (diperbarui saat kembali foreground; batas jujur iOS ±30 detik–3 menit, bukan selamanya — banner menyebutnya dan checkpoint ditandai terputus saat assertion habis). Android memakai foreground service + notifikasi "Berjalan di background" dengan aksi Stop selama generasi (izin notifikasi Android 13+ diminta saat mulai; ditolak pun loop tetap jalan tanpa notifikasi). **Checkpoint persisten ditulis tiap langkah**: sesudah respons model, sebelum tool jalan (daftar tool pending), sesudah tiap tool selesai (hasil utuh masuk history), dan usage resmi server. App dibunuh/suspend/network putus: buka lagi chat menampilkan banner "Terputus di langkah N, hasil tool tersimpan" + tombol **Lanjutkan** yang hanya mengulang request model terakhir / tool yang belum selesai — prompt user tidak dikirim ulang dari awal dan tool yang sudah selesai tidak dijalankan ulang (itu yang sebelumnya membakar token sampai 2,18M). Network lost pada request model di-retry otomatis terbatas 3x backoff 2/5/10 detik, hanya request model, bukan tool. Tool yang terputus di tengah ditandai hasil tidak diketahui: tool baca-saja (web_search/web_fetch/GET panel) boleh jalan lagi saat Lanjutkan, tool mutasi (run_script/save_file/save_script/aksi mengubah) wajib konfirmasi "Jalankan ulang tool yang terputus?" dengan perintahnya ditampilkan; menolak = hasil "tidak diketahui" dikirim ke model, tidak dianggap berhasil. Stop membatalkan bersih + melepas assertion/service dan checkpoint tetap bisa dilanjutkan. Token: hanya usage resmi server yang dicatat sekali sesudah respons sukses (resume/retry tidak dobel), request gagal tanpa usage dicatat tidak dilaporkan, tidak ditebak. Error "network connection was lost" mentah diganti pesan Indonesia + langkah terakhir.
- **Retry per kartu tool** (iOS + Android): kartu tool gagal/terputus punya tombol **Retry** yang menjalankan ulang persis tool + argumen yang sama **tanpa request model (nol token model)**; hasil menggantikan output kartu itu dan satu entri hasil tool di history (hasil gagal lama tidak ikut terkirim dobel), status/durasi diperbarui dan percobaan dicatat "retry ke-N". Label dibedakan: **exit gagal** (perintah selesai exit nonzero, sekarang benar-benar ditandai gagal dari exit code tertangkap, bukan sukses) vs **terputus** (network/app keluar). Bila loop memang berhenti menunggu tool itu, sesudah retry berhasil loop lanjut otomatis dari checkpoint dengan hasil baru; bila chat sudah selesai, retry hanya memperbarui kartu lalu banner menawarkan **Lanjutkan** ke model, tidak mengirim diam-diam. Retry manual oleh user adalah konfirmasi untuk run_script mutasi (perintah tampil di kartu); tidak ada auto-retry tool mutasi.
- **AI bisa menulis file langsung ke Files** (iOS + Android): tool baru `save_file` (name, content, folder opsional) menulis teks UTF-8 maks 5 MB ke **Documents/MJR Files/AI/** — iOS terlihat di Files > On My iPhone > MJR Files (`UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace` di Info.plist lewat project.yml), Android ke Documents/MJR Files/AI lewat MediaStore (API 29+; API 26–28 folder eksternal khusus app). Approval seperti tool lain (Run once/always allow/Cancel) menampilkan nama + ukuran + path tujuan; nama file/folder disanitasi (path traversal `../` dan karakter ilegal ditolak), ekstensi apa adanya (.md/.sh/.py/.txt/.json dll), file sudah ada **tidak ditimpa diam-diam** — diberi suffix ` (2)`, ` (3)` dan nama final disebut di kartu. Isi file tidak dikirim ulang ke model; hasil tool hanya nama + ukuran + path. Kartu tool ada tombol **Buka** (preview/viewer) dan **Bagikan**. Blok kode di jawaban AI punya tombol **Simpan** (nama usulan dari bahasa kode, mis. `kode.py`) dan menu jawaban punya **Simpan ke Files (.md)** (nama usulan dari heading pertama) — keduanya lewat picker Files iOS (export, user pilih folder iCloud/On My iPhone sendiri) / SAF CreateDocument Android.
- **AI bisa menyimpan langsung ke menu Script** (iOS + Android): tool baru `save_script` (name, code, group opsional, kind shell/python/timpa, update_existing opsional) menyimpan ke daftar Script app dan langsung muncul di menu Script, **tidak auto-run**. Approval menampilkan nama + grup + jenis + pratinjau awal kode. Python mengikuti konvensi yang ada (default grup Python, dibungkus heredoc, tidak dobel bila sudah terbungkus), Timpa menyimpan markdown sebagai script Timpa dengan target dari komentar target bila model menyertakan, shell apa adanya termasuk shebang. Nama duplikat default suffix ` (2)`; script lama hanya ditimpa bila `update_existing` eksplisit true dan approval menampilkan **TIMPA script lama**. Hasil tool ke model hanya nama + grup + jenis + id, code tidak terkirim ulang. Kartu tool ada tombol **Buka di Script** (editor script itu) dan **Run** yang hanya membuka sheet Set & Run seperti biasa, bukan menjalankan diam-diam. System prompt membedakan tegas: `save_script` ke menu Script, `save_file` ke Files, `run_script` menjalankan di server.

## v0.3.60

- **Impor script dari Files lengkap** (iOS + Android): tombol **Impor dari Files** jelas di menu **+** daftar Script, di empty state daftar kosong, dan di dalam editor script. Daftar: multi-select (iOS document picker Files, Android SAF OpenMultipleDocuments), tiap file jadi script sendiri, tidak auto-run. Editor: satu file mengganti isi editor sesudah konfirmasi **Ganti isi editor?** bila editor tidak kosong (template Python bawaan dianggap kosong), nama file jadi nama script hanya bila nama masih kosong/default, hasil impor belum tersimpan sampai **Simpan**. Format didukung `.sh` `.bash` `.zsh` `.py` `.md` `.txt` dan file teks tanpa ekstensi (termasuk dotfile seperti `.bashrc`); ekstensi lain ditolak per file dengan alasannya. Batas **2 MB per file** dicek sebelum/selama dibaca (Android stream dibaca terbatas, iOS ukuran dicek dulu + security-scoped resource dibuka/ditutup), file binary (byte NUL) dan non-UTF8 ditolak dengan nama file + alasan (Android decode UTF-8 ketat, tidak lagi diam-diam mengganti byte rusak), satu file gagal tidak menggagalkan batch. Deteksi satu logika bersama per platform untuk daftar + editor: `.py` atau shebang python -> grup **Python** terbungkus heredoc seperti sebelumnya (tidak dobel bungkus, delimiter tabrakan diganti), `.md` -> script **Timpa** seperti sebelumnya (komentar target menang, tanpa itu editor mencari path di server, tebakan model_refusal tetap cadangan), `.sh`/`.bash`/`.zsh`/shebang shell -> grup **VM** isi apa adanya termasuk shebang, `.txt`/tanpa ekstensi mengikuti shebang selain itu shell. Isi shell/Python dinormalkan CRLF -> LF dan BOM dibuang supaya shebang tidak rusak di server; isi `.md` dipertahankan apa adanya selain BOM. Nama script dari nama file tanpa ekstensi (`.md` tetap `Timpa <file>`), duplikat terhadap daftar lama maupun sesama batch diberi suffix ` (2)`, ` (3)`, dst. Hasil impor selalu dilaporkan jumlah berhasil/gagal + baris per file (`✓ file -> nama (grup)` / `✗ file: alasan`); bila editor `.md` langsung terbuka di iOS laporan ikut sebagai catatan editor. Impor folder Restore/Timpa tidak berubah.

## v0.3.59

- **Script run tidak lagi gagal generik / sukses palsu** (iOS + Android): wrapper perintah shell diganti dari brace group `{ ...; }` menjadi subshell `( ... ) 2>&1; ec=$?; echo "[exit $ec]"`, jadi `exit`, `set -e` yang gagal, atau `exec` di dalam script hanya mengakhiri subshell — wrapper tetap mencetak marker exit dan seluruh stdout/stderr kembali ke app. Sebelumnya shell utama mati sebelum marker, iOS menampilkan "The operation couldn't be completed (Citadel.SSHClient.CommandFailed error 1)" tanpa output sama sekali padahal script yang sama jalan di Terminal. Caller Script run sekarang memakai `runCaptured()`/`execRemoteCaptured()`: hasil **ok hanya bila exit code tertangkap 0**; exit nonzero menampilkan output penuh + `[exit N]` dan ditandai gagal (termasuk staging folder Files dan mkdir backup-erofs yang gagal). Jalur Backend API ikut di-parse dari marker `[exit N]` backend. `run()`/`execRemote()` lama dipertahankan format dan semantiknya (output + marker, exit nonzero tidak throw) supaya caller metrics/container/AI run_script/extract tidak berubah; syntax error script yang tetap membunuh shell sebelum marker kini dilaporkan "Perintah selesai dengan exit code N" beserta penjelasan output tidak kembali, bukan NSError mentah Citadel.

## v0.3.58

- **Ikon gaya NeoServer menyeluruh** (iOS + Android), menggantikan Mono Ring v0.3.57 atas permintaan user dari screenshot NeoServer: daftar menu/Settings/More/panel/script/profile/forward sekarang tile squircle gradien warna jenuh dua stop diagonal + glyph putih, ukuran daftar konsisten 36pt. Pemetaan persis screenshot: **Script** tile hijau lingkaran huruf S putih, **AI Chat** tile biru sparkles putih, **Server** tile magenta hard drive putih, **Private Key** tile hijau kunci putih dengan bracket scan empat pojok, **Forward** tile biru kotak putih rounded berisi dua panah diagonal biru berlawanan, **Settings** tile hijau gear putih; destinasi lain Metrics biru cpu, Terminal hijau tua prompt, SFTP oranye folder, Container indigo cube, Pembaruan biru download. Settings: Terminal Settings hijau tua, SFTP Settings oranye, Metrics Settings biru chart, Tab Menu Order biru list, Known Hosts oranye fingerprint, Legenda ungu shield, Bookmark kuning, About abu info. Baris server Terminal/SFTP/Metrics/Container: ikon OS di tile squircle tint lembut warna distro (Ubuntu Circle of Friends oranye di peach), titik status hijau, badge **Jump** oranye lembut, tombol terminal kanan lingkaran biru sangat muda glyph terminal biru; **Local** tile tint lembut laptop+phone biru. Form/context menu tetap plain outline berwarna aksen supaya tidak ramai. Notification ala NeoServer tidak dibuat karena fiturnya tidak ada. Komponen pusat `MJRIcons` diubah (tile/provider/file/plain), jadi semua permukaan ikut satu gaya; token warna hex sama persis iOS/Android.
- **Tab bar iOS native sistem**: pil custom dibuang, sekarang `TabView` native — di iOS 26+ otomatis Liquid Glass tab bar bawaan dengan `tabBarMinimizeBehavior(.onScrollDown)` (di-guard `#available(iOS 26.0, *)`, deployment target tetap 17.0), di iOS <26 TabView native biasa. 4 destinasi teratas Tab Menu Order + More tetap dinamis (ForEach + tag), badge Pembaruan native (di tab Pembaruan bila masuk tab bar, selain itu di More), ikon thin outline terpilih biru, label selalu tampil. Android tetap NavigationBar Material native.

## v0.3.57

- Pembaruan app langsung dari GitHub (iOS + Android): menu **More > Pembaruan** mengecek rilis terbaru repo `bangmujer/mjr-files` lewat GitHub API tanpa token/cookie (User-Agent `MJRFiles`), membandingkan semver dengan versi app sekarang, dan menampilkan versi sekarang/terbaru, tanggal rilis, ukuran file platform ini, catatan rilis markdown, status **Terakhir dicek**, serta tombol **Cek Pembaruan**. Hasil cek di-cache; cek otomatis saat app dibuka maksimal sekali per 6 jam dan bisa dimatikan di layar Pembaruan. Error jaringan dan rate limit GitHub API ditampilkan jelas dengan tombol **Coba lagi**. Ada versi baru: badge di tab More + titik merah di baris Pembaruan + banner di layar Pembaruan. Sudah sama: pesan "Sudah versi terbaru". Versi dev lebih baru dari rilis ditampilkan apa adanya tanpa downgrade paksa (unduh rilis tetap boleh). Tombol **Unduh Pembaruan** mengunduh asset platform ini (`MJR-Files.ipa`/`MJR-Files.apk`) dengan progress persen dan tombol batal. iOS: IPA tersimpan ke Documents (kelihatan di Files), lalu **Bagikan ke TrollStore** lewat share sheet atau **Buka TrollStore** — iOS tidak bisa memasang IPA sendiri dari dalam app, jadi tidak ada tombol pasang palsu. Android: APK tersimpan ke folder Downloads app, tombol **Pasang** membuka installer paket sistem (FileProvider), izin install unknown apps diminta dulu bila belum diberikan.
- Ikon tab bar outline tipis di mode terang dan gelap (iOS + Android): Metrics/Terminal/SFTP/Container/More dan destinasi lain yang naik ke tab bar memakai ikon outline non-fill (SF Symbols weight light di iOS, Material Outlined di Android), tidak terpilih hitam/putih mengikuti tema, terpilih biru aksen termasuk folder SFTP yang tetap outline. iOS tab bar jadi pil custom supaya sistem tidak mengubah ikon terpilih jadi filled/tebal; badge Pembaruan di More tetap ada (dan di tab Pembaruan bila destinasi itu masuk tab bar).
- Metrics Settings lengkap gaya NeoServer dan semuanya berfungsi nyata (iOS + Android, persisten): **Temperature Unit** °C/°F mengonversi suhu sensor server yang ditampilkan di kartu/detail bila server melaporkan suhu thermal/hwmon, **Storage Unit** Decimal (1000)/Binary (1024) mengubah format total memory/disk dan rate network/I/O, **Auto Refresh Duration** 2/5/10/30 detik/mati mengatur interval koleksi metrics, **Show Latency** mengukur latency TCP nyata ke host:port SSH dan menampilkannya per kartu/detail, **Move Offline Servers to Bottom** mengurut server error ke bawah, **Show Summary Card** menampilkan kartu ringkasan online/offline + rata-rata CPU/memory/disk dari data server nyata, **Start Metrics on Launch** mulai koleksi sejak app dibuka walau tab Metrics belum dibuka dan pause saat background, **Open Single Server in Full View** langsung membuka detail metrics penuh bila hanya satu server SSH tersimpan. Koleksi metrics dipusatkan (collector bersama) supaya kartu, summary, urutan offline, dan detail memakai data yang sama; kartu metrics bisa diketuk membuka detail penuh. Menu Settings gaya NeoServer: baris ikon warna Terminal/SFTP/Metrics Settings, Tab Menu Order, Known Hosts, lalu App Color Scheme/Bookmark/Pembaruan/About (Language/Accent tidak ditambah karena belum ada fiturnya, tidak dibuat pajangan).
- **Metrics setara NeoServer** (iOS + Android): daftar Metrics dapat chip filter **ALL + group**, kartu per server ikon OS + nama + titik online/nama OS + **Uptime … ›** di kanan, dan seluruh kartu termasuk area Uptime bisa diketuk membuka detail server itu. Isi kartu ring CPU % + cores, Memory % + total, Disk % + total, panel Network down/up dan I/O read/write dengan **sparkline garis dua seri** dari riwayat 60 sampel collector (reset bila server restart/uptime mundur), warna ring hijau/kuning/merah; Summary Card dan Metrics Settings tetap jalan, urutan offline-ke-bawah dan group order dihormati, profile Backend API ikut tampil. Detail server: header nama + aksi SFTP/Terminal/Edit Server, kartu OS + hostname + uptime, ring CPU/Memory/Disk/Load, bar Load 1m/5m/15m, quick actions berfungsi **Process List** (proses nyata PID/CPU/MEM/command, refresh, kill SIGTERM dengan konfirmasi), **SFTP**, **TCP Ping** (5× latency dari HP, min/avg/max, catatan bukan lewat bastion), **Traffic Stats** (RX/TX total per interface sejak boot), **IP Address** (IP interface + egress; IP publik hanya ditampilkan bila egress benar-benar publik, selain itu "tidak diketahui" tanpa layanan pihak ketiga). Seksi collapsible: **CPU** (% total, model + cores, breakdown user/system/wa/hi/si/steal/nice/idle, grafik riwayat, bar per-core), **Memory** (used/total %, bar used/buff-cache/free, Swap, grafik), **Disk** (mount nyata path/device/fstype/volume/bar, tabel READ/WRITE IOPS/WAIT/SPEED/TOTAL dari delta `/proc/diskstats`; ringkasan Disk memakai mount total terbesar di luar tmpfs/devtmpfs dan menyebut mount-nya, bukan overlay `/` kecil), **Network Interface** (rate total, grafik, per-interface badge Default, DOWN/UP rate + total, tap detail IP/MAC/MTU/status), **Network Protocol** (TCP/IP/UDP/ICMP dari delta `/proc/net/snmp` berlabel interval nyata; nilai yang kernel tidak sediakan tampil `-`, bukan 0 palsu). Collector satu script SSH efisien dua snapshot selang 1 detik (`/proc/stat`, meminfo, loadavg, uptime, os-release, cpuinfo, df, diskstats, net/dev, net/snmp, route) lewat jalur bastion/failover/proxy yang sama; server non-Linux menampilkan yang tersedia + pesan jujur bagian yang tidak tersedia.
- **Tab Menu Order** dari Settings (iOS + Android): daftar drag-reorder semua destinasi yang benar-benar ada — Metrics, Terminal, SFTP, Container, Server, Forward, Script, AI Chat, Private Key, Pembaruan, Settings — dengan ikon outline biru + handle drag dan label Tab bar/More. 4 teratas jadi tab bar, More selalu terakhir, sisanya tampil urut di menu More. Urutan persisten, langsung berlaku tanpa restart app, ada tombol **Reset ke Bawaan** dan catatan "4 teratas tampil di tab bar". Safety Templates tidak masuk daftar karena layarnya butuh profile/Remote aktif; Notification ala NeoServer tidak ditampilkan karena fiturnya tidak ada. Urutan tersimpan versi lama otomatis menyisipkan Server sesudah Container dan Forward sesudah Server.


- Menu **Server** gaya NeoServer (iOS + Android, masuk More + Tab Menu Order): segmented **Server/Group** + tombol tambah. Tab Server: chip filter ALL + nama group, daftar server SSH ikon OS, nama, badge oranye **Jump** bila memakai bastion, `user@host:port`, tap membuka Edit Server, drag/tombol reorder — urutan server yang sama dipakai daftar SFTP, Metrics, dan Container. Tab Group: search, daftar group ikon layers + nama + anggota + jumlah, tambah/edit/hapus group, assign server ke group (checklist), reorder group dan anggota. Edit Server lengkap: Name, Host, Port, User Name, segmented Password/Private Key + picker private key tersimpan (editor PEM manual tetap ada), Advanced berisi SFTP Default DIR (folder awal SFTP), Enable Metrics, Enable Container, Container Type **Docker/Podman** (perintah dan label benar-benar mengikuti engine terpilih), Group, Proxy, Bastion Server, Failover, WOL MAC + tombol **Wake** (magic packet UDP broadcast port 9), Startup Script (dijalankan tiap terminal dibuka), dan tmux auto-attach. Enable Metrics/Container benar-benar memfilter daftar Metrics/Container. Profile lama tetap terbaca (field baru opsional/default), kredensial tetap Keychain/EncryptedSharedPreferences dan tidak dilog.
- **Jump/Bastion nyata (ProxyJump)** iOS + Android: koneksi SSH target dibuka lewat channel direct-tcpip bastion, berlaku untuk SFTP, Terminal, Metrics, Container, Script run, AI run_script, dan Forward. iOS memakai `jump(to:)` Citadel/NIOSSH; Android memakai sesi JSch bastion + local port forwarding ephemeral `127.0.0.1:0` ke target lalu sesi target ke port itu dengan auth dan pin host-key target asli. Bastion dan target login masing-masing dengan password/private key profile-nya, host key TOFU per hop/endpoint, rantai bastion bertingkat rekursif dengan deteksi siklus dan bastion hilang, hop ditahan selama koneksi target hidup dan ditutup urut target → forwarding → bastion. **Failover**: primary gagal unreachable/timeout, backup dicoba sekali (host backup kosong = host+port utama lewat bastion failover; host terisi memakai port backup atau 22), status/error menyebut jalur yang dipakai; gagal auth, private key, atau host key berubah tidak failover. Bastion wajib mengizinkan TCP forwarding di servernya.
- **Proxy SOCKS5 / HTTP CONNECT nyata** per profile (iOS + Android) untuk hop terluar (bastion terluar bila ada bastion, target bila tanpa bastion; hop jump berikutnya lewat direct-tcpip): host/port/user/password, auth SOCKS5 RFC1929 dan HTTP Basic, error proxy ditampilkan jelas. Android memakai ProxySOCKS5/ProxyHTTP JSch; iOS memakai transport NIO custom (handshake SOCKS5/HTTP CONNECT) lalu SSH Citadel di atas channel itu, termasuk meneruskan byte banner SSH yang tiba sepaket reply proxy. Batas iOS: target IPv6 literal ke SOCKS5 dikirim bentuk domain (resolusi di proxy).
- Menu **Forward** gaya NeoServer (iOS + Android, masuk More + Tab Menu Order): search nama/port/server, tombol tambah, empty state **No Forward Rules**, QUICK START grid 3 kolom (SOCKS5 Proxy :1080, Web :80, MySQL :3306, PostgreSQL :5432, Redis :6379, MongoDB :27017, Jupyter :8888, VNC :5900, Reverse Tunnel :8080) yang membuka form terisi. Tiga tipe rule nyata memakai jalur SSH yang sama termasuk bastion chain/proxy/failover: **Local** (bind lokal HP → target host:port dari sisi server), **Dynamic SOCKS5** (proxy SOCKS5 lokal sendiri, CONNECT IPv4/domain/IPv6, UDP ASSOCIATE ditolak jujur), **Remote/Reverse** (port dengar di server → layanan lokal HP/LAN; butuh AllowTcpForwarding, bind non-loopback butuh GatewayPorts). Form nama/tipe/server/bind/target/auto-start/keterangan, daftar rule status jalan/mati/error/reconnecting + pesan, Start/Stop, edit/hapus/duplikat, alamat dengar → tujuan + server, koneksi aktif + byte naik/turun terukur (Android Remote: statistik tidak diekspos JSch, tampil "-"), salin alamat, buka browser untuk rule Web/HTTP. Rule persisten, port bentrok error jelas, SSH putus reconnect otomatis backoff 2/5/10/30 detik selama app hidup, stop bersih. Android: foreground service notification selama tunnel aktif + aksi Stop All (batas dataSync Android 15 ±6 jam/24 jam menghentikan tunnel bersih). iOS jujur: tunnel bisa berhenti saat app di-suspend background, status terakhir tampil dan rule berjalan/auto-start disambung ulang otomatis saat app kembali foreground. Bind lokal port <1024 bisa ditolak sistem (terutama Android tanpa root) — error ditampilkan apa adanya, preset Web :80 tidak diganti diam-diam.
- **SSH Agent Forwarding**: Android nyata lewat JSch `setAgentForwarding` pada channel terminal/exec, default mati, hanya mode private key, dengan peringatan jujur bahwa JSch tidak menyediakan konfirmasi per request sehingga server dapat meminta tanda tangan key selama sesi berjalan — hanya untuk server tepercaya. iOS toggle nonaktif dengan alasan persis: Citadel/NIOSSH tidak punya channel `auth-agent@openssh.com` dan tidak ada API publik mengirim `auth-agent-req@openssh.com`; butuh fork Citadel/NIOSSH, jadi tidak dipura-purakan. **Mosh tidak ditambahkan** (butuh port mosh-client terpisah); pengganti praktisnya toggle **tmux auto-attach (pengganti praktis Mosh)** default mati — terminal menyambung sesi tmux `mjr` di server bila tmux ada sehingga reconnect kembali ke sesi yang sama, tetap SSH/TCP bukan Mosh, startup script berjalan di dalam tmux tiap terminal dibuka.

- **Ikon Opsi F Mono Ring menyeluruh** (iOS + Android): semua ikon daftar/menu sekarang satu bahasa — glyph outline monokrom hitam/putih mengikuti tema di dalam cincin tipis abu dengan satu titik aksen warna kecil per fitur (token warna sama iOS/Android), varian plain outline untuk form/context menu, tab bar mono tetap seperti sebelumnya. Tile gradien/solid klasik glyph putih di Settings, Metrics Settings, modul panel, script, profile, forward rule, dan AI attach dihapus; Android ikon Filled diganti Outlined menyeluruh kecuali status play/stop/terpilih. Yang tadinya tanpa ikon sekarang berikon: semua field/seksi Edit Server + picker tipe profile (glyph beda cPanel/DirectAdmin/Plesk/FTP/WebDAV/S3/Cloudflare/Backend API/VPS), context menu File Manager cPanel/RemoteBrowser/Hosts/browser + selection toolbar, preset/rule/form Forward + ikon status terpisah, quick action Metrics dengan warna identitas + header seksi Android, container/service/menu, header seksi form/detail, slash-menu/history/skills/sent AI Chat, tile monogram provider AI + ikon per tool, kuota panel, legenda keamanan ikon per level, baris/tombol Pembaruan, sesi + quick-command Terminal, seksi Private Key (key) dibedakan dari Known Hosts (touchid/Fingerprint), dan empty state satu komponen berikon di semua layar. Ikon tipe file satu fungsi bersama untuk SFTP/cPanel/Remote/Local/Bookmark: folder, gambar, video, audio, arsip, PDF, teks, markdown, kode, shell, Python, JSON, config, database, key, cert, executable, symlink, hidden, plus badge ekstensi ambigu. Script beda ikon per tipe Shell/Python/.md Timpa/folder/builtin. Android akhirnya punya **launcher icon** dari AppIcon iOS (adaptive icon + mipmap semua densitas + round icon) dan ikon notifikasi Forward sendiri (bukan ikon upload sistem); Settings Android dapat baris **Legenda Keamanan** yang tadinya hilang; About memakai logo app asli. Toolbar konsisten `ellipsis.circle` iOS / MoreVert Android, tombol ikon tanpa teks punya accessibility label, ikon dekoratif disembunyikan dari pembaca layar.
- **FTPS eksplisit AUTH TLS nyata** (iOS + Android): profile FTP sekarang pilihan mode **FTP biasa** (port 21), **FTPS eksplisit (AUTH TLS)** port 21, dan **FTPS implisit** port 990; profile lama tetap terbaca (mode lama `ftps`/port 990 = implisit, selain itu biasa). Eksplisit: connect plain, baca banner, `AUTH TLS`, TLS handshake channel kontrol dengan validasi sertifikat + hostname, `PBSZ 0`, `PROT P` (data TLS) sebagai bawaan, login hanya sesudah TLS, lalu EPSV/PASV dengan data channel TLS memakai session reuse konteks yang sama bila server mewajibkannya. **PROT C** (data tidak terenkripsi) hanya bila user memilihnya eksplisit di editor dengan peringatan merah; login tetap TLS. Sertifikat self-signed/tidak valid tidak diterima diam-diam: dialog konfirmasi menampilkan fingerprint SHA-256 + subjek + alasan, user menyetujui baru pin disimpan per profile (TOFU) dan koneksi diulang; pin yang berubah ditolak dengan pesan jelas dan pin bisa dihapus di editor. Error dibedakan persis: AUTH TLS ditolak server, PBSZ/PROT P ditolak (tidak downgrade diam-diam ke PROT C/plain), sertifikat tidak cocok/pin berubah, data TLS gagal padahal kontrol OK (session reuse/firewall), login gagal. Mode eksplisit tidak pernah turun diam-diam ke FTP biasa. **Tes Koneksi** melaporkan mode + versi TLS + cipher + PROT + jumlah item folder awal. iOS memakai socket POSIX + SecureTransport karena NWConnection tidak bisa upgrade socket plain ke TLS di tengah koneksi; Android memakai SSLSocket dengan trust manager pin yang sama.
- **cPanel File Manager: file biner/besar tidak lagi lewat `get_file_content`** (iOS + Android): unduh/edit file biner (zip/arsip, PDF, gambar, video, audio, exe/apk/ipa, database, office, font, dll) atau ukuran di atas 2 MB, dan unggah biner atau di atas 5 MB, tidak dikirim lewat jalur teks UAPI yang merusak biner. Sebagai gantinya tampil dialog jalur FTP/SFTP: pilih profile FTP/SFTP tersimpan yang host-nya cocok (exact/subdomain) untuk membuka browser profile itu di folder yang sama (path relatif FTP, atau digabung folder awal SFTP; pemetaan `public_html` dicoba apa adanya — bila root akun FTP bukan home cPanel, folder bisa perlu dikoreksi manual), atau buat profile FTP baru terisi host cPanel + user cPanel + folder saat ini + mode FTPS eksplisit PROT P, password tetap user isi sendiri di editor (tidak disalin dari token cPanel). File teks kecil tetap lewat File Manager seperti sebelumnya.
- **Objek R2 Cloudflare lewat profil S3** (iOS + Android): kartu **Objek R2** di panel Cloudflare punya tombol **Buka lewat profil S3**. App mencoba membaca account ID dari token (daftar accounts, fallback zone) untuk menyusun endpoint `https://<account-id>.r2.cloudflarestorage.com` region `auto`; bila token tidak bisa membaca account ID, dialog mengatakannya terus terang dan endpoint diisi manual. Profile S3 tersimpan bisa dipilih (yang endpoint-nya cocok account ID diurutkan atas) dan langsung dibuka browser-nya, atau buat profile S3 baru terisi nama **R2 Cloudflare** + endpoint + region auto — access key/secret tetap kosong untuk user isi sendiri di editor, tidak pernah diminta lewat chat.
- **Pencarian path `.md` di seluruh filesystem server** (iOS + Android), menggantikan batas lama `/opt/hatch-private` + `~/workspace` + `/opt` berkedalaman terbatas: nama file dicari persis sama mulai dari `/` tanpa batas kedalaman praktis. Bertahap supaya tetap cepat dan aman: tahap 1 `plocate`/`locate` bila database ada untuk kandidat instan (diverifikasi file-nya benar ada, file reguler, nama persis), hasilnya langsung tampil selagi tahap 2 jalan; tahap 2 jalan filesystem penuh (`os.walk` dari `/`, tidak mengikuti symlink folder) dengan prune `/proc` `/sys` `/dev` `/run` `/snap` dan mount jaringan (nfs/cifs/smb/sshfs/ceph/gluster/9p dari `/proc/mounts`), mengecualikan copy bindmount, `backup-erofs`, `decompress`, `.git`, `node_modules`, folder masuk akal (`workspace`/`home`/`opt`/`srv`/`data`) didahulukan tiap level, batas internal ±100 detik + maksimal 200 hasil, hasil parsial tetap ditampilkan bila timeout/penuh dengan catatan jujur, indikator tahap + tombol Batalkan (hasil telat dibuang; exec SSH/API yang sudah jalan tidak bisa dibatalkan dari klien). Kandidat diurutkan paling masuk akal: path `model_refusal_response.md` asli paling atas, bukan cache/tmp, path lebih pendek, mtime lebih baru. Komentar target C di awal file tetap prioritas dan tidak berubah. Profile panel non-shell sekarang ikut bisa dicari lewat kemampuan panelnya: cPanel (list rekursif `public_html` lalu root), FTP/WebDAV/S3 (list rekursif dari root/bucket) dengan batas 400 folder + kedalaman 14 + 200 hasil + batal antar-folder, hasil disebut relatif terhadap root panel; panel DirectAdmin/Plesk/Cloudflare yang tidak punya pencarian file menampilkan pesan jelas untuk memilih profile shell SSH/Backend API demi pencarian seluruh server, tidak diam-diam manual. Satu hasil hanya mengisi otomatis bila path target belum diubah manual; banyak hasil tetap pemilih tap-untuk-pakai yang langsung tersimpan.

## v0.3.56

- Impor `.md` path target otomatis A+C (iOS + Android): komentar `<!-- target: /path/absolut/file.md -->` (atau `<!-- target=/path -->`) di awal file langsung mengisi path target script Timpa, isi file tidak diubah. Tanpa komentar, editor yang terbuka sesudah impor langsung mencari file bernama persis sama di server profile shell aktif (SSH/Backend API `/api/exec`; profile panel non-shell dilewati, belum ada profile = manual seperti sebelumnya) di `/opt/hatch-private`, `~/workspace`, dan `/opt` dengan batas waktu internal 18 detik + kedalaman terbatas, mengecualikan `~/workspace/bindmount/`, `backup-erofs`, `decompress`, `.git`, dan `node_modules`. Ketemu tepat satu: path terisi otomatis dan langsung tersimpan ke daftar script (editor tetap terbuka untuk konfirmasi, Batal tidak menghilangkannya; path yang sudah diubah manual tidak ditimpa, hasilnya ditawarkan sebagai tombol). Ketemu banyak: pemilih daftar path + ukuran + tanggal, tap memilih dan tersimpan. Tidak ketemu/gagal/timeout/dibatalkan: pesan jelas di editor, path kosong manual seperti sebelumnya (tebakan `model_refusal` dipertahankan sebagai cadangan), tombol **Cari path di server** + pilihan server bila profile shell lebih dari satu untuk cari ulang, pencarian async tidak memblok UI dan editor bisa ditutup kapan pun. Impor `.sh`/`.py`/folder tidak berubah.
- README.md dibuat ulang mencontoh gaya/struktur README MJR Browser (tagline, badge release/lisensi/platform/build, Fitur Utama per area, tabel platform, instalasi IPA TrollStore/APK + backend, build GitHub Actions, batasan jujur, privasi & keamanan, dokumentasi, struktur repo) dengan isi fitur MJR Files terkini; ikon memakai AppIcon yang memang ada di repo, tanpa screenshot karangan. Sisa Flutter lama di `app/` diaudit untuk dihapus terpisah (CI sudah native murni: `android-native` + `ios-native`); referensi Flutter di `.gitignore` dibersihkan, penyebutan historis di changelog lama dipertahankan sebagai sejarah.

## v0.3.55

- Template Python di menu Script + impor file `.py` (iOS + Android): menu **+** di Script sekarang punya dua pilihan, **Add Script Shell** (kosong seperti sebelumnya) dan **Add Script Python** (nama kosong, grup `Python`, code terisi kerangka heredoc `python3 - <<'PYEOF'` + `import os, platform` + print contoh + komentar, tinggal isi kode Python di tengahnya lalu Run ke server terpilih). Label impor jadi **Impor File (.md/.sh/.py)**: file `.py` yang diimpor otomatis dibungkus heredoc yang sama (newline sebelum delimiter dipastikan ada; bila isi file mengandung baris `PYEOF` persis, delimiter diganti `MJRPYEOF` supaya tidak putus di tengah), nama script dari nama file tanpa `.py`, masuk grup `Python`, langsung bisa Run. File `.py` yang isinya sudah terbungkus heredoc tidak dibungkus dobel, dan edit script Python tampil apa adanya. Impor `.sh` tetap mentah grup VM, `.md` tetap script Timpa.

## v0.3.54

- Fix daftar folder basi sesudah compress/decompress (iOS + Android): hasil arsip sebelumnya tidak muncul di folder yang sedang dibuka sampai back lalu masuk lagi, karena `load()` daftar folder jalan sebagai task lepas tanpa penanda urutan — hasil load lama (buka folder/pull-refresh) bisa datang belakangan dan menimpa daftar baru, dan indikator "Mengompres…" mati sebelum refresh selesai. Sekarang load daftar folder diberi generasi: hanya hasil load terakhir yang boleh menulis daftar, hasil basi dibuang (berlaku semua pemanggil: compress/decompress/hapus/rename/upload/buat file-folder/move/copy/bind mount/pull-refresh/buka folder, termasuk File Manager cPanel dan browser panel FTP/WebDAV/S3 Android). Operasi mutasi menunggu refresh selesai sebelum indikator sibuk mati. Sesudah compress/decompress selesai ada pesan menyebut nama hasil (path penuh bila hasil jatuh di folder lain, mis. fallback backup-erofs/decompress karena folder induk EROFS), baris hasil di-highlight dengan badge "Baru" dan daftar auto-scroll ke baris itu bila hasil ada di folder saat ini; highlight hilang sendiri sesudah 10 detik. Perilaku lain tidak berubah.

## v0.3.53

- Retry kirim ulang + edit pesan di AI Chat (iOS + Android), supaya error API tidak menumpuk seperti screenshot model tidak ada: bubble error sekarang punya tombol jelas **Coba lagi** (ikon retry, kirim ulang prompt user terakhir sebelum error itu; item error dan semua item sesudah prompt itu dibuang dulu, jadi gagal lagi pun hanya satu bubble error baru) dan **Edit pesan** (mengedit prompt user sebelum error itu). Pesan user bisa diedit lewat long-press/context menu **Edit pesan** dan ikon pensil kecil di bawah bubble user terakhir; sheet/dialog edit terisi teks lama dengan tombol **Kirim ulang** + **Batal** — kirim ulang mengganti teks pesan itu, membuang semua item sesudahnya (jawaban/reasoning/alat/error lama), memotong history API konsisten sampai entri user itu (content history ikut diganti, bagian gambar lampiran dipertahankan, lampiran pesan lama tetap ikut), lalu loop agen jalan lagi dari prompt hasil edit. Bar aksi jawaban AI terakhir dapat ikon **retry** langsung sesudah titik 3 (selain Buat ulang jawaban di dalam menu titik 3). Saat streaming/loop berjalan tombol retry/edit nonaktif (pensil disembunyikan, tombol error disabled, menu Edit disabled). Sesi lama tetap kompatibel, termasuk sesi tanpa entri history user yang cocok (entri prompt dibangun ulang dari item-nya).

## v0.3.52

- Fix compile iOS run #294 (APK sudah sukses), tanpa ubah perilaku bar aksi: `AIItemView` punya init kustom `init(item:initiallyExpanded:)` di badan struct yang menekan memberwise init, padahal call site bar aksi v0.3.51 mengirim `onFeedback`/`onReaction`/`onRegenerate` — tidak ada init yang cocok sehingga compiler timeout "unable to type-check this expression in reasonable time" di call `AIItemView(`. Init eksplisit sekarang memuat semua parameter bertipe jelas; body `AIItemView` dipecah jadi `userBubble`/`errorBubble`/`assistantBubble`, body `AIAssistantActionBar` dipecah per tombol (salin/like/dislike/speaker/bagikan/menu titik 3), dan baris pesan dibuat lewat `itemRow(offset:item:)` dengan closure bertipe eksplisit (ternary regenerate diganti if). Perilaku salin/like/dislike/speaker/bagikan/titik 3/reaksi emoji sama persis.

## Backend (belum rilis app)

- Tambah endpoint `POST /api/exec` di `backend/server.py`: app mode Backend API selama ini memanggil endpoint ini untuk run_script/execRemote (body JSON `{"command": ...}`, header `Authorization: Bearer <token pairing>`), tapi backend belum punya route-nya sehingga balas 404 "endpoint tidak ditemukan". Sekarang perintah dijalankan `/bin/sh -c` dengan timeout default 120 detik (bisa diminta sampai 600), respons teks mentah stdout+stderr gabungan diakhiri baris `[exit N]` persis format jalur SSH (app mencari marker seperti MJR_PATCH_OK/MJR_PATHCHECK di dalamnya, jadi tidak dibungkus JSON), output dibatasi 2 MB (kepala+ekor disimpan), timeout membunuh process group dan balas `[exit 124]`. Auth sama seperti `/api/*` lain: tanpa token perangkat yang sah ditolak 401. App tidak berubah, jadi tidak ada bump versi.

## v0.3.51

- Bar aksi gaya ChatGPT di bawah tiap jawaban AI selesai (bukan streaming/reasoning/kartu alat), iOS + Android: ikon kecil abu **Salin** (teks markdown jawaban, berubah centang sesaat), **Like/Dislike** toggle eksklusif tersimpan per pesan di sesi (ikon terisi saat aktif, tap lagi batal), **Speaker** TTS bawaan (AVSpeechSynthesizer iOS / TextToSpeech Android, bahasa Indonesia bila suara tersedia, tap lagi stop, ikon berubah saat bicara, teks dibersihkan dari markdown dan blok kode tidak dibacakan mentah), **Bagikan** share sheet teks jawaban, dan **titik 3**: reaksi emoji 👍❤️😂😮😢🔥 (chip reaksi tampil di pesan, tersimpan, tap chip/menu yang sama menghapus), **Buat ulang jawaban** (hanya jawaban AI terakhir: item sesudah pesan user terakhir dibuang, history API dipotong sampai prompt itu, loop jalan lagi; loop agen Android dipisah dari `send()` jadi `launchAgentLoop()`), **Salin markdown**, **Ekspor .md** (file `jawaban-ai.md` lewat share sheet; Android FileProvider + `file_paths.xml` baru). Pesan user: long-press/context menu Salin + reaksi emoji, chip reaksi sama. Feedback/reaksi field opsional di `AIItem` (iOS) dan kunci JSON baru (Android), sesi lama tetap terbaca. Tema terang/gelap mengikuti sistem.

## v0.3.50

- Fix compile Android run #291 (iOS sudah sukses di run itu), tanpa ubah fitur: `AIMarkdownBlocksView` di `AIMarkdown.kt` tadinya fungsi publik yang parameternya `List<AIMDBlock>`, padahal `AIMDBlock` adalah sealed class private-in-file, sehingga Kotlin menolaknya ("Function 'public' exposes its 'private-in-file' parameter type"). Fungsi itu hanya dipakai di dalam file yang sama (dari `AIMarkdownView` dan tampilan "Lihat selengkapnya"), jadi visibilitasnya diturunkan jadi `private fun` agar konsisten dengan tipe parameternya; `AIMDBlock` tetap private. Pola sama diaudit di file Android baru (AIChat/AIMarkdown/AIProviders/Panels): satu-satunya tipe private lain, `AIWebResult` di AIChat, hanya dipakai fungsi private `aiWebGet`, jadi bersih.

## v0.3.49

- Chat panjang sekarang langsung terlipat **"Lihat selengkapnya"**: pesan user dan jawaban AI yang lebih dari 12 baris atau 900 karakter tampil terpotong rapi (blok markdown awal utuh sampai ±650 karakter, fade di bawah) dengan tombol Lihat selengkapnya untuk expand penuh dan Sembunyikan untuk melipat lagi. Pemotongan per blok markdown, jadi blok kode/tabel tidak dibelah di tengah sampai rusak — paragraf tunggal sangat panjang dipotong di batas kata, kode/tabel tunggal sangat panjang dibatasi tinggi tampilnya. Markdown/tabel/kode/gambar di dalam tetap render benar saat expand, lampiran path panjang di bubble user ikut aturan sama. Pesan yang sedang streaming tidak dilipat sampai selesai; pesan terakhir yang baru selesai tampil penuh sekali lalu bisa dilipat manual, pesan lama terlipat (iOS + Android).

## v0.3.48

- Reasoning model AI Chat tidak lagi memenuhi layar sebagai paragraf jawaban: field reasoning terpisah dari provider (`reasoning_content`/`reasoning`/`thinking` OpenAI-compatible termasuk DeepSeek/Qwen, thinking block + `thinking_delta` Claude, part `thought` Gemini) dipisah dari content sejak streaming maupun respons JSON utuh, tampil sebagai pill ringkas abu terlipat default "Thinking n.n s · n baris" (live "Thinking… · n baris"), ketuk untuk expand isi reasoning, ketuk lagi melipat. Reasoning disimpan sebagai item sesi terpisah supaya tampil ulang, dan tidak dikirim balik ke provider sebagai assistant content (field reasoning dibuang dari message history). Provider/model yang mencampur reasoning ke content tanpa field terpisah tidak ditebak pemotongannya; system prompt sekarang meminta model tidak menulis reasoning/monolog internal ("The user says...", "Let me check...") di jawaban akhir. Jawaban akhir tetap markdown rapi seperti sebelumnya.
- Composer AI Chat: tombol + fixed di kiri dan tombol kirim/stop fixed di kanan, tidak ikut kegeser lagi; hanya chip tengah (/ , Plan, Skills, chip server SFTP, chip token) yang scroll horizontal, dengan fade di kedua tepi area scroll dan chip pertama tidak kepotong (iOS + Android).

## v0.3.47

- Fix compile run #288 dua platform, tanpa ubah fitur. Android: `activeSkills` di AI Chat tadinya `val` lokal bergustom getter (properti lokal Kotlin tidak boleh punya getter, memicu Unresolved get/return prohibited/must be initialized) diganti fungsi `activeSkills()`; definisi tool `browser_action` kurang satu kurung tutup sehingga `.put(panelToolDef(...))` menempel ke JSONObject (no candidate put + syntax error) ditambah kurungnya. iOS: interpolasi string multi-baris di PanelsViews (query cPanel/Cloudflare + S3) diekstrak jadi variabel `encoded` sebelum string-nya; operator range `..<` di awal baris lanjutan di AIMarkdown/AIProviders (spasi operator tidak konsisten, Expected ',' separator) ditulis sebaris dengan operand-nya. Pola sama diaudit di semua file Swift/Kotlin terkait dan bersih (iOS + Android).

## v0.3.46

- Tekan area kosong menurunkan keyboard: di AI Chat, tap area kosong/daftar pesan menutup keyboard dan scroll pesan menurunkannya secara interaktif (iOS `scrollDismissesKeyboard(.interactively)` di root semua tab + tap gesture simultan di area pesan yang tidak menghalangi tap kartu/link/tombol maupun scroll; Android tap area kosong = clear focus + hide IME lewat clickable tanpa indikasi di kontainer, jadi tap kolom teks/kartu/tombol dikonsumsi anaknya dan tidak ikut menutup). Pola sama diterapkan di layar yang masuk akal: tambah/edit profil semua panel, dashboard + dialog aksi panel (cPanel/DirectAdmin/Plesk/Cloudflare), editor script, dan pencarian server — di iOS lewat scroll interaktif root yang mencakup form/pencarian/editor script. Composer dan kolom tetap bisa diketuk lagi buat menaikkan keyboard (iOS + Android).

## v0.3.45

- Token AI Chat sekarang dihitung **per chat** dan murni dari `usage` resmi server, bukan tebakan: tiap request diakumulasi ke sesi chat itu (persisten, ikut tersimpan bersama sesi) dan ke total semua chat — Input, Cached Input, Output, Total, jumlah Requests, konteks terakhir. Chip token di composer = total chat ini (belum ada data server tampil "—"), ketuk membuka Token Usage berisi bagian **Chat ini** + **Semua chat** dengan angka persis. Sumbernya: OpenAI-compatible `usage.prompt_tokens/completion_tokens/total_tokens` (+ `prompt_tokens_details.cached_tokens`), Claude `usage.input_tokens/output_tokens/cache_read_input_tokens` (cache creation ikut input), Gemini `usage` endpoint OpenAI-compatible atau `usageMetadata` native bila provider mengirimnya. Streaming mengambil usage chunk terakhir; `stream_options.include_usage` hanya dikirim ke preset resmi OpenAI/Gemini, ArxPays/Custom tidak dikirimi field itu dan memakai usage yang provider kirim sukarela. Provider/model yang tidak melaporkan usage: request dicatat **"Tidak dilaporkan server"** dan tokennya tidak dihitung sama sekali — tidak ada estimasi lokal. Sesi lama sebelum versi ini tampil belum ada data server untuk chat itu. Reset di Chat Settings sekarang khusus total semua chat, data per chat tetap (iOS + Android).

## v0.3.44

- Kartu alat AI Chat jadi **Terminal Mini** (opsi B) untuk semua alat (Run script, Browser/web_search/web_fetch/browser_action, cPanel/DirectAdmin/Plesk/Cloudflare): satu kartu gelap kecil lebar maks 85% rata kiri, tidak full layar — header tiga titik merah/kuning/hijau + ikon + judul alat + pil status/durasi (waiting oranye, running biru, selesai hijau, gagal merah, cancelled abu), isi maks 3 baris monospaced hijau terpotong, footer **Tool output · n baris** + chevron + **Copy** (menyalin output, atau script bila output kosong; berubah "Disalin"). Tap header/footer/isi mini membuka expand penuh (script/aksi + Tool output lengkap, bisa diseleksi di iOS), tap lagi melipat ke mini. Kartu Tool output terpisah dilebur ke kartu ini. Persetujuan per tool tidak berubah.
- AI Chat sekarang mengikuti tema HP, tidak lagi dipaksa terang: mode terang chat terang gaya Opsi B dengan kartu terminal gelap kontras seperti mockup; mode gelap chat ikut gelap (latar, header/composer material, bubble user, teks markdown, tabel markdown menyesuaikan) dan kartu Terminal Mini menyatu gelap dengan latar sedikit lebih terang + border/tepi lebih terang agar batasnya tetap kelihatan, teks kode hijau terbaca di dua mode. iOS memakai colorScheme sistem, Android isSystemInDarkTheme + darkColorScheme (iOS + Android).

## v0.3.43

- AI Chat rapi: jawaban AI sekarang dirender markdown beneran — tabel markdown jadi tabel asli (header jelas, zebra, align kiri/tengah/kanan, scroll horizontal), blok kode ``` jadi kotak gelap sendiri berlabel bahasa + tombol Copy yang bekerja (isi tidak ikut terformat), inline **bold** *italic* `code` ~~coret~~, heading, list bullet/nomor/checkbox, blockquote, garis hr, link bisa diketuk. Gambar dari AI tampil inline (![alt](url), hasil generate dari field images/content image provider, dan foto lampiran user di bubble-nya), ketuk untuk zoom (pinch) + Simpan ke Foto/Galeri + Bagikan; gagal muat jadi placeholder berisi alt + link aslinya. Jawaban sekarang streaming token demi token (SSE) dan fence/tabel yang belum tertutup tetap dirender rapi tanpa loncat parah; provider yang membalas JSON utuh tetap diterima.
- Skills dilengkapi (sistem yang sama, bukan sistem kedua): toggle skill berlaku per chat, skill aktif kelihatan di chip Skills composer (jumlah + nama), tambah skill custom nama+instruksi (otomatis aktif di chat itu), edit nama/instruksi/enabled-global, hapus. Chat baru mengikuti skill enabled global seperti sebelumnya.
- Provider preset di Model Settings: **ArxPays** (default tetap, key/model lama utuh), **ChatGPT (OpenAI)** api.openai.com/v1 Bearer, **Gemini (Google)** endpoint OpenAI-compatible generativelanguage.googleapis.com/v1beta/openai Bearer key AI Studio, **Claude (Anthropic)** Messages API api.anthropic.com auth x-api-key + anthropic-version dengan tool use diterjemahkan ke tool_use/tool_result (gambar lampiran jadi image block), dan **Custom** OpenAI-compatible bebas. Base URL + model bisa diubah per provider, daftar model dimuat dari API provider bila mendukung (OpenAI/Gemini/Custom /models, Claude /v1/models) dengan fallback tambah manual. API key tersimpan terpisah per provider di Keychain/EncryptedSharedPreferences, tidak saling menimpa, tidak tampil di chat/log. Streaming, token usage (termasuk cached Claude), gambar, dan semua alat (run_script/web_search/web_fetch/browser_action/cpanel/directadmin/plesk/cloudflare) jalan sejauh provider mendukung tool calling; persetujuan per tool tidak dilonggarkan. Model yang tidak mendukung tool/gambar akan membalas error API apa adanya di chat (iOS + Android).

## v0.3.42

- Semua panel satu tempat, gaya Liquid Glass (iOS glassEffect native iOS 26+, fallback material; Android tiruan gradasi + kartu transparan), profil baru sejajar SFTP/Backend/VPS dengan Tes Koneksi dan kredensial di Keychain/EncryptedSharedPreferences (tidak dilog, tidak ditampilkan ulang): **cPanel** (UAPI HTTPS 2083 + API Token: dashboard status + kuota disk/bandwidth/inode, File Manager public_html jelajah/upload/download/edit/buat/rename/hapus/zip-unzip/permission, Database MySQL+user+remote host, Domain addon/subdomain/alias/redirect, DNS Zone Editor, SSL/AutoSSL/force HTTPS, Email akun/kuota/password/forwarder/autoresponder/filter, FTP, Cron, Backup, PHP versi/info, Logs error + Statistik visitor + Bandwidth, IP Blocker, Hotlink protection, SSH Keys, WordPress/Softaculous bila API hosting menyediakan), **DirectAdmin** (CMD_API_* + login key: domain/subdomain/pointer/DNS, database, email/forwarder/autoresponder, kuota, cron, SSL Let's Encrypt, backup, FTP, File Manager API), **Plesk** (REST API v2 + API key: domain, server, klien, service plan, database per domain, email per domain, file/ekstensi/sertifikat), **FTP/FTPS** (jelajah/upload/download/edit teks/buat/rename/hapus; FTPS implicit port 990, explicit AUTH TLS belum didukung dan dinyatakan apa adanya), **WebDAV** (PROPFIND/GET/PUT/MKCOL/DELETE/MOVE), **S3-compatible** (SigV4 path-style, endpoint custom R2/MinIO/B2/AWS: daftar bucket, objek jelajah/upload/download/hapus/rename, folder), dan **Cloudflare** lengkap selengkap izin API Token: daftar zona+status+plan, DNS record CRUD (A/AAAA/CNAME/MX/TXT/NS/SRV/CAA, proxy on/off, TTL), purge cache semua/URL, Development Mode, Under Attack Mode, SSL mode + Always HTTPS + HSTS + min TLS, speed (Brotli, minify, HTTP/2-3, WebSockets, Rocket Loader, Polish, Early Hints), cache level/browser TTL, Page Rules, Redirect Rules, WAF custom rules, IP Access rules, Rate Limiting rules, Email Routing (alamat + rule), Workers (daftar script, routes), R2 buckets (daftar/buat/hapus; objek lewat profil S3), KV namespaces, Analytics zona, registrar domain. Menu yang API panel/hosting atau izin token tidak sediakan menampilkan error asli API per menu, tidak pura-pura jalan. AI Chat dapat alat terpisah per panel dengan persetujuan per tool (tanya setiap kali / Selalu izinkan tool ini / Cancel, bisa dicabut di Chat Settings): **cpanel_action**, **directadmin_action**, **plesk_action**, **cloudflare_action** untuk operasi baca/tulis di atas sesuai profil target (iOS + Android).

## v0.3.41

- AI Chat browser sekarang support JavaScript sungguhan seperti browser Muse: **web_fetch** membuka URL di WebView persisten (WKWebView iOS / WebView Android, cookie non-persisten di iOS), menunggu render SPA, lalu mengembalikan judul + teks bersih + link penting + kontrol halaman; WebView gagal/timeout (25 detik) jatuh ke fetch biasa tanpa JS dengan catatan fallback. Alat baru **browser_action** untuk sesi browser yang sama: open(url), click(text tombol/link atau selector CSS), type(selector, value), scroll(direction, amount), back, extract — AI bisa navigasi halaman JS/SPA langkah demi langkah, tiap aksi kartu alat **Browser** gaya Opsi B + Tool output yang bisa dilipat. Persetujuan per tool terpisah untuk browser_action (kartu "Browser action?", tanya setiap kali / Selalu izinkan tool ini / Cancel, tercatat di Chat Settings bisa dicabut), di luar izin web_search/web_fetch/run_script. Batas jujur di system prompt dan kartu persetujuan: tanpa login otomatis, captcha/OTP diselesaikan user, AI tidak memasukkan kredensial — type menolak field password/kartu/OTP. Tombol stop membatalkan navigasi browser (iOS + Android).

## v0.3.40

- AI Chat support browser seperti NeoServer: dua alat baru **web_search(query)** (mencari web via DuckDuckGo Lite, hasil judul + URL + cuplikan) dan **web_fetch(url)** (membuka halaman http(s), mengembalikan judul + teks bersih dipotong 10.000 karakter), dijalankan dari HP langsung (URLSession iOS / HttpURLConnection Android, tanpa API key dan tanpa mengirim kredensial server ke web). Hasilnya masuk kartu alat **Browser** / **Fetch URL** gaya Opsi B terang yang sama + kartu Tool output, bisa dilipat penuh seperti Run script. Persetujuan berlaku per tool: kartu "Search the web?" / "Fetch this URL?" dengan opsi tanya setiap kali atau **Selalu izinkan tool ini** terpisah untuk web_search dan web_fetch (tercatat di Chat Settings, bisa dicabut), di luar izin run_script. System prompt menyebut alat browser untuk info terkini/dokumentasi; chat browser bisa jalan tanpa server target. Error jaringan/HTTP/konten bukan teks tampil jelas sebagai Tool output gagal (iOS + Android).

## v0.3.39

- AI Chat redesign Opsi B Terang Liquid Glass (pilihan user dari mockup): layar AI Chat saja jadi tema terang putih bersih gaya Apple — latar gradasi putih ke biru pucat, header kapsul kaca, bubble user biru muda di kanan, kartu Run script/Tool output putih bayangan lembut radius besar, jawaban AI teks gelap tanpa bubble, composer kapsul kaca terang dengan tombol +, chip Plan, chip server teal muda, chip token, tombol kirim biru lingkaran. Sheet lampiran + dan menu tetap berfungsi; semua fungsi AI Chat tidak berubah (Model Settings, persetujuan Selalu izinkan tool, lampiran File/Photo/Video/Camera, Plan, history, token usage). Kartu Tool output dan Run script sekarang bisa dilipat penuh: tap header menutup isinya (tinggal baris header + jumlah baris/durasi + chevron), tap lagi membuka; default setelah selesai tetap ringkas terpotong seperti sebelumnya, tap isi kartu untuk membuka penuh / meringkas lagi (iOS + Android).

## v0.3.38

- AI Chat composer ada tombol **+** di kiri chip `/` membuka sheet persis NeoServer: **File** (Copy a file into the AI workdir), **Photo** (Choose an image from Photos), **Video** (Choose a video from Photos), **Camera** (Take a photo or record a video), **Sent Messages** (Reuse a message you sent before). Lampiran tampil sebagai chip di atas composer (ikon + nama + ukuran, bisa dihapus sebelum kirim). Saat kirim, file/foto/video diupload ke `~/workspace/ai-workdir/` di server target dan path-nya disisipkan ke pesan supaya AI bisa membacanya via run_script; foto (dikompres JPEG maks sisi 1568) juga dikirim sebagai `image_url` data URL ke model bila model mendukung vision. Upload gagal = pesan tidak dikirim dan lampiran tetap di composer. Sent Messages memilih pesan terkirim sebelumnya untuk dipakai ulang di composer. Maks 100 MB per lampiran. Android: picker file/foto/video, kamera foto + rekam video (MediaStore), sama persis (iOS + Android).

## v0.3.37

- AI Chat kartu persetujuan "Run this command?" sekarang ada opsi per tool: **Run (tanya setiap kali)** tetap default, atau **Selalu izinkan tool ini (run_script)** — sekali dipilih, tool itu saja tidak ditanya lagi selamanya (tersimpan lokal per tool, tool lain tetap ditanya), bukan semua tool. Chat Settings menampilkan daftar "Tool selalu diizinkan" dengan tombol Cabut per tool dan Reset tanya lagi semua tool. Mode Gas sendiri tetap ada (iOS + Android).

## v0.3.36

- AI Chat bawaan gaya NeoServer (More → AI Chat paling atas): header nama model + titik hijau server target, menu New Chat/Open Chats/Chat History/Sent Messages/Model Settings/Chat Settings/Skills/Token Usage, klik nama model membuka pop-up provider + daftar model bercentang + Target Server. Model Settings: Base URL (default https://arxpay.my.id/v1), API Key tersimpan di Keychain (iOS) / EncryptedSharedPreferences (Android) dan tidak pernah ditampilkan/log, muat daftar model dari {base}/models, tambah model manual tanpa batas. Composer "Ask about <server>..." dengan chip / (slash commands), Plan (hanya menyusun rencana), chip server target teal untuk ganti profil SFTP/Backend, chip token usage, tombol kirim/stop. Agen OpenAI-compatible chat/completions dengan alat run_script yang dieksekusi lewat Remote profil target (SSH/API), loop alat maks 25 langkah, kartu "Run script" waiting/running/durasi + expand Script/Copy dan kartu "Tool output · n" collapsible, indikator Thinking.... Persetujuan perintah: kartu "Run this command?" Cancel/Run (default Tanya dulu; Chat Settings bisa Gas sendiri). Token usage dari usage respons API (total/input/cached/output/requests/context). Sesi chat + skills tersimpan lokal; error API/model/key tampil jelas di chat (iOS + Android).

## v0.3.35

- Fix compile iOS run #275: `FeatureViews.swift:2523 cannot use mutating member on immutable value` — `Section(prompt)` di ScriptEditor memakai `prompt` yang hanya terdefinisi di ScriptRunView (pop-up Run). Judul section editor file Timpa sekarang literal "File Timpa"; binding lain diaudit, tidak ada pola serupa.

## v0.3.34

- Browser SFTP: nama folder diturunkan dari baris toolbar ke bawahnya, tepat di bawah tombol kembali, sebagai judul besar rata kiri — nama folder panjang tidak lagi ketimpa menu ikon (bookmark/terminal/shield/…) di atas, terpotong rapi. Judul tetap bisa diketuk membuka menu breadcrumb/Copy Path/Bookmarks & Recent; toolbar atas tinggal tombol kembali + ikon (iOS + Android).

## v0.3.33

- Bookmark: tiap kartu bisa digeser ke kiri untuk Hapus (full swipe langsung hapus bookmark, file/folder di VM tidak disentuh), tekan lama kartu muncul menu Open File (kalau file) / Open Folder (kalau folder) dan Hapus dari Bookmark. Tap biasa tetap membuka seperti sekarang (iOS + Android; di Android menu Open ada di dialog Bookmark browser yang punya profil aktif, layar Bookmark di More swipe + tekan lama untuk hapus).

## v0.3.32

- Script: path tidak perlu diketik manual di dalam kode. Klik baris script atau ▶ muncul pop-up "Mau timpa/backup folder apa? Path-nya apa?" — kolom path terisi nilai terakhir, pilih VM, klik Set & Run langsung script bekerja (cek path ada dulu, log keluar); Edit Script tetap ada lewat tombol pensil/long-press. Pop-up mendeteksi variabel path di script (`SRC=`, `ARCHIVE=`, `TARGET=`, `DEST=`, pola `VAR=/path` di awal baris/setelah `;`, termasuk script buatan user) dan menampilkan kolom per variabel terisi nilai sekarang, bisa diedit, plus tombol Browse membuka penjelajah direktori VM (ls) dari server terpilih pertama: navigasi folder, breadcrumb, naik folder, ketik path manual tetap bisa; SRC/TARGET memilih folder, ARCHIVE memilih file arsip/folder. Nilai pilihan menggantikan `VAR=...` saat Run per VM terpilih tanpa mengubah kode tersimpan, nilai terakhir diingat per script, dan cek path ada dulu tetap jalan sebelum gas (DEST dilewati karena dibuat script dengan `mkdir -p`). Script file/folder Timpa: Path target di Run juga bisa diedit + Browse yang sama (iOS + Android).
- Script pop-up: kolom sumber (`ARCHIVE`/`SRC`) ada pilihan sumber **Dari VM** (Browse direktori VM) atau **Dari Files** (picker HP): folder HP diimpor (file teks + subfolder) lalu Set & Run menulisnya ke copy di VM terpilih dan bind-mount menimpa TARGET (untuk Backup, SRC menunjuk copy-nya); file arsip HP diupload ke `~/workspace/backup-erofs/` di VM lalu di-restore dari situ. Nama folder/file HP terpilih tampil di pop-up (iOS + Android).

## v0.3.31

- Fix compile Android run #271: `Remote.kt:996 Unresolved reference 'session'` — variabel lokal `session` menaungi properti dan `this.session` di dalam `withContext` menunjuk CoroutineScope. Lokal diganti `sess`, properti `session` sekarang benar terisi sehingga Close sesi terminal Android benar-benar disconnect.

## v0.3.30

- Daftar Terminal: kartu Active Session bisa digeser ke kiri memunculkan tombol Close merah besar gaya NeoServer; full swipe langsung menutup sesi (disconnect SSH nyata lewat handler per sesi di registry, kartu hilang). Bila sesi sudah tidak terjangkau, registry dibersihkan dan statusnya ditampilkan jujur (iOS + Android).
- Masuk terminal: layar Opening Shell gaya NeoServer — kartu "Nama:1", user@host:port, badge Connecting, timer detik berjalan, langkah Network (cek TCP nyata) → Auth (Key/Password) → Shell (PTY) → Initialize (Ready) dengan centang hijau sesuai tahap koneksi sebenarnya, Connection Logs bisa dilipat, tombol Cancel membatalkan koneksi dan kembali; gagal tampil tahap gagal + pesan error + Coba lagi/Tutup. Setelah shell siap kartu hilang masuk terminal seperti biasa (iOS + Android).

## v0.3.29

- Fix compile run #269: Android Remote.kt script decompress/Lihat Isi Arsip di raw string Kotlin memakai `\$` yang tidak valid — diganti `${'$'}` (40 error Unresolved SRC/BASE/ext/PARENT/STEM/DEST/LOWER); iOS MJRFilesApp.swift `sed "s/\$ext\$//I"` invalid escape di literal Swift non-raw — diganti `s/$ext\\$//I`. Audit semua string shell v0.3.23–27 kedua platform, tidak ada sisa sejenis; script decompress hasil akhir teruji lokal (arsip .TAR.GZ uppercase).

## v0.3.28

- Fix compile Android: import `androidx.compose.foundation.layout.widthIn` yang hilang di FeatureScreens.kt (run #262 gagal Unresolved reference 'widthIn'); audit import layout semua file Kotlin, tidak ada yang hilang lain.

## v0.3.27

- Safety Templates: Impor Folder dari HP (preset .md masuk cache preset, file teks lain jadi File Bebas, folder utuh tersimpan sebagai Folder Template dengan target prefill untuk folder prompts), status cek VM otomatis folder target ADA/TIDAK ADA + mounted, Apply Folder bindmount hanya bila target ada (iOS + Android).
- Safety Templates dirombak gaya NeoServer ringkas: header status, kartu ikon Impor Preset/Folder/File, menu … Simpan/Cek Semua Path, Pengaturan bisa dilipat, kartu preset/folder/custom kompak dengan badge Mounted/Cache/Path, Auto-Restore ringkas; semua fungsi lama tetap ada.
- Preflight cek path di VM sebelum jalan: Script file/folder (log Cek path … ADA / TIDAK ADA — dibatalkan per VM), Restore/Timpa arsip, Compress, Decompress, Lihat Isi Arsip, Safety Apply — path tidak ada berhenti dengan pesan jelas, tidak jalan setengah.

- Panel Cache Lokal: tap badge/kartu Cache membuka daftar cache preset/custom/folder (ukuran, tanggal), Lihat saja, Edit langsung simpan ke cache lokal, Hapus cache dengan konfirmasi hanya lokal HP; cache kosong ada tombol Impor.

## v0.3.26

- Menu Script: label "Impor Folder (Restore/Timpa)" + penjelasan alur di editor folder; folder bernama prompts otomatis mengisi Path folder target EROFS prompts saat impor (iOS + Android).

## v0.3.25

- Restore/Timpa Folder EROFS: menu konteks arsip/folder
  "Restore/Timpa ke Folder EROFS…" membuka sheet/dialog path folder
  target (arsip prompts-* terisi otomatis path prompts), isi arsip
  diekstrak ke copy ~/workspace/bindmount/<nama-target> (folder
  pembungkus dinormalisasi), active.json diperbarui, lalu bind mount
  menimpa folder target read-only; target harus sudah ada, log
  findmnt + jumlah file ditampilkan.
- Script bawaan baru "Restore/Timpa Folder EROFS" (seed v4) dengan
  variabel ARCHIVE dan TARGET untuk restore multi-VM dari menu Script.

## v0.3.24

- Compress folder apa pun (termasuk /opt dan subfolder EROFS):
  arsip fallback ke ~/workspace/backup-erofs/ bertimestamp bila
  folder induk tidak writable; root "/" ditolak dengan pesan jelas.
- Script bawaan baru "Backup Folder Apa Saja" (seed v3): SRC=/opt
  sebagai contoh, ganti dengan path folder apa pun.

## v0.3.23

- Decompress: menu konteks arsip "Decompress" (zip, tar.gz, tgz,
  tar, tar.xz, tar.bz2, gz, 7z, rar) mengekstrak semua isi ke folder
  di sebelahnya (nama arsip tanpa ekstensi); folder induk EROFS
  fallback ke ~/workspace/decompress. Mode Select: tombol Decompress
  untuk semua arsip terpilih sekaligus (non-arsip dilewati, hasil per
  file dilaporkan). Menu browser: Decompress Semua Arsip di Folder Ini.
- Lihat Isi Arsip: daftar isi arsip (nama + ukuran) tanpa decompress,
  dengan tombol Decompress langsung dari layar isi arsip.
  iOS + Android.

## v0.3.22

- Tampilan Metrics menyamai NeoServer: kartu ringkas, ring
  CPU/Memory/Disk 48pt dalam kotak sempit 68pt, kolom
  Network/I-O lebih lebar (min 108pt) dengan teks rate satu
  baris (tidak membungkus vertikal) + grafik batang mini,
  logo OS 40pt, padding kartu 12.
- Ikon tab bar outline tipis (cpu, terminal, folder, cube,
  ellipsis) di iOS dan Android.

## v0.3.21

- Android: perbaiki 11 error compile port v0.3.20 (escape $ script Backup Folder EROFS, key bookmark tanpa scope, readText FileEntry).

## v0.3.20 — 2026-12-23

- Android native port menyamai iOS: shell 5 tab (Metrics,
  Terminal, SFTP, Container, More), profil + kredensial
  terenkripsi, remote SSH/SFTP (JSch) + Backend API, browser
  file (list/grid/sort/go-to/disk usage/bookmark global/Local),
  editor, Safety Templates + Timpa file .md + Timpa folder,
  menu Script (impor .md/.sh/folder, run banyak VM paralel +
  log langsung), Private Key manager, Known Hosts TOFU,
  Metrics NeoServer otomatis, Container otomatis, Terminal
  PTY xterm-256color. Sebelumnya APK Android tidak bisa
  dibuka (class MainActivity tidak ada).
- Script bawaan ke-4 grup VM: Backup Folder EROFS (tar.gz
  folder prompts ke ~/workspace/backup-erofs).
- Compress fallback: folder induk tidak writable (EROFS),
  arsip ditulis ke ~/workspace/backup-erofs/.

## v0.3.19 — 2026-12-23

- Menu Script: Impor Folder (Timpa Folder). Seluruh folder
  termasuk subfolder tersimpan sebagai satu script; Run ke
  banyak VM menulis semua file ke
  ~/workspace/bindmount/<folder>/, mencatat active.json, lalu
  mount --bind folder copy ke folder target. Log keluar
  langsung per VM dengan daftar file-nya.

## v0.3.18 — 2026-12-23

- Menu Script: Impor File (.md/.sh) dari Files. File .sh jadi
  script perintah; file .md jadi script Timpa berisi file +
  path target (bisa diubah di editor, copy otomatis di
  ~/workspace/bindmount/<file>). Run-nya pilih banyak VM
  sekaligus, paralel, log keluar langsung per VM.

## v0.3.17 — 2026-12-23

- Menu Script sekarang berisi script VM bawaan (group VM):
  Terapkan Timpa ke VM, Restore VM penuh, Cek kesehatan VM.
  Tinggal tap play, pilih VM-nya (ada Pilih Semua VM), Run.
- Run script ke banyak VM sekarang paralel dan lognya keluar
  langsung per VM begitu VM itu selesai, lengkap dengan tombol
  Salin Log; tidak lagi menunggu semua VM berurutan.

## v0.3.16 — 2026-12-23

- Bookmark sekarang global: tampil di semua akun, tidak perlu
  bookmark ulang per akun. Duplikat path yang sama digabung,
  tiap baris menampilkan path lengkapnya.
- Timpa: TARGET.touch() dihapus untuk target yang sudah ada;
  di filesystem read-only touch gagal EROFS sebelum mount.
- Metrics gaya NeoServer: kartu CPU/Memory/Disk ring berwarna
  (hijau/oranye/merah), Network & I/O rate per detik dengan
  grafik batang mini, uptime, dan logo distro terdeteksi
  otomatis dari /etc/os-release (Ubuntu oranye). Diambil
  otomatis saat tab dibuka, refresh tiap 5 detik.
- Private Key di tab More gaya NeoServer: daftar SSH keys
  dengan badge ED25519, jumlah server pemakai, fingerprint;
  detail berisi fingerprint, Copy/Add to Servers/Share/
  Export, public key, manual install, Used By, private key
  Tap to Reveal + Copy/Export File, Delete Key. Generate
  Ed25519 baru atau impor PEM.
- Fitur Script di tab More gaya NeoServer: tab Script/Group,
  pencarian nama/code, Add Script (nama, group, code),
  jalankan satu script ke banyak server sekaligus dengan
  hasil per server.
- Toolbar browser diringkas: ikon dashboard dihapus, judul
  cukup nama folder dan bisa diketuk untuk breadcrumb
  (folder induk, /, Copy Path, Bookmarks & Recent).
- SFTP gaya NeoServer: daftar server dengan baris Local dan
  logo OS, menu browser Select/Bookmarks & Recent/Go to
  Folder/List/Grid/Sort By/Show Hidden Files/Copy Folder
  Path/Disk Usage/Refresh, footer jumlah folder/file/ukuran.
- Container gaya NeoServer: kartu per server otomatis terisi
  status Connecting/Connected/No Docker/Offline, versi Docker,
  Running/Stopped/Total, cores, memory, dan jumlah image,
  refresh tiap 10 detik. Ketuk kartu untuk detail container.
- Daftar Terminal gaya NeoServer: seksi Active Session dengan
  jumlah sesi aktif per server, seksi Servers dengan jumlah
  server, pencarian server, dan logo OS.
- Terminal diganti emulator SwiftTerm (xterm-256color): warna
  prompt/output, aplikasi full-screen (htop/vim/less) jalan,
  ketik langsung di terminal tanpa kolom perintah terpisah dan
  tanpa perintah boot yang tampil. Tombol perintah cepat dan
  Ctrl/Tab/Esc/panah tetap ada.

## v0.3.15 — 2026-12-23

- Perbaiki Timpa yang mount ke path salah: pythonString memakai
  JSONEncoder yang meng-escape "/" menjadi "\/", dan di literal
  Python backslash itu dipertahankan sehingga TARGET menjadi path
  ber-backslash relatif cwd (mount nyangkut di /root, file asli
  tidak berubah). Slash sekarang dikembalikan sebelum script
  dikirim, entri active.json ber-backslash dari bug ini dibersihkan
  (umount + hapus file nyangkut), dan MJR_DIAG sekarang menyertakan
  path target serta size target vs copy.

## v0.3.14 — 2026-12-22

- Timpa lewat SSH: script dikirim base64 dan dijalankan eksplisit
  dengan /bin/sh, tidak lagi tergantung shell login root. Output
  Timpa sekarang menyertakan baris diagnostik MJR_DIAG (hostname,
  uid, home, mount namespace, path copy, sha target vs copy) supaya
  hasil jalur API dan SSH bisa dibandingkan persis.

## v0.3.13 — 2026-12-22

- HOME_DIR kosong pada Timpa sekarang berarti /home/hatch persis,
  bukan $HOME server: SSH sebagai root memberi $HOME=/root sehingga
  copy dan active.json nyangkut di /root/workspace dan tidak pernah
  dibaca restore. Isi field HOME_DIR manual kalau home VM berbeda.

## v0.3.12 — 2026-12-22

- Timpa Safety Templates sekarang menjalankan script yang sama
  seperti patch_refusal.py di server (backup .orig, copy di
  $HOME/workspace/bindmount/<nama file>, active.json, umount,
  mount --bind, verifikasi findmnt) dan kegagalan mount dilaporkan
  sebagai error. HOME_DIR kosong berarti $HOME server, bukan /root.
  Lewat SSH user biasa script dinaikkan dengan sudo karena
  mount --bind butuh root; jalur API yang sudah jalan tidak berubah.

## v0.3.11 — 2026-12-22

- Audit iOS native: feedback Safety Templates tampil di dalam sheet,
  sync cache systemd jalan di mode API, bind mount SFTP memakai $HOME
  asli, nama file berisi &, #, + aman di query API, host key SSH
  dipin trust-on-first-use (hapus pin di Settings > Known Hosts),
  sesi terminal tidak hilang saat pindah tab sesi, toggle Wrap editor
  berfungsi, import banyak file tidak lagi orphan saat satu gagal,
  preset non-UTF8 ditolak dengan pesan jelas, dan segment kuning
  legenda keamanan diperbaiki ejaannya.

## v0.3.10 — 2026-12-22

- Perbaikan import Safety Templates di iOS: picker Files bisa dibuka
  dan file bisa dipilih, tetapi tombol Buka tidak berefek sama sekali
  karena .fileImporter SwiftUI di dalam sheet membuang pilihan user.
  Import preset dan file bebas sekarang memakai
  UIDocumentPickerViewController UIKit langsung, dan feedback hasil
  impor tampil di dalam sheet.

## v0.3.9 — 2026-12-22

- Terminal bersih total: TERM dumb dan sisa urutan ANSI yatim
  dibuang, tidak ada lagi [?2004h dan sejenisnya.

## v0.3.8 — 2026-12-22

- Ekstrak arsip zip/tar.gz/tar di tempat, Pindah/Salin ke folder
  lain, ukuran total folder di Get Info, terminal banyak sesi
  dengan tab Sesi, dan syntax highlighting editor.

## v0.3.7 — 2026-12-22

- Tekan lama file: Download File ke HP dan Kirim ke akun lain
  (pilih akun tujuan + folder, mis. VPS /root) di iOS.

## v0.3.6 — 2026-12-22

- Lepas Bind Mount idempotent: path yang sudah tidak ter-mount
  dibersihkan catatannya dan dibalas sukses, bukan HTTP 500.
- Audit aturan merah server: /opt/hatch-private dipastikan masuk
  daftar tolak bind mount backend.

## v0.3.5 — 2026-12-21

- Terminal interaktif penuh PTY: sesi shell persisten, cd bertahan,
  program interaktif jalan, baris Ctrl+C/D/Z/L, Tab, Esc, panah
  atas/bawah di iOS. Android memakai shell PTY JSch.

## v0.3.4 — 2026-12-21

- Bind mount tercatat persisten dan dipasang ulang otomatis
  sesudah VM ter-replace/reboot lewat restore script; Lepas Bind
  Mount menghapus catatannya jadi tidak dipasang lagi.

## v0.3.3 — 2026-12-21

- Daftar bind mount aktif dengan tombol Lepas, upload file dari HP
  ke folder yang dibuka, preview gambar/PDF, diff dengan file lain
  dari menu tekan lama, dan kredensial akun disimpan terenkripsi
  (Keychain iOS, EncryptedSharedPreferences Android).

## v0.3.2 — 2026-12-21

- Bind mount file dan folder read-only: tekan lama file/folder, Salin & Bind
  Mount menyalin folder ke workspace persisten lalu memasangnya
  menimpa path asli supaya bisa diedit; Lepas Bind Mount melepasnya
  kembali ke asli. Sifatnya sementara, hilang saat VM ter-replace.
  Aturan ikon: yang merah tidak bisa di-bind, kuning dan hijau bisa. Folder teks /opt/hatch jadi kuning, hatch-private dan bin tetap merah. Backend
  API dapat endpoint bindmount/unbind/bindmounts.

## v0.3.1 — 2026-12-21

- Diff sebelum simpan di editor: tombol Save menampilkan blok
  perubahan merah/hijau dengan konteks, tiap blok bisa dicentang
  untuk disimpan atau dibatalkan, ada Pilih semua/Batalkan semua.
  Hanya blok tercentang yang ditulis ke server.

## v0.3.0 — 2026-12-21

- Terminal memeriksa login dulu sebelum masuk: layar Memeriksa
  login, kalau auth gagal tampil pesan error lengkap dengan tombol
  Coba lagi, kalau login public key/password beres otomatis masuk
  terminal dengan user dan hostname server.

## v0.2.9 — 2026-12-21

- Akun bisa diganti namanya langsung: tekan lama akun di Hosts,
  Terminal, Metrics, Container, atau daftar akun di Settings,
  pilih Ganti Nama (mis. SFTP - Scout). Nama yang sama tampil di
  semua tab. Android dapat tombol Ganti Nama di kartu Hosts.

## v0.2.8 — 2026-12-21

- Menu tekan lama folder/file bertambah: Salin Path, Get Info
  (path, tipe, ukuran, permission, owner, waktu diubah, bisa
  disalin), Permission untuk chmod mode oktal, dan Select untuk
  memilih banyak item lalu Compress atau Hapus sekaligus.
  Backend API dapat endpoint GET /api/info dan POST /api/chmod.

## v0.2.7 — 2026-12-21

- Terminal didesain ulang: header status koneksi, tombol Salin
  semua dan bersihkan, perintah cepat bentuk pil, prompt $ dan
  tombol kirim. Isi terminal bisa dipilih (tekan lama) dan
  disalin sebagian, di iOS dan Android.

## v0.2.6 — 2026-12-21

- Perbaikan kartu akun tidak bisa diklik di iOS: gesture ketuk
  global untuk menurunkan keyboard ternyata menelan ketukan
  kartu Hosts/Terminal. Gesture itu dicabut; keyboard tetap turun
  dengan menggeser daftar file dan tombol tutup keyboard di editor.

## v0.2.5 — 2026-12-21

- Menu tekan lama folder/file dapat Rename: isi nama baru,
  folder/file diganti namanya di tempat yang sama, semua jalur
  (Backend API, SFTP, VPS).

## v0.2.4 — 2026-12-21

- Terminal iOS menampilkan output asli perintah yang gagal plus
  baris [exit N], bukan error generik Citadel; perintah clear
  membersihkan layar secara lokal.
- Form akun: port tampil polos tanpa pemisah ribuan (22222,
  bukan 22,222) dengan keyboard angka.
- Error koneksi SSH tampil jelas (host/port tidak terjangkau,
  login ditolak), bukan nama error mentah.

## v0.2.3 — 2026-12-21

- Pencarian balik lengkap seperti versi Flutter: mode Nama file
  dan Isi teks, rekursif ke subfolder, hasil isi teks menampilkan
  nomor baris dan potongannya. Backend API memakai /api/search
  dan /api/grep, SFTP/VPS memakai find dan grep di server.
- Keyboard turun saat ketuk di luar kolom isian, di semua layar
  iOS dan Android; daftar file iOS juga bisa digeser untuk
  menurunkan keyboard.

## v0.2.2 — 2026-12-21

- iOS dibangun dengan Xcode 26 di runner macos-26 supaya tab bar
  dan material kaca Liquid Glass iOS 26 asli muncul; build lama
  memakai SDK iOS 18 sehingga tab bar tampil datar gaya lama.
- Ikon aplikasi Logo 7 dipasang di iOS native; sebelumnya hilang
  karena asset catalog tidak ikut terbawa saat pindah native.
- Tab Metrics, Terminal, dan Container sekarang menampilkan
  penjelasan saat belum ada akun, bukan layar kosong.

## v0.2.1 — 2026-12-21

- Tekan lama folder/file: Download Folder (compress zip lalu
  simpan lewat share sheet iOS / folder Downloads Android),
  Compress tar.gz atau zip jadi arsip di folder yang sama,
  Duplicate, dan Delete. Backend API dapat endpoint
  POST /api/compress.
- Perbaikan build iOS: Section Setting memakai header eksplisit
  agar compiler tidak memilih overload Section versi Table.
- Perbaikan build iOS: daftar Known Hosts memakai parameter
  closure eksplisit (`profile in`) karena `$0` di dalam VStack
  terbaca sebagai parameter closure VStack, bukan baris List.

## v0.2.0 — 2026-12-21

- Ditulis ulang native: iOS Swift/SwiftUI (Liquid Glass, SF Pro,
  tema sistem asli iOS) dan Android Kotlin/Jetpack Compose.
  Fitur sama seperti v0.1.20: multi akun Backend API/SFTP/VPS,
  file manager + legenda keamanan + bookmark, editor Done/Save,
  terminal + perintah siap pakai, Metrics ring, dashboard
  VPS service systemd + Docker, Setting semua bisa diklik.
  Flutter lama tetap di repo sampai native terbukti di perangkat.
- Perbaikan build iOS: SSH/SFTP memakai Citadel (SwiftNIO SSH,
  mendukung iOS) menggantikan Shout yang hanya macOS dan tidak
  punya versi 3.x; private key OpenSSH ed25519/RSA tanpa
  passphrase, atau password.

## v0.1.20 — 2026-12-21

- Font memakai font bawaan iOS (SF Pro Text/Display) di iPhone
  dan Mac; Android memakai font sistemnya.

## v0.1.19 — 2026-12-21

- Semua kartu Setting sekarang bisa diklik dan membuka halaman
  aslinya: Terminal Settings, SFTP Settings (daftar akun),
  Metrics Settings, Known Hosts (lihat/hapus fingerprint),
  Tema, legenda, Bookmark (lihat/hapus), dan Tentang.
- Tema mengikuti bawaan iOS (Sistem) secara bawaan, bisa dipilih
  Terang/Gelap di Setting > Tema dan tersimpan.
- Tab bar bawah kaca Liquid Glass: blur tembus pandang melayang,
  konten mengalir di belakangnya, menyesuaikan terang/gelap.

## v0.1.18 — 2026-12-21

- Editor gaya NeoServer: Done biru di kiri, nama file di tengah
  dengan status Ready/Belum disimpan, Save teks di kanan, wrap
  baris menyala secara bawaan, dan toolbar di atas keyboard
  (indent kurang/tambah, undo, redo, tempel, turunkan keyboard)
  sebelum baris simbol.

## v0.1.17 — 2026-12-21

- UI gaya NeoServer: tema hitam, bar bawah melayang bentuk pil
  Metrics / Terminal / SFTP / Container / More. Metrics menampilkan
  kartu per server dengan ring CPU/Memory/Disk, Terminal daftar
  server siap buka, SFTP daftar akun seperti sebelumnya, Container
  masuk ke dashboard Docker/service, More berisi Setting
  berkelompok (Terminal/SFTP/Metrics/Known Hosts, legenda, bookmark).
  Editor ikut gelap.

## v0.1.16 — 2026-12-21

- Support VPS lengkap: preset akun VPS (SSH port 22, user root,
  folder /root), dashboard VPS dari ikon server di Files (hostname,
  OS, uptime, load, RAM, disk), daftar service systemd berjalan
  dengan restart/stop/log, dan container Docker dengan
  restart/stop/start. Semua lewat koneksi SSH akun itu, konfirmasi
  sebelum perintah jalan.

## v0.1.15 — 2026-12-20

- Editor naik kelas: syntax highlighting (komentar, string, angka,
  kata kunci), nomor baris dengan baris aktif disorot, status bar
  Ln/Col + bahasa + UTF-8 + indikator tersimpan, baris simbol di
  atas keyboard, undo/redo, ukuran font dan toggle wrap, loncat ke
  baris, dan peringatan keluar saat belum disimpan.
- Termasuk desain iOS native terang v0.1.14 (Desain B).

## v0.1.14 — 2026-12-20

- Desain ulang UI/UX gaya iOS native terang (pilihan Desain B):
  latar abu sistem, kartu putih berkelompok, aksen biru iOS,
  judul besar Hosts dengan jumlah akun, daftar file berupa kartu,
  terminal sebagai kartu gelap di dalam layar terang. Semua fitur
  dan menu tetap: multi akun, tab, bookmark, terminal, editor,
  pencarian, legenda keamanan.

## v0.1.13 — 2026-12-20

- Bookmark file dan folder per akun: menu titik tiga pada item untuk
  menambah/menghapus bookmark, menu folder untuk bookmark folder
  yang sedang dibuka, ikon bookmark di bar atas untuk daftar dan
  lompat langsung ke file/foldernya. Item ter-bookmark ditandai ★.
  Tersimpan di HP, terpisah per akun.

## v0.1.12 — 2026-12-20

- Sistem tab: buka banyak jendela sekaligus, campuran Files dan
  Terminal dari akun mana pun. Bar tab di atas, tombol + untuk tab
  baru (pilih akun, Files atau Terminal), x untuk menutup tab.
  Semua tab tetap hidup saat berpindah, sesi terminal tidak putus.
  Tombol terminal di Files sekarang membuka tab Terminal baru.

## v0.1.11 — 2026-12-20

- Shortcut terminal diperbanyak supaya tidak perlu mengetik: restart
  backend/SFTP/tunnel, log tunnel, ikuti log audit, ping VPS, cek
  files publik, navigasi folder, history, mount, lsblk, timer
  systemd, file besar, DNS, jam sistem, koneksi aktif, route, versi
  Python/Dart. Total 47 perintah siap pakai.
- Tombol Ctrl ditambah A/E/K/U/W/R, plus baris simbol sisip
  (| / ~ - _ . : ; $ & * ? dan lainnya) yang mengetikkan simbol
  tanpa Enter.

## v0.1.10 — 2026-12-20

- Terminal: ketuk area terminal untuk menurunkan keyboard, ketuk lagi
  untuk menaikkannya.
- Perintah siap pakai ditambah banyak: hostname/tanggal, proses CPU
  dan RAM teratas, port listen, IP, service gagal, log error/backend/
  SSH, health backend, isi home, ukuran workspace, file terbaru, cron,
  load CPU, versi OS, clear.
- Baris tombol khusus: Esc, Tab, Ctrl+C/D/Z/L, panah, Home, End.

## v0.1.9 — 2026-12-20

- Logo aplikasi baru (pilihan Ruslim dari 8 opsi): jendela terminal
  outline teal dengan prompt mint dan sudut halaman file terlipat,
  latar navy. Dipakai di ikon iOS dan Android.

## v0.1.8 — 2026-12-20

- Multi akun: daftar Hosts sekarang bisa berisi banyak akun, campuran
  Backend API dan SFTP, masing-masing dengan nama sendiri. Tombol
  Akun baru untuk menambah, tahan kartu untuk atur ulang atau hapus.
  Akun lama dari versi sebelumnya otomatis termigrasi jadi akun
  pertama, tidak perlu pairing/isi ulang.

## v0.1.7 — 2026-12-20

- UI ala Termius: tema navy gelap dengan permukaan slate dan aksen
  teal, layar masuk gaya daftar Hosts dengan kartu host, titik status
  terhubung, dan detail koneksi monospace (alamat server, user@host:port).
  Ikon jadi kotak membulat, kartu/input/tombol/chip seragam membulat,
  path folder monospace aksen teal, latar terminal navy yang sama.
  Mode terang tetap ada dengan palet slate terang. Semua fungsi lama
  dipertahankan.

## v0.1.6 — 2026-12-20

- Terminal di dalam aplikasi: tombol terminal di app bar membuka shell
  interaktif penuh ke VM, lewat WebSocket + PTY di Backend API (tiket
  sekali pakai 60 detik, hanya perangkat yang sudah pairing) atau
  shell SSH di jalur SFTP. Ada konfirmasi sebelum sesi dimulai karena
  ini akses root, dan perintah tercatat di log audit yang sama seperti
  login SSH.
- Tombol perintah siap pakai di atas terminal: status service,
  restore SSH, who, w, last, log audit, disk, memori, uptime. Tap
  langsung menjalankan, mengetik bebas tetap bisa, ada tombol Ctrl+C.

## v0.1.5 — 2026-12-20

- File teks tanpa ekstensi sekarang bisa dibuka di editor: nama config
  umum dikenali (sshd_config, passwd, hosts, fstab, crontab,
  authorized_keys, Makefile, Dockerfile, .bashrc, file *_config dan
  *.conf), dan file lain di bawah 4 MB dicek isinya, teks UTF-8 tanpa
  NUL dibuka di editor, biner tetap diunduh. Sebelumnya file seperti
  /etc/ssh/sshd_config jatuh ke unduh/share karena tidak punya
  ekstensi. Legenda warna tetap jalan, file merah tetap ada banner
  peringatan di editor.

## v0.1.4 — 2026-12-20

- Legenda keamanan edit: tiap file/folder diberi titik kode warna
  HIJAU (relatif aman diedit), KUNING (boleh diubah sebaiknya lewat
  Muse dengan backup dan verifikasi), MERAH (jangan edit/hapus
  manual: state runtime, log, cache sesi, kredensial, file sistem).
  Tombol perisai di app bar membuka penjelasan legendanya, dan
  editor menampilkan banner peringatan untuk file kuning/merah.
- Cari isi teks di semua file: mode pencarian "Isi teks" di samping
  "Nama file", rekursif dari folder yang dibuka, hasil menampilkan
  nama file, nomor baris, dan cuplikan barisnya; tap hasil membuka
  file di editor. Backend API memakai endpoint /api/grep baru; SFTP
  mencari dari sisi aplikasi dengan batas file yang dipindai.

## v0.1.3 — 2026-12-20

- Editor: cari & ganti teks. Tombol cari di app bar editor membuka
  panel cari dengan hitungan hasil, tombol sebelumnya/berikutnya,
  saklar bedakan huruf besar/kecil, ganti satu, dan ganti semua
  (replace all) dengan laporan jumlah yang diganti.

## v0.1.2 — 2026-12-20

- Backend: kegagalan simpan/upload karena permission (EPERM/EACCES/
  EROFS) sekarang mengembalikan pesan yang jelas, bukan error mentah.
  File inti Muse (MEMORY.md, SOUL.md, AGENTS.md, USER.md,
  IDENTITY.md) yang dilindungi runtime dijelaskan apa adanya, dan
  file sementara .mjr-tmp dibersihkan saat simpan gagal.

## v0.1.1 — 2026-12-20

- Saklar file tersembunyi (dotfile) on/off di file manager: tombol
  mata di app bar dan menu "File tersembunyi", pilihan tersimpan di
  HP dan berlaku di kedua jalur (Backend API dan SFTP).

## v0.1.0 — 2026-12-20

Rilis pertama MJR Files oleh Bodhi.

- Aplikasi Flutter untuk Android (APK) dan iOS (IPA unsigned).
- Layar pilih jalur masuk: Backend API atau SFTP.
- Backend API: pairing kode 6 digit di belakang Cloudflare Access,
  token perangkat, root default `/` (seluruh filesystem, bisa
  dipersempit lewat konfigurasi), trash untuk hapus, tulis atomik.
- SFTP: password/private key, fingerprint host key TOFU.
- File manager: browse, cari, urut, edit teks dengan deteksi konflik,
  preview gambar, buat/rename/hapus, unggah, unduh/bagikan.
- CI GitHub Actions: build APK + IPA, rilis berversi + `latest`.
