import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Environment key for the backend API base URL passed via `--dart-define`.
const String apiBaseUrlEnvKey = 'API_BASE_URL';
const String reverbAppKeyEnvKey = 'REVERB_APP_KEY';
const String reverbHostEnvKey = 'REVERB_HOST';
const String reverbPortEnvKey = 'REVERB_PORT';
const String reverbSchemeEnvKey = 'REVERB_SCHEME';

/// Application configuration loaded from compile-time `--dart-define` values.
class AppConfig {
  const AppConfig._({
    required this.rawApiBaseUrl,
    required this.baseUri,
    required this.validationError,
    this.reverbAppKey = '',
    this.reverbHost = '',
    this.reverbPort,
    this.reverbScheme = '',
  });

  /// Parses and validates [rawApiBaseUrl] and optional public Reverb config.
  ///
  /// Does not fall back to any default API URL if [rawApiBaseUrl] is empty.
  factory AppConfig.fromRaw(
    String rawApiBaseUrl, {
    String reverbAppKey = '',
    String reverbHost = '',
    String reverbPort = '',
    String reverbScheme = '',
  }) {
    final trimmed = rawApiBaseUrl.trim();
    final parsedPort = int.tryParse(reverbPort.trim());
    if (trimmed.isEmpty) {
      return AppConfig._(
        rawApiBaseUrl: rawApiBaseUrl,
        baseUri: null,
        validationError:
            'API_BASE_URL belum dikonfigurasi. Jalankan aplikasi dengan '
            '--dart-define=API_BASE_URL=<alamat-api>.',
        reverbAppKey: reverbAppKey.trim(),
        reverbHost: reverbHost.trim(),
        reverbPort: parsedPort,
        reverbScheme: reverbScheme.trim().toLowerCase(),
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
        reverbAppKey: reverbAppKey.trim(),
        reverbHost: reverbHost.trim(),
        reverbPort: parsedPort,
        reverbScheme: reverbScheme.trim().toLowerCase(),
      );
    }

    return AppConfig._(
      rawApiBaseUrl: trimmed,
      baseUri: _normalizeBaseUri(parsed),
      validationError: null,
      reverbAppKey: reverbAppKey.trim(),
      reverbHost: reverbHost.trim(),
      reverbPort: parsedPort,
      reverbScheme: reverbScheme.trim().toLowerCase(),
    );
  }

  /// Reads configuration from `--dart-define` values.
  factory AppConfig.fromEnvironment() {
    const raw = String.fromEnvironment(apiBaseUrlEnvKey);
    const rKey = String.fromEnvironment(reverbAppKeyEnvKey);
    const rHost = String.fromEnvironment(reverbHostEnvKey);
    const rPort = String.fromEnvironment(reverbPortEnvKey);
    const rScheme = String.fromEnvironment(reverbSchemeEnvKey);
    return AppConfig.fromRaw(
      raw,
      reverbAppKey: rKey,
      reverbHost: rHost,
      reverbPort: rPort,
      reverbScheme: rScheme,
    );
  }

  final String rawApiBaseUrl;
  final Uri? baseUri;
  final String? validationError;
  final String reverbAppKey;
  final String reverbHost;
  final int? reverbPort;
  final String reverbScheme;

  bool get isValid => baseUri != null && validationError == null;
  bool get hasReverbConfig => isValid && reverbAppKey.isNotEmpty;

  /// Public WebSocket URI for Laravel Reverb (Pusher protocol).
  /// Returns `null` when `REVERB_APP_KEY` is not configured.
  Uri? get reverbWebSocketUri {
    final base = baseUri;
    if (base == null || reverbAppKey.isEmpty) return null;
    final scheme = (reverbScheme == 'ws' || reverbScheme == 'wss')
        ? reverbScheme
        : (base.scheme == 'https' ? 'wss' : 'ws');
    final host = reverbHost.isNotEmpty ? reverbHost : base.host;
    final port = reverbPort ?? (scheme == 'wss' ? 443 : 8080);
    return Uri(
      scheme: scheme,
      host: host,
      port: port,
      path: '/app/$reverbAppKey',
      queryParameters: const <String, String>{
        'protocol': '7',
        'client': 'js',
        'version': '8.4.0',
        'flash': 'false',
      },
    );
  }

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
