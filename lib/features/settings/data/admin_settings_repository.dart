import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';

/// Account settings for the signed-in administrator.
///
/// Uses the shared [ApiClient], so the web build sends the Sanctum cookie
/// session with its CSRF header and the Android build sends the bearer
/// token, exactly like every other authenticated request.
abstract interface class AdminSettingsRepository {
  /// Changes the administrator's own password and returns the server's
  /// success message.
  Future<String> changePassword({
    required String currentPassword,
    required String newPassword,
    required String newPasswordConfirmation,
  });
}

class ApiAdminSettingsRepository implements AdminSettingsRepository {
  const ApiAdminSettingsRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String changePasswordEndpoint = '/auth/change-password';

  final ApiClient _apiClient;

  @override
  Future<String> changePassword({
    required String currentPassword,
    required String newPassword,
    required String newPasswordConfirmation,
  }) async {
    final json = await _apiClient.post(
      changePasswordEndpoint,
      data: <String, dynamic>{
        'current_password': currentPassword,
        'password': newPassword,
        'password_confirmation': newPasswordConfirmation,
      },
    );

    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons server tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is Map<String, dynamic> && data['message'] is String) {
      final message = (data['message'] as String).trim();
      if (message.isNotEmpty) return message;
    }
    return 'Kata sandi berhasil diganti. Sesi di perangkat lain telah dicabut.';
  }
}

final adminSettingsRepositoryProvider = Provider<AdminSettingsRepository>((
  ref,
) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiAdminSettingsRepository(apiClient: apiClient);
});
