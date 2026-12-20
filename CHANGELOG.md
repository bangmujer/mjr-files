# Changelog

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
