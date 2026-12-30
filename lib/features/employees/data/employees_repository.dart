import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../../auth/domain/user_account.dart';
import '../../sales_management/domain/sales_page_result.dart';

/// Akun karyawan multi-akses yang dikelola admin utama.
///
/// Kontrak backend (di bawah prefix `/api/v1` dari ApiClient):
/// - `GET/POST /admin/employees`
/// - `PATCH/DELETE /admin/employees/{id}`
/// - `POST /admin/employees/{id}/reset-password`
/// - `POST /admin/employees/{id}/reset-session`
/// - body create `{name, username, password, accesses, stock_location_id?}`
///   dengan `accesses` subset `["sales", "admin_gudang"]` (akses
///   gudang store lama `warehouse` sudah dihapus; respons lama yang
///   masih memuatnya dipetakan ke `admin_gudang` belum terikat);
///   `admin_gudang` wajib `stock_location_id` gudang luar.
/// - user payload memuat `accesses`, `role` lama, dan
///   `stock_location_id` untuk admin_gudang.
abstract interface class EmployeesRepository {
  Future<({List<UserAccount> items, PaginationMeta pagination})>
  fetchEmployees({
    int page = 1,
    int perPage = 15,
    String? search,
    bool? isActive,
  });

  Future<UserAccount> createEmployee({
    required String name,
    required String username,
    required String password,
    required Set<UserAccess> accesses,
    required bool isActive,
    int? stockLocationId,
  });

  /// Ubah nama, username (bila [username] terisi), + gabungan akses
  /// akun. [stockLocationId] wajib terisi bila [accesses] memuat
  /// Admin Gudang; dikirim `null` untuk melepas ikatan gudang luar
  /// bila akses itu dicabut.
  Future<UserAccount> updateEmployee({
    required int id,
    required String name,
    String? username,
    required Set<UserAccess> accesses,
    required bool isActive,
    int? stockLocationId,
  });

  Future<UserAccount> updateEmployeeStatus({
    required int id,
    required bool isActive,
  });

  Future<String> resetEmployeePassword({
    required int id,
    required String password,
  });

  /// Reset session login karyawan: seluruh sesi aktifnya dicabut
  /// sehingga ia keluar dari semua perangkat dan harus login ulang
  /// dengan username/password yang sama. Data akun dan password
  /// tidak berubah. Mengembalikan pesan hasil backend.
  Future<String> resetEmployeeSession({required int id});

  /// Mengembalikan pesan hasil backend (terhapus permanen, atau
  /// dinonaktifkan bila akun sudah memiliki riwayat).
  Future<String> deleteEmployee({required int id});
}

class ApiEmployeesRepository implements EmployeesRepository {
  const ApiEmployeesRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String baseEndpoint = '/admin/employees';

  final ApiClient _apiClient;

  static List<String> _accessValues(Set<UserAccess> accesses) => <String>[
    for (final access in UserAccess.values)
      if (accesses.contains(access)) access.apiValue,
  ];

