import '../domain/app_update_manifest.dart';
import 'platform_app_update_delegate_stub.dart'
    if (dart.library.io) 'platform_app_update_delegate_io.dart'
    as platform_impl;

/// Platform side of the in-app update feature.
///
/// Only Android is supported: the web build is updated by redeploying
/// the hosting, so the stub (web and every non-IO platform) reports
/// [isSupported] as false and the update check silently does nothing.
abstract interface class PlatformAppUpdateDelegate {
  bool get isSupported;

  /// Installed version code/name, device ABIs (`Build.SUPPORTED_ABIS`)
  /// and the app cache directory, from the native channel.
  /// Null when it cannot be determined.
  Future<InstalledAppInfo?> installedInfo();

  /// Downloads [download] into the app cache directory, verifies its
  /// SHA-256 (and size when published), and returns the file path.
  ///
  /// [onProgress] receives 0.0–1.0, or null while the total size is
  /// unknown. Throws [AppUpdateException] with an Indonesian message
  /// on any failure; a checksum mismatch deletes the file.
  Future<String> downloadApk(
    AppUpdateDownload download, {
    required String cacheDirectoryPath,
    required String fileName,
    void Function(double? progress)? onProgress,
  });

  /// Whether Android currently allows this app to install packages
  /// ("install unknown apps" permission, Android 8+).
  Future<bool> canInstallPackages();

  /// Opens the Android settings screen where the user can allow this
  /// app to install packages.
  Future<void> openInstallPermissionSettings();

  /// Hands the downloaded APK at [path] to the Android package
  /// installer (`ACTION_VIEW`, `application/vnd.android.package-archive`,
  /// via FileProvider). The user confirms with one tap on Install.
  ///
  /// Throws [AppUpdateException] when the installer cannot be opened,
  /// including code `izin_install_belum_diberikan` when the unknown
  /// apps permission is still missing.
  Future<void> installApk(String path);
}

PlatformAppUpdateDelegate createPlatformAppUpdateDelegate() =>
    platform_impl.createDelegate();
