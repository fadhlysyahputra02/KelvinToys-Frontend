/// In-app update (Android) domain model.
///
/// The backend publishes a manifest at `GET {API_BASE_URL}/app-update`.
/// Because the check uses the same `API_BASE_URL` as the rest of the app,
/// a dev build only ever sees dev updates and a production build only
/// ever sees production updates.
///
/// Manifest shape:
/// ```json
/// {
///   "update_available": true,
///   "platform": "android",
///   "latest_version_code": 3,
///   "latest_version_name": "1.0.2",
///   "min_supported_version_code": 2,
///   "mandatory": false,
///   "release_notes": "- Perbaikan ...",
///   "published_at": "2026-12-22T10:00:00+07:00",
///   "downloads": {
///     "armeabi-v7a": {"url": "https://...", "sha256": "...", "size_bytes": 1},
///     "arm64-v8a": {"url": "https://...", "sha256": "...", "size_bytes": 1},
///     "universal": {"url": "https://...", "sha256": "...", "size_bytes": 1}
///   }
/// }
/// ```
library;

/// Coded, user-facing (Indonesian) failure for the update flow.
///
/// [code] is a stable diagnostic identifier; [message] is safe to show.
class AppUpdateException implements Exception {
  const AppUpdateException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'AppUpdateException($code): $message';
}

/// One downloadable APK variant from the manifest.
class AppUpdateDownload {
  const AppUpdateDownload({
    required this.abi,
    required this.url,
    required this.sha256,
    required this.sizeBytes,
  });

  /// ABI key as published by the backend, e.g. `arm64-v8a`.
  final String abi;

  /// Direct APK download URL. Must be HTTPS (enforced before download).
  final Uri url;

  /// Expected SHA-256 of the APK file, lowercase hex.
  final String sha256;

  /// Expected file size in bytes, when the backend publishes it.
  final int? sizeBytes;

  static AppUpdateDownload? fromJson(String abi, Object? raw) {
    if (raw is! Map) return null;
    final url = Uri.tryParse('${raw['url'] ?? ''}'.trim());
    if (url == null || url.host.isEmpty) return null;
    final sha = '${raw['sha256'] ?? ''}'.trim().toLowerCase();
    return AppUpdateDownload(
      abi: abi,
      url: url,
      sha256: sha,
      sizeBytes: _parseInt(raw['size_bytes']),
    );
  }
}

/// Parsed `GET /app-update` manifest.
class AppUpdateManifest {
  const AppUpdateManifest({
    required this.updateAvailable,
    required this.platform,
    required this.latestVersionCode,
    required this.latestVersionName,
    required this.minSupportedVersionCode,
    required this.mandatory,
    required this.releaseNotes,
    required this.publishedAt,
    required this.downloads,
  });

  factory AppUpdateManifest.fromJson(Map<String, dynamic> json) {
    final rawDownloads = json['downloads'];
    final downloads = <String, AppUpdateDownload>{};
    if (rawDownloads is Map) {
      for (final entry in rawDownloads.entries) {
        final abi = '${entry.key}'.trim();
        final download = AppUpdateDownload.fromJson(abi, entry.value);
        if (abi.isNotEmpty && download != null) {
          downloads[abi] = download;
        }
      }
    }
    return AppUpdateManifest(
      updateAvailable: json['update_available'] == true,
      platform: '${json['platform'] ?? ''}'.trim().toLowerCase(),
      latestVersionCode: _parseInt(json['latest_version_code']) ?? 0,
      latestVersionName: '${json['latest_version_name'] ?? ''}'.trim(),
      minSupportedVersionCode:
          _parseInt(json['min_supported_version_code']) ?? 0,
      mandatory: json['mandatory'] == true,
      releaseNotes: '${json['release_notes'] ?? ''}'.trim(),
      publishedAt: DateTime.tryParse('${json['published_at'] ?? ''}'),
      downloads: downloads,
    );
  }

  final bool updateAvailable;
  final String platform;
  final int latestVersionCode;
  final String latestVersionName;
  final int minSupportedVersionCode;
  final bool mandatory;
  final String releaseNotes;
  final DateTime? publishedAt;
  final Map<String, AppUpdateDownload> downloads;

