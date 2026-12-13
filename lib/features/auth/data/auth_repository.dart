import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../domain/user_account.dart';

abstract interface class AuthRepository {
  Future<UserAccount?> restoreSession();

  Future<UserAccount> login({
    required String username,
    required String password,
  });

  Future<UserAccount> fetchMe();

  Future<void> logout();
}

class ApiAuthRepository implements AuthRepository {
  const ApiAuthRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String webLoginEndpoint = '/auth/web/login';
  static const String mobileLoginEndpoint = '/auth/mobile/login';
  static const String meEndpoint = '/auth/me';
  static const String logoutEndpoint = '/auth/logout';

  final ApiClient _apiClient;

  @override
  Future<UserAccount?> restoreSession() async {
    final usesCookie = _apiClient.platformDelegate.usesCookieSession;
    if (!usesCookie) {
      final token = await _apiClient.platformDelegate.readToken();
      if (token == null || token.trim().isEmpty) {
        return null;
      }
    }

    try {
      return await _fetchMeInternal(notifyAuthFailure: false);
    } on UnauthenticatedFailure {
      await _apiClient.platformDelegate.clearToken();
      return null;
    } on SessionReplacedFailure {
      await _apiClient.platformDelegate.clearToken();
      rethrow;
    } on AccountDisabledFailure {
      await _apiClient.platformDelegate.clearToken();
      rethrow;
    }
  }

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) async {
    final trimmedUsername = username.trim();
    final usesCookie = _apiClient.platformDelegate.usesCookieSession;

    if (usesCookie) {
      await _apiClient.bootstrapCsrf();
      final json = await _apiClient.post(
        webLoginEndpoint,
        data: <String, dynamic>{
          'username': trimmedUsername,
          'password': password,
        },
        notifyAuthFailure: false,
      );
      return _extractUserFromEnvelope(json);
    }

    final deviceName = _apiClient.platformDelegate.deviceName;
    final json = await _apiClient.post(
      mobileLoginEndpoint,
      data: <String, dynamic>{
        'username': trimmedUsername,
        'password': password,
        if (deviceName != null && deviceName.isNotEmpty)
          'device_name': deviceName,
      },
      notifyAuthFailure: false,
    );

    final data = _extractDataMap(json);
    final token = data['token'];
    if (token is! String || token.trim().isEmpty) {
      throw const InvalidResponseFormatFailure(
        message: 'Token autentikasi tidak ditemukan pada respons login.',
      );
    }

    final user = UserAccount.fromJson(data['user']);
    await _apiClient.platformDelegate.saveToken(token.trim());
    return user;
  }

  @override
  Future<UserAccount> fetchMe() {
    return _fetchMeInternal(notifyAuthFailure: true);
  }

  Future<UserAccount> _fetchMeInternal({
    required bool notifyAuthFailure,
  }) async {
    final json = await _apiClient.get(
      meEndpoint,
      notifyAuthFailure: notifyAuthFailure,
    );
    return _extractUserFromEnvelope(json);
  }

  @override
  Future<void> logout() async {
    try {
      await _apiClient.post(logoutEndpoint, notifyAuthFailure: false);
    } on UnauthenticatedFailure {
      // Session already expired/revoked on server; local cleanup still proceeds.
    } on SessionReplacedFailure {
      // Session already replaced on server; local cleanup still proceeds.
    } on AccountDisabledFailure {
      // Account already disabled on server; local cleanup still proceeds.
    } finally {
      await _apiClient.platformDelegate.clearToken();
    }
  }

  Map<String, dynamic> _extractDataMap(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons server tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" pada respons server tidak valid.',
      );
    }
    return data;
  }

  UserAccount _extractUserFromEnvelope(dynamic json) {
    final data = _extractDataMap(json);
    return UserAccount.fromJson(data['user']);
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiAuthRepository(apiClient: apiClient);
});
