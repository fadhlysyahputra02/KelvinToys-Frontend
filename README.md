# Kelvin Toys — Flutter Frontend (Android & Web)

Aplikasi frontend Flutter (Android dan Web) untuk **Kelvin Toys** — sistem kasir dan manajemen stok (~10.000 item) yang terhubung ke backend **Laravel REST API** pada repository terpisah. Frontend tidak terhubung langsung ke MySQL.

> **Status saat ini: Tahap 3B (Fondasi, Autentikasi, Akun Sales, Master Barang, & Master Customer Langganan).**
> Belum mencakup modul stok (qty), modal (HPP), peringatan harga di bawah modal, pesanan/booking, pembayaran, retur, laporan, retensi transaksi, atau printer.

---

## Teknologi

- **Flutter** (Target: Android & Web; tanpa iOS)
- **Riverpod** (`flutter_riverpod`) untuk state management
- **Dio** (`dio`) untuk HTTP client
- **go_router** (`go_router`) untuk routing
- **Material 3** untuk UI responsif (HP, tablet, dan browser desktop)

---

## Struktur Proyek

```text
lib/
  app/
    app.dart
    router.dart
  core/
    config/
      app_config.dart
    network/
      api_client.dart
      api_failure.dart
    theme/
      app_theme.dart
    widgets/
      responsive_center_container.dart
  features/
    connection/
      data/
        connection_repository.dart
      domain/
        health_status.dart
      presentation/
        connection_controller.dart
        connection_page.dart
  main.dart
```

---

## Konfigurasi `API_BASE_URL`

Aplikasi mewajibkan `--dart-define=API_BASE_URL=...` saat dijalankan atau di-build.
Jika `API_BASE_URL` kosong atau tidak valid, aplikasi akan menampilkan pesan kesalahan konfigurasi dan **tidak** melakukan fallback ke `localhost` maupun server produksi.

Kontrak endpoint Tahap 1:
- Contoh Base URL: `http://localhost:8000/api/v1`
- Endpoint relatif: `/health`
- URL akhir: `http://localhost:8000/api/v1/health` (prefix `/api/v1` tetap dipertahankan)

---

## Menjalankan Aplikasi (Development)

### 1. Flutter Web dengan API Lokal

Untuk alur autentikasi Web (session cookie + CSRF Sanctum), frontend dan backend **harus** sama-sama menggunakan `localhost` (jangan mencampur `localhost` dan `127.0.0.1`).

Pastikan backend Laravel berjalan di `http://localhost:8000`, lalu jalankan Flutter Web pada host `localhost` dan port `3000`:

```bash
flutter run -d chrome --web-hostname=localhost --web-port=3000 \
--dart-define=API_BASE_URL=http://localhost:8000/api/v1
```

**Catatan CORS, Cookie, & CSRF untuk Flutter Web:**
- Backend Laravel **wajib** mengizinkan origin `http://localhost:3000` pada `CORS_ALLOWED_ORIGINS` dengan `CORS_SUPPORTS_CREDENTIALS=true` dan `SANCTUM_STATEFUL_DOMAINS=localhost,localhost:3000`.
- Pada **production**, frontend Web dan API **wajib** menggunakan HTTPS pada domain induk yang sama (misalnya `app.kelvintoys.com` dan `api.kelvintoys.com` dengan `SESSION_DOMAIN=.kelvintoys.com` dan `SESSION_SECURE_COOKIE=true`).
- Tab browser Web yang berbagi cookie dianggap **satu sesi**, bukan perangkat berbeda.

**Mekanisme Sesi & `SESSION_REPLACED`:**
- **Web:** menggunakan session cookie `HttpOnly` (`laravel_session`) + `GET /sanctum/csrf-cookie` + header `X-XSRF-TOKEN` (URL-decoded). Token tidak pernah disimpan di `localStorage`, `sessionStorage`, `IndexedDB`, atau `SharedPreferences`.
- **Android:** menggunakan `/api/v1/auth/mobile/login` dengan Bearer token yang disimpan di `FlutterSecureStorage` (bukan `SharedPreferences`) dan hanya dikirim ke origin `API_BASE_URL` yang sama.
- Deteksi `SESSION_REPLACED` untuk akun `sales` diperiksa saat startup (`/auth/me`), saat aplikasi kembali aktif (`resumed`), secara berkala ringan saat aplikasi aktif, serta pada setiap protected request. Tanpa mekanisme push, deteksi sesi digantikan tidak terjadi seketika pada layar yang benar-benar idle di background.

