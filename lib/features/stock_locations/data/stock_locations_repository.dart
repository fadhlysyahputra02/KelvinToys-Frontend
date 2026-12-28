import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../../auth/domain/user_account.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../../warehouse/domain/warehouse_models.dart';
import '../domain/stock_location.dart';

/// Gudang luar dalam satu store + akun `admin_gudang` terikat lokasi.
///
/// Kontrak backend:
/// - `GET/POST /admin/stock-locations`, `PATCH/DELETE /admin/stock-locations/{id}`
///   (di bawah prefix `/api/v1` dari ApiClient)
/// - user `admin_gudang` dengan `stock_location_id`, dikelola lewat
///   endpoint akun gudang yang sudah ada (`/admin/warehouse-users`)
///   dengan field `role: admin_gudang` + `stock_location_id`
/// - stok gudang luar admin_gudang lewat `/admin-gudang/products`
///   qty-only (tambah barang katalog, set qty absolut, hapus baris
///   stok lokasi itu); backend membatasi ke lokasi user yang login.
abstract interface class StockLocationsRepository {
  Future<List<StockLocation>> fetchStockLocations();

  Future<StockLocation> createStockLocation({required String name});

  Future<StockLocation> updateStockLocation({
    required int id,
    required String name,
  });

  Future<StockLocation> updateStockLocationActive({
    required int id,
    required bool isActive,
  });

  Future<String> deleteStockLocation({required int id});

  Future<({List<UserAccount> items, PaginationMeta pagination})>
  fetchWarehouseAdminUsers({String? search, int page = 1, int perPage = 25});

  Future<UserAccount> createWarehouseAdminUser({
    required String name,
    required String username,
    required String password,
    required bool isActive,
    required int stockLocationId,
  });

  Future<UserAccount> updateWarehouseAdminUser({
    required int id,
    String? name,
    int? stockLocationId,
  });

  Future<UserAccount> updateWarehouseAdminUserStatus({
    required int id,
    required bool isActive,
  });

  Future<String> resetWarehouseAdminUserPassword({
    required int id,
    required String password,
  });

  Future<String> deleteWarehouseAdminUser({required int id});

  /// Daftar barang katalog + qty gudang luar admin_gudang saja.
  /// Item dengan `inStockLocation == false` belum ada di gudang itu.
  Future<
    ({
      List<WarehouseProduct> items,
      PaginationMeta pagination,
      StockLocation? stockLocation,
    })
  >
  fetchExternalWarehouseProducts({
    String? search,
    bool? hasStock,
    int page = 1,
    int perPage = 25,
  });

  /// Tambahkan barang katalog yang belum ada di gudang luar ini.
  Future<WarehouseProduct> addExternalWarehouseProduct({
    required int productId,
    required int quantityPieces,
    String? reason,
  });

  /// Set qty absolut barang di gudang luar ini.
  Future<WarehouseProduct> setExternalWarehouseProductQty({
    required int productId,
    required int quantityPieces,
    String? reason,
  });

  /// Hapus baris stok barang dari gudang luar ini.
  Future<String> deleteExternalWarehouseProduct({required int id});
}