  /// True when the manifest offers a strictly newer build than the one
  /// installed. Equal or older version codes are never offered, so a
  /// stale or misconfigured manifest cannot trigger a downgrade.
  bool hasNewerThan(int installedVersionCode) =>
      updateAvailable && latestVersionCode > installedVersionCode;

  /// True when the user may not postpone this update: either the backend
  /// flags it mandatory, or the installed build is below the minimum
  /// supported version code.
  bool isMandatoryFor(int installedVersionCode) =>
      mandatory || installedVersionCode < minSupportedVersionCode;

  /// Picks the APK matching the device ABIs (`Build.SUPPORTED_ABIS`).
  ///
  /// Preference order: `arm64-v8a` first, then `armeabi-v7a`, but only
  /// when the device actually supports that ABI; `universal` is the
  /// fallback for anything else. Returns null when nothing matches.
  AppUpdateDownload? selectDownload(List<String> supportedAbis) {
    for (final abi in const <String>['arm64-v8a', 'armeabi-v7a']) {
      if (supportedAbis.contains(abi) && downloads.containsKey(abi)) {
        return downloads[abi];
      }
    }
    return downloads['universal'];
  }
}

/// Normalizes the version code Android reports for the installed APK
/// back to the base version code from `pubspec.yaml` (`version: x+y`).
///
/// `--split-per-abi` builds get `abiOffset * 1000 + baseVersionCode`
/// (armeabi-v7a = 1000+, arm64-v8a = 2000+), while the manifest
/// publishes the base code. Without this, a split-APK install would
/// always look newer than every manifest and never update. The base
/// version code must therefore stay below 1000 (see
/// `docs/update-in-app.md`).
int normalizeInstalledVersionCode(int rawVersionCode) {
  if (rawVersionCode >= 1000) return rawVersionCode % 1000;
  return rawVersionCode;
}

/// Information about the build currently installed on the device,
/// reported by the native Android channel.
class InstalledAppInfo {
  const InstalledAppInfo({
    required this.versionCode,
    required this.versionName,
    required this.supportedAbis,
    required this.cacheDirectoryPath,
  });

  /// Base version code (already normalized, see
  /// [normalizeInstalledVersionCode]).
  final int versionCode;
  final String versionName;
  final List<String> supportedAbis;

  /// App cache directory (`Context.getCacheDir()`) where the downloaded
  /// APK is stored before installing.
  final String cacheDirectoryPath;
}

/// A confirmed, downloadable update ready to show in the dialog.
class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    required this.manifest,
    required this.download,
    required this.installed,
  });

  final AppUpdateManifest manifest;
  final AppUpdateDownload download;
  final InstalledAppInfo installed;

  bool get isMandatory => manifest.isMandatoryFor(installed.versionCode);
}

final RegExp _sha256HexPattern = RegExp(r'^[0-9a-f]{64}$');

/// Validates a candidate download before any byte is fetched.
///
/// Throws [AppUpdateException] with a stable code when the manifest
/// points at a non-HTTPS URL, carries a malformed checksum, or would
/// install a version that is not newer than the installed one.
void validateAppUpdateDownload({
  required AppUpdateManifest manifest,
  required AppUpdateDownload download,
  required int installedVersionCode,
}) {
  if (manifest.latestVersionCode <= installedVersionCode) {
    throw const AppUpdateException(
      'versi_tidak_lebih_baru',
      'Versi yang ditawarkan tidak lebih baru dari versi terpasang, '
          'jadi pembaruan dibatalkan.',
    );
  }
  if (download.url.scheme != 'https') {
    throw const AppUpdateException(
      'url_tidak_aman',
      'Alamat unduhan pembaruan tidak aman (harus HTTPS), '
          'jadi pembaruan dibatalkan.',
    );
  }
  if (!_sha256HexPattern.hasMatch(download.sha256)) {
    throw const AppUpdateException(
      'checksum_tidak_valid',
      'Checksum pembaruan tidak valid, jadi pembaruan dibatalkan.',
    );
  }
}

int? _parseInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}
