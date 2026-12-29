import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/idempotency_key.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../../warehouse/domain/warehouse_models.dart';
import '../domain/stock_location.dart';
import '../domain/stock_transfer.dart';

/// Gudang luar dalam satu store, stok qty-only Admin Gudang, dan
/// transfer dua arah Store <-> gudang oleh Admin Utama. Akun Admin Gudang
/// dikelola di halaman Akun Karyawan (`/admin/employees`).
///
/// Kontrak backend (di bawah prefix `/api/v1` dari ApiClient):
/// - `GET/POST /admin/stock-locations`, `PATCH/DELETE /admin/stock-locations/{id}`
/// - stok gudang luar admin_gudang lewat `/admin-gudang/products`
///   qty-only (tambah barang katalog, set qty absolut, hapus baris
///   stok lokasi itu); backend membatasi ke lokasi user yang login.
///   Semantiknya pindahan dari Store: qty tambah/naik diambil dari
///   stok Store tersedia dan langsung tersimpan. Qty turun / hapus
///   baris ber-qty TIDAK memakai endpoint ini dari UI: keduanya
///   menjadi pengajuan pindah ke Store (lihat
///   WarehouseTransferRequestsRepository) yang baru mengurangi
///   stok gudang setelah disetujui Admin Utama; hapus langsung
///   hanya baris kosong qty 0. Total stok barang tidak berubah;
///   server menolak selisih melebihi stok tersedia Store (`422
///   INSUFFICIENT_AVAILABLE_STOCK`) dan penolakannya ditampilkan
///   UI apa adanya. Payload daftar diharapkan
///   memuat `store_available_pieces` per item (frontend juga
///   menerima alias/objek bersarang/entri Store di
///   `stock_locations[]`, lihat WarehouseProduct.fromJson); bila
///   belum dikirim, UI tidak menampilkan sisa Store dan server
///   tetap penegak batas qty terhadap stok Store.
/// - transfer `GET/POST /admin/inventory/transfers` (lihat
///   [StockTransferResult]).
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
  /// [quantityPieces] dipindahkan dari stok Store tersedia.
  Future<WarehouseProduct> addExternalWarehouseProduct({
    required int productId,
    required int quantityPieces,
    String? reason,
  });

  /// Set qty absolut barang di gudang luar ini. Dari UI hanya
  /// untuk qty naik/tetap (selisih naik diambil dari Store);
  /// qty turun diarahkan UI ke pengajuan persetujuan Admin
  /// Utama, bukan ke endpoint ini.
  Future<WarehouseProduct> setExternalWarehouseProductQty({
    required int productId,
    required int quantityPieces,
    String? reason,
  });

  /// Hapus baris stok barang dari gudang luar ini. Dari UI hanya
  /// baris kosong qty 0; baris ber-qty diajukan pindah semua ke
  /// Store dan butuh persetujuan Admin Utama sebelum qty-nya
  /// berkurang.
  Future<String> deleteExternalWarehouseProduct({required int id});

  /// Transfer item dua arah antara Store dan gudang (Admin Utama).
  ///
  /// Kontrak: `POST /admin/inventory/transfers` body `{product_id,
  /// to_stock_location_id, quantity_pieces, reason, direction,
  /// idempotency_key}`. Field gudang lama `to_stock_location_id`
  /// dipertahankan untuk kedua arah (id gudang yang terlibat);
  /// [direction] menyatakan arahnya (`store_to_warehouse` /
  /// `warehouse_to_store`). Backend menolak qty melebihi stok
  /// tersedia di lokasi asal.
  Future<StockTransferResult> transferStock({
    required int productId,
    required int warehouseStockLocationId,
    required int quantityPieces,
    required String reason,
    required StockTransferDirection direction,
  });

  /// Transfer Store ke gudang; pembungkus lama [transferStock]
  /// dengan arah `store_to_warehouse`.
  Future<StockTransferResult> transferStockToExternalWarehouse({
    required int productId,
    required int destinationStockLocationId,
    required int quantityPieces,
    required String reason,
  });

  /// Riwayat transfer terakhir (`GET /admin/inventory/transfers`).
  Future<List<StockTransferRecord>> fetchStockTransfers({
    int page = 1,
    int perPage = 10,
  });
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

  @override
  Future<StockTransferResult> transferStock({
    required int productId,
    required int warehouseStockLocationId,
    required int quantityPieces,
    required String reason,
    required StockTransferDirection direction,
  }) async {
    final json = await _apiClient.post(
      '/admin/inventory/transfers',
      data: <String, dynamic>{
        'product_id': productId,
        // Field gudang lama dipertahankan untuk kedua arah; arah
        // transfer dinyatakan field direction di bawah.
        'to_stock_location_id': warehouseStockLocationId,
        'quantity_pieces': quantityPieces,
        'reason': reason.trim(),
        'direction': direction.apiValue,
        'idempotency_key': IdempotencyKey.generateUuidV4(),
      },
    );
    final data = _data(json);
    final dataMap = data is Map<String, dynamic> ? data : null;
    final transfer = dataMap?['transfer'];
    final transferMap = transfer is Map<String, dynamic> ? transfer : null;
    final rawId = transferMap?['id'] ?? dataMap?['id'];
    return StockTransferResult(
      message: _message(
        json,
        direction.isStoreToWarehouse
            ? 'Transfer stok ke gudang berhasil dicatat.'
            : 'Transfer stok ke Store berhasil dicatat.',
      ),
      transferId: rawId is int ? rawId : null,
    );
  }

  @override
  Future<StockTransferResult> transferStockToExternalWarehouse({
    required int productId,
    required int destinationStockLocationId,
    required int quantityPieces,
    required String reason,
  }) {
    return transferStock(
      productId: productId,
      warehouseStockLocationId: destinationStockLocationId,
      quantityPieces: quantityPieces,
      reason: reason,
      direction: StockTransferDirection.storeToWarehouse,
    );
  }

  @override
  Future<List<StockTransferRecord>> fetchStockTransfers({
    int page = 1,
    int perPage = 10,
  }) async {
    final json = await _apiClient.get(
      '/admin/inventory/transfers',
      queryParameters: <String, dynamic>{'page': page, 'per_page': perPage},
    );
    final data = _data(json);
    final raw = data is List
        ? data
        : (data is Map<String, dynamic>
              ? (data['items'] ?? data['transfers'])
              : null);
    if (raw is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Format daftar transfer stok tidak sesuai kontrak.',
      );
    }
    return raw
        .map(StockTransferRecord.tryFromJson)
        .whereType<StockTransferRecord>()
        .toList();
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
