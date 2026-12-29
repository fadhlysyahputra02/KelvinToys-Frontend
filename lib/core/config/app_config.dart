import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Environment key for the backend API base URL passed via `--dart-define`.
const String apiBaseUrlEnvKey = 'API_BASE_URL';
const String reverbAppKeyEnvKey = 'REVERB_APP_KEY';
const String reverbHostEnvKey = 'REVERB_HOST';
const String reverbPortEnvKey = 'REVERB_PORT';
const String reverbSchemeEnvKey = 'REVERB_SCHEME';
const String appEnvNamespaceEnvKey = 'APP_ENV_NAMESPACE';
const String localDraftTtlHoursEnvKey = 'LOCAL_DRAFT_TTL_HOURS';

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
    this.explicitEnvNamespace = '',
    this.localDraftTtl = const Duration(hours: 24),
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
    String envNamespace = '',
    int localDraftTtlHours = 24,
  }) {
    final trimmed = rawApiBaseUrl.trim();
    final parsedPort = int.tryParse(reverbPort.trim());
    final effectiveTtlHours = localDraftTtlHours < 1 ? 24 : localDraftTtlHours;
    final ttl = Duration(hours: effectiveTtlHours);
    final trimmedNamespace = envNamespace.trim().toLowerCase();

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
        explicitEnvNamespace: trimmedNamespace,
        localDraftTtl: ttl,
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
        explicitEnvNamespace: trimmedNamespace,
        localDraftTtl: ttl,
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
      explicitEnvNamespace: trimmedNamespace,
      localDraftTtl: ttl,
    );
  }

  /// Reads configuration from `--dart-define` values.
  factory AppConfig.fromEnvironment() {
    const raw = String.fromEnvironment(apiBaseUrlEnvKey);
    const rKey = String.fromEnvironment(reverbAppKeyEnvKey);
    const rHost = String.fromEnvironment(reverbHostEnvKey);
    const rPort = String.fromEnvironment(reverbPortEnvKey);
    const rScheme = String.fromEnvironment(reverbSchemeEnvKey);
    const rEnvNamespace = String.fromEnvironment(appEnvNamespaceEnvKey);
    const rTtlHours = int.fromEnvironment(
      localDraftTtlHoursEnvKey,
      defaultValue: 24,
    );
    return AppConfig.fromRaw(
      raw,
      reverbAppKey: rKey,
      reverbHost: rHost,
      reverbPort: rPort,
      reverbScheme: rScheme,
      envNamespace: rEnvNamespace,
      localDraftTtlHours: rTtlHours,
    );
  }

  final String rawApiBaseUrl;
  final Uri? baseUri;
  final String? validationError;
  final String reverbAppKey;
  final String reverbHost;
  final int? reverbPort;
  final String reverbScheme;
  final String explicitEnvNamespace;
  final Duration localDraftTtl;

  bool get isValid => baseUri != null && validationError == null;
  bool get hasReverbConfig => isValid && reverbAppKey.isNotEmpty;

  /// Canonical environment namespace used to isolate local drafts between
  /// staging, local, and production backends.
  String get envNamespace {
    if (explicitEnvNamespace.isNotEmpty) return explicitEnvNamespace;
    final base = baseUri;
    if (base == null) return 'unconfigured';
    return '${base.scheme}://${base.host}:${base.port}${base.path}'
        .toLowerCase();
  }

  /// Public WebSocket URI for Laravel Reverb (Pusher protocol).
  /// Returns `null` when `REVERB_APP_KEY` is not configured.
  Uri? get reverbWebSocketUri => reverbWebSocketUriWithKey(reverbAppKey);

  /// WebSocket URI Reverb dengan [appKey] tertentu, misalnya key terbaru
  /// dari server (`GET /realtime-config`) yang mengalahkan key tertanam
  /// bila server berpindah dan key-nya berganti. Host/port/scheme tetap
  /// dari konfigurasi tertanam. Mengembalikan `null` bila konfigurasi API
  /// tidak valid atau [appKey] kosong.
  Uri? reverbWebSocketUriWithKey(String appKey) {
    final base = baseUri;
    final key = appKey.trim();
    if (base == null || key.isEmpty) return null;
    final scheme = (reverbScheme == 'ws' || reverbScheme == 'wss')
        ? reverbScheme
        : (base.scheme == 'https' ? 'wss' : 'ws');
    final host = reverbHost.isNotEmpty ? reverbHost : base.host;
    final port = reverbPort ?? (scheme == 'wss' ? 443 : 8080);
    return Uri(
      scheme: scheme,
      host: host,
      port: port,
      path: '/app/$key',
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
