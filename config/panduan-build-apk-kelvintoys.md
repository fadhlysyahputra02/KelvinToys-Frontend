# Panduan Build APK Kelvin Toys

Dibuat 22 Desember 2026. Semua perintah dijalankan di **MacBook, folder Flutter Kelvin Toys**.

## Pilih dulu: server mana, HP mana

Dua hal ini yang paling sering tertukar:

| Pilihan | Artinya |
|---|---|
| `config/development.json` | APK **testing/dev**, menunjuk server dev |
| `config/production.json` | APK **production**, menunjuk server production |
| `armeabi-v7a` | HP lama 32-bit |
| `arm64-v8a` | HP modern 64-bit, paling kecil dan cepat |
| Universal (tanpa split) | Satu file untuk HP lama + baru, ukuran paling besar |
| File `.apk.sha1` | Bukan APK, cuma sidik jari/checksum. Abaikan, tidak bisa diinstal |

Catatan: APK dev dan production memakai `applicationId` yang sama, jadi tidak bisa terpasang berdampingan di satu HP — memasang satu akan mengganti yang lain.

## Langkah 0 — selalu cek commit dulu

```bash
git switch feature/firebase-hosting-dev
git fetch origin
git merge origin/main
git log -1 --oneline
flutter pub get
```

Lihat baris `git log`: itu commit yang benar-benar masuk ke APK. Kalau log menunjukkan commit lokal di atas `main` (terakhir terlihat `13e3db3` pada 21 Desember 2026), APK ikut memuat commit lokal itu, bukan murni `main`.

## A. Dev, khusus HP lama (armeabi-v7a) — yang diminta 22 Desember 2026

Cara yang sudah diberikan di chat (build semua arsitektur, ambil yang v7a):

```bash
flutter build apk --release --split-per-abi --dart-define-from-file=config/development.json
ls -lh build/app/outputs/flutter-apk/
cp build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk ~/Desktop/kelvintoys-testing-armeabi-v7a.apk
ls -lh ~/Desktop/kelvintoys-testing-armeabi-v7a.apk
```

Cara lebih cepat kalau memang cuma butuh v7a (build satu arsitektur saja):

```bash
flutter build apk --release --target-platform android-arm --dart-define-from-file=config/development.json
cp build/app/outputs/flutter-apk/app-release.apk ~/Desktop/kelvintoys-testing-armeabi-v7a.apk
ls -lh ~/Desktop/kelvintoys-testing-armeabi-v7a.apk
```

## B. Dev, HP modern (arm64-v8a)

```bash
flutter build apk --release --split-per-abi --dart-define-from-file=config/development.json
cp build/app/outputs/flutter-apk/app-arm64-v8a-release.apk ~/Desktop/kelvintoys-testing.apk
ls -lh ~/Desktop/kelvintoys-testing.apk
```

## C. Satu file untuk HP lama + baru (universal)

Dev:

```bash
flutter build apk --release --dart-define-from-file=config/development.json
cp build/app/outputs/flutter-apk/app-release.apk ~/Desktop/kelvintoys-testing-universal.apk
ls -lh ~/Desktop/kelvintoys-testing-universal.apk
```

Production (ganti config saja, sisanya sama):

```bash
flutter build apk --release --dart-define-from-file=config/production.json
cp build/app/outputs/flutter-apk/app-release.apk ~/Desktop/kelvintoys.apk
ls -lh ~/Desktop/kelvintoys.apk
```

## Kenapa nama file di Desktop dibedakan

`kelvintoys-testing.apk` selama ini adalah versi arm64. Kalau versi armeabi-v7a disalin dengan nama yang sama, file arm64 di Desktop tertimpa dan nanti tidak ketahuan lagi file itu untuk HP yang mana. Makanya panduan ini memakai akhiran `-armeabi-v7a` dan `-universal`. Kalau mau tetap satu nama, tidak masalah — asal sadar isinya sudah berganti arsitektur.

## Kalau APK gagal terinstal

- HP baru menolak APK `armeabi-v7a`: sebagian HP baru sudah 64-bit saja. Pakai versi `arm64-v8a` atau universal.
- Aplikasi lama terganti: itu wajar karena dev dan production `applicationId`-nya sama.
- Ragu file mana yang benar: cek nama file di Desktop dan ukuran dari `ls -lh`, lalu cocokkan dengan tabel di atas.

## Catatan sebelum dibagikan jangka panjang

Terakhir dicek, build release masih memakai debug signing dan versi `1.0.0+1`. Sebelum APK dibagikan untuk dipakai lama, buat dan cadangkan release keystore yang benar — mengganti signing belakangan bisa memaksa uninstall/reinstall di HP pengguna.
