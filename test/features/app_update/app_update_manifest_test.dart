import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/features/app_update/domain/app_update_manifest.dart';

Map<String, dynamic> manifestJson({
  bool updateAvailable = true,
  int latestVersionCode = 3,
  int minSupportedVersionCode = 2,
  bool mandatory = false,
  Map<String, dynamic>? downloads,
}) {
  return <String, dynamic>{
    'update_available': updateAvailable,
    'platform': 'android',
    'latest_version_code': latestVersionCode,
    'latest_version_name': '1.0.2',
    'min_supported_version_code': minSupportedVersionCode,
    'mandatory': mandatory,
    'release_notes': '- Perbaikan cetak',
    'published_at': '2026-12-22T10:00:00+07:00',
    'downloads':
        downloads ??
        <String, dynamic>{
          'armeabi-v7a': <String, dynamic>{
            'url': 'https://api.example.test/app-updates/app-armeabi.apk',
            'sha256': 'a' * 64,
            'size_bytes': 100,
          },
          'arm64-v8a': <String, dynamic>{
            'url': 'https://api.example.test/app-updates/app-arm64.apk',
            'sha256': 'b' * 64,
            'size_bytes': 200,
          },
          'universal': <String, dynamic>{
            'url': 'https://api.example.test/app-updates/app.apk',
            'sha256': 'c' * 64,
            'size_bytes': 300,
          },
        },
  };
}

void main() {
  group('perbandingan versi', () {
    test('versi lebih baru ditawarkan', () {
      final manifest = AppUpdateManifest.fromJson(manifestJson());
      expect(manifest.hasNewerThan(2), isTrue);
    });

    test('versi sama tidak ditawarkan', () {
      final manifest = AppUpdateManifest.fromJson(
        manifestJson(latestVersionCode: 2),
      );
      expect(manifest.hasNewerThan(2), isFalse);
    });

    test('downgrade tidak ditawarkan', () {
      final manifest = AppUpdateManifest.fromJson(
        manifestJson(latestVersionCode: 1),
      );
      expect(manifest.hasNewerThan(2), isFalse);
    });

    test('update_available false tidak ditawarkan walau lebih baru', () {
      final manifest = AppUpdateManifest.fromJson(
        manifestJson(updateAvailable: false),
      );
      expect(manifest.hasNewerThan(2), isFalse);
    });

    test('versionCode split-per-abi dinormalisasi ke base', () {
      expect(normalizeInstalledVersionCode(2002), 2);
      expect(normalizeInstalledVersionCode(1002), 2);
      expect(normalizeInstalledVersionCode(2), 2);
    });
  });

  group('mandatory', () {
    test('flag mandatory backend membuat wajib', () {
      final manifest = AppUpdateManifest.fromJson(
        manifestJson(mandatory: true),
      );
      expect(manifest.isMandatoryFor(2), isTrue);
    });

    test('di bawah min_supported membuat wajib', () {
      final manifest = AppUpdateManifest.fromJson(
        manifestJson(minSupportedVersionCode: 3),
      );
      expect(manifest.isMandatoryFor(2), isTrue);
    });

    test('tepat di min_supported dan tidak mandatory berarti opsional', () {
      final manifest = AppUpdateManifest.fromJson(manifestJson());
      expect(manifest.isMandatoryFor(2), isFalse);
    });
  });

  group('pilih ABI', () {
    final manifest = AppUpdateManifest.fromJson(manifestJson());

    test('arm64-v8a didahulukan bila perangkat mendukung', () {
      final download = manifest.selectDownload(const <String>[
        'arm64-v8a',
        'armeabi-v7a',
        'armeabi',
      ]);
      expect(download?.abi, 'arm64-v8a');
    });

    test('armeabi-v7a dipilih bila perangkat hanya 32-bit', () {
      final download = manifest.selectDownload(const <String>[
        'armeabi-v7a',
        'armeabi',
      ]);
      expect(download?.abi, 'armeabi-v7a');
    });

    test('universal fallback untuk ABI lain', () {
      final download = manifest.selectDownload(const <String>['x86_64']);
      expect(download?.abi, 'universal');
    });

    test('universal fallback bila varian ABI tidak dipublish', () {
      final partial = AppUpdateManifest.fromJson(
        manifestJson(
          downloads: <String, dynamic>{
            'universal': <String, dynamic>{
              'url': 'https://api.example.test/app-updates/app.apk',
              'sha256': 'c' * 64,
              'size_bytes': 300,
            },
          },
        ),
      );
      expect(
        partial.selectDownload(const <String>['arm64-v8a'])?.abi,
        'universal',
      );
    });

    test('null bila tidak ada APK yang cocok', () {
      final empty = AppUpdateManifest.fromJson(
        manifestJson(downloads: const <String, dynamic>{}),
      );
      expect(empty.selectDownload(const <String>['arm64-v8a']), isNull);
    });
  });

  group('validasi unduhan', () {
    test('unduhan valid lolos', () {
      final manifest = AppUpdateManifest.fromJson(manifestJson());
      expect(
        () => validateAppUpdateDownload(
          manifest: manifest,
          download: manifest.downloads['arm64-v8a']!,
          installedVersionCode: 2,
        ),
        returnsNormally,
      );
    });

    test('URL non-HTTPS ditolak', () {
      final manifest = AppUpdateManifest.fromJson(
        manifestJson(
          downloads: <String, dynamic>{
            'arm64-v8a': <String, dynamic>{
              'url': 'http://api.example.test/app-updates/app-arm64.apk',
              'sha256': 'b' * 64,
              'size_bytes': 200,
            },
          },
        ),
      );
      expect(
        () => validateAppUpdateDownload(
          manifest: manifest,
          download: manifest.downloads['arm64-v8a']!,
          installedVersionCode: 2,
        ),
        throwsA(
          isA<AppUpdateException>().having(
            (error) => error.code,
            'code',
            'url_tidak_aman',
          ),
        ),
      );
    });

    test('downgrade ditolak', () {
      final manifest = AppUpdateManifest.fromJson(
        manifestJson(latestVersionCode: 2),
      );
      expect(
        () => validateAppUpdateDownload(
          manifest: manifest,
          download: manifest.downloads['arm64-v8a']!,
          installedVersionCode: 2,
        ),
        throwsA(
          isA<AppUpdateException>().having(
            (error) => error.code,
            'code',
            'versi_tidak_lebih_baru',
          ),
        ),
      );
    });

    test('checksum malformed ditolak', () {
      final manifest = AppUpdateManifest.fromJson(
        manifestJson(
          downloads: <String, dynamic>{
            'arm64-v8a': <String, dynamic>{
              'url': 'https://api.example.test/app-updates/app-arm64.apk',
              'sha256': 'bukan-sha',
              'size_bytes': 200,
            },
          },
        ),
      );
      expect(
        () => validateAppUpdateDownload(
          manifest: manifest,
          download: manifest.downloads['arm64-v8a']!,
          installedVersionCode: 2,
        ),
        throwsA(
          isA<AppUpdateException>().having(
            (error) => error.code,
            'code',
            'checksum_tidak_valid',
          ),
        ),
      );
    });
  });
}