  @override
  Future<({List<UserAccount> items, PaginationMeta pagination})>
  fetchEmployees({
    int page = 1,
    int perPage = 15,
    String? search,
    bool? isActive,
  }) async {
    final json = await _apiClient.get(
      baseEndpoint,
      queryParameters: <String, dynamic>{
        'page': page,
        'per_page': perPage,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (isActive != null) 'is_active': isActive ? '1' : '0',
      },
    );
    final data = _data(json);
    final rawItems = data is List
        ? data
        : (data is Map<String, dynamic>
              ? (data['items'] ?? data['employees'] ?? data['users'])
              : null);
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Format daftar akun karyawan tidak sesuai kontrak.',
      );
    }
    final items = rawItems.map(UserAccount.fromJson).toList();
    final rawPagination = data is Map<String, dynamic>
        ? data['pagination']
        : null;
    return (
      items: items,
      pagination: rawPagination == null
          ? PaginationMeta(
              currentPage: page,
              perPage: perPage,
              total: items.length,
              lastPage: 1,
            )
          : PaginationMeta.fromJson(rawPagination),
    );
  }

  @override
  Future<UserAccount> createEmployee({
    required String name,
    required String username,
    required String password,
    required Set<UserAccess> accesses,
    required bool isActive,
    int? stockLocationId,
  }) async {
    final json = await _apiClient.post(
      baseEndpoint,
      data: <String, dynamic>{
        'name': name.trim(),
        'username': username.trim(),
        'password': password,
        'accesses': _accessValues(accesses),
        if (accesses.contains(UserAccess.warehouseAdmin))
          'stock_location_id': stockLocationId,
        'is_active': isActive,
      },
    );
    return _extractUser(json);
  }

  @override
  Future<UserAccount> updateEmployee({
    required int id,
    required String name,
    String? username,
    required Set<UserAccess> accesses,
    required bool isActive,
    int? stockLocationId,
  }) async {
    final json = await _apiClient.patch(
      '$baseEndpoint/$id',
      data: <String, dynamic>{
        'name': name.trim(),
        if (username != null && username.trim().isNotEmpty)
          'username': username.trim(),
        'accesses': _accessValues(accesses),
        // Selalu kirim: terisi untuk admin_gudang, null untuk melepas
        // ikatan gudang luar saat akses Admin Gudang dicabut.
        'stock_location_id': accesses.contains(UserAccess.warehouseAdmin)
            ? stockLocationId
            : null,
        'is_active': isActive,
      },
    );
    return _extractUser(json);
  }

  @override
  Future<UserAccount> updateEmployeeStatus({
    required int id,
    required bool isActive,
  }) async {
    final json = await _apiClient.patch(
      '$baseEndpoint/$id',
      data: <String, dynamic>{'is_active': isActive},
    );
    return _extractUser(json);
  }

  @override
  Future<String> resetEmployeePassword({
    required int id,
    required String password,
  }) async {
    final json = await _apiClient.post(
      '$baseEndpoint/$id/reset-password',
      data: <String, dynamic>{'password': password},
    );
    return _message(json, 'Password akun karyawan berhasil direset.');
  }

  @override
  Future<String> resetEmployeeSession({required int id}) async {
    final json = await _apiClient.post('$baseEndpoint/$id/reset-session');
    return _message(
      json,
      'Session login akun karyawan berhasil direset. Akun tersebut '
      'keluar dari semua perangkat dan harus login ulang.',
    );
  }

  @override
  Future<String> deleteEmployee({required int id}) async {
    final json = await _apiClient.delete('$baseEndpoint/$id');
    return _message(json, 'Akun karyawan berhasil diproses.');
  }

  UserAccount _extractUser(dynamic json) {
    final data = _data(json);
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" akun karyawan tidak valid.',
      );
    }
    return UserAccount.fromJson(data['user'] ?? data['employee'] ?? data);
  }

  dynamic _data(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons akun karyawan tidak sesuai kontrak.',
      );
    }
    return json['data'];
  }

  String _message(dynamic json, String fallback) {
    final data = _data(json);
    if (data is Map<String, dynamic>) {
      final message = data['message'];
      if (message is String && message.trim().isNotEmpty) {
        return message.trim();
      }
      // Bentuk hasil hapus seperti akun sales lama.
      if (data['deleted'] == true) return 'Akun karyawan berhasil dihapus.';
      if (data['deactivated'] == true) {
        return 'Akun karyawan memiliki riwayat sehingga dinonaktifkan '
            'agar riwayat tetap utuh.';
      }
    }
    // Pesan hasil backend juga bisa berada di `message` tingkat atas
    // envelope; tampilkan apa adanya.
    final topLevelMessage = json is Map<String, dynamic>
        ? json['message']
        : null;
    if (topLevelMessage is String && topLevelMessage.trim().isNotEmpty) {
      return topLevelMessage.trim();
    }
    return fallback;
  }
}

final employeesRepositoryProvider = Provider<EmployeesRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiEmployeesRepository(apiClient: apiClient);
});
