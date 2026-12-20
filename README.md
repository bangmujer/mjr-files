# MJR Files

File manager untuk iOS dan Android yang bisa melihat daftar file dan
mengeditnya langsung. Saat masuk, pengguna memilih jalur koneksi:

1. **Backend API** — HTTPS ke backend kecil di server, login pairing
   sekali pakai kode dari halaman yang dilindungi Cloudflare Access
   (One-time PIN). Token perangkat tersimpan aman di HP.
2. **SFTP** — koneksi SSH langsung dengan password atau private key.
   Fingerprint host key disimpan pada koneksi pertama dan dicek pada
   koneksi berikutnya.

Kedua jalur memakai antarmuka file yang sama di aplikasi, jadi fitur
browse/edit/upload/download bekerja identik.

Oleh **Bodhi**.

## Fitur

- Browse folder, cari nama file atau isi teks di semua file, urut
  nama/tanggal/ukuran
- Saklar file tersembunyi (dotfile) on/off, pilihan tersimpan di HP
- Error simpan karena permission ditampilkan jelas (termasuk file inti
  Muse yang dilindungi runtime), tanpa file sementara tertinggal
- Edit file teks/kode langsung, deteksi konflik bila file berubah di server
- Cari & ganti teks di editor, termasuk ganti semua (replace all)
- Legenda keamanan edit berkode warna per file/folder: HIJAU aman
  diedit, KUNING sebaiknya lewat Muse, MERAH jangan edit manual
- Preview gambar
- Buat file/folder, ganti nama, hapus (API: masuk trash di server;
  SFTP: permanen), unggah, unduh/bagikan
- Light dan dark mengikuti sistem, ikon vektor lingkaran pastel,
  tampilan menyesuaikan platform (iOS/Android)

Lihat [FEATURES.md](FEATURES.md) untuk daftar lengkap dan
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) untuk desain koneksi.

## Struktur repo

- `app/` — aplikasi Flutter (Android APK + iOS IPA)
- `backend/` — backend API Python stdlib-only (tanpa dependensi)
- `.github/workflows/build.yml` — CI: build APK + IPA, rilis berversi
  dan rilis rolling `latest`

## Menjalankan backend

```bash
MJR_FILES_ROOT=/ \
MJR_FILES_OWNER_EMAIL=email-pemilik@example.com \
python3 backend/server.py
```

Backend bind ke `127.0.0.1:8791` secara default dan dimaksudkan berada
di belakang Cloudflare Tunnel. Halaman `/pair` wajib dilindungi
Cloudflare Access; endpoint `/api/*` memakai token perangkat.

Detail deployment ada di [backend/README.md](backend/README.md).

## Build aplikasi

```bash
cd app
flutter pub get
flutter analyze --no-fatal-infos
flutter build apk --release          # Android
flutter build ipa --release --no-codesign   # iOS (unsigned)
```

## Keamanan

- Tidak ada password, token, atau private key di repo ini.
- Root backend default `/` (seluruh filesystem, seperti login SSH).
  Pemilik bisa mempersempitnya lewat `MJR_FILES_ROOT`; path di luar
  root yang dikonfigurasi ditolak.
- Token perangkat hanya disimpan sebagai hash SHA-256 di server.
- Kredensial SFTP hanya tersimpan di secure storage HP pengguna.

Terminal shell interaktif tersedia di dalam aplikasi lewat kedua
jalur, dengan tombol perintah siap pakai.
