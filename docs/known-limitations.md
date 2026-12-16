# Known Limitations — Kelvin Toys Flutter (Tahap 8A)

Dokumen ini mencatat keterbatasan teknis, scope yang memang belum dikerjakan, dan hal yang masih memerlukan konfirmasi atau verifikasi lapangan sebelum pemakaian penuh oleh klien.

---

## 1. Platform & Runtime Belum Terverifikasi Penuh
- **Android Runtime & Emulator:** Build debug APK (`flutter build apk --debug`) berhasil dibuat, namun aplikasi belum dijalankan secara runtime di emulator `Pixel_7_Pro` maupun perangkat fisik Android pada sesi audit ini. `flutter doctor -v` juga mencatat `cmdline-tools component is missing` dan `Android license status unknown`.
- **Target iOS:** Tidak ada dukungan maupun pekerjaan iOS pada proyek ini sesuai batasan scope.
- **Realtime Multi-User & Backend Live:** Seluruh 102 unit/widget test pada repo menggunakan dependency mock; alur WebSocket Reverb lintas dua akun nyata dan konsistensi data backend produksi/staging belum diuji otomatis secara E2E di sesi 8A.

## 2. Pencetakan & Printer Kasir
- **Cetak Via Layanan / Dialog OS (`printing`):** Aplikasi menghasilkan PDF dan mengirimkannya melalui dialog cetak / share sistem operasi OS (Web browser print dialog & Android Print Service). Belum mendukung koneksi langsung **ESC/POS Bluetooth, USB, LAN/Wi-Fi**, maupun **silent printing** tanpa dialog.
- **Pemotongan Kertas Otomatis (Auto-Cutter):** Pemisahan halaman PDF (`<= 15` item per halaman) tidak mengirim perintah hardware cutter. Apakah kertas terpotong per halaman atau di akhir cetakan sepenuhnya bergantung pada driver OS dan pengaturan printer fisik klien.
- **Ukuran Kertas Final:** Profil `58 mm`, `80 mm`, dan `Ukuran Khusus` dengan batas maksimal 15 item per halaman sudah tersedia di UI, namun kalibrasi akhir pada unit printer fisik klien belum dilakukan.
- **Karakter PDF:** Renderer PDF memakai font standar `Helvetica` bawaan (tanpa unduh font remote saat cetak), sehingga simbol Unicode non-Latin tertentu yang tidak didukung Helvetica harus dihindari.

## 3. Keamanan & Penyimpanan File Lokal
- **PDF yang Diunduh/Disimpan Pengguna:** File PDF Invoice atau Bukti Retur yang sengaja diunduh (Web) atau disimpan/dibagikan (Android) oleh admin berada di sistem file perangkat pengguna, sehingga proses logout aplikasi tidak dapat menarik kembali atau menghapus file yang sudah disimpan ke perangkat tersebut.
- **Deteksi Session Replaced:** Untuk layar yang idle, pemeriksaan sesi dilakukan berkala saat aplikasi aktif dan saat request protected; tidak ada mekanisme push logout instan apabila pengguna diam tanpa aktivitas di antara interval pemeriksaan.
- **Pemulihan Draft Lokal & Operasi Ambigu (Batasan Penyimpanan):** Draft isian dan `idempotency_key` kini disimpan secara lokal (IndexedDB pada Web, SQLite terenkripsi AndroidKeyStore pada Android) dengan TTL default 24 jam. Namun, apabila pengguna menutup paksa browser (`window close`), OS mematikan proses (`app kill`) sebelum write asynchronous selesai, atau browser menghapus/menolak penyimpanan (*storage eviction* / mode privasi / kuota penuh), data belum tentu tersimpan. Pada Web, enkripsi lokal dengan key di sisi klien bukan proteksi terhadap XSS. Lihat [draft-protection-and-recovery.md](draft-protection-and-recovery.md).

## 4. Fitur Bisnis di Luar Scope Hingga Tahap 8A
- Belum ada fitur: cetak massal, export laporan ke PDF/Excel, perhitungan laba bersih / biaya operasional / kerugian barang rusak, utang/piutang atau cicilan pembayaran/refund, penukaran barang saat retur, pembatalan/koreksi dokumen retur atau penjualan yang sudah diposting, serta kebijakan retensi/arsip data lama.
- APK yang dibangun pada tahap verifikasi ini adalah **debug APK** (memerlukan HTTPS produksi dan release signing key sebelum distribusi ke pengguna akhir).
