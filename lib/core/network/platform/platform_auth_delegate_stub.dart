import 'package:dio/dio.dart';

import 'platform_auth_delegate.dart';

PlatformAuthDelegate createDelegate() => _StubPlatformAuthDelegate();

class _StubPlatformAuthDelegate implements PlatformAuthDelegate {
  @override
  bool get usesCookieSession => false;

  @override
  void configureDio(Dio dio) {}

  @override
  String? readXsrfToken() => null;

  @override
  Future<String?> readToken() async => null;

  @override
  Future<void> saveToken(String token) async {}

  @override
  Future<void> clearToken() async {}

  @override
  String? get deviceName => null;
}
