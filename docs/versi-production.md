# Versi Production Kelvin Toys

Production memakai penomoran versi sendiri, terpisah dari dev. File ini
catatan resminya supaya tidak lupa: setiap rilis production baru, perbarui
tabel di bawah pada commit yang sama dengan rilisnya.

## Versi saat ini

| Environment | Versi | Nomor build | Tanggal rilis | Commit sumber |
| --- | --- | --- | --- | --- |
| Production | 1.0.0 | 1 | 2026-12-29 | `45a20ba` |
| Dev | 1.0.23 | 25 | 2026-12-29 | `45a20ba` |

Production kembali ke 1.0.0+1 mulai 2026-12-29. Web production
ter-deploy 2026-12-29 dari kode frontend `main` `45a20ba`, dengan
backend production `6f04b85`. Database production dikosongkan total
(users, stores, locations, products, dan customers semuanya 0, termasuk
akun admin lama dan toko bawaan migrasi), jadi toko dan admin pertama
production dibuat ulang lewat CLI `app:create-store`. APK production
belum dibangun; HP Syahputra dan klien masih memakai APK dev.

`pubspec.yaml` di `main` mengikuti versi dev (1.0.23+25). Jangan
mengubah `pubspec.yaml` hanya untuk build production; pakai cara di
bawah.

## Build APK production dengan versi sendiri

```bash
flutter clean
./scripts/build-apk.sh production 1.0.0 1
```

Argumen versi dan nomor build diteruskan ke Flutter sebagai
`--build-name` dan `--build-number`, jadi `pubspec.yaml` tidak berubah.
Salinan bernama di `build/app-production/` memakai versi argumen
(`kelvintoys v1.0.0.apk`). Tanpa argumen, script berperilaku seperti
sebelumnya: versi dibaca dari `pubspec.yaml`.

`flutter clean` dulu sebelum build rilis supaya tidak memakai cache
build lama.

## Build web production dengan versi sendiri

```bash
flutter build web --release \
  --dart-define-from-file=config/production.json \
  --build-name=1.0.0 --build-number=1 \
  --output=build/web-production
firebase deploy --only hosting:production
```

## Peringatan nomor build production lebih rendah

Nomor build production (1) lebih rendah daripada yang pernah diumumkan
sebelumnya. Akibatnya:

- Dialog update in-app tidak muncul di perangkat yang sudah terpasang
  versi production lama bernomor build lebih tinggi, karena aplikasi
  menganggap 1.0.0+1 lebih lama.
- Install manual APK 1.0.0+1 menimpa versi bernomor build lebih tinggi
  ditolak Android; aplikasi lama harus di-uninstall dulu.

Rilis production berikutnya harus menaikkan nomor build dari catatan di
atas (mis. 1.0.1+2 atau lebih tinggi) supaya dialog update kembali
bekerja untuk perangkat production.
