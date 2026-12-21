# Kelvin Toys — Frontend (Flutter Android & Web)

![Flutter](https://img.shields.io/badge/Flutter-Android%20%7C%20Web-02569B?logo=flutter&logoColor=white)
![Riverpod](https://img.shields.io/badge/State-Riverpod-0175C2)
![Laravel API](https://img.shields.io/badge/Backend-Laravel%20REST%20API-FF2D20?logo=laravel&logoColor=white)

Mengelola toko dengan catatan manual itu melelahkan: stok di gudang dan catatan sales tidak sinkron, pesanan pelanggan tercecer di chat, harga dan modal dihitung ulang tiap transaksi, dan struk ditulis tangan. **Kelvin Toys** adalah aplikasi kasir dan manajemen stok untuk toko mainan yang menyatukan semuanya — barang & stok, pesanan, penjualan, retur, sampai cetak struk langsung ke printer thermal Bluetooth — dalam satu aplikasi yang berjalan di **Android dan Web** dari satu codebase Flutter.

Frontend ini terhubung ke backend Laravel REST API di repository terpisah: [KelvinToys-Backend](https://github.com/fadhlysyahputra02/KelvinToys-Backend). Frontend tidak terhubung langsung ke database.

Sistemnya **multi-toko dalam satu database**: setiap admin mengelola tokonya sendiri (`store_id` terpisah), dan data antar-toko tidak tercampur.

## Peran Pengguna

| Peran | Yang bisa dilakukan |
|---|---|
| **Admin** | Dashboard ringkasan, kelola barang & stok (termasuk modal dan harga per pcs), customer, pesanan, finalisasi penjualan, retur, laporan, kelola user sales & gudang, impor barang dari Excel, pengaturan & ganti password |
| **Sales** | Lihat barang & stok, buat pesanan/booking untuk customer, riwayat transaksi, cetak invoice; satu akun hanya bisa login di satu perangkat |
| **Gudang** | Lihat stok (qty saja, tanpa harga/modal), penyesuaian stok beralasan yang tercatat audit dan ternotifikasi ke admin, checklist per item pesanan yang sudah terkonfirmasi/final |

## Fitur Utama

### Barang, Stok & Customer
- Daftar barang dan stok terpadu dengan pencarian dan filter status dropdown.
- Field modal dan harga per pcs terpisah; semua input harga berformat Rupiah otomatis dengan pemisah ribuan titik saat mengetik.
- Riwayat pergerakan stok, penerimaan stok, dan riwayat perubahan modal.
- Impor barang massal dari file Excel.
- Master customer; customer yang lebih dari 15 hari tanpa transaksi terakhir dinonaktifkan otomatis oleh backend.
- Notifikasi stok menipis saat stok turun di bawah 12 pcs.

### Pesanan, Penjualan & Retur
- Pesanan/booking dari sales dengan konfirmasi admin, lalu finalisasi menjadi penjualan.
- Riwayat penjualan dan detail transaksi.
- Retur penjualan dengan pemeriksaan barang dan bukti retur.
- Laporan admin.

### Notifikasi Realtime
- Notifikasi pesanan dan stok terkirim realtime via Laravel Reverb (WebSocket).
- Di web, notifikasi meluncur masuk dari kanan; di Android tersedia ikon lonceng dengan daftar notifikasi.

### Cetak & Printer Thermal
- Cetak struk/invoice dan bukti retur **langsung ke printer thermal Bluetooth** (ESC/POS, lebar 58/80mm atau custom) dari Android maupun web Chrome.
- Halaman cetak menampilkan nama printer terkoneksi dan pratinjau struk berformat rapi sebelum mencetak.
- Mode cetak gabungan, struk pelanggan, atau checklist gudang.
- Di web tersedia juga unduh/cetak PDF sebagai cadangan; di Android cetak selalu langsung ke printer Bluetooth.

### Pengalaman Pengguna
- Tata letak web full kanan-kiri yang responsif untuk desktop, tablet, dan HP.
- Dashboard admin dengan hero ringkasan; tampilan kartu rapi dan sejajar.
- Environment development dan production terpisah, sehingga uji coba data tidak mengganggu data production.

## Teknologi

- **Flutter** (Dart SDK ^3.9.2) — target Android & Web
- **Riverpod** untuk state management
- **Dio** untuk HTTP client, **go_router** untuk routing
- **Material 3** untuk UI responsif
- ESC/POS untuk printer thermal, PDF untuk pratinjau dan cadangan cetak web
- WebSocket client untuk notifikasi realtime Laravel Reverb

## Menjalankan Aplikasi

Prasyarat: Flutter SDK terpasang dan backend Kelvin Toys berjalan (lihat repo backend). Alamat API dan konfigurasi realtime diberikan lewat `--dart-define` saat menjalankan/build:

- `API_BASE_URL` — base URL API backend (wajib; aplikasi menampilkan pesan kesalahan konfigurasi bila kosong/tidak valid, tanpa fallback diam-diam)
- `REVERB_APP_KEY`, `REVERB_HOST`, `REVERB_PORT`, `REVERB_SCHEME` — konfigurasi WebSocket realtime (opsional; tanpa kunci, aplikasi berjalan dengan REST saja)

```bash
flutter pub get
flutter run -d chrome \
  --dart-define=API_BASE_URL=<base-url-api> \
  --dart-define=REVERB_APP_KEY=<kunci-reverb>
```

Untuk Android, ganti target device-nya; konfigurasi yang sama berlaku.

## Struktur Proyek

```text
lib/
  app/          # router, shell, navigasi
  core/         # konfigurasi, network, realtime, printer, tema, widget bersama
  features/
    auth/             # login & sesi
    home/             # dashboard admin & sales
    products/         # barang & impor Excel
    inventory/        # stok, penerimaan, pergerakan, modal
    customers/        # master customer
    orders/           # pesanan/booking
    sales/            # finalisasi, transaksi, invoice
    returns/          # retur & bukti retur
    warehouse/        # gudang: stok qty-only & checklist pesanan
    notifications/    # daftar notifikasi
    printer/          # pengaturan & koneksi printer Bluetooth
    reports/          # laporan admin
    sales_management/ # kelola user sales
    settings/         # pengaturan & ganti password
```

## Status

Aplikasi aktif dikembangkan dan dipakai sebagai sistem kasir/stok dengan environment dev dan production terpisah. Backend: [KelvinToys-Backend](https://github.com/fadhlysyahputra02/KelvinToys-Backend).

---

Project ini bagian dari portofolio Syahputra, yang membuka jasa pembuatan aplikasi web & mobile — terutama sistem operasional seperti kasir/stok, manajemen sekolah, dan ujian online.
