# Versi Production Kelvin Toys

Production memakai penomoran versi sendiri, terpisah dari dev. File ini
catatan resminya supaya tidak lupa: setiap rilis production baru, perbarui
tabel di bawah pada commit yang sama dengan rilisnya.

## Versi saat ini

| Environment | Versi | Nomor build | Tanggal rilis | Commit sumber |
| --- | --- | --- | --- | --- |
| Production | 1.0.1 | 2 | 2026-12-26 | `6f32a48` |
| Dev | 1.0.15 | 16 | 2026-12-26 | `6f32a48` |

Production 1.0.1+2 (APK, web, dan manifest update) ter-deploy 2026-12-26
dari kode `main` `6f32a48`, kode yang sama dengan dev 1.0.15+16. Hanya
label versi dan nomor build-nya yang berbeda.

`pubspec.yaml` di `main` mengikuti versi dev. Jangan mengubah
`pubspec.yaml` hanya untuk build production; pakai cara di bawah.

## Build APK production dengan versi sendiri

```bash
flutter clean
./scripts/build-apk.sh production 1.0.1 2
```

Argumen versi dan nomor build diteruskan ke Flutter sebagai
`--build-name` dan `--build-number`, jadi `pubspec.yaml` tidak berubah.
Salinan bernama di `build/app-production/` memakai versi argumen
(`kelvintoys v1.0.1.apk`). Tanpa argumen, script berperilaku seperti
sebelumnya: versi dibaca dari `pubspec.yaml`.

`flutter clean` dulu sebelum build rilis supaya tidak memakai cache
build lama.

## Build web production dengan versi sendiri

```bash
flutter build web --release \
  --dart-define-from-file=config/production.json \
  --build-name=1.0.1 --build-number=2 \
  --output=build/web-production
firebase deploy --only hosting:production
```

## Peringatan nomor build production lebih rendah

Nomor build production (2) lebih rendah daripada yang pernah diumumkan
sebelumnya (1.0.2, nomor build 3). Akibatnya:

- Dialog update in-app tidak muncul di perangkat yang sudah terpasang
  1.0.2, karena aplikasi menganggap 1.0.1+2 lebih lama.
- Install manual APK 1.0.1+2 menimpa 1.0.2 ditolak Android; aplikasi
  lama harus di-uninstall dulu.

Rilis production berikutnya harus menaikkan nomor build dari catatan di
atas (mis. 1.0.2+3 atau lebih tinggi) supaya dialog update kembali
bekerja untuk perangkat production.
