import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../../auth/domain/user_account.dart';
import '../domain/sales_delete_result.dart';
import '../domain/sales_page_result.dart';

abstract interface class SalesManagementRepository {
  Future<SalesPageResult> fetchSales({
    int page = 1,
    int perPage = 15,
    String? search,
    bool? isActive,
  });

  Future<UserAccount> createSales({
    required String name,
    required String username,
    required String password,
    required bool isActive,
  });

  Future<UserAccount> updateSalesName({required int id, required String name});

  Future<UserAccount> updateSalesStatus({
    required int id,
    required bool isActive,
  });

  Future<String> resetSalesPassword({
    required int id,
    required String password,
  });

  /// Hapus akun sales. Backend menentukan jalurnya: terhapus permanen
  /// bila belum ada riwayat, atau dinonaktifkan bila sudah berriwayat.
  Future<SalesDeleteResult> deleteSales({required int id});
}

class ApiSalesManagementRepository implements SalesManagementRepository {
  const ApiSalesManagementRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String baseEndpoint = '/admin/sales';

  final ApiClient _apiClient;

  @override
  Future<SalesPageResult> fetchSales({
    int page = 1,
    int perPage = 15,
    String? search,
    bool? isActive,
  }) async {
    final query = <String, dynamic>{
      'page': page,
      'per_page': perPage,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      if (isActive != null) 'is_active': isActive ? '1' : '0',
    };

    final json = await _apiClient.get(baseEndpoint, queryParameters: query);
    return SalesPageResult.fromJson(json);
  }

  @override
  Future<UserAccount> createSales({
    required String name,
    required String username,
    required String password,
    required bool isActive,
  }) async {
    final json = await _apiClient.post(
      baseEndpoint,
      data: <String, dynamic>{
        'name': name.trim(),
        'username': username.trim(),
        'password': password,
        'is_active': isActive,
      },
    );
    return _extractUser(json);
  }

  @override
  Future<UserAccount> updateSalesName({
    required int id,
    required String name,
  }) async {
    final json = await _apiClient.patch(
      '$baseEndpoint/$id',
      data: <String, dynamic>{'name': name.trim()},
    );
    return _extractUser(json);
  }

  @override
  Future<UserAccount> updateSalesStatus({
    required int id,
    required bool isActive,
  }) async {
    final json = await _apiClient.patch(
      '$baseEndpoint/$id/status',
      data: <String, dynamic>{'is_active': isActive},
    );
    return _extractUser(json);
  }

  @override
  Future<String> resetSalesPassword({
    required int id,
    required String password,
  }) async {
    final json = await _apiClient.post(
      '$baseEndpoint/$id/reset-password',
      data: <String, dynamic>{'password': password},
    );

    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons reset password tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is Map<String, dynamic> && data['message'] is String) {
      return (data['message'] as String).trim();
    }
    return 'Password akun sales berhasil direset.';
  }

  @override
  Future<SalesDeleteResult> deleteSales({required int id}) async {
    final json = await _apiClient.delete('$baseEndpoint/$id');

    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons hapus akun sales tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" hapus akun sales tidak valid.',
      );
    }
    final result = SalesDeleteResult.fromData(data);
    if (!result.deleted && !result.deactivated) {
      throw const InvalidResponseFormatFailure(
        message: 'Hasil hapus akun sales tidak dikenali oleh aplikasi.',
      );
    }
    return result;
  }

  UserAccount _extractUser(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons akun sales tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" akun sales tidak valid.',
      );
    }
    return UserAccount.fromJson(data['user']);
  }
}

final salesManagementRepositoryProvider = Provider<SalesManagementRepository>((
  ref,
) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiSalesManagementRepository(apiClient: apiClient);
});
