#!/usr/bin/env bash
# Build APK release Kelvin Toys per environment dan taruh hasilnya di
# folder sendiri supaya APK dev dan production tidak pernah tertukar:
#
#   ./scripts/build-apk.sh dev         -> build/app/outputs/flutter-apk/apps-dev/
#   ./scripts/build-apk.sh production  -> build/app/outputs/flutter-apk/app-production/
#
# Di dalam folder tujuan ada APK split-per-abi (armeabi-v7a + arm64-v8a)
# plus salinan bernama "kelvintoys testing v<versi>.apk" (dev) atau
# "kelvintoys v<versi>.apk" (production) dari varian armeabi-v7a.
# Di akhir script mencetak isi folder, SHA-256, dan ukuran byte kedua APK
# split untuk diisi ke manifest update in-app (docs/update-in-app.md).
set -euo pipefail

usage() {
  echo "Pemakaian: ./scripts/build-apk.sh dev|production" >&2
  echo "  dev         build dengan config/development.json -> build/app/outputs/flutter-apk/apps-dev/" >&2
  echo "  production  build dengan config/production.json  -> build/app/outputs/flutter-apk/app-production/" >&2
}

if [ "$#" -ne 1 ]; then
  usage
  exit 1
fi

case "$1" in
  dev)
    config_file="config/development.json"
    output_dir="build/app/outputs/flutter-apk/apps-dev"
    named_prefix="kelvintoys testing"
    ;;
  production)
    config_file="config/production.json"
    output_dir="build/app/outputs/flutter-apk/app-production"
    named_prefix="kelvintoys"
    ;;
  *)
    echo "Environment tidak dikenal: $1" >&2
    usage
    exit 1
    ;;
esac

# Selalu jalan dari root repo, dari folder mana pun script dipanggil.
cd "$(dirname "$0")/.."

if [ ! -f "$config_file" ]; then
  echo "Config tidak ditemukan: $config_file" >&2
  exit 1
fi

# Versi dari pubspec.yaml, mis. "version: 1.0.2+3" -> "1.0.2".
version="$(sed -n 's/^version:[[:space:]]*\([0-9][0-9.]*\)+.*/\1/p' pubspec.yaml | head -n 1)"
if [ -z "$version" ]; then
  echo "Tidak bisa membaca versi dari pubspec.yaml" >&2
  exit 1
fi

echo "Build APK $1 versi $version dengan $config_file ..."
flutter build apk --release --split-per-abi \
  --dart-define-from-file="$config_file"

build_dir="build/app/outputs/flutter-apk"
armeabi_apk="app-armeabi-v7a-release.apk"
arm64_apk="app-arm64-v8a-release.apk"

for apk in "$armeabi_apk" "$arm64_apk"; do
  if [ ! -f "$build_dir/$apk" ]; then
    echo "Hasil build tidak ditemukan: $build_dir/$apk" >&2
    exit 1
  fi
done

mkdir -p "$output_dir"
cp "$build_dir/$armeabi_apk" "$output_dir/$armeabi_apk"
cp "$build_dir/$arm64_apk" "$output_dir/$arm64_apk"
cp "$build_dir/$armeabi_apk" "$output_dir/$named_prefix v$version.apk"

echo
echo "APK $1 versi $version ada di $output_dir/:"
ls -lh "$output_dir"
echo
echo "SHA-256 (untuk manifest APP_UPDATE_DOWNLOAD_*_SHA256):"
shasum -a 256 "$output_dir/$armeabi_apk" "$output_dir/$arm64_apk"
echo
echo "Ukuran byte (untuk manifest APP_UPDATE_DOWNLOAD_*_SIZE_BYTES):"
for apk in "$armeabi_apk" "$arm64_apk"; do
  printf '%s %s\n' "$apk" "$(wc -c < "$output_dir/$apk" | tr -d ' ')"
done
