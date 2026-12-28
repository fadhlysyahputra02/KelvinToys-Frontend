# Kontrak API Checklist, Transfer, dan Riwayat Stok

Diselaraskan dengan kontrak backend final (backend PR #16, head
`a988d48`). Semua path di bawah prefix `/api/v1` yang ditambah
`ApiClient`. Parsing frontend tetap toleran terhadap alias field lama
supaya payload lama tidak mematahkan UI.

## Role dan akun karyawan

- Role yang tersisa: Admin Utama (`admin`), Admin Gudang
  (`admin_gudang`), Sales (`sales`). Role gudang store lama
  (`warehouse`) dihapus.
- `accesses` karyawan hanya subset dari `sales` dan `admin_gudang`.
- Payload user dapat memuat `admin_gudang_unbound: bool` untuk akun
  Admin Gudang yang belum terikat gudang luar; frontend memakainya
  bila ada, kalau tidak menurunkan dari `stock_location_id == null`.
  Akun lama `warehouse` dari API lama diperlakukan sebagai
  `admin_gudang` belum terikat.
- Akun dikelola lewat `GET/POST /admin/employees` dan
  `PATCH /admin/employees/{id}`; ikatan gudang luar dikirim sebagai
  `stock_location_id`.

## Checklist per lokasi

- `GET /checklists?status=&search=&page=&per_page=`
- `GET /checklists/{orderId}`
- `PATCH /checklists/{orderId}/items/{itemId}` body
  `{is_checked, stock_location_id?}` (lokasi kelompok item, karena
  item yang sama bisa teralokasi ke beberapa lokasi).
- `POST /checklists/{orderId}/complete|reopen` body
  `{stock_location_id}` — wajib untuk Admin Utama pada pesanan
  multi-lokasi; frontend selalu mengirim lokasi kelompok yang
  diselesaikan/dibuka lagi.
- Admin Utama boleh checklist semua lokasi; Admin Gudang hanya
  gudang luar yang ditugaskan. Izin per kelompok dibaca dari flag
  `can_mutate`; status kelompok lain tetap tampil tersinkron.
- Stok satu lokasi hanya berkurang setelah checklist lokasi itu
  lengkap. Statusnya dibaca dari `stock_deducted`,
  `stock_deducted_at`, `stock_deducted_by`, dan objek respons
  `stock_deduction`. Payload lama tanpa field itu tidak diklaim
  sudah/belum berkurang.
- Endpoint lama `/warehouse/*` sudah dihapus backend
  (`410 ROLE_WAREHOUSE_REMOVED`) dan tidak dipanggil lagi; kode
  error itu dipetakan ke pesan yang jelas di `ApiClient`.

## Stok fisik, tersedia, reservasi

- Produk: `physical_pieces` (fisik), `available_pieces` /
  `total_available_pieces` (tersedia), `reserved_pieces`
  (reservasi). Rincian per lokasi di `stock_locations[]` dengan
  field yang sama per lokasi.
- UI menampilkan fisik vs tersedia/reservasi; payload lama tanpa
  rincian jatuh ke angka tersedia yang ada.

## Transfer Store ke gudang luar

- `GET /admin/inventory/transfers?page=&per_page=` — daftar transfer
  terakhir ditampilkan di halaman Transfer Stok.
- `POST /admin/inventory/transfers` (Admin Utama) body
  `{product_id, to_stock_location_id, quantity_pieces, reason,
  idempotency_key}`. Frontend memvalidasi qty tidak melebihi stok
  tersedia Store bila angka itu ada di payload produk; backend
  tetap penegak batasnya.

## Riwayat pergerakan stok

- Admin Utama: `GET /admin/inventory/movements`.
- Admin Gudang: `GET /admin-gudang/stock-movements` (lokasi tugasnya).
- Filter: `product_id`, `stock_location_id`, `movement_type`,
  `date_from`, `date_to` (plus `page`/`per_page` dan `search`
  kode/nama barang yang juga disaring di klien).
- Jenis pergerakan yang ditawarkan filter: `transfer_out`,
  `transfer_in`, `checklist_deduction`, `quantity_edit`,
  `stock_adjustment`, `product_added`, `product_deleted`,
  `reservation_release`, `order_cancelled`, `sales_return`,
  `initial_stock`, `restock`, `sale`. Kategori tampilan (transfer,
  pengurangan checklist, edit qty, tambah/hapus, batal/release,
  retur) diturunkan dari `movement_type`.
- Entri menampilkan barang, qty delta, saldo sebelum/sesudah,
  pelaku, waktu, lokasi atau dari-ke, referensi, dan alasan bila
  payload menyediakannya.
