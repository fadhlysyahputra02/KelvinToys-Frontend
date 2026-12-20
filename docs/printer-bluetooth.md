# Fitur Printer Bluetooth — Kelvin Toys Flutter (Tahap 1)

Dokumen ini menjelaskan fitur koneksi printer thermal Bluetooth tahap 1 dan
checklist uji fisiknya. **Status: implementasi selesai dan lulus test
otomatis, tetapi belum terverifikasi di unit printer fisik.** Jangan
menganggap fitur ini terbukti di lapangan sebelum checklist di bagian bawah
dijalankan pada printer sebenarnya.

## Printer target

- **PUTIAN POS POS80-01** — thermal 80 mm, Bluetooth + USB 2-in-1
  label/struk, port RJ11 untuk laci kasir.
- Tahap 1 hanya memakai **Bluetooth (mode struk/receipt)** dari aplikasi
  **Android**. USB, cetak label, dan laci kasir RJ11 adalah tahap opsional
  berikutnya.
- Di **Web**, halaman Pengaturan Printer menampilkan penjelasan bahwa cetak
  langsung hanya tersedia di Android; cetak invoice/bukti retur di Web tetap
  memakai dialog cetak browser (PDF) seperti sebelumnya.

## Cara memakai

1. Pastikan printer dalam **mode struk/receipt**, bukan mode label. Printer
   2-in-1 yang berada di mode label dapat terhubung tetapi tidak mencetak,
   atau mencetak karakter acak, karena bahasa perintahnya berbeda.
2. Pairing printer dari **Pengaturan Bluetooth Android** terlebih dahulu
   (Pengaturan > Perangkat terhubung > Pasangkan perangkat baru). Aplikasi
   hanya menampilkan perangkat yang sudah ter-pairing; aplikasi tidak
   melakukan scan/discovery dan tidak meminta izin lokasi.
3. Di aplikasi, masuk sebagai **administrator**, buka menu **Printer**
   (`/admin/printer`).
4. Berikan izin Bluetooth ("Perangkat di sekitar") bila diminta. Izin ini
   hanya untuk terhubung ke printer kasir.
5. Pilih printer dari daftar **Perangkat Ter-pairing**. Aplikasi menyimpan
   pilihan (nama + alamat MAC) di perangkat ini saja — tidak dikirim ke
   backend dan tidak hilang saat logout — lalu mencoba terhubung.
6. Setelah status **Terhubung**, tekan **Test Print** untuk mencetak struk
   uji 80 mm.
7. **Putuskan** memutus koneksi tanpa menghapus pilihan. **Ganti Printer**
   memutus koneksi dan menghapus pilihan tersimpan.

## Isi struk uji

Struk uji mencetak nama toko, nama printer, tanggal-jam, lebar kertas,
penggaris angka selebar 48 kolom, teks normal/tebal/rata tengah, kolom
kiri-kanan, dan contoh total. Tujuannya memverifikasi sekaligus:

- koneksi Bluetooth benar-benar hidup;
- lebar efektif kertas (garis pemisah dan penggaris tidak terpotong/wrap);
- perataan kolom harga kiri-kanan;
- karakter angka dan pemisah ribuan terbaca;
- jarak/potongan kertas di akhir struk.

## Penanganan error di aplikasi

| Kondisi | Perilaku |
| --- | --- |
| Izin Bluetooth belum diberikan | Penjelasan fungsi izin + tombol **Minta Izin Bluetooth**. |
| Izin ditolak permanen | Arahan mengaktifkan izin dari pengaturan aplikasi + tombol **Buka Pengaturan Aplikasi**. |
| Bluetooth mati | Pesan "Bluetooth belum menyala" + tombol **Muat Ulang**. |
| Belum ada perangkat ter-pairing | Panduan pairing dari Pengaturan Bluetooth Android. |
| Printer mati / di luar jangkauan / mode label | Status **Gagal Terhubung** dengan arahan memeriksa printer dan mode struk; pilihan tetap tersimpan untuk dicoba lagi. |
| Gagal saat test print (kertas habis, koneksi putus) | Pesan gagal cetak, status kembali **Terputus**, tidak ada pengulangan otomatis. |
| Dibuka di Web | Halaman penjelasan; gunakan dialog cetak browser. |

