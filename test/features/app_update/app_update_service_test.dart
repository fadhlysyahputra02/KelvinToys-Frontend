import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/features/app_update/data/app_update_service.dart';
import 'package:kelvin_toys/features/app_update/domain/app_update_manifest.dart';
import 'package:kelvin_toys/features/app_update/platform/platform_app_update_delegate.dart';
import 'package:kelvin_toys/features/app_update/platform/platform_app_update_delegate_io.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<Uri> requests = <Uri>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakePlatform implements PlatformAppUpdateDelegate {
  _FakePlatform({this.supported = true});

  final bool supported;

  @override
  bool get isSupported => supported;

  @override
  Future<InstalledAppInfo?> installedInfo() async {
    return InstalledAppInfo(
      versionCode: 2,
      versionName: '1.0.1',
      supportedAbis: const <String>['arm64-v8a', 'armeabi-v7a'],
      cacheDirectoryPath: '/tmp',
    );
  }

  @override
  Future<String> downloadApk(
    AppUpdateDownload download, {
    required String cacheDirectoryPath,
    required String fileName,
    void Function(double? progress)? onProgress,
  }) async => '$cacheDirectoryPath/$fileName';

  @override
  Future<bool> canInstallPackages() async => true;

  @override
  Future<void> openInstallPermissionSettings() async {}

  @override
  Future<void> installApk(String path) async {}
}

Map<String, dynamic> _manifest({int latest = 3, String scheme = 'https'}) {
  return <String, dynamic>{
    'update_available': true,
    'platform': 'android',
    'latest_version_code': latest,
    'latest_version_name': '1.0.2',
    'min_supported_version_code': 2,
    'mandatory': false,
    'release_notes': '- Perbaikan',
    'published_at': '2026-12-22T10:00:00+07:00',
    'downloads': <String, dynamic>{
      'arm64-v8a': <String, dynamic>{
        'url': '$scheme://api.example.test/app-updates/app-arm64.apk',
        'sha256': 'b' * 64,
        'size_bytes': 200,
      },
    },
  };
}

AppUpdateService _service({
  required _FakeAdapter adapter,
  _FakePlatform? platform,
}) {
  final dio = Dio()..httpClientAdapter = adapter;
  return AppUpdateService(
    config: AppConfig.fromRaw('https://api.example.test/api/v1'),
    platform: platform ?? _FakePlatform(),
    dio: dio,
  );
}

void main() {
  group('checkForUpdate', () {
    test('manifest lebih baru menghasilkan update arm64', () async {
      final adapter = _FakeAdapter(
        (_) => ResponseBody.fromString(
          jsonEncode(_manifest()),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        ),
      );
      final result = await _service(adapter: adapter).checkForUpdate();

      expect(result, isNotNull);
      expect(result!.download.abi, 'arm64-v8a');
      expect(result.isMandatory, isFalse);
      // Endpoint mengikuti API_BASE_URL environment yang sama.
      expect(
        adapter.requests.single.toString(),
        'https://api.example.test/api/v1/app-update',
      );
    });

    test('respons terbungkus envelope backend terdeteksi update', () async {
      // Bentuk persis GET /app-update backend: manifest di dalam "data".
      final adapter = _FakeAdapter(
        (_) => ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'success': true,
            'data': _manifest(),
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        ),
      );
      final result = await _service(adapter: adapter).checkForUpdate();

      expect(result, isNotNull);
      expect(result!.manifest.latestVersionCode, 3);
      expect(result.manifest.latestVersionName, '1.0.2');
      expect(result.download.abi, 'arm64-v8a');
    });

    test('envelope success false tidak menghasilkan dialog', () async {
      final adapter = _FakeAdapter(
        (_) => ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'success': false,
            'data': _manifest(),
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        ),
      );
      expect(await _service(adapter: adapter).checkForUpdate(), isNull);
    });

    test('versi sama tidak menghasilkan dialog', () async {
      final adapter = _FakeAdapter(
        (_) => ResponseBody.fromString(
          jsonEncode(_manifest(latest: 2)),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        ),
      );
      expect(await _service(adapter: adapter).checkForUpdate(), isNull);
    });

    test('URL unduhan non-HTTPS ditolak', () async {
      final adapter = _FakeAdapter(
        (_) => ResponseBody.fromString(
          jsonEncode(_manifest(scheme: 'http')),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        ),
      );
      expect(await _service(adapter: adapter).checkForUpdate(), isNull);
    });

    test('platform tidak didukung (web) tidak mengecek sama sekali', () async {
      final adapter = _FakeAdapter((_) => ResponseBody.fromString('{}', 200));
      final service = _service(
        adapter: adapter,
        platform: _FakePlatform(supported: false),
      );
      expect(await service.checkForUpdate(), isNull);
      expect(adapter.requests, isEmpty);
    });

    test('endpoint gagal tidak memblokir aplikasi', () async {
      final adapter = _FakeAdapter(
        (_) => ResponseBody.fromString('not found', 404),
      );
      expect(await _service(adapter: adapter).checkForUpdate(), isNull);
    });
  });

  group('unduh + verifikasi SHA-256', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('app-update-test-');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    IoAppUpdateDelegate delegateServing(List<int> bytes) {
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter(
          (_) => ResponseBody.fromBytes(
            bytes,
            200,
            headers: <String, List<String>>{
              Headers.contentLengthHeader: <String>['${bytes.length}'],
            },
          ),
        );
      return IoAppUpdateDelegate(dio: dio);
    }

    test('checksum cocok: file tersimpan di cache', () async {
      final bytes = utf8.encode('isi-apk-palsu');
      final download = AppUpdateDownload(
        abi: 'arm64-v8a',
        url: Uri.parse('https://api.example.test/app-updates/app.apk'),
        sha256: sha256.convert(bytes).toString(),
        sizeBytes: bytes.length,
      );
      final progresses = <double?>[];
      final path = await delegateServing(bytes).downloadApk(
        download,
        cacheDirectoryPath: tempDir.path,
        fileName: 'kelvin-toys.apk',
        onProgress: progresses.add,
      );

      expect(await File(path).readAsBytes(), bytes);
      expect(progresses.last, 1.0);
    });

    test('checksum tidak cocok: ditolak dan file dihapus', () async {
      final bytes = utf8.encode('isi-apk-palsu');
      final download = AppUpdateDownload(
        abi: 'arm64-v8a',
        url: Uri.parse('https://api.example.test/app-updates/app.apk'),
        sha256: '0' * 64,
        sizeBytes: bytes.length,
      );

      await expectLater(
        delegateServing(bytes).downloadApk(
          download,
          cacheDirectoryPath: tempDir.path,
          fileName: 'kelvin-toys.apk',
        ),
        throwsA(
          isA<AppUpdateException>().having(
            (error) => error.code,
            'code',
            'checksum_tidak_cocok',
          ),
        ),
      );
      expect(
        await File('${tempDir.path}/app-updates/kelvin-toys.apk').exists(),
        isFalse,
      );
      expect(
        await File('${tempDir.path}/app-updates/kelvin-toys.apk.part').exists(),
        isFalse,
      );
    });

    test('URL non-HTTPS ditolak sebelum unduh', () async {
      final download = AppUpdateDownload(
        abi: 'arm64-v8a',
        url: Uri.parse('http://api.example.test/app-updates/app.apk'),
        sha256: 'b' * 64,
        sizeBytes: 10,
      );
      await expectLater(
        delegateServing(const <int>[1, 2, 3]).downloadApk(
          download,
          cacheDirectoryPath: tempDir.path,
          fileName: 'kelvin-toys.apk',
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
  });
}
