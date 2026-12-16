# Kelvin Toys — Flutter Frontend (Android & Web)

Aplikasi frontend Flutter (Android dan Web) untuk **Kelvin Toys** — sistem kasir dan manajemen stok (~10.000 item) yang terhubung ke backend **Laravel REST API** pada repository terpisah. Frontend tidak terhubung langsung ke MySQL.

> **Status saat ini: Tahap 4A + UX Terpadu "Barang & Stok" (Fondasi, Autentikasi, Akun Sales, Master Customer, & Barang & Stok Terpadu).**
> Belum mencakup modul booking/pesanan, barang rusak/penyesuaian stok, retur, laporan laba kotor, retensi transaksi, atau printer.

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

## Konfigurasi `API_BASE_URL` & Reverb Realtime

Aplikasi mewajibkan `--dart-define=API_BASE_URL=...` saat dijalankan atau di-build.
Jika `API_BASE_URL` kosong atau tidak valid, aplikasi akan menampilkan pesan kesalahan konfigurasi dan **tidak** melakukan fallback ke `localhost` maupun server produksi.

Kontrak endpoint Tahap 1:
- Contoh Base URL: `http://localhost:8000/api/v1`
- Endpoint relatif: `/health`
- URL akhir: `http://localhost:8000/api/v1/health` (prefix `/api/v1` tetap dipertahankan)

Konfigurasi **Laravel Reverb (WebSocket realtime)** via `--dart-define`:
- `REVERB_APP_KEY`: public key Reverb (contoh dev lokal: `59a154c157d767bf89bb`). Jika kosong, realtime WebSocket nonaktif (`disabled`) dan aplikasi mengandalkan REST/polling saja.
- `REVERB_HOST`: opsional; default mengikuti `host` dari `API_BASE_URL`.
- `REVERB_PORT`: opsional; default `8080` (untuk `ws`) atau `443` (untuk `wss`). Sesuaikan jika `reverb:start` berjalan di port lain (mis. `8081`).
- `REVERB_SCHEME`: opsional (`ws` atau `wss`, **bukan** `REVERB_TLS`); default mengikuti scheme `API_BASE_URL` (`http` -> `ws`, `https` -> `wss`).

---

## Menjalankan Aplikasi (Development)

### 1. Flutter Web dengan API Lokal

Untuk alur autentikasi Web (session cookie + CSRF Sanctum), frontend dan backend **harus** sama-sama menggunakan `localhost` (jangan mencampur `localhost` dan `127.0.0.1`).

Pastikan backend Laravel berjalan di `http://localhost:8000` dan Reverb berjalan di port `8080` (atau sesuaikan `REVERB_PORT` bila memakai port lain), lalu jalankan Flutter Web pada host `localhost` dan port `3000`:

```bash
flutter run -d chrome --web-hostname=localhost --web-port=3000 \
  --dart-define=API_BASE_URL=http://localhost:8000/api/v1 \
  --dart-define=REVERB_APP_KEY=59a154c157d767bf89bb \
  --dart-define=REVERB_HOST=localhost \
  --dart-define=REVERB_PORT=8080 \
  --dart-define=REVERB_SCHEME=ws
```

**Catatan CORS, Cookie, & CSRF untuk Flutter Web:**
- Backend Laravel **wajib** mengizinkan origin `http://localhost:3000` pada `CORS_ALLOWED_ORIGINS` dengan `CORS_SUPPORTS_CREDENTIALS=true` dan `SANCTUM_STATEFUL_DOMAINS=localhost,localhost:3000`.
- Pada **production**, frontend Web dan API **wajib** menggunakan HTTPS/WSS pada domain induk yang sama (misalnya `app.kelvintoys.com` dan `api.kelvintoys.com` dengan `SESSION_DOMAIN=.kelvintoys.com`, `SESSION_SECURE_COOKIE=true`, `REVERB_SCHEME=wss`, dan `REVERB_PORT=443`).
- Tab browser Web yang berbagi cookie dianggap **satu sesi**, bukan perangkat berbeda.

**Mekanisme Sesi & `SESSION_REPLACED`:**
- **Web:** menggunakan session cookie `HttpOnly` (`laravel_session`) + `GET /sanctum/csrf-cookie` + header `X-XSRF-TOKEN` (URL-decoded). Token tidak pernah disimpan di `localStorage`, `sessionStorage`, `IndexedDB`, atau `SharedPreferences`.
- **Android:** menggunakan `/api/v1/auth/mobile/login` dengan Bearer token yang disimpan di `FlutterSecureStorage` (bukan `SharedPreferences`) dan hanya dikirim ke origin `API_BASE_URL` yang sama.
- Deteksi `SESSION_REPLACED` untuk akun `sales` diperiksa saat startup (`/auth/me`), saat aplikasi kembali aktif (`resumed`), secara berkala ringan saat aplikasi aktif, serta pada setiap protected request. Tanpa mekanisme push, deteksi sesi digantikan tidak terjadi seketika pada layar yang benar-benar idle di background.