### 2. Android Emulator

Pada Android Emulator, `localhost` atau `127.0.0.1` merujuk ke perangkat emulator itu sendiri, bukan Mac host. Gunakan alamat host khusus emulator (`10.0.2.2`):

```bash
flutter run -d <id-emulator> --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

### 3. Perangkat Android Fisik

Untuk perangkat Android fisik yang terhubung ke jaringan Wi-Fi yang sama dengan Mac:

1. Pastikan server backend Laravel listen pada semua interface jaringan (bukan hanya `127.0.0.1`), misalnya:
   ```bash
   php artisan serve --host=0.0.0.0 --port=8000
   ```
2. Gunakan alamat IP LAN Mac yang dapat dijangkau oleh perangkat Android (contoh `192.168.1.10`):
   ```bash
   flutter run -d <id-device> --dart-define=API_BASE_URL=http://192.168.1.10:8000/api/v1
   ```
3. Pastikan firewall Mac dan jaringan Wi-Fi mengizinkan koneksi masuk ke port backend (mis. `8000`).

---

## Keamanan Koneksi HTTP vs HTTPS

- **Development saja:** Koneksi HTTP lokal (`http://...`) hanya digunakan untuk pengembangan lokal.
- **Pengecualian Android dibatasi pada Debug:** `android:usesCleartextTraffic="true"` hanya dipasang di `android/app/src/debug/AndroidManifest.xml`, tidak di konfigurasi `main` atau `release`.
- **Production wajib HTTPS:** Seluruh environment production harus menggunakan `https://` pada `API_BASE_URL`.

---

## Pengujian

Jalankan formatter, analyzer, dan unit/widget test:

```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

---

## Rencana Modul Mendatang (Dokumentasi Arsitektur)

Fitur-fitur bisnis berikut **belum diimplementasikan** pada Tahap 1 dan direncanakan sebagai modul terpisah pada tahap berikutnya:

1. **Modul Autentikasi & Sesi (`features/auth/`)**
   - Login berbasis Laravel REST API.
   - Satu sesi aktif per akun (ditentukan dan divalidasi oleh backend; sesi lama otomatis dicabut saat login baru atau ditolak sesuai kebijakan backend).
   - Penyimpanan token aman sesuai platform.
2. **Modul Master Produk & Stok (`features/products/`)**
   - Dukungan ~10.000 item dengan pencarian cepat, filter, dan pagination dari backend.
   - **Administrator:** mengelola produk, harga jual, modal/harga pokok, stok, dan master customer.
   - **Sales:** hanya dapat melihat stok (tanpa informasi modal dan tanpa hak ubah harga/master barang).
3. **Modul Customer Langganan (`features/customers/`) — Selesai pada Tahap 3B**
   - Master customer digunakan khusus untuk **customer langganan** (referensi `customer_id`).
   - Nama manual yang diisikan pada pesanan mendatang **tidak** otomatis masuk ke master customer.
   - Penonaktifan customer hanya menyembunyikan customer dari pilihan baru dan **bukan** penghapusan histori.
   - Kebijakan retensi transaksi (mis. 3 bulan untuk customer manual/non-langganan) **belum diimplementasikan**.
   - **Administrator:** daftar paginated, detail, tambah, ubah nama, aktifkan/nonaktifkan dengan konfirmasi, serta konfirmasi nama sama/mirip dan `version` concurrency.
   - **Sales:** hanya melihat daftar dan detail customer aktif secara read-only (tanpa histori pembelian atau pesanan sales lain).
4. **Modul Pesanan & Booking (`features/orders/`)**
   - **Sales:** membuat dan mengonfirmasi pesanan sendiri, serta melihat ringkasan booking. Pesanan yang sudah dikonfirmasi tidak dapat diedit atau dibatalkan oleh Sales.
   - **Administrator:** memeriksa pesanan sales, memberi diskon per item, memfinalisasi pembayaran, mencetak invoice, dan menangani retur.
5. **Modul Akun Sales & Laporan (`features/users/`, `features/reports/`)**
   - Khusus **Administrator**: pengelolaan akun sales dan laporan penjualan/stok.