## Catatan teknis

- Transport: MethodChannel native `kelvin_toys/printer_bluetooth`
  (`PrinterBluetooth.kt`). Menghubungkan membatalkan discovery, mencoba
  socket RFCOMM aman (UUID SPP `00001101-0000-1000-8000-00805F9B34FB`),
  lalu fallback socket insecure dengan satu kali percobaan ulang berjeda;
  tiap percobaan ber-timeout 10 detik dan socket gagal selalu ditutup.
  Kegagalan menampilkan kode diagnostik (mis. `socket_ditolak`, `timeout`)
  di halaman Pengaturan Printer. Permintaan izin `BLUETOOTH_CONNECT`
  Android 12+ dan membuka pengaturan aplikasi lewat MethodChannel
  `kelvin_toys/printer_permission` di `MainActivity`.
- Konten: package `esc_pos_utils_plus` (`Generator` + `PaperSize.mm80`)
  membangun byte ESC/POS struk uji. Teks struk uji sengaja ASCII saja
  sampai codepage printer terverifikasi.
- Lebar baris diasumsikan **48 kolom** (80 mm, font A). Ini asumsi yang
  harus diverifikasi dari hasil test print fisik; bila garis pemisah wrap
  atau tepi terpotong, konstanta `escPos80mmColumns` di
  `lib/features/printer/data/escpos_test_receipt.dart` yang disesuaikan.
- Perintah potong kertas ESC/POS standar dikirim di akhir struk. Bila unit
  tidak memiliki auto-cutter, struk diberi jarak sobek oleh perintah feed
  sebelum perintah potong.
- Asumsi transport adalah Bluetooth Classic (SPP). Bila unit ternyata
  hanya BLE, penggantian terbatas pada delegate platform di
  `lib/core/printer/platform/`.

## Checklist uji fisik (wajib sebelum dinyatakan siap)

Jalankan di perangkat Android dan printer POS80-01 sebenarnya, lalu catat
hasilnya (foto struk uji sangat membantu):

- [ ] Printer dalam mode struk/receipt dan kertas thermal 80 mm terpasang.
- [ ] Pairing dari Pengaturan Bluetooth Android berhasil; nama perangkat
      yang muncul dicatat.
- [ ] Buka menu Printer sebagai admin; izin Bluetooth diminta dengan
      penjelasan, dan setelah diberikan daftar perangkat tampil.
- [ ] Pilih printer: status menjadi **Terhubung**.
- [ ] **Test Print**: struk tercetak, teks terbaca jelas, garis pemisah dan
      penggaris angka tidak terpotong di tepi dan tidak wrap, kolom
      kanan (harga/total) rapi, akhir struk terpotong/terjarak rapi.
- [ ] Matikan printer, lalu coba **Hubungkan** dan **Test Print**: pesan
      error jelas, aplikasi tidak menggantung dan tidak mencetak ganda.
- [ ] Nyalakan lagi printer, hubungkan ulang dari pilihan tersimpan tanpa
      memilih ulang perangkat.
- [ ] Tutup dan buka lagi aplikasi: pilihan printer tetap tersimpan,
      status awal Terputus, tombol Hubungkan tersedia.
- [ ] Tolak izin Bluetooth (termasuk "jangan tanya lagi" bila tersedia):
      halaman memberi arahan yang benar dan tombol pengaturan aplikasi
      bekerja.
- [ ] Matikan Bluetooth perangkat: halaman menampilkan keadaan Bluetooth
      mati dan pulih setelah dinyalakan + Muat Ulang.
- [ ] Buka halaman yang sama di Web: tampil penjelasan Android-only, tidak
      ada error.

Setelah checklist ini lulus, perbarui dokumen ini dan
`docs/known-limitations.md` dengan hasil nyatanya (lebar kolom efektif,
perilaku auto-cutter, nama Bluetooth perangkat), lalu lanjutkan ke tahap 2
(cetak langsung invoice & bukti retur).
