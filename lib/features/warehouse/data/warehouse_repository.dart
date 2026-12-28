import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/idempotency_key.dart';
import '../../auth/domain/user_account.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../domain/warehouse_models.dart';

class WarehousePageResult<T> {
  const WarehousePageResult({required this.items, required this.pagination});

  final List<T> items;
  final PaginationMeta pagination;
}

abstract interface class WarehouseRepository {
  Future<WarehousePageResult<WarehouseChecklistSummary>> fetchChecklists({
    String status = 'pending',
    String? search,
    int page = 1,
    int perPage = 25,
  });

  Future<WarehouseChecklistDetail> fetchChecklistDetail(int orderId);

  Future<WarehouseChecklistDetail> setItemChecked({
    required int orderId,
    required int itemId,
    required bool isChecked,
  });

  Future<WarehouseChecklistDetail> completeChecklist(
    int orderId, {
    int? stockLocationId,
  });

  Future<WarehouseChecklistDetail> reopenChecklist(
    int orderId, {
    int? stockLocationId,
  });

  Future<WarehousePageResult<WarehouseProduct>> fetchProducts({
    String? search,
    int page = 1,
    int perPage = 25,
  });

  /// Sesuaikan qty fisik satu bucket (`sellable`/`unsellable`) dengan
  /// alasan. Backend menolak field selain qty dan qty di bawah reservasi.
  Future<WarehouseProduct> adjustQty({
    required WarehouseProduct product,
    required String stockBucket,
    required int countedPhysicalQty,
    required String reason,
  });

  // --- Pengelolaan akun gudang oleh admin ---
  Future<WarehousePageResult<UserAccount>> fetchWarehouseUsers({
    String? search,
    bool? isActive,
    int page = 1,
    int perPage = 15,
  });

  Future<UserAccount> createWarehouseUser({
    required String name,
    required String username,
    required String password,
    required bool isActive,
  });

  Future<UserAccount> updateWarehouseUserName({
    required int id,
    required String name,
  });

  Future<UserAccount> updateWarehouseUserStatus({
    required int id,
    required bool isActive,
  });

  Future<String> resetWarehouseUserPassword({
    required int id,
    required String password,
  });

  /// Mengembalikan pesan hasil dari backend (terhapus permanen atau
  /// dinonaktifkan karena sudah berriwayat).
  Future<String> deleteWarehouseUser({required int id});
}

