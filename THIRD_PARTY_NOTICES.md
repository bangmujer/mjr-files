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

## Termux (mode Termux Local Terminal Android)

Mode **Termux** di Local Terminal Android menjalankan perintah di
app **Termux** resmi yang terpasang terpisah di perangkat
(`com.termux`, build F-Droid/GitHub) lewat `RUN_COMMAND` intent
ke `RunCommandService` Termux, dengan izin
`com.termux.permission.RUN_COMMAND` yang diberikan user dan
`allow-external-apps=true` di konfigurasi Termux user sendiri.

Bootstrap, binary, dan paket Termux **tidak** ditanam, disalin,
atau didistribusikan bersama MJR Files; yang ada di MJR Files
hanya kode klien intent-nya sendiri (`TermuxBridge.kt`).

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
Files mengarahkan install ke F-Droid/GitHub releases.
