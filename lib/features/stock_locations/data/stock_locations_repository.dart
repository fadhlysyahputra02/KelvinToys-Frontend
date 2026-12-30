import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../../warehouse/domain/warehouse_models.dart';
import '../domain/stock_location.dart';

/// Gudang luar dalam satu store dan stok qty-only Admin Gudang.
/// Transfer antar gudang memakai StockTransferOrdersRepository
/// (penerimaan supplier + mutasi bertahap), bukan endpoint lama.
/// Koreksi qty Admin Gudang naik/turun/hapus berlaku langsung
/// sebagai koreksi gudang saja + notifikasi Admin Utama.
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

  /// Tambahkan barang katalog yang belum ada di gudang luar ini;
  /// [quantityPieces] koreksi awal gudang ini, bukan dari Store.
  Future<WarehouseProduct> addExternalWarehouseProduct({
    required int productId,
    required int quantityPieces,
    String? reason,
  });

  /// Set qty absolut barang di gudang luar ini: koreksi langsung
  /// naik/turun, Store tidak berubah, Admin Utama ternotifikasi.
  Future<WarehouseProduct> setExternalWarehouseProductQty({
    required int productId,
    required int quantityPieces,
    String? reason,
  });

  /// Hapus baris stok barang dari gudang luar ini: koreksi ke 0
  /// langsung, Store tidak bertambah, Admin Utama ternotifikasi.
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
