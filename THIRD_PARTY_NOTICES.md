# Third-Party Notices

## iSH (mode Alpine Local Terminal)

Mode **Alpine** di Local Terminal MJR Files menjalankan Alpine
Linux i386 di atas core emulator **iSH** (usermode x86 emulation
+ syscall translation). Core iSH tidak disalin ke repo ini; CI
meng-clone dan membuild-nya dari source upstream pada commit pin:

- Project: iSH — <https://ish.app>
- Source: <https://github.com/ish-app/ish>
- Commit yang dipakai:
  `35bf43d137364ebbbc155be7d1d7aa980b49333d`
  (<https://github.com/ish-app/ish/tree/35bf43d137364ebbbc155be7d1d7aa980b49333d>)
- License: GNU General Public License version 3 (GPLv3);
  contributions after commit
  `0e3a4144f93135c4fd618c8397d2cfd87194f69f` are additionally
  licensed under GPLv2. The additional terms in `LICENSE.IOS`
  also apply. Full license texts:
  - GPLv3: <https://www.gnu.org/licenses/gpl-3.0.html>
  - GPLv2: <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>
  - `LICENSE.md` and `LICENSE.IOS` in the source tree above.
- Copyright: the iSH contributors (see `LICENSE.md` in the
  source tree for the author list).

Kode bridge MJR Files (`AlpineBridge.h/.m`,
`AlpineTerminal.swift`) ditulis untuk MJR Files di atas API core
iSH dan didistribusikan bersama app; source MJR Files tersedia
di repo ini. Sesuai GPL, penerima app berhak atas source code
yang bersesuaian untuk core iSH pada commit pin di atas.

## Alpine Linux

Rootfs mode Alpine dibuat CI dari Alpine minirootfs resmi:

- Version: Alpine Linux 3.19.1, architecture x86 (i386)
- Artifact: `alpine-minirootfs-3.19.1-x86.tar.gz`
- Source: <https://dl-cdn.alpinelinux.org/alpine/v3.19/releases/x86/>
- SHA-256:
  `2467f8ba0fc1539f1d6f4143dac02e8c573e88ee18a4e0024a66adc26202a82b`
- Alpine Linux is a trademark of the Alpine Linux project;
  packages inside the rootfs keep their own licenses
  (BusyBox GPLv2, apk-tools GPLv2, musl MIT, etc.), visible in
  `/usr/share/licenses` and via `apk info -L` inside Alpine.

CI menambahkan file konfigurasi kecil ke rootfs sebelum
fakefsify (`/ish/version`, `/ish/apk-version`,
`/etc/apk/repositories` v3.19 main+community, `/etc/hostname`,
`/mnt/mjr`, `/root/.profile`); isi paket Alpine tidak diubah.

## Termux (mode Tertanam + F-Droid Local Terminal Android)

Local Terminal Android punya dua mode Termux:

1. **Tertanam** — lingkungan Termux di dalam MJR Files sendiri,
   dijalankan lewat proot (lihat bagian proot di bawah).
   Bootstrap Termux **tidak dibundel di APK dan tidak
   didistribusikan bersama MJR Files**: saat user memilih mode
   ini pertama kali, app mengunduh bootstrap resmi aarch64
   langsung dari rilis resmi termux-packages, memverifikasi
   SHA-256-nya, lalu mengekstraknya ke folder app sendiri.
   Pin yang dipakai:

   - Release: `bootstrap-2026.12.20-r1+apt.android-7`
   - Artifact: `bootstrap-aarch64.zip`
   - URL:
     <https://github.com/termux/termux-packages/releases/download/bootstrap-2026.12.20-r1%2Bapt.android-7/bootstrap-aarch64.zip>
   - Size: 36,684,317 bytes
   - SHA-256:
     `72825dd591bf09d412bc0f0f1f911c2971a121d9aa8c67e4651d4a595f651309`
   - Source (resep paket bootstrap):
     <https://github.com/termux/termux-packages>

   Paket-paket di dalam bootstrap (bash, apt, coreutils, dst.)
   mempertahankan lisensinya masing-masing (antara lain GPLv3,
   GPLv2, MIT, BSD) sebagaimana di upstream Termux; source
   paket yang bersesuaian tersedia di repo termux-packages di
   atas. Paket tambahan yang user install sendiri lewat
   `pkg`/`apt` di mode Tertanam diunduh dari repo Termux oleh
   user dan bukan distribusi MJR Files.

2. **F-Droid** — menjalankan perintah di app **Termux** resmi
   yang terpasang terpisah di perangkat (`com.termux`, build
   F-Droid/GitHub) lewat `RUN_COMMAND` intent ke
   `RunCommandService` Termux, dengan izin
   `com.termux.permission.RUN_COMMAND` yang diberikan user dan
   `allow-external-apps=true` di konfigurasi Termux user
   sendiri. Yang ada di MJR Files untuk mode ini hanya kode
   klien intent-nya sendiri (`TermuxBridge.kt`); bootstrap dan
   paket mode F-Droid milik instalasi Termux user.

- Project: Termux — <https://termux.dev>
- F-Droid: <https://f-droid.org/packages/com.termux/>
- Source: <https://github.com/termux/termux-app>
- RUN_COMMAND API:
  <https://github.com/termux/termux-app/wiki/RUN_COMMAND-Intent>
- License: GNU General Public License version 3 (GPLv3):
  <https://www.gnu.org/licenses/gpl-3.0.html>
- Copyright: the Termux contributors.

Catatan kompatibilitas: build Termux Play Store lama tidak
kompatibel dengan plugin/paket build F-Droid/GitHub; UI MJR
Files mengarahkan install mode F-Droid ke F-Droid/GitHub
releases.

## proot (mode Termux Tertanam Android)

Mode **Tertanam** menjalankan bootstrap Termux lewat **proot**
(userspace chroot/bind-mount via ptrace). Binary
`libproot.so` + `libproot-loader.so` (+ `libproot-loader32.so`
bila dibangun) di dalam APK dibuild CI dari source upstream
pada pin berikut; binary hasil build tidak di-commit ke repo
ini, CI yang men-generate-nya tiap build:

- Project: proot (fork Termux) —
  <https://github.com/termux/proot>
- Version: v5.1.107.105
- Source:
  <https://github.com/termux/proot/archive/v5.1.107.105.zip>
- Source SHA-256:
  `d41ccba799f2998b19f13b89cf1bcc756cdd1f264f8d74f41fbf6bcf77990971`
  (sama dengan `TERMUX_PKG_SHA256` recipe proot di
  termux-packages)
- License: GNU General Public License version 2 (GPL-2.0):
  <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>
- Copyright: the PRoot contributors (see `COPYING`/`AUTHORS`
  in the source tree above).

Sesuai GPL-2.0, penerima app berhak atas source code yang
bersesuaian untuk binary proot/loader di APK, yaitu source
pin di atas; build-nya tidak memodifikasi source proot
(konfigurasi hanya lewat flag compiler/linker di workflow CI
repo ini).

## talloc (dependensi proot, link statis)

proot di-link statis dengan **talloc** single-file
(`talloc.c`, shim `replace.h` minimal ditulis di workflow CI;
source talloc sendiri tidak diubah):

- Project: talloc (Samba) — <https://talloc.samba.org>
- Version: 2.4.2
- Source: <https://www.samba.org/ftp/talloc/talloc-2.4.2.tar.gz>
- Source SHA-256:
  `85ecf9e465e20f98f9950a52e9a411e14320bc555fa257d87697b7e7a9b1d8a6`
- License: GNU Lesser General Public License version 3 or
  later (LGPLv3+):
  <https://www.gnu.org/licenses/lgpl-3.0.html>
- Copyright: Andrew Tridgell, Stefan Metzmacher, and the Samba
  contributors (see the header of `talloc.c` in the source
  tarball above).
