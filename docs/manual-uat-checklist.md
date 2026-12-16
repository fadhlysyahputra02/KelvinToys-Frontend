# Checklist UAT Manual — Kelvin Toys Flutter (Android & Web)

Gunakan checklist ini saat backend Laravel API + Laravel Reverb aktif pada environment uji (mis. `http://localhost:8000/api/v1` untuk Web dan `http://10.0.2.2:8000/api/v1` untuk Emulator Android). Jangan memakai akun dengan password hardcoded di source code.

---

## 1. Autentikasi, Sesi, & Role Guard
- [ ] **Web — Login & Refresh:** Login Admin di `http://localhost:3000` (`flutter run -d chrome --web-hostname=localhost --web-port=3000 --dart-define=API_BASE_URL=http://localhost:8000/api/v1`), tekan refresh browser, pastikan tetap masuk melalui `/auth/me`. Verifikasi tidak ada bearer token di `Application -> Local Storage` / `Session Storage`.
- [ ] **Android — Login & Restore Token:** Login Sales di emulator/perangkat Android, tutup penuh aplikasi lalu buka kembali, pastikan sesi dipulihkan.
- [ ] **Session Replacement Lintas Platform:** Login akun Sales yang sama di Web dan Android secara bergantian. Saat perangkat kedua login, perangkat pertama harus keluar saat request berikutnya / resume dengan pesan `"Akun Anda digunakan untuk login pada perangkat lain."` dan cache bersih.
- [ ] **Multi-Sesi Admin:** Login Admin di Web dan Android sekaligus; keduanya tetap aktif.
- [ ] **Role Guard:** Login sebagai Sales, coba akses URL `/#/admin/sales`, `/#/admin/reports`, `/#/admin/products/new`, dan `/#/admin/sales/1/return`; pastikan semuanya ditolak dan tidak membocorkan data modal/HPP/laba.

## 2. Master Barang, Stok, & Pelanggan
- [ ] **Create Barang + Stok Awal Atomik:** Buat barang baru dengan isi per dus > 1, harga pcs, harga dus (pastikan harga dus tidak berubah otomatis saat harga pcs diubah), modal awal, dan stok awal. Verifikasi tidak terjadi duplikasi saat submit.
- [ ] **Daftar Tidak Menghilang:** Buka daftar **Barang & Stok** dan **Pelanggan Langganan**, tunggu pengecekan sesi berkala / navigasi bolak-balik ke detail; pastikan daftar tidak menghilang menjadi kosong.
- [ ] **Restock & Ubah Modal:** Lakukan restock dus, cek konversi pcs, centang/tidak centang `"Jadikan modal ini sebagai modal terbaru"`, lalu uji perubahan modal dengan alasan wajib.
- [ ] **Kondisi & Penyesuaian Stok:** Uji tandai tidak layak jual, kembalikan ke layak jual, serta koreksi stok fisik; pastikan total stok terjaga dan barang nonaktif tetap berstatus nonaktif.

## 3. Pesanan Sales, Live Hold, & Realtime (2 Akun Terpisah)
Siapkan Browser Profil A (Sales A) dan Browser Profil B / Android (Sales B):
- [ ] **Auto Hold & Debounce:** Sales A membuat draf pesanan dan mengetik jumlah `60` pcs. Tunggu > 500 ms hingga muncul `"Ditahan sementara"`.
- [ ] **Realtime Antar-Sales:** Pada layar Sales B, stok tersedia untuk barang tersebut langsung berkurang `60` pcs. Ketika Sales B mengetik jumlah melebihi sisa tersedia, muncul penolakan merah sesuai nama Sales A yang menahan stok.
- [ ] **Heartbeat & Navigasi Keluar:** Biarkan editor Sales A terbuka > 45 detik (heartbeat tetap menahan stok). Tekan Back/Keluar dari editor -> verifikasi penjelasan pelepasan hold sementara dan stok kembali tersedia bagi Sales B.
- [ ] **Konfirmasi Pesanan & Revisi Admin:** Sales A mengonfirmasi pesanan (cek dialog rincian item, harga/pcs, jumlah, total). Pastikan setelah dikonfirmasi status menjadi **Dikonfirmasi (Booking)** (read-only untuk Sales, tidak bertuliskan "Penjualan selesai"). Uji Admin revisi/batal dengan alasan wajib.