class ApiStockLocationsRepository implements StockLocationsRepository {
  const ApiStockLocationsRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<List<StockLocation>> fetchStockLocations() async {
    final json = await _apiClient.get('/admin/stock-locations');
    final data = _data(json);
    final raw = data is List
        ? data
        : (data is Map<String, dynamic>
              ? (data['items'] ?? data['stock_locations'] ?? data['locations'])
              : null);
    if (raw is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Format daftar gudang luar tidak sesuai kontrak.',
      );
    }
    final locations = raw
        .map(StockLocation.tryFromJson)
        .whereType<StockLocation>()
        .toList();
    locations.sort((a, b) {
      final byType = (a.type == StockLocationType.store ? 0 : 1).compareTo(
        b.type == StockLocationType.store ? 0 : 1,
      );
      return byType != 0 ? byType : a.id.compareTo(b.id);
    });
    return locations;
  }

  @override
  Future<StockLocation> createStockLocation({required String name}) async {
    final json = await _apiClient.post(
      '/admin/stock-locations',
      data: <String, dynamic>{'name': name.trim(), 'type': 'external'},
    );
    return _locationResult(json);
  }

  @override
  Future<StockLocation> updateStockLocation({
    required int id,
    required String name,
  }) async {
    final json = await _apiClient.patch(
      '/admin/stock-locations/$id',
      data: <String, dynamic>{'name': name.trim()},
    );
    return _locationResult(json);
  }

  @override
  Future<StockLocation> updateStockLocationActive({
    required int id,
    required bool isActive,
  }) async {
    final json = await _apiClient.patch(
      '/admin/stock-locations/$id',
      data: <String, dynamic>{'is_active': isActive},
    );
    return _locationResult(json);
  }

  @override
  Future<String> deleteStockLocation({required int id}) async {
    final json = await _apiClient.delete('/admin/stock-locations/$id');
    return _message(json, 'Gudang luar berhasil dihapus.');
  }

  @override
  Future<({List<UserAccount> items, PaginationMeta pagination})>
  fetchWarehouseAdminUsers({
    String? search,
    int page = 1,
    int perPage = 25,
  }) async {
    final json = await _apiClient.get(
      '/admin/warehouse-users',
      queryParameters: <String, dynamic>{
        'role': 'admin_gudang',
        'page': page,
        'per_page': perPage,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    final data = _dataMap(json);
    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Format daftar admin gudang luar tidak sesuai kontrak.',
      );
    }
    // Toleran bila backend belum memfilter role: saring di klien.
    final users = rawItems
        .map(UserAccount.fromJson)
        .where((u) => u.role == UserRole.warehouseAdmin)
        .toList();
    return (
      items: users,
      pagination: PaginationMeta.fromJson(data['pagination']),
    );
  }

  @override
  Future<UserAccount> createWarehouseAdminUser({
    required String name,
    required String username,
    required String password,
    required bool isActive,
    required int stockLocationId,
  }) async {
    final json = await _apiClient.post(
      '/admin/warehouse-users',
      data: <String, dynamic>{
        'name': name.trim(),
        'username': username.trim(),
        'password': password,
        'is_active': isActive,
        'role': 'admin_gudang',
        'stock_location_id': stockLocationId,
      },
    );
    return UserAccount.fromJson(_dataMap(json)['user']);
  }

  @override
  Future<UserAccount> updateWarehouseAdminUser({
    required int id,
    String? name,
    int? stockLocationId,
  }) async {
    final json = await _apiClient.patch(
      '/admin/warehouse-users/$id',
      data: <String, dynamic>{
        if (name != null) 'name': name.trim(),
        if (stockLocationId != null) 'stock_location_id': stockLocationId,
      },
    );
    return UserAccount.fromJson(_dataMap(json)['user']);
  }

  @override
  Future<UserAccount> updateWarehouseAdminUserStatus({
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
  Future<String> resetWarehouseAdminUserPassword({
    required int id,
    required String password,
  }) async {
    final json = await _apiClient.post(
      '/admin/warehouse-users/$id/reset-password',
      data: <String, dynamic>{'password': password},
    );
    return _message(json, 'Password admin gudang luar berhasil direset.');
  }

  @override
  Future<String> deleteWarehouseAdminUser({required int id}) async {
    final json = await _apiClient.delete('/admin/warehouse-users/$id');
    return _message(json, 'Akun admin gudang luar berhasil diproses.');
  }

  @override
  Future<
    ({
      List<WarehouseProduct> items,
      PaginationMeta pagination,
      StockLocation? stockLocation,
    })
  >
  fetchExternalWarehouseProducts({
    String? search,
    bool? hasStock,
    int page = 1,
    int perPage = 25,
  }) async {
    final json = await _apiClient.get(
      '/admin-gudang/products',
      queryParameters: <String, dynamic>{
        'page': page,
        'per_page': perPage,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (hasStock != null) 'has_stock': hasStock ? '1' : '0',
      },
    );
    final data = _dataMap(json);
    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Format daftar barang gudang luar tidak sesuai kontrak.',
      );
    }
    return (
      items: rawItems.map(WarehouseProduct.fromJson).toList(),
      pagination: PaginationMeta.fromJson(data['pagination']),
      stockLocation: StockLocation.tryFromJson(data['stock_location']),
    );
  }

  @override
  Future<WarehouseProduct> addExternalWarehouseProduct({
    required int productId,
    required int quantityPieces,
    String? reason,
  }) async {
    final json = await _apiClient.post(
      '/admin-gudang/products',
      data: <String, dynamic>{
        'product_id': productId,
        'quantity_pieces': quantityPieces,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    final data = _dataMap(json);
    return WarehouseProduct.fromJson(data['product'] ?? data);
  }

  @override
  Future<WarehouseProduct> setExternalWarehouseProductQty({
    required int productId,
    required int quantityPieces,
    String? reason,
  }) async {
    final json = await _apiClient.patch(
      '/admin-gudang/products/$productId',
      data: <String, dynamic>{
        'quantity_pieces': quantityPieces,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    final data = _dataMap(json);
    return WarehouseProduct.fromJson(data['product'] ?? data);
  }

  @override
  Future<String> deleteExternalWarehouseProduct({required int id}) async {
    final json = await _apiClient.delete('/admin-gudang/products/$id');
    return _message(json, 'Barang berhasil dihapus dari gudang luar.');
  }

  StockLocation _locationResult(dynamic json) {
    final data = _data(json);
    final raw = data is Map<String, dynamic>
        ? (data['stock_location'] ?? data['location'] ?? data)
        : data;
    final location = StockLocation.tryFromJson(raw);
    if (location == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons gudang luar tidak sesuai kontrak.',
      );
    }
    return location;
  }

  dynamic _data(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons gudang luar tidak sesuai kontrak.',
      );
    }
    return json['data'];
  }

  Map<String, dynamic> _dataMap(dynamic json) {
    final data = _data(json);
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" respons gudang luar tidak valid.',
      );
    }
    return data;
  }

  String _message(dynamic json, String fallback) {
    try {
      final data = _data(json);
      if (data is Map<String, dynamic>) {
        final message = data['message'];
        if (message is String && message.trim().isNotEmpty) {
          return message.trim();
        }
      }
    } on ApiFailure {
      // Respons sukses tanpa envelope data tetap dianggap berhasil.
    }
    return fallback;
  }
}

final stockLocationsRepositoryProvider = Provider<StockLocationsRepository>((
  ref,
) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiStockLocationsRepository(apiClient: apiClient);
});
