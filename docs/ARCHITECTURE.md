# Arsitektur MJR Files

## Keputusan utama

Aplikasi menyediakan **dua jalur koneksi** dan pengguna memilih saat
masuk. Keduanya mengimplementasikan antarmuka `FileSource` yang sama
(`app/lib/src/file_source.dart`), sehingga layar browser/editor tidak
perlu tahu transport yang dipakai.

## Jalur 1 — Backend API (HTTPS)

```
App ──HTTPS──> Cloudflare Tunnel ──> backend/server.py (127.0.0.1:8791)
                                          │
                                          └── root / (seluruh filesystem)
```

- `GET /pair` dilindungi Cloudflare Access (One-time PIN, email pemilik
  saja). Halaman menampilkan kode pairing 6 digit, berlaku 5 menit,
  sekali pakai.
- App menukar kode di `POST /api/pair` menjadi token perangkat acak.
  Server hanya menyimpan hash SHA-256 token di
  `~/.mjr-files/devices.json` (mode 600).
- Semua endpoint `/api/*` lain wajib `Authorization: Bearer <token>`.
- Endpoint API tidak boleh ikut dilindungi Access (app tidak punya
  cookie Access); keamanannya bertumpu pada token perangkat. Di
  Cloudflare, buat Access application hanya untuk path `/pair`, atau
  hostname terpisah untuk pairing.
- Hapus memindah file ke folder trash di state dir backend.
- Tulis file atomik dan mendukung `base_mtime` untuk deteksi konflik.

Alasan desain ini: app mobile tidak bisa menjalankan `cloudflared
access` seperti desktop, dan tidak ada secret yang tertanam di app
maupun repo.

## Jalur 2 — SFTP (SSH)

```
App ──SSH/SFTP (TCP)──> sshd di server
```

- Login password atau private key PEM yang dimasukkan pengguna dan
  hanya tersimpan di secure storage HP.
- Fingerprint host key: disimpan pada koneksi pertama (TOFU), koneksi
  ditolak bila fingerprint berubah.
- Hapus bersifat permanen (tidak ada trash di protokol SFTP), aplikasi
  memberi peringatan sebelum menghapus.
- Jalur ini butuh endpoint TCP yang bisa dijangkau app. Cloudflare
  Tunnel untuk SSH membutuhkan client `cloudflared` di sisi pengguna,
  jadi untuk app mobile endpoint-nya harus disediakan terpisah
  (misalnya port SSH khusus key-only di VPS yang meneruskan ke sshd).
  Keputusan membuka port itu ada di pemilik server; aplikasi tidak
  mengasumsikan host tertentu.

## Keamanan bersama

- Tidak ada kredensial di repo.
- Root backend default `/` atas keputusan pemilik (akses penuh seperti
  SSH). `MJR_FILES_ROOT` bisa dipersempit; path di luar root yang
  dikonfigurasi ditolak, termasuk lewat symlink.
- Editor membatasi file teks maksimal 4 MB di kedua jalur.
