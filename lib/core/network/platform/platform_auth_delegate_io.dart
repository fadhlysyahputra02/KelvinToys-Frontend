import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'platform_auth_delegate.dart';

PlatformAuthDelegate createDelegate() => _IoPlatformAuthDelegate();

class _IoPlatformAuthDelegate implements PlatformAuthDelegate {
  _IoPlatformAuthDelegate({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _tokenStorageKey = 'kelvin_toys_auth_token';

  final FlutterSecureStorage _storage;

  @override
  bool get usesCookieSession => false;

  @override
  void configureDio(Dio dio) {
    // Default IO adapter is used for Android/VM.
  }

  @override
  String? readXsrfToken() => null;

  @override
  Future<String?> readToken() => _storage.read(key: _tokenStorageKey);

  @override
  Future<void> saveToken(String token) =>
      _storage.write(key: _tokenStorageKey, value: token);

  @override
  Future<void> clearToken() => _storage.delete(key: _tokenStorageKey);

  @override
  String? get deviceName {
    try {
      return 'Android (${Platform.operatingSystem})';
    } catch (_) {
      return 'Android';
    }
  }
}
