import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/idempotency_key.dart';
import '../domain/stock_transfer_order.dart';

abstract interface class StockTransferOrdersRepository {
  Future<List<StockTransferOrder>> fetchOrders({String? type, String? status});
  Future<StockTransferOrder> createSupplierInbound({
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
  });
  Future<StockTransferOrder> receive({
    required int id,
    required List<({int itemId, int quantityPieces, String? discrepancyNote})>
    items,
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
  }) async {
    final j = await _apiClient.get(
      '/stock-transfer-orders',
      queryParameters: {
        'per_page': 50,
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
    return raw
        .map(StockTransferOrder.tryFromJson)
        .whereType<StockTransferOrder>()
        .toList();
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
  Future<StockTransferOrder> createSupplierInbound({
    required int warehouseId,
    required List<({int productId, int quantityPieces})> items,
    String? note,
  }) => _create(
    '/stock-transfer-orders/supplier-inbounds',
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
    List<({int itemId, int quantityPieces, String? discrepancyNote})> items,
  ) async => _one(
    await _apiClient.post(
      '/stock-transfer-orders/$id/$action',
      data: {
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
  }) => _checklist('handover', id, items);
  @override
  Future<StockTransferOrder> receive({
    required int id,
    required List<({int itemId, int quantityPieces, String? discrepancyNote})>
    items,
  }) => _checklist('receive', id, items);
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