class ApiWarehouseRepository implements WarehouseRepository {
  const ApiWarehouseRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<WarehousePageResult<WarehouseChecklistSummary>> fetchChecklists({
    String status = 'pending',
    String? search,
    int page = 1,
    int perPage = 25,
  }) async {
    final json = await _apiClient.get(
      '/warehouse/checklists',
      queryParameters: <String, dynamic>{
        'status': status,
        'page': page,
        'per_page': perPage,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return _pageResult(json, WarehouseChecklistSummary.fromJson);
  }

  @override
  Future<WarehouseChecklistDetail> fetchChecklistDetail(int orderId) async {
    final json = await _apiClient.get('/warehouse/checklists/$orderId');
    return _detailResult(json);
  }

  @override
  Future<WarehouseChecklistDetail> setItemChecked({
    required int orderId,
    required int itemId,
    required bool isChecked,
  }) async {
    final json = await _apiClient.patch(
      '/warehouse/checklists/$orderId/items/$itemId',
      data: <String, dynamic>{'is_checked': isChecked},
    );
    return _detailResult(json);
  }

  @override
  Future<WarehouseChecklistDetail> completeChecklist(
    int orderId, {
    int? stockLocationId,
  }) async {
    final json = await _apiClient.post(
      '/warehouse/checklists/$orderId/complete',
      data: <String, dynamic>{
        if (stockLocationId != null) 'stock_location_id': stockLocationId,
      },
    );
    return _detailResult(json);
  }

  @override
  Future<WarehouseChecklistDetail> reopenChecklist(
    int orderId, {
    int? stockLocationId,
  }) async {
    final json = await _apiClient.post(
      '/warehouse/checklists/$orderId/reopen',
      data: <String, dynamic>{
        if (stockLocationId != null) 'stock_location_id': stockLocationId,
      },
    );
    return _detailResult(json);
  }

  @override
  Future<WarehousePageResult<WarehouseProduct>> fetchProducts({
    String? search,
    int page = 1,
    int perPage = 25,
  }) async {
    final json = await _apiClient.get(
      '/warehouse/products',
      queryParameters: <String, dynamic>{
        'page': page,
        'per_page': perPage,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return _pageResult(json, WarehouseProduct.fromJson);
  }

  @override
  Future<WarehouseProduct> adjustQty({
    required WarehouseProduct product,
    required String stockBucket,
    required int countedPhysicalQty,
    required String reason,
  }) async {
    final expectedBalance = stockBucket == 'unsellable'
        ? product.unsellableStock
        : product.sellableStock;
    final json = await _apiClient.post(
      '/warehouse/products/${product.id}/adjust-qty',
      data: <String, dynamic>{
        'idempotency_key': IdempotencyKey.generateUuidV4(),
        'stock_bucket': stockBucket,
        'counted_physical_qty': countedPhysicalQty,
        'expected_version': product.version,
        'expected_system_balance': expectedBalance,
        'reason': reason.trim(),
      },
    );
    final data = _dataMap(json);
    return WarehouseProduct.fromJson(data['product']);
  }

  @override
  Future<WarehousePageResult<UserAccount>> fetchWarehouseUsers({
    String? search,
    bool? isActive,
    int page = 1,
    int perPage = 15,
  }) async {
    final json = await _apiClient.get(
      '/admin/warehouse-users',
      queryParameters: <String, dynamic>{
        'page': page,
        'per_page': perPage,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (isActive != null) 'is_active': isActive ? '1' : '0',
      },
    );
    return _pageResult(json, UserAccount.fromJson);
  }

  @override
  Future<UserAccount> createWarehouseUser({
    required String name,
    required String username,
    required String password,
    required bool isActive,
  }) async {
    final json = await _apiClient.post(
      '/admin/warehouse-users',
      data: <String, dynamic>{
        'name': name.trim(),
        'username': username.trim(),
        'password': password,
        'is_active': isActive,
      },
    );
    return UserAccount.fromJson(_dataMap(json)['user']);
  }

  @override
  Future<UserAccount> updateWarehouseUserName({
    required int id,
    required String name,
  }) async {
    final json = await _apiClient.patch(
      '/admin/warehouse-users/$id',
      data: <String, dynamic>{'name': name.trim()},
    );
    return UserAccount.fromJson(_dataMap(json)['user']);
  }

  @override
  Future<UserAccount> updateWarehouseUserStatus({
    required int id,
    required bool isActive,
  }) async {
    final json = await _apiClient.patch(
      '/admin/warehouse-users/$id/status',
      data: <String, dynamic>{'is_active': isActive},
    );
    return UserAccount.fromJson(_dataMap(json)['user']);
  }

  @override
  Future<String> resetWarehouseUserPassword({
    required int id,
    required String password,
  }) async {
    final json = await _apiClient.post(
      '/admin/warehouse-users/$id/reset-password',
      data: <String, dynamic>{'password': password},
    );
    final message = _dataMap(json)['message'];
    return message is String && message.trim().isNotEmpty
        ? message.trim()
        : 'Password akun gudang berhasil direset.';
  }

  @override
  Future<String> deleteWarehouseUser({required int id}) async {
    final json = await _apiClient.delete('/admin/warehouse-users/$id');
    final message = _dataMap(json)['message'];
    return message is String && message.trim().isNotEmpty
        ? message.trim()
        : 'Akun gudang berhasil diproses.';
  }

  Map<String, dynamic> _dataMap(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons gudang tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" respons gudang tidak valid.',
      );
    }
    return data;
  }

  WarehouseChecklistDetail _detailResult(dynamic json) {
    return WarehouseChecklistDetail.fromJson(
      _dataMap(json)['checklist_detail'],
    );
  }

  WarehousePageResult<T> _pageResult<T>(
    dynamic json,
    T Function(dynamic) parseItem,
  ) {
    final data = _dataMap(json);
    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "items" respons gudang tidak valid.',
      );
    }
    return WarehousePageResult<T>(
      items: rawItems.map(parseItem).toList(),
      pagination: PaginationMeta.fromJson(data['pagination']),
    );
  }
}

final warehouseRepositoryProvider = Provider<WarehouseRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiWarehouseRepository(apiClient: apiClient);
});
