import 'package:dio/browser.dart';
import 'package:dio/dio.dart';
import 'package:web/web.dart' as web;

import 'platform_auth_delegate.dart';

PlatformAuthDelegate createDelegate() => _WebPlatformAuthDelegate();

class _WebPlatformAuthDelegate implements PlatformAuthDelegate {
  static const String _xsrfCookieName = 'XSRF-TOKEN';

  @override
  bool get usesCookieSession => true;

  @override
  void configureDio(Dio dio) {
    dio.httpClientAdapter = BrowserHttpClientAdapter(withCredentials: true);
  }

  @override
  String? readXsrfToken() {
    final rawCookies = web.document.cookie;
    if (rawCookies.isEmpty) return null;

    for (final cookie in rawCookies.split(';')) {
      final separatorIndex = cookie.indexOf('=');
      if (separatorIndex <= 0) continue;

      final name = cookie.substring(0, separatorIndex).trim();
      if (name != _xsrfCookieName) continue;

      final rawValue = cookie.substring(separatorIndex + 1).trim();
      if (rawValue.isEmpty) return null;

      try {
        return Uri.decodeComponent(rawValue);
      } catch (_) {
        return rawValue;
      }
    }
    return null;
  }

  @override
  Future<String?> readToken() async => null;

  @override
  Future<void> saveToken(String token) async {}

  @override
  Future<void> clearToken() async {}

  @override
  String? get deviceName => null;
}
