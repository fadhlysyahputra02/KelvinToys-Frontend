# Perlindungan Isian Lokal & Pemulihan Koneksi — Kelvin Toys

Dokumen ini merangkum arsitektur penyimpanan draft lokal, matriks form yang dilindungi, kebijakan keamanan/TTL, kontrak pemulihan server, serta batasan penyimpanan pada Android dan Web.

---

## 1. Prinsip Sistem Tetap Online
- **Tidak ada transaksi offline:** Aplikasi tetap sistem online. Tidak ada pembuatan penjualan offline, penahanan stok offline (*offline hold*), ataupun auto-sync / antrean mutasi otomatis di background saat reconnect.
- **Otoritas Backend:** Saldo stok, harga jual, modal/HPP, `version`, `hold_revision`, dan hasil finalisasi/refund/restock sepenuhnya diputuskan oleh server Laravel.
- **Retry Manual:** Operasi idempotent yang mengalami timeout/putus hanya diulang atas tindakan eksplisit pengguna dengan `idempotency_key` dan payload kanonis yang sama.

---

## 2. Arsitektur Penyimpanan Lokal
- **Web (`lib/core/drafts/storage/local_draft_storage_web.dart`):**
  - Menggunakan **IndexedDB** (`kelvin_toys_local_drafts_v1`, object store `draft_records`).
  - **Tidak** menggunakan `localStorage` untuk menyimpan token maupun record draft.
  - Tidak menyimpan token/cookie/password. Enkripsi lokal dengan key yang tersimpan bersama data di browser **tidak** diklaim sebagai proteksi terhadap serangan XSS (mitigasi XSS tetap bergantung pada sanitasi, CSP, dan session cookie `HttpOnly`).
- **Android (`LocalDraftDatabase.kt` + `local_draft_storage_io.dart`):**
  - Menggunakan **SQLite** terstruktur (`kelvin_toys_drafts.db`) yang dipadukan dengan **`AndroidKeyStore` AES-256-GCM** (`kelvin_toys_draft_master_key_v1`, API 23+).
  - Kunci master berada di `AndroidKeyStore` dan **tidak pernah** ditulis dalam plaintext bersama file database SQLite.
  - Kolom indeks (`record_key`, `env_namespace`, `user_id`, `local_revision`, `tab_instance_id`, `expires_at_ms`, `updated_at_ms`) dipisahkan dari `payload_cipher` yang terenkripsi at-rest.

---

## 3. Kebijakan Keamanan, Namespace, & Expiry
- **Namespace & Isolasi Akun:** Record dikunci dengan `envNamespace` (berasal dari `API_BASE_URL` terkanonisasi atau `--dart-define=APP_ENV_NAMESPACE`), `userId`, `role`, `formType`, `resourceId`, dan `localDraftId`. Draft User A atau staging tidak pernah tampil atau dikirim lewat sesi User B / production.
- **Redaction Firewall (`DraftSecuritySanitizer`):**
  - Field berpola `password`, `passwd`, `secret`, `token`, `cookie`, `xsrf`, `csrf`, `authorization`, `bearer`, `pin` selalu dibuang sebelum write.
  - Role `sales` tidak pernah menyimpan field modal/HPP (`latest_cost_piece`, `unit_cost_piece`, `cost_total`, `line_cost_total`, dll.).
- **Form yang Tidak Pernah Disimpan ke Draft/Outbox:** Login, Tambah Sales (password awal), dan Reset Password Sales.
- **TTL Expiry:** Default **24 jam** (dapat dikonfigurasi dengan `--dart-define=LOCAL_DRAFT_TTL_HOURS=<jam>`). Record kedaluwarsa dihapus saat startup/restore maupun sebelum daftar draft dimuat.
- **Perilaku Sesi Berakhir:**
  - **Explicit logout:** Jika ada draft belum selesai, aplikasi meminta konfirmasi lalu menghapus seluruh draft lokal akun tersebut.
  - **`SESSION_REPLACED` / `ACCOUNT_DISABLED`:** Menghentikan timer/heartbeat, membersihkan state UI, dan menghapus draft lokal akun dari perangkat.
  - **Session expired biasa (`UNAUTHENTICATED`):** Draft dipertahankan hingga batas TTL dan hanya dipulihkan apabila user yang **sama** login kembali.

---

## 4. Batasan Penyimpanan & Operasional
- **Browser Close / App Kill Mendadak:** Karena penulisan IndexedDB dan MethodChannel SQLite bersifat asynchronous, penutupan tab/browser secara tiba-tiba atau *force kill* oleh OS sebelum penulisan selesai tidak menjamin byte terakhir sudah ter-commit.
- **Browser Storage Eviction / Kuota / Mode Privasi:** Browser dapat membersihkan IndexedDB saat kuota menipis, menolak akses di mode privasi ketat, atau gagal menulis saat kuota penuh. Jika simpan lokal gagal, banner menampilkan: `"Isian belum dapat disimpan di perangkat. Jangan tutup halaman."` dengan tombol `"Coba simpan kembali"`.
- **Multi-Tab:** Tab browser berbeda mempertahankan `tabInstanceId` terpisah (disimpan hanya sebagai ID acak non-sensitif di `sessionStorage`) untuk form pembuatan baru, dan pengecekan optimistik `localRevision` untuk resource yang sama agar tab tidak saling menimpa secara diam-diam.