## 4. Penyelesaian Penjualan (Finalisasi), Retur, Refund, & Inspeksi
- [ ] **Diskon Baris & Pembayaran Campuran:** Admin membuka pesanan terkonfirmasi → **Proses Pembayaran**, isi **Potongan untuk baris ini (Rp)** (verifikasi potongan tidak dikalikan jumlah pcs), pilih metode **Campuran** (Tunai + Transfer), selesaikan penjualan.
- [ ] **Retur Barang (Penjualan Dus Diretur Pcs):** Buka **Detail Penjualan** → klik **Retur Barang**, masukkan jumlah retur dalam `pcs`, isi alasan, verifikasi preview backend tampil otomatis, centang `"Barang sudah diterima di gudang"`, simpan.
- [ ] **Refund & Inspeksi Bertahap:** Pada detail retur, pastikan status belum selesai sebelum **Bagian A (Pengembalian Uang)** dan **Bagian B (Pemeriksaan Barang)** sama-sama selesai. Catat pengembalian uang (Tunai/Transfer/Campuran tepat sama dengan `refund_due`) dan inspeksi sebagian (mis. layak jual + tidak layak jual) dengan **Catatan Pemeriksaan Umum \***.

## 5. Cetak PDF Invoice & Bukti Retur (`58 mm`, `80 mm`, `Ukuran Khusus`)
- [ ] **Ukuran Struk & Preview:** Buka **Invoice** dan **Bukti Retur**, uji pemilih lebar **58 mm**, **80 mm**, dan **Ukuran Khusus**. Pastikan keterangan `"Maksimal 15 item per halaman. Panjang halaman mengikuti isi."` tampil dan preview mengikuti isi (bukan A4 tinggi penuh).
- [ ] **Pagination 15, 16, 30, 31 Item:** Gunakan transaksi dengan ≥ 16 dan ≥ 31 item:
  - 15 item → 1 halaman
  - 16 item → 2 halaman (`15 + 1`, halaman 2 pendek mengikuti isi)
  - 30 item → 2 halaman (`15 + 15`)
  - 31 item → 3 halaman (`15 + 15 + 1`)
- [ ] **Konten Struk:** Pastikan header utama hanya di halaman 1, halaman lanjutan hanya bertuliskan `"Lanjutan - Halaman X dari Y"`, total & pembayaran hanya di halaman terakhir, tidak ada `No: SL-...`, tidak ada `(Asia/Jakarta)`, tidak ada kode item di baris barang, tanda `:` sejajar, serta tidak ada modal/HPP/laba.
- [ ] **Print / Unduh:** Batalkan dialog cetak OS dan pastikan transaksi tidak berubah atau terduplikasi. Jika printer thermal tersedia, cetak fisik dari dialog OS dan catat hasil per model printer.

## 6. Laporan Penjualan & Laba Kotor (Admin)
- [ ] **Fixture Laporan:** Dengan 2 penjualan final (`10 pcs`, gross `Rp 100.000`, diskon `Rp 6.000`, modal `Rp 74.000`) dan 1 retur (`2 pcs`, nilai `Rp 18.000`, pengurang modal `Rp 14.000`), verifikasi UI menampilkan:
  - `2 transaksi`, `1 dokumen`, `10 pcs`, `2 pcs`, `Jumlah terjual bersih: 8 pcs`
  - `Penjualan Bersih: Rp 76.000`, `Modal Bersih Barang Terjual: Rp 60.000`, `Laba Kotor: Rp 16.000`, `Persentase laba kotor: 21,05%`
  - `Total pergerakan uang bersih: Rp 76.000` (jika refund selesai pada periode sama) dengan label `"Bukan Saldo Kas/Bank"`.
- [ ] **Filter Pending vs Applied:** Pilih **Hari Ini** sebelum menekan **Terapkan**; pastikan muncul `"Pilihan filter berubah. Tekan Terapkan untuk memperbarui laporan."` dan banner periode tetap menunjukkan data yang sedang dimuat sampai **Terapkan** ditekan.
