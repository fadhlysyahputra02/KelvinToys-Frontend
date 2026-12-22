import 'dart:io' show Directory, File, Platform;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

import '../domain/app_update_manifest.dart';
import 'platform_app_update_delegate.dart';

PlatformAppUpdateDelegate createDelegate() => IoAppUpdateDelegate();

/// Android implementation of the in-app update platform side.
///
/// Native work (installed version, `Build.SUPPORTED_ABIS`, cache dir,
/// unknown-apps permission, installer intent via FileProvider) lives in
/// `AppUpdate.kt` behind the `kelvin_toys/app_update` channel, the same
/// pattern already used for the printer and the local draft database,
/// so no extra plugin is needed. Downloading and SHA-256 verification
/// happen here in Dart where they are unit-testable.
class IoAppUpdateDelegate implements PlatformAppUpdateDelegate {
  IoAppUpdateDelegate({Dio? dio, MethodChannel? channel})
    : _dio = dio ?? Dio(),
      _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'kelvin_toys/app_update';

  final Dio _dio;
  final MethodChannel _channel;

  @override
  bool get isSupported => Platform.isAndroid;

  @override
  Future<InstalledAppInfo?> installedInfo() async {
    if (!isSupported) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'installedInfo',
      );
      if (raw == null) return null;
      final versionCode = raw['versionCode'];
      if (versionCode is! num) return null;
      final abis = raw['supportedAbis'];
      return InstalledAppInfo(
        // Split-per-ABI installs report abiOffset * 1000 + base code;
        // the manifest publishes the base code.
        versionCode: normalizeInstalledVersionCode(versionCode.toInt()),
        versionName: '${raw['versionName'] ?? ''}',
        supportedAbis: abis is List
            ? abis.map((abi) => '$abi').toList(growable: false)
            : const <String>[],
        cacheDirectoryPath: '${raw['cacheDirectoryPath'] ?? ''}',
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<String> downloadApk(
    AppUpdateDownload download, {
    required String cacheDirectoryPath,
    required String fileName,
    void Function(double? progress)? onProgress,
  }) async {
    // Defense in depth: the service validates before calling, but the
    // downloader never fetches a non-HTTPS URL on its own either.
    if (download.url.scheme != 'https') {
      throw const AppUpdateException(
        'url_tidak_aman',
        'Alamat unduhan pembaruan tidak aman (harus HTTPS), '
            'jadi pembaruan dibatalkan.',
      );
    }
    if (cacheDirectoryPath.isEmpty) {
      throw const AppUpdateException(
        'cache_tidak_tersedia',
        'Folder cache aplikasi tidak tersedia untuk menyimpan pembaruan.',
      );
    }

    final directory = Directory('$cacheDirectoryPath/app-updates');
    await directory.create(recursive: true);
    final target = File('${directory.path}/$fileName');
    final partial = File('${target.path}.part');

    try {
      await _dio.downloadUri(
        download.url,
        partial.path,
        onReceiveProgress: (received, total) {
          final expectedTotal = total > 0 ? total : download.sizeBytes;
          if (expectedTotal == null || expectedTotal <= 0) {
            onProgress?.call(null);
          } else {
            onProgress?.call((received / expectedTotal).clamp(0.0, 1.0));
          }
        },
        options: Options(
          // The APK is a plain file on the shop's own server; never send
          // API credentials or cookies along with this request.
          headers: const <String, Object?>{
            'Accept': 'application/vnd.android.package-archive',
          },
          receiveTimeout: const Duration(minutes: 10),
        ),
      );
    } on DioException catch (error) {
      await _deleteQuietly(partial);
      throw AppUpdateException(
        'unduhan_gagal',
        'Unduhan pembaruan gagal '
            '(${error.response?.statusCode ?? error.type.name}). '
            'Periksa koneksi internet lalu coba lagi.',
      );
    }

    final sizeBytes = await partial.length();
    final expectedSize = download.sizeBytes;
    if (expectedSize != null && expectedSize > 0 && sizeBytes != expectedSize) {
      await _deleteQuietly(partial);
      throw const AppUpdateException(
        'ukuran_tidak_sesuai',
        'Ukuran file pembaruan tidak sesuai, jadi pembaruan dibatalkan. '
            'Coba unduh lagi.',
      );
    }

    final digest = await sha256.bind(partial.openRead()).first;
    if (digest.toString() != download.sha256.toLowerCase()) {
      await _deleteQuietly(partial);
      throw const AppUpdateException(
        'checksum_tidak_cocok',
        'File pembaruan tidak lolos verifikasi keamanan (SHA-256 tidak '
            'cocok), jadi pembaruan dibatalkan.',
      );
    }

    if (await target.exists()) {
      await target.delete();
    }
    await partial.rename(target.path);
    onProgress?.call(1.0);
    return target.path;
  }

  @override
  Future<bool> canInstallPackages() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('canInstallPackages') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> openInstallPermissionSettings() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('openInstallPermissionSettings');
    } on PlatformException catch (error) {
      throw AppUpdateException(
        error.code,
        error.message ??
            'Pengaturan izin install tidak bisa dibuka. Buka Pengaturan '
                'Android > Aplikasi > Kelvin Toys > Install aplikasi '
                'tidak dikenal, lalu izinkan.',
      );
    } on MissingPluginException {
      throw const AppUpdateException(
        'channel_tidak_tersedia',
        'Fitur pembaruan tidak tersedia di build ini.',
      );
    }
  }

  @override
  Future<void> installApk(String path) async {
    if (!isSupported) {
      throw const AppUpdateException(
        'tidak_didukung',
        'Pembaruan dalam aplikasi hanya tersedia di Android.',
      );
    }
    try {
      await _channel.invokeMethod<void>('installApk', <String, Object?>{
        'path': path,
      });
    } on PlatformException catch (error) {
      throw AppUpdateException(
        error.code,
        error.message ??
            'Installer Android tidak bisa dibuka. Coba lagi, atau '
                'pasang file pembaruan secara manual.',
      );
    } on MissingPluginException {
      throw const AppUpdateException(
        'channel_tidak_tersedia',
        'Fitur pembaruan tidak tersedia di build ini.',
      );
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on Object {
      // Best effort cleanup only; the coded error above is what matters.
    }
  }
}