### 2. Android Emulator

Pada Android Emulator, `localhost` atau `127.0.0.1` merujuk ke perangkat emulator itu sendiri, bukan Mac host. Gunakan alamat host khusus emulator (`10.0.2.2`), baik untuk `API_BASE_URL` maupun `REVERB_HOST`:

```bash
flutter run -d <id-emulator> \
  --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1 \
  --dart-define=REVERB_APP_KEY=59a154c157d767bf89bb \
  --dart-define=REVERB_HOST=10.0.2.2 \
  --dart-define=REVERB_PORT=8080 \
  --dart-define=REVERB_SCHEME=ws
```

*(Lihat `<id-emulator>` dengan `flutter devices`.)*

### 3. Perangkat Android Fisik

#### Opsi A — Via Wi-Fi / IP LAN Mac
Untuk perangkat Android fisik yang terhubung ke jaringan Wi-Fi yang sama dengan Mac:

1. Pastikan server backend Laravel dan Reverb listen pada semua interface jaringan (bukan hanya `127.0.0.1`):
   ```bash
   php artisan serve --host=0.0.0.0 --port=8000
   php artisan reverb:start --host=0.0.0.0 --port=8080
   ```
2. Gunakan alamat IP LAN Mac yang dapat dijangkau oleh perangkat Android (contoh `192.168.100.10`):
   ```bash
   flutter run -d <id-device> \
     --dart-define=API_BASE_URL=http://<IP_LAN_MAC>:8000/api/v1 \
     --dart-define=REVERB_APP_KEY=59a154c157d767bf89bb \
     --dart-define=REVERB_HOST=<IP_LAN_MAC> \
     --dart-define=REVERB_PORT=8080 \
     --dart-define=REVERB_SCHEME=ws
   ```
3. Pastikan firewall Mac dan jaringan Wi-Fi mengizinkan koneksi masuk ke port backend (`8000`) dan port Reverb (`8080`).

#### Opsi B — Via Kabel USB + `adb reverse`
Jika Wi-Fi memiliki AP isolation atau IP LAN sering berubah:

1. Forward port API dan Reverb lewat USB:
   ```bash
   adb reverse tcp:8000 tcp:8000
   adb reverse tcp:8080 tcp:8080
   ```
2. Jalankan Flutter dengan host `127.0.0.1`:
   ```bash
   flutter run -d <id-device> \
     --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1 \
     --dart-define=REVERB_APP_KEY=59a154c157d767bf89bb \
     --dart-define=REVERB_HOST=127.0.0.1 \
     --dart-define=REVERB_PORT=8080 \
     --dart-define=REVERB_SCHEME=ws
   ```

---

## Keamanan Koneksi HTTP vs HTTPS

- **Development saja:** Koneksi HTTP/WS lokal (`http://...`, `ws://...`) hanya digunakan untuk pengembangan lokal.
- **Pengecualian Android dibatasi pada Debug:** `android:usesCleartextTraffic="true"` hanya dipasang di `android/app/src/debug/AndroidManifest.xml`, tidak di konfigurasi `main` atau `release`.
- **Production wajib HTTPS/WSS:** Seluruh environment production harus menggunakan `https://` pada `API_BASE_URL`, `REVERB_SCHEME=wss`, dan `REVERB_PORT=443`.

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

---

## Cetak, Preview, & Unduh Invoice PDF (Tahap 6A)

- **Akses:** Khusus **Administrator** pada transaksi penjualan berstatus final (`GET /api/v1/admin/sales/{id}/invoice`).
- **Profil Kertas Sementara:** Menggunakan **A4 Portrait** (`InvoiceLayoutConfig`) dengan batas maksimal **15 baris item per halaman**, header utama hanya pada halaman pertama, dan ringkasan total/pembayaran hanya pada halaman terakhir. Dukungan kertas thermal 58/80 mm belum dibuat sebelum model printer dipilih klien.
- **Layanan Cetak OS:** Tombol **Cetak** menggunakan dialog cetak sistem OS (Browser Print di Web, Android Print Service di Android). Printer yang digunakan harus didukung oleh layanan cetak OS; fitur ini **bukan** koneksi langsung Bluetooth/USB/LAN ESC-POS atau silent printing ke semua printer kasir.
- **Unduh / Simpan PDF:**
  - **Web:** Tombol **Unduh PDF** memicu unduhan file PDF oleh browser. File yang sudah sengaja diunduh ke perangkat pengguna berada di luar kendali logout aplikasi untuk ditarik kembali.
  - **Android:** Tombol **Simpan / Bagikan PDF** membuka sheet sistem Android sesuai plugin `printing`.
- **Pengujian 16+ Item:** Buat/finalisasi pesanan dengan 16–31 baris barang, buka **Riwayat Penjualan** -> detail penjualan -> klik **Invoice**, lalu verifikasi header hanya di halaman 1, nomor urut berlanjut, dan total hanya di halaman terakhir.
