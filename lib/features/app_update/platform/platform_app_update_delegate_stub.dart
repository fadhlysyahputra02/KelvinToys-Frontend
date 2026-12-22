import '../domain/app_update_manifest.dart';
import 'platform_app_update_delegate.dart';

PlatformAppUpdateDelegate createDelegate() =>
    const _UnsupportedAppUpdateDelegate();

/// Web and other non-Android platforms never self-update: the web
/// build is refreshed by redeploying the hosting instead.
class _UnsupportedAppUpdateDelegate implements PlatformAppUpdateDelegate {
  const _UnsupportedAppUpdateDelegate();

  @override
  bool get isSupported => false;

  @override
  Future<InstalledAppInfo?> installedInfo() async => null;

  @override
  Future<String> downloadApk(
    AppUpdateDownload download, {
    required String cacheDirectoryPath,
    required String fileName,
    void Function(double? progress)? onProgress,
  }) {
    throw const AppUpdateException(
      'tidak_didukung',
      'Pembaruan dalam aplikasi hanya tersedia di Android.',
    );
  }

  @override
  Future<bool> canInstallPackages() async => false;

  @override
  Future<void> openInstallPermissionSettings() async {}

  @override
  Future<void> installApk(String path) {
    throw const AppUpdateException(
      'tidak_didukung',
      'Pembaruan dalam aplikasi hanya tersedia di Android.',
    );
  }
}
