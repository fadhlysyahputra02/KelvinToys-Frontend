import 'dart:developer' as developer;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../domain/app_update_manifest.dart';
import '../platform/platform_app_update_delegate.dart';

/// Actions the update dialog needs, implemented by [AppUpdateService].
/// Kept as an interface so widget tests can fake the whole flow.
abstract interface class AppUpdateActions {
  Future<bool> canInstallPackages();

  Future<void> openInstallPermissionSettings();

  /// Downloads and verifies the APK, returning its cache file path.
  Future<String> download(
    AppUpdateCheckResult result, {
    void Function(double? progress)? onProgress,
  });

  Future<void> install(String path);
}

/// Checks `GET {API_BASE_URL}/app-update` and drives download/install.
///
/// The manifest endpoint is public and environment-scoped by
/// `API_BASE_URL`: a dev build checks the dev backend, a production
/// build checks production. No auth token is sent with either the
/// manifest request or the APK download.
class AppUpdateService implements AppUpdateActions {
  AppUpdateService({
    required AppConfig config,
    required PlatformAppUpdateDelegate platform,
    Dio? dio,
  }) : _config = config,
       _platform = platform,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(seconds: 15),
               headers: const <String, Object?>{'Accept': 'application/json'},
             ),
           );

  final AppConfig _config;
  final PlatformAppUpdateDelegate _platform;
  final Dio _dio;

  bool get isSupported => _platform.isSupported;

  /// Returns a downloadable update, or null when there is nothing to
  /// show: unsupported platform (web), unconfigured API, no newer
  /// version, no APK for this device ABI, or any fetch/parse problem.
  ///
  /// A failed check never blocks the app: the shop must keep selling
  /// even when the update endpoint is down or not deployed yet.
  Future<AppUpdateCheckResult?> checkForUpdate() async {
    if (!_platform.isSupported || !_config.isValid) return null;
    try {
      final installed = await _platform.installedInfo();
      if (installed == null) return null;

      final uri = _config.resolveEndpoint('/app-update');
      final response = await _dio.getUri<dynamic>(uri);
      final data = response.data;
      if (data is! Map) return null;
      // Backend membungkus manifest dalam envelope ApiResponse
      // {"success": true, "data": {...manifest...}}. Manifest telanjang
      // tetap diterima agar kompatibel.
      final envelope = data.map((key, value) => MapEntry('$key', value));
      if (envelope['success'] == false) return null;
      final inner = envelope['data'];
      final manifestJson = inner is Map
          ? inner.map((key, value) => MapEntry('$key', value))
          : envelope;
      final manifest = AppUpdateManifest.fromJson(manifestJson);

      if (manifest.platform.isNotEmpty && manifest.platform != 'android') {
        return null;
      }
      if (!manifest.hasNewerThan(installed.versionCode)) return null;

      final download = manifest.selectDownload(installed.supportedAbis);
      if (download == null) {
        developer.log(
          'Manifest pembaruan tidak punya APK untuk ABI '
          '${installed.supportedAbis}.',
          name: 'AppUpdate',
        );
        return null;
      }
      // Rejects non-HTTPS URLs, malformed checksums, and downgrades.
      // A broken manifest is treated as "no update" instead of showing
      // the user an error they cannot act on at startup.
      validateAppUpdateDownload(
        manifest: manifest,
        download: download,
        installedVersionCode: installed.versionCode,
      );
      return AppUpdateCheckResult(
        manifest: manifest,
        download: download,
        installed: installed,
      );
    } on AppUpdateException catch (error) {
      developer.log(
        'Manifest pembaruan ditolak: ${error.code}.',
        name: 'AppUpdate',
      );
      return null;
    } on Object catch (error) {
      developer.log('Cek pembaruan gagal: $error', name: 'AppUpdate');
      return null;
    }
  }

  @override
  Future<bool> canInstallPackages() => _platform.canInstallPackages();

  @override
  Future<void> openInstallPermissionSettings() =>
      _platform.openInstallPermissionSettings();

  @override
  Future<String> download(
    AppUpdateCheckResult result, {
    void Function(double? progress)? onProgress,
  }) {
    // Re-validate right before fetching bytes, not only at check time.
    validateAppUpdateDownload(
      manifest: result.manifest,
      download: result.download,
      installedVersionCode: result.installed.versionCode,
    );
    final version = result.manifest.latestVersionName.isEmpty
        ? '${result.manifest.latestVersionCode}'
        : result.manifest.latestVersionName;
    return _platform.downloadApk(
      result.download,
      cacheDirectoryPath: result.installed.cacheDirectoryPath,
      fileName:
          'kelvin-toys-$version-${result.manifest.latestVersionCode}'
          '-${result.download.abi}.apk',
      onProgress: onProgress,
    );
  }

  @override
  Future<void> install(String path) => _platform.installApk(path);
}

final platformAppUpdateDelegateProvider = Provider<PlatformAppUpdateDelegate>((
  ref,
) {
  return createPlatformAppUpdateDelegate();
});

final appUpdateServiceProvider = Provider<AppUpdateService>((ref) {
  return AppUpdateService(
    config: ref.watch(appConfigProvider),
    platform: ref.watch(platformAppUpdateDelegateProvider),
  );
});
