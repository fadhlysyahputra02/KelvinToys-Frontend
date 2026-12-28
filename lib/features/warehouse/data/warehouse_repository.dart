import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../domain/warehouse_models.dart';

class WarehousePageResult<T> {
  const WarehousePageResult({required this.items, required this.pagination});

  final List<T> items;
  final PaginationMeta pagination;
}

/// Checklist pengambilan barang per lokasi.
///
/// Kontrak backend final (di bawah prefix `/api/v1` dari ApiClient):
/// - `GET /checklists?status=&search=&page=&per_page=`
/// - `GET /checklists/{orderId}`
/// - `PATCH /checklists/{orderId}/items/{itemId}`
///   body `{is_checked, stock_location_id?}`
/// - `POST /checklists/{orderId}/complete|reopen`
///   body `{stock_location_id}` — wajib untuk Admin Utama pada
///   pesanan multi-lokasi; frontend selalu mengirim lokasi kelompok
///   yang diselesaikan/dibuka lagi.
/// Endpoint lama `/warehouse/*` sudah dihapus backend
/// (`410 ROLE_WAREHOUSE_REMOVED`) dan tidak dipanggil lagi.
///
/// Admin Utama boleh checklist semua lokasi; Admin Gudang hanya item
/// gudang luar yang ditugaskan kepadanya. Backend yang menegakkan
/// batas itu lewat flag kelompok `can_mutate`; frontend
/// menonaktifkan kelompok lokasi lain dan menampilkan statusnya
/// tersinkron. Stok satu lokasi hanya berkurang setelah checklist
/// lokasi itu lengkap; statusnya dibaca dari
/// `stock_deducted`/`stock_deducted_at`/`stock_deducted_by` dan
/// objek respons `stock_deduction`.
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
    int? stockLocationId,
  });

  Future<WarehouseChecklistDetail> completeChecklist(
    int orderId, {
    int? stockLocationId,
  });

  Future<WarehouseChecklistDetail> reopenChecklist(
    int orderId, {
    int? stockLocationId,
  });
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
      '/checklists',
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
    final json = await _apiClient.get('/checklists/$orderId');
    return _detailResult(json);
  }

  @override
  Future<WarehouseChecklistDetail> setItemChecked({
    required int orderId,
    required int itemId,
    required bool isChecked,
    int? stockLocationId,
  }) async {
    final json = await _apiClient.patch(
      '/checklists/$orderId/items/$itemId',
      data: <String, dynamic>{
        'is_checked': isChecked,
        // Item yang sama bisa teralokasi ke lebih dari satu lokasi;
        // lokasi kelompok yang dicentang dikirim agar backend tahu
        // checklist lokasi mana yang diubah.
        if (stockLocationId != null) 'stock_location_id': stockLocationId,
      },
    );
    return _detailResult(json);
  }

  @override
  Future<WarehouseChecklistDetail> completeChecklist(
    int orderId, {
    int? stockLocationId,
  }) async {
    final json = await _apiClient.post(
      '/checklists/$orderId/complete',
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
      '/checklists/$orderId/reopen',
      data: <String, dynamic>{
        if (stockLocationId != null) 'stock_location_id': stockLocationId,
      },
    );
    return _detailResult(json);
  }

  Map<String, dynamic> _dataMap(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons checklist tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" respons checklist tidak valid.',
      );
    }
    return data;
  }

  WarehouseChecklistDetail _detailResult(dynamic json) {
    final data = _dataMap(json);
    return WarehouseChecklistDetail.fromJson(
      data['checklist_detail'] ?? data['checklist'] ?? data,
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
        message: 'Field "items" respons checklist tidak valid.',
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
