# Update In-App Kelvin Toys (Android)

Supaya APK tidak perlu dikirim manual tiap ada versi baru, aplikasi Android
mengecek pembaruan sendiri saat dibuka, mengunduh APK-nya, dan pengguna
tinggal menekan **Install** sekali di layar Android.

Cara kerjanya:

1. Saat aplikasi dibuka (sekali per sesi, Android saja — web tidak),
   aplikasi memanggil `GET {API_BASE_URL}/app-update`. Karena memakai
   `API_BASE_URL` yang sama dengan fitur lain, build dev hanya melihat
   update dev dan build production hanya melihat update production.
2. Bila `latest_version_code` lebih besar dari versi terpasang, muncul
   dialog berisi versi baru + catatan rilis, dengan tombol
   **Unduh & Install** dan **Nanti**.
3. Bila `mandatory: true` **atau** versi terpasang di bawah
   `min_supported_version_code`, dialog tidak punya tombol **Nanti** dan
   tidak bisa ditutup sebelum update dipasang.
4. APK yang diunduh dipilih sesuai ABI perangkat
   (`Build.SUPPORTED_ABIS`): `arm64-v8a` didahulukan, lalu
   `armeabi-v7a`, terakhir `universal` sebagai fallback.
5. Unduhan disimpan di cache aplikasi, lalu **SHA-256-nya wajib cocok**
   dengan manifest sebelum installer dibuka. URL non-HTTPS dan versi yang
   tidak lebih baru (downgrade) selalu ditolak.
6. Installer Android dibuka lewat FileProvider; pengguna menekan
   **Install** sekali. Bila izin "Install aplikasi tidak dikenal" belum
   diberikan, aplikasi mengarahkan ke halaman pengaturannya.

> **Penting:** APK pertama yang sudah berfitur ini tetap harus dipasang
> manual sekali (kirim file seperti biasa). Update berikutnya baru bisa
> dari dalam aplikasi. Dan semua APK update **wajib ditandatangani keystore
> yang sama** — ganti keystore berarti aplikasi lama harus di-uninstall
> dulu (data lokal hilang), Android menolak install di atasnya.

## 1. Buat keystore release (sekali saja, di MacBook)

Keystore adalah "tanda tangan" aplikasi. Dibuat **sekali**, dipakai
selamanya untuk semua rilis dev maupun production, dan **tidak pernah**
masuk repo/chat.

```bash
mkdir -p ~/Documents/KelvinToys/signing
keytool -genkeypair -v \
  -keystore ~/Documents/KelvinToys/signing/kelvin-toys-release.jks \
  -alias kelvin-toys \
  -keyalg RSA -keysize 2048 -validity 10000
```

- Isi password keystore dan password key saat diminta (boleh sama).
  **Password jangan dikirim ke chat/screenshot** — simpan di password
  manager.
- **Cadangkan** file `.jks` + passwordnya di tempat aman terpisah
  (mis. password manager / drive pribadi). Kalau keystore hilang, tidak
  ada cara membuat yang sama: semua perangkat harus uninstall lalu
  install manual lagi.

## 2. Buat `android/key.properties` (sekali saja, di MacBook)

Di folder project frontend:

```properties
storeFile=/Users/<nama-user>/Documents/KelvinToys/signing/kelvin-toys-release.jks
storePassword=<password-keystore>
keyAlias=kelvin-toys
keyPassword=<password-key>
```

`android/app/build.gradle.kts` membaca file ini bila ada dan memakai
signing release; bila tidak ada, build release jatuh ke debug signing
(supaya `flutter run --release` tetap jalan di mesin tanpa keystore —
tapi APK debug-signed **tidak bisa** meng-update APK release-signed dan
sebaliknya). `key.properties`, `*.jks`, dan `*.keystore` sudah masuk
`.gitignore`, jadi tidak akan ikut ter-commit.

## 3. Naikkan versi tiap rilis

Di `pubspec.yaml`, naikkan `version: <nama>+<kode>`:

```yaml
version: 1.0.2+3
```

- Angka sesudah `+` adalah `versionCode` Android — **wajib selalu naik**
  tiap rilis, tidak boleh sama/turun. Inilah yang dibandingkan aplikasi
  dengan `latest_version_code` di manifest.
- Nama versi (`1.0.2`) yang tampil ke pengguna.

## 4. Build APK per environment

Selalu build lewat script `scripts/build-apk.sh` supaya APK dev dan
production masuk foldernya masing-masing dan tidak pernah tertukar:

```bash
./scripts/build-apk.sh dev         # config/development.json
./scripts/build-apk.sh production  # config/production.json
```

Script menjalankan `flutter build apk --release --split-per-abi` dengan
config environment tersebut, lalu menyalin hasilnya ke folder sendiri:

- dev → `build/app/outputs/flutter-apk/apps-dev/`
- production → `build/app/outputs/flutter-apk/app-production/`

Di dalam tiap folder ada:

- `app-armeabi-v7a-release.apk` (HP lama 32-bit)
- `app-arm64-v8a-release.apk` (HP baru 64-bit)
- salinan bernama `kelvintoys testing v<versi>.apk` (dev) atau
  `kelvintoys v<versi>.apk` (production) dari varian armeabi-v7a, untuk
  kirim/install manual.

