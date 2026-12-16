# Laporan QA Frontend Kelvin Toys (Tahap 8A)

Dokumen ini merangkum hasil audit, verifikasi build, dan pengujian frontend Flutter Kelvin Toys sebelum UAT dan persiapan deployment.

---

## 1. Inventarisasi Environment & Platform

- **Flutter SDK:** `3.35.6` (`channel stable`)
- **Dart SDK:** `3.9.2` (`DevTools 2.48.0`)
- **Perangkat / Emulator Tersedia:**
  - `Chrome` (`Google Chrome 159.0.8154.59`)
  - `macOS` (`desktop`, bukan target aplikasi)
  - Emulator terdeteksi (`flutter emulators`): `Pixel_7_Pro` (Android, **belum dijalankan/dihubungkan saat audit**)
- **Android Toolchain:**
  - Android SDK `35.0.0` (`/Users/user/Library/Android/sdk`), OpenJDK `21.0.10`
  - Peringatan `flutter doctor -v`: `cmdline-tools component is missing` dan `Android license status unknown` (`flutter doctor --android-licenses` belum dijalankan).
- **Resolved Direct Dependencies (`pubspec.lock` / `flutter pub deps`):**
  - `flutter_riverpod 3.3.2`, `dio 5.11.1`, `go_router 17.2.3`, `flutter_secure_storage 10.3.4`, `web 1.1.1`, `web_socket_channel 3.0.3`, `pdf 3.12.0`, `printing 5.14.3`, `cupertino_icons 1.0.9`
  - `dependency_overrides`: `image 4.5.4` (karena `pdf 3.12.0` membatasi `archive <4.1.0`)
  - `pubspec.lock` tersedia dan tidak diabaikan pada `.gitignore`.

---

## 2. Status Pengujian Terpisah

| Kategori Pengujian | Status | Rincian |
|---|---|---|
| **Static Analysis & Formatter** | **Lulus** | `dart format lib test` & `flutter analyze` → `No issues found!` |
| **Unit & Widget Mock Test** | **Lulus (102/102)** | Seluruh suite di `test/` mencakup Tahap 1 s/d 8A + revisi pagination struk & laporan |
| **Build Flutter Web (Dev)** | **Lulus** | `flutter build web --dart-define=API_BASE_URL=http://localhost:8000/api/v1` → `✓ Built build/web` |
| **Build Android Debug APK** | **Lulus** | `flutter build apk --debug --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1` → `✓ Built build/app/outputs/flutter-apk/app-debug.apk` (**bukan rilis produksi**) |
| **Runtime Backend Integration** | **Belum diuji pada sesi 8A** | Backend lokal `http://127.0.0.1:8000/api/v1/health` tidak aktif (`BACKEND_UNREACHABLE`) saat audit 8A |
| **Web Runtime (Sesi 8A)** | **Belum diuji pada sesi 8A** | Sebagian alur sudah pernah dicoba pengguna di browser sebelumnya, namun full regression E2E dengan backend menyala masih memerlukan UAT manual |
| **Android Actual Runtime** | **Belum diuji** | Emulator `Pixel_7_Pro` / perangkat fisik Android belum dijalankan dan belum diuji langsung |
| **Realtime Multi-User** | **Belum diuji end-to-end 8A** | Mock test `WebSocketReverbClient` & out-of-order lulus; uji lintas 2 akun nyata di Reverb aktif memerlukan UAT manual |
| **Printer Fisik** | **Belum diuji** | Pengujian hanya memverifikasi renderer PDF & mock print delegate OS; printer thermal fisik belum diuji |

---

## 3. Ringkasan Temuan & Audit Keamanan / State

1. **Realtime Cleanup Antar-Akun ([reverb_client.dart](file:///Applications/development/Kelvin%20Toys/Flutter/lib/core/realtime/reverb_client.dart)):**
   - Ditambahkan guard pada `reverbClientProvider` agar perpindahan langsung dari `AuthAuthenticated(userA)` ke `AuthAuthenticated(userB)` tetap memutus koneksi WebSocket lama (`disconnect()` -> `connect()`) sebelum berlangganan channel akun baru.
2. **Storage, Auth, dan Origin:**
   - Android hanya memakai `flutter_secure_storage` (`PlatformAuthDelegateIo`); Web tidak menyimpan bearer token di `localStorage`/`sessionStorage`/`shared_preferences` dan memakai cookie `HttpOnly` + `withCredentials` + header `X-XSRF-TOKEN`.
   - Tidak ada `usesCleartextTraffic="true"` di konfigurasi `main` atau `release` Android (hanya di [android/app/src/debug/AndroidManifest.xml](file:///Applications/development/Kelvin%20Toys/Flutter/android/app/src/debug/AndroidManifest.xml)).
   - Tidak ada logging secret/token/cookie (`print`/`debugPrint` tidak ditemukan di `lib/`).
3. **Mutasi Ambigu & Concurrency:**
   - Operasi create produk/stok awal, restock, penyesuaian stok, create/confirm/revise/cancel order, finalisasi, retur, refund, dan inspeksi memakai `idempotency_key` stabil untuk payload sama saat timeout dan tidak melakukan auto-retry mutasi.
   - Dialog/banner error tidak menampilkan `DioException`, `SQLSTATE`, atau `stackTrace` mentah ke UI.
4. **Print / PDF Struk 58 mm, 80 mm, Ukuran Khusus:**
   - Default struk menggunakan `80 mm` dengan pilihan `58 mm`, `80 mm`, dan `Ukuran Khusus` (bukan A4); tinggi halaman diukur langsung dari layout engine `package:pdf` (`measurePdfWidgetHeight`), batas maksimal **15 logical item rows per halaman**, header utama hanya di halaman 1, total & pembayaran hanya di halaman terakhir.
   - Pengujian unit/widget lulus untuk **1, 10, 15, 16, 30, dan 31 item** pada ketiga profil lebar.
5. **Laporan Penjualan & Laba Kotor:**
   - Terverifikasi pada unit/widget test untuk fixture **2 transaksi, 1 dokumen retur, 10 pcs terjual, 2 pcs dikembalikan, penjualan bersih Rp 76.000, modal bersih barang terjual Rp 60.000, laba kotor Rp 16.000, persentase 21,05%**, serta pemisahan pending filter vs applied filter.

---

## 4. Blocker Sebelum Digunakan Klien / Rilis Produksi

1. **Menjalankan UAT Lengkap terhadap Backend Laravel & Reverb Nyata:** Terutama alur Web + Android secara bersamaan (session replacement lintas platform, realtime live hold, confirm, finalisasi, invoice/bukti retur, serta verifikasi fixture laporan langsung dari database).
2. **Pengujian Android Aktual:** Mengaktifkan emulator/perangkat Android fisik, memastikan `cmdline-tools` dan Android licenses lengkap jika diperlukan tooling CLI, lalu menguji login, lifecycle background/resume, dan share/print Android.
3. **Konfirmasi Model Printer Fisik & Uji Cetak:** Menguji hasil PDF `58 mm` / `80 mm` / ukuran khusus pada printer kasir klien melalui layanan cetak OS (serta menentukan kebutuhan integrasi cetak thermal/cutter langsung bila OS print dialog tidak memadai).
4. **Konfigurasi Produksi:** Menyiapkan domain HTTPS produksi yang valid untuk `API_BASE_URL`, konfigurasi CORS/Sanctum/Reverb produksi pada parent domain sama untuk Web, serta Android release signing key (jangan memakai `app-debug.apk` untuk produksi).
