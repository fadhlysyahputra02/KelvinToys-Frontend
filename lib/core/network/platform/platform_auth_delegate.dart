import 'package:dio/dio.dart';

import 'platform_auth_delegate_stub.dart'
    if (dart.library.js_interop) 'platform_auth_delegate_web.dart'
    if (dart.library.io) 'platform_auth_delegate_io.dart'
    as platform_impl;

/// Platform-specific delegate for Web cookie/CSRF vs Android Bearer token auth.
abstract interface class PlatformAuthDelegate {
  /// True on Web (uses HttpOnly session cookie + CSRF), false on mobile/IO.
  bool get usesCookieSession;

  /// Configures [dio] for the active platform (e.g. browser credentials on Web).
  void configureDio(Dio dio);

  /// Returns the URL-decoded XSRF token from browser cookies on Web, or null.
  String? readXsrfToken();

  /// Reads the stored Bearer token on mobile/IO, or null on Web.
  Future<String?> readToken();

  /// Persists the Bearer token on mobile/IO (no-op on Web).
  Future<void> saveToken(String token);

  /// Clears the stored Bearer token on mobile/IO (no-op on Web).
  Future<void> clearToken();

  /// Optional device label for `/auth/mobile/login`.
  String? get deviceName;
}

PlatformAuthDelegate createPlatformAuthDelegate() =>
    platform_impl.createDelegate();
