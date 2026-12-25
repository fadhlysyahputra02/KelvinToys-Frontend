#!/usr/bin/env bash
# Build APK release Kelvin Toys per environment dan taruh hasilnya di
# folder sendiri supaya APK dev dan production tidak pernah tertukar:
#
#   ./scripts/build-apk.sh dev         -> build/apps-dev/
#   ./scripts/build-apk.sh production  -> build/app-production/
#
# Versi boleh ditimpa tanpa mengubah pubspec.yaml (production memakai
# penomoran sendiri, lihat docs/versi-production.md):
#
#   ./scripts/build-apk.sh production 1.0.1 2
#
# Di dalam folder tujuan ada APK split-per-abi (armeabi-v7a + arm64-v8a)
# plus salinan bernama "kelvintoys testing v<versi>.apk" (dev) atau
# "kelvintoys v<versi>.apk" (production) dari varian arm64-v8a (64-bit).
# Di akhir script mencetak isi folder, SHA-256, dan ukuran byte kedua APK
# split untuk diisi ke manifest update in-app (docs/update-in-app.md).
set -euo pipefail

usage() {
  echo "Pemakaian: ./scripts/build-apk.sh dev|production [versi nomor-build]" >&2
  echo "  dev         build dengan config/development.json -> build/apps-dev/" >&2
  echo "  production  build dengan config/production.json  -> build/app-production/" >&2
  echo "  versi + nomor-build opsional, mis. production 1.0.1 2 (tanpa mengubah pubspec.yaml)" >&2
}

if [ "$#" -ne 1 ] && [ "$#" -ne 3 ]; then
  usage
  exit 1
fi

override_version=""
override_build=""
if [ "$#" -eq 3 ]; then
  override_version="$2"
  override_build="$3"
  if ! printf '%s' "$override_version" | grep -Eq '^[0-9]+(\.[0-9]+)*$'; then
    echo "Versi tidak valid: $override_version (contoh: 1.0.1)" >&2
    exit 1
  fi
  if ! printf '%s' "$override_build" | grep -Eq '^[0-9]+$'; then
    echo "Nomor build tidak valid: $override_build (harus angka, contoh: 2)" >&2
    exit 1
  fi
fi

case "$1" in
  dev)
    config_file="config/development.json"
    output_dir="build/apps-dev"
    named_prefix="kelvintoys testing"
    ;;
  production)
    config_file="config/production.json"
    output_dir="build/app-production"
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

# Versi dari pubspec.yaml, mis. "version: 1.0.2+3" -> "1.0.2", kecuali
# ditimpa argumen versi + nomor-build.
version="$(sed -n 's/^version:[[:space:]]*\([0-9][0-9.]*\)+.*/\1/p' pubspec.yaml | head -n 1)"
if [ -z "$version" ]; then
  echo "Tidak bisa membaca versi dari pubspec.yaml" >&2
  exit 1
fi

flutter_version_args=()
if [ -n "$override_version" ]; then
  version="$override_version"
  flutter_version_args=(--build-name="$override_version" --build-number="$override_build")
  echo "Versi ditimpa argumen: $override_version+$override_build (pubspec.yaml tidak diubah)"
fi

echo "Build APK $1 versi $version dengan $config_file ..."
flutter build apk --release --split-per-abi \
  --dart-define-from-file="$config_file" \
  ${flutter_version_args[@]+"${flutter_version_args[@]}"}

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
cp "$build_dir/$arm64_apk" "$output_dir/$named_prefix v$version.apk"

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
