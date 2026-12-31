import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/idempotency_key.dart';
import '../domain/stock_transfer_order.dart';

/// Satu halaman riwayat transfer stok beserta metadata pagination-nya.
class StockTransferOrderPage {
  const StockTransferOrderPage({
    required this.items,
    required this.currentPage,
    required this.perPage,
    this.lastPage,
    this.total,
  });

  final List<StockTransferOrder> items;
  final int currentPage;
  final int perPage;
  final int? lastPage;
  final int? total;

  /// Metadata pagination bersifat opsional pada kontrak; bila server
  /// tidak menyertakannya, halaman penuh dianggap pertanda mungkin
  /// masih ada halaman berikutnya.
  bool get hasMore =>
      lastPage != null ? currentPage < lastPage! : items.length >= perPage;
}

abstract interface class StockTransferOrdersRepository {
  Future<List<StockTransferOrder>> fetchOrders({String? type, String? status});
  Future<StockTransferOrderPage> fetchOrderPage({
    String? type,
    String? status,
    int page = 1,
    int perPage = 10,
  });
  Future<StockTransferOrder> createStoreToWarehouse({
    required int warehouseId,
    required List<({int productId, int quantityPieces})> items,
    String? note,
  });
  Future<StockTransferOrder> createMutation({
    required int warehouseId,
    required List<({int productId, int quantityPieces})> items,
    String? note,
  });
  Future<StockTransferOrder> handover({
    required int id,
    required List<({int itemId, int quantityPieces, String? discrepancyNote})>
    items,
    String? reason,
  });
  Future<StockTransferOrder> receive({
    required int id,
    required List<({int itemId, int quantityPieces, String? discrepancyNote})>
    items,
    String? reason,
  });
  Future<StockTransferOrder> cancel({required int id});
}

class ApiStockTransferOrdersRepository
    implements StockTransferOrdersRepository {
  const ApiStockTransferOrdersRepository({required ApiClient apiClient})
    : _apiClient = apiClient;
  final ApiClient _apiClient;
  dynamic _data(dynamic j) => j is Map<String, dynamic> ? (j['data'] ?? j) : j;
  StockTransferOrder _one(dynamic j) {
    final o = StockTransferOrder.tryFromJson(_data(j));
    if (o == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Format transfer tidak sesuai kontrak.',
      );
    }
    return o;
  }

  @override
  Future<List<StockTransferOrder>> fetchOrders({
    String? type,
    String? status,
  }) async =>
      (await fetchOrderPage(type: type, status: status, perPage: 50)).items;

  @override
  Future<StockTransferOrderPage> fetchOrderPage({
    String? type,
    String? status,
    int page = 1,
    int perPage = 10,
  }) async {
    final j = await _apiClient.get(
      '/stock-transfer-orders',
      queryParameters: {
        'page': page,
        'per_page': perPage,
        if (type != null) 'type': type,
        if (status != null) 'status': status,
      },
    );
    final data = _data(j);
    final raw = data is Map<String, dynamic> ? data['items'] : data;
    if (raw is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Format riwayat transfer tidak sesuai kontrak.',
      );
    }
    int? asInt(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    final metaSource = data is Map<String, dynamic>
        ? (data['meta'] ?? data['pagination'] ?? data)
        : null;
    final meta = metaSource is Map<String, dynamic>
        ? metaSource
        : const <String, dynamic>{};
    return StockTransferOrderPage(
      items: raw
          .map(StockTransferOrder.tryFromJson)
          .whereType<StockTransferOrder>()
          .toList(),
      currentPage: asInt(meta['current_page']) ?? page,
      perPage: asInt(meta['per_page']) ?? perPage,
      lastPage: asInt(meta['last_page']),
      total: asInt(meta['total']),
    );
  }

  Future<StockTransferOrder> _create(
    String path,
    int warehouseId,
    List<({int productId, int quantityPieces})> items,
    String? note,
  ) async => _one(
    await _apiClient.post(
      path,
      data: {
        'warehouse_stock_location_id': warehouseId,
        'items': items
            .map(
              (e) => {
                'product_id': e.productId,
                'quantity_pieces': e.quantityPieces,
              },
            )
            .toList(),
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        'idempotency_key': IdempotencyKey.generateUuidV4(),
      },
    ),
  );
  @override
  Future<StockTransferOrder> createStoreToWarehouse({
    required int warehouseId,
    required List<({int productId, int quantityPieces})> items,
    String? note,
  }) => _create(
    '/stock-transfer-orders/store-to-warehouse',
    warehouseId,
    items,
    note,
  );
  @override
  Future<StockTransferOrder> createMutation({
    required int warehouseId,
    required List<({int productId, int quantityPieces})> items,
    String? note,
  }) => _create('/stock-transfer-orders/mutations', warehouseId, items, note);
  Future<StockTransferOrder> _checklist(
    String action,
    int id,
    List<({int itemId, int quantityPieces, String? discrepancyNote})> items, {
    String? reason,
  }) async => _one(
    await _apiClient.post(
      '/stock-transfer-orders/$id/$action',
      data: {
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        'items': items
            .map(
              (e) => {
                'item_id': e.itemId,
                'quantity_pieces': e.quantityPieces,
                if (e.discrepancyNote != null &&
                    e.discrepancyNote!.trim().isNotEmpty)
                  'discrepancy_note': e.discrepancyNote!.trim(),
              },
            )
            .toList(),
      },
    ),
  );
  @override
  Future<StockTransferOrder> handover({
    required int id,
    required List<({int itemId, int quantityPieces, String? discrepancyNote})>
    items,
    String? reason,
  }) => _checklist('handover', id, items, reason: reason);
  @override
  Future<StockTransferOrder> receive({
    required int id,
    required List<({int itemId, int quantityPieces, String? discrepancyNote})>
    items,
    String? reason,
  }) => _checklist('receive', id, items, reason: reason);
  @override
  Future<StockTransferOrder> cancel({required int id}) async =>
      _one(await _apiClient.post('/stock-transfer-orders/$id/cancel'));
}

final stockTransferOrdersRepositoryProvider =
    Provider<StockTransferOrdersRepository>(
      (ref) => ApiStockTransferOrdersRepository(
        apiClient: ref.watch(apiClientProvider),
      ),
    );
