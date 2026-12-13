import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Environment key for the backend API base URL passed via `--dart-define`.
const String apiBaseUrlEnvKey = 'API_BASE_URL';

/// Application configuration loaded from compile-time `--dart-define` values.
class AppConfig {
  const AppConfig._({
    required this.rawApiBaseUrl,
    required this.baseUri,
    required this.validationError,
  });

  /// Parses and validates [rawApiBaseUrl].
  ///
  /// Does not fall back to any default URL if [rawApiBaseUrl] is empty.
  factory AppConfig.fromRaw(String rawApiBaseUrl) {
    final trimmed = rawApiBaseUrl.trim();
    if (trimmed.isEmpty) {
      return AppConfig._(
        rawApiBaseUrl: rawApiBaseUrl,
        baseUri: null,
        validationError:
            'API_BASE_URL belum dikonfigurasi. Jalankan aplikasi dengan '
            '--dart-define=API_BASE_URL=<alamat-api>.',
      );
    }

    final parsed = Uri.tryParse(trimmed);
    final hasValidScheme =
        parsed != null && (parsed.scheme == 'http' || parsed.scheme == 'https');
    final hasValidHost = parsed != null && parsed.host.isNotEmpty;

    if (!hasValidScheme || !hasValidHost) {
      return AppConfig._(
        rawApiBaseUrl: trimmed,
        baseUri: null,
        validationError:
            'Format API_BASE_URL tidak valid ("$trimmed"). Gunakan URL lengkap '
            'dengan skema http:// atau https:// (contoh: http://localhost:8000/api/v1).',
      );
    }

    return AppConfig._(
      rawApiBaseUrl: trimmed,
      baseUri: _normalizeBaseUri(parsed),
      validationError: null,
    );
  }

  /// Reads configuration from `--dart-define=API_BASE_URL=...`.
  factory AppConfig.fromEnvironment() {
    const raw = String.fromEnvironment(apiBaseUrlEnvKey);
    return AppConfig.fromRaw(raw);
  }

  final String rawApiBaseUrl;
  final Uri? baseUri;
  final String? validationError;

  bool get isValid => baseUri != null && validationError == null;

  /// Returns true when [uri] matches the exact scheme, host, and port of
  /// [baseUri]. Used to ensure Bearer tokens are never sent to third-party
  /// origins.
  bool isTrustedOrigin(Uri uri) {
    final base = baseUri;
    if (base == null) return false;
    return uri.scheme == base.scheme &&
        uri.host == base.host &&
        uri.port == base.port;
  }

  /// Joins [baseUri] with a relative [endpoint] without stripping base path
  /// prefixes (such as `/api/v1`) or duplicating slashes/segments.
  Uri resolveEndpoint(String endpoint) {
    final base = baseUri;
    if (base == null) {
      throw StateError(
        validationError ?? 'AppConfig tidak valid: baseUri kosong.',
      );
    }
    return joinUrl(base, endpoint);
  }

  /// Resolves a root-relative [endpoint] against the origin of [baseUri]
  /// (for example `/sanctum/csrf-cookie` when `baseUri` includes `/api/v1`).
  Uri resolveRootEndpoint(String endpoint) {
    final base = baseUri;
    if (base == null) {
      throw StateError(
        validationError ?? 'AppConfig tidak valid: baseUri kosong.',
      );
    }
    final rootUri = base.replace(pathSegments: const <String>[]);
    return joinUrl(rootUri, endpoint);
  }

  /// Joins [base] and [endpoint] safely, preserving any path prefix on [base].
  static Uri joinUrl(Uri base, String endpoint) {
    final endpointUri = Uri.parse(endpoint.trim());
    final baseSegments = base.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    final endpointSegments = endpointUri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();

    final combinedSegments = <String>[...baseSegments, ...endpointSegments];

    return base.replace(
      pathSegments: combinedSegments,
      query: endpointUri.hasQuery ? endpointUri.query : null,
      fragment: null,
    );
  }

  static Uri _normalizeBaseUri(Uri uri) {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    return uri.replace(pathSegments: segments, query: null, fragment: null);
  }
}

final appConfigProvider = Provider<AppConfig>((ref) {
  return AppConfig.fromEnvironment();
});