Di akhir, script mencetak isi folder tujuan, SHA-256, dan ukuran byte
kedua APK split — persis yang dibutuhkan manifest di langkah 6, jadi
tidak perlu menghitung manual lagi.

Catatan: `--split-per-abi` membuat `versionCode` terpasang ber-offset per
ABI (armeabi-v7a = 1000+base, arm64-v8a = 2000+base). Aplikasi
menormalisasikannya kembali ke angka base sebelum membandingkan dengan
manifest, jadi manifest tetap diisi angka sesudah `+` di pubspec.
Konsekuensinya angka base itu **harus tetap di bawah 1000**, dan kedua
varian split harus selalu dipublish bersama. APK universal tidak dibangun
script ini; entri universal di manifest boleh dikosongkan. (Android
sendiri menolak memasang APK universal berkode base kecil di atas APK
split berkode ber-offset karena dianggap downgrade.)

## 5. Upload APK ke VPS

Upload kedua APK split dari folder environment-nya ke folder publik
backend environment yang sama, `public/app-updates/` (dev dan production
foldernya terpisah mengikuti backend masing-masing), misalnya production:

```bash
scp build/app/outputs/flutter-apk/app-production/app-armeabi-v7a-release.apk \
    build/app/outputs/flutter-apk/app-production/app-arm64-v8a-release.apk \
    <user>@<vps>:<path-backend>/public/app-updates/
```

Untuk dev, ambil dari `apps-dev/` dan upload ke backend dev. Nama file
bebas, yang penting URL finalnya HTTPS dan bisa diunduh tanpa login,
contoh:
`https://api.kelvintoys.web.id/app-updates/app-arm64-v8a-release.apk`.

## 6. Set env `APP_UPDATE_*` di backend

Di `.env` backend environment tersebut, isi manifest-nya. Nama env
mengikuti implementasi backend (`config/app_update.php`): unduhan per ABI
memakai awalan `APP_UPDATE_DOWNLOAD_*`, dan tidak ada env
`APP_UPDATE_AVAILABLE` — update dianggap tersedia begitu versi dan
unduhannya terisi valid. Contoh production (dev sama, host-nya
`dev-api.kelvintoys.web.id`):

```dotenv
APP_UPDATE_LATEST_VERSION_CODE=3
APP_UPDATE_LATEST_VERSION_NAME=1.0.2
APP_UPDATE_MIN_SUPPORTED_VERSION_CODE=
APP_UPDATE_MANDATORY=false
APP_UPDATE_RELEASE_NOTES="Dashboard admin baru: grafik penjualan 7 hari, stok menipis, dan ringkasan toko."
APP_UPDATE_PUBLISHED_AT=2026-12-25T17:00:00+07:00
APP_UPDATE_DOWNLOAD_ARMEABI_V7A_URL=https://api.kelvintoys.web.id/app-updates/app-armeabi-v7a-release.apk
APP_UPDATE_DOWNLOAD_ARMEABI_V7A_SHA256=<SHA-256 dari output script>
APP_UPDATE_DOWNLOAD_ARMEABI_V7A_SIZE_BYTES=<ukuran byte dari output script>
APP_UPDATE_DOWNLOAD_ARM64_V8A_URL=https://api.kelvintoys.web.id/app-updates/app-arm64-v8a-release.apk
APP_UPDATE_DOWNLOAD_ARM64_V8A_SHA256=<SHA-256 dari output script>
APP_UPDATE_DOWNLOAD_ARM64_V8A_SIZE_BYTES=<ukuran byte dari output script>
APP_UPDATE_DOWNLOAD_UNIVERSAL_URL=
APP_UPDATE_DOWNLOAD_UNIVERSAL_SHA256=
APP_UPDATE_DOWNLOAD_UNIVERSAL_SIZE_BYTES=
```

Lalu bersihkan cache config backend:

```bash
php artisan config:clear
# atau config:cache ulang bila production memakai config cache
```

Urutan aman: **upload APK dulu, baru set env**. Kalau env menunjuk file
yang belum ada, pengguna melihat dialog update tapi unduhannya gagal.

## 7. Uji update lama → baru

1. Pasang APK versi lama (yang sudah berfitur ini, signing sama) di HP.
2. Publish manifest versi baru di **dev** dulu.
3. Buka aplikasi: dialog update harus muncul sekali, berisi versi +
   catatan rilis.
4. Ketuk **Unduh & Install**: progress bar jalan, lalu installer Android
   muncul; ketuk **Install**; aplikasi ter-update tanpa uninstall dan
   data login tetap ada.
5. Uji juga: tombol **Nanti** (dialog tidak muncul lagi di sesi yang
   sama), mode mandatory (tanpa **Nanti**), dan izin install belum
   diberikan (harus diarahkan ke Pengaturan).
6. Setelah dev terbukti, ulangi publish di production.

## Catatan keamanan

- Aplikasi hanya mengunduh dari URL **HTTPS** dan menolak file yang
  SHA-256-nya tidak cocok, jadi APK yang rusak/tertukar di server tidak
  akan terpasang.
- Manifest dan unduhan APK tidak membawa token login.
- Endpoint `/app-update` dan file APK bersifat publik (siapa pun bisa
  mengunduh APK-nya) — jangan taruh rahasia apa pun di dalam APK;
  dart-define yang dipakai memang hanya konfigurasi publik.
