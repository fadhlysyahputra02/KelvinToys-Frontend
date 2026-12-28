import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../domain/cost_history.dart';
import '../domain/inventory_product.dart';
import '../domain/stock_movement.dart';
import '../domain/stock_operation.dart';
import '../domain/stock_receipt.dart';

abstract interface class InventoryRepository {
  Future<InventoryProductPageResult> fetchInventoryProducts({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  });

  Future<InventoryProduct> fetchInventoryProductDetail(int id);

  Future<StockReceiptSubmitResult> submitInitialStock({
    required String idempotencyKey,
    required List<StockReceiptItemInput> items,
    String? notes,
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  });

  Future<StockReceiptSubmitResult> submitRestock({
    required String idempotencyKey,
    required List<StockReceiptItemInput> items,
    String? notes,
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  });

  Future<StockReceiptPageResult> fetchReceipts({
    int page = 1,
    int perPage = 25,
    StockReceiptType? type,
    int? productId,
    String? dateFrom,
    String? dateTo,
  });

  Future<StockReceipt> fetchReceiptDetail(int id);

  /// Riwayat pergerakan stok Admin Utama
  /// (`GET /admin/inventory/movements`). Filter kontrak final:
  /// `product_id`, `stock_location_id`, `movement_type`,
  /// `date_from`, `date_to`. [search] kode/nama barang dikirim juga
  /// dan disaring di klien.
  Future<StockMovementPageResult> fetchMovements({
    int page = 1,
    int perPage = 25,
    int? productId,
    StockReceiptType? movementType,
    StockBucket? stockBucket,
    String? dateFrom,
    String? dateTo,
    String? movementTypeValue,
    int? stockLocationId,
    String? search,
  });

  /// Riwayat pergerakan stok gudang luar Admin Gudang
  /// (`GET /admin-gudang/stock-movements`), filter sama seperti
  /// [fetchMovements]; backend membatasi ke lokasi pengguna.
  Future<StockMovementPageResult> fetchAdminGudangMovements({
    int page = 1,
    int perPage = 25,
    int? productId,
    String? dateFrom,
    String? dateTo,
    String? movementTypeValue,
    int? stockLocationId,
    String? search,
  });

  Future<StockOperationSubmitResult> submitStockConditionOperation({
    required StockOperationType operationType,
    required String idempotencyKey,
    required int productId,
    required int inputQuantity,
    required StockInputUnit inputUnit,
    int? expectedPiecesPerBox,
    required String reason,
    String? externalReference,
    int? correctionOfOperationId,
  });

  Future<StockOperationSubmitResult> submitStockAdjustment({
    required String idempotencyKey,
    required int productId,
    required StockBucket stockBucket,
    required int countedPhysicalQty,
    required int expectedVersion,
    required int expectedSystemBalance,
    required String reason,
    String? externalReference,
    int? correctionOfOperationId,
  });

  Future<StockOperationPageResult> fetchStockOperations({
    int page = 1,
    int perPage = 25,
    int? productId,
    StockOperationType? operationType,
    StockBucket? stockBucket,
    String? dateFrom,
    String? dateTo,
  });

  Future<StockOperation> fetchStockOperationDetail(int id);

  Future<InventoryProduct> updateProductCost({
    required int productId,
    required int version,
    required String latestCostPiece,
    required String reason,
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  });

  Future<CostHistoryPageResult> fetchCostHistory({
    required int productId,
    int page = 1,
    int perPage = 25,
  });
}

class ApiInventoryRepository implements InventoryRepository {
  const ApiInventoryRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String productsEndpoint = '/inventory/products';
  static const String initialStockEndpoint = '/admin/inventory/initial-stock';
  static const String restockEndpoint = '/admin/inventory/restock';
  static const String receiptsEndpoint = '/admin/inventory/receipts';
  static const String movementsEndpoint = '/admin/inventory/movements';
  static const String adminGudangMovementsEndpoint =
      '/admin-gudang/stock-movements';
  static const String operationsEndpoint = '/admin/inventory/operations';

  final ApiClient _apiClient;

  @override
  Future<InventoryProductPageResult> fetchInventoryProducts({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) async {
    final json = await _apiClient.get(
      productsEndpoint,
      queryParameters: <String, dynamic>{
        'page': page,
        'per_page': perPage,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (isActive != null) 'is_active': isActive ? '1' : '0',
        if (sortBy != null && sortBy.isNotEmpty) 'sort_by': sortBy,
        if (sortDir != null && sortDir.isNotEmpty) 'sort_dir': sortDir,
      },
    );
    return InventoryProductPageResult.fromJson(json);
  }

  @override
  Future<InventoryProduct> fetchInventoryProductDetail(int id) async {
    final json = await _apiClient.get('$productsEndpoint/$id');
    return _extractProduct(json);
  }

  @override
  Future<StockReceiptSubmitResult> submitInitialStock({
    required String idempotencyKey,
    required List<StockReceiptItemInput> items,
    String? notes,
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  }) async {
    final json = await _apiClient.post(
      initialStockEndpoint,
      data: _buildReceiptBody(
        idempotencyKey: idempotencyKey,
        items: items,
        notes: notes,
        acknowledgeZeroCost: acknowledgeZeroCost,
        acknowledgeBelowCost: acknowledgeBelowCost,
      ),
    );
    return StockReceiptSubmitResult.fromJson(json);
  }

  @override
  Future<StockReceiptSubmitResult> submitRestock({
    required String idempotencyKey,
    required List<StockReceiptItemInput> items,
    String? notes,
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  }) async {
    final json = await _apiClient.post(
      restockEndpoint,
      data: _buildReceiptBody(
        idempotencyKey: idempotencyKey,
        items: items,
        notes: notes,
        acknowledgeZeroCost: acknowledgeZeroCost,
        acknowledgeBelowCost: acknowledgeBelowCost,
      ),
    );
    return StockReceiptSubmitResult.fromJson(json);
  }

  Map<String, dynamic> _buildReceiptBody({
    required String idempotencyKey,
    required List<StockReceiptItemInput> items,
    String? notes,
    required bool acknowledgeZeroCost,
    required bool acknowledgeBelowCost,
  }) {
    final trimmedNotes = notes?.trim();
    return <String, dynamic>{
      'idempotency_key': idempotencyKey.trim(),
      'notes': trimmedNotes == null || trimmedNotes.isEmpty
          ? null
          : trimmedNotes,
      'acknowledge_zero_cost': acknowledgeZeroCost,
      'acknowledge_below_cost': acknowledgeBelowCost,
      'items': items.map((e) => e.toJson()).toList(),
    };
  }

  @override
  Future<StockReceiptPageResult> fetchReceipts({
    int page = 1,
    int perPage = 25,
    StockReceiptType? type,
    int? productId,
    String? dateFrom,
    String? dateTo,
  }) async {
    final json = await _apiClient.get(
      receiptsEndpoint,
      queryParameters: <String, dynamic>{
        'page': page,
        'per_page': perPage,
        if (type != null) 'type': type.apiValue,
        if (productId != null) 'product_id': productId,
        if (dateFrom != null && dateFrom.trim().isNotEmpty)
          'date_from': dateFrom.trim(),
        if (dateTo != null && dateTo.trim().isNotEmpty)
          'date_to': dateTo.trim(),
      },
    );
    return StockReceiptPageResult.fromJson(json);
  }

  @override
  Future<StockReceipt> fetchReceiptDetail(int id) async {
    final json = await _apiClient.get('$receiptsEndpoint/$id');
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons detail penerimaan tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" detail penerimaan tidak valid.',
      );
    }
    return StockReceipt.fromJson(data['receipt']);
  }

  @override
  Future<StockMovementPageResult> fetchMovements({
    int page = 1,
    int perPage = 25,
    int? productId,
    StockReceiptType? movementType,
    StockBucket? stockBucket,
    String? dateFrom,
    String? dateTo,
    String? movementTypeValue,
    int? stockLocationId,
    String? search,
  }) {
    return _fetchMovements(
      movementsEndpoint,
      page: page,
      perPage: perPage,
      productId: productId,
      movementType: movementTypeValue ?? movementType?.apiValue,
      stockBucket: stockBucket,
      dateFrom: dateFrom,
      dateTo: dateTo,
      stockLocationId: stockLocationId,
      search: search,
    );
  }

  @override
  Future<StockMovementPageResult> fetchAdminGudangMovements({
    int page = 1,
    int perPage = 25,
    int? productId,
    String? dateFrom,
    String? dateTo,
    String? movementTypeValue,
    int? stockLocationId,
    String? search,
  }) {
    return _fetchMovements(
      adminGudangMovementsEndpoint,
      page: page,
      perPage: perPage,
      productId: productId,
      movementType: movementTypeValue,
      dateFrom: dateFrom,
      dateTo: dateTo,
      stockLocationId: stockLocationId,
      search: search,
    );
  }

  Future<StockMovementPageResult> _fetchMovements(
    String endpoint, {
    required int page,
    required int perPage,
    int? productId,
    String? movementType,
    StockBucket? stockBucket,
    String? dateFrom,
    String? dateTo,
    int? stockLocationId,
    String? search,
  }) async {
    final json = await _apiClient.get(
      endpoint,
      queryParameters: <String, dynamic>{
        'page': page,
        'per_page': perPage,
        if (productId != null) 'product_id': productId,
        if (movementType != null && movementType.trim().isNotEmpty)
          'movement_type': movementType.trim(),
        if (stockBucket != null) 'stock_bucket': stockBucket.apiValue,
        if (dateFrom != null && dateFrom.trim().isNotEmpty)
          'date_from': dateFrom.trim(),
        if (dateTo != null && dateTo.trim().isNotEmpty)
          'date_to': dateTo.trim(),
        if (stockLocationId != null) 'stock_location_id': stockLocationId,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return StockMovementPageResult.fromJson(json);
  }

  @override
  Future<StockOperationSubmitResult> submitStockConditionOperation({
    required StockOperationType operationType,
    required String idempotencyKey,
    required int productId,
    required int inputQuantity,
    required StockInputUnit inputUnit,
    int? expectedPiecesPerBox,
    required String reason,
    String? externalReference,
    int? correctionOfOperationId,
  }) async {
    final endpoint = switch (operationType) {
      StockOperationType.markUnsellable =>
        '$operationsEndpoint/mark-unsellable',
      StockOperationType.receiveUnsellable =>
        '$operationsEndpoint/receive-unsellable',
      StockOperationType.restoreSellable =>
        '$operationsEndpoint/restore-sellable',
      StockOperationType.writeOffUnsellable =>
        '$operationsEndpoint/write-off-unsellable',
      StockOperationType.stockAdjustment => throw ArgumentError.value(
        operationType,
        'operationType',
        'Use submitStockAdjustment for stock_adjustment.',
      ),
    };

    final trimmedRef = externalReference?.trim();
    final json = await _apiClient.post(
      endpoint,
      data: <String, dynamic>{
        'idempotency_key': idempotencyKey,
        'product_id': productId,
        'input_quantity': inputQuantity,
        'input_unit': inputUnit.apiValue,
        if (inputUnit == StockInputUnit.box && expectedPiecesPerBox != null)
          'expected_pieces_per_box': expectedPiecesPerBox,
        'reason': reason.trim(),
        'external_reference': trimmedRef != null && trimmedRef.isNotEmpty
            ? trimmedRef
            : null,
        if (correctionOfOperationId != null)
          'correction_of_operation_id': correctionOfOperationId,
      },
    );
    return StockOperationSubmitResult.fromJson(json);
  }

  @override
  Future<StockOperationSubmitResult> submitStockAdjustment({
    required String idempotencyKey,
    required int productId,
    required StockBucket stockBucket,
    required int countedPhysicalQty,
    required int expectedVersion,
    required int expectedSystemBalance,
    required String reason,
    String? externalReference,
    int? correctionOfOperationId,
  }) async {
    final trimmedRef = externalReference?.trim();
    final json = await _apiClient.post(
      '$operationsEndpoint/adjust',
      data: <String, dynamic>{
        'idempotency_key': idempotencyKey,
        'product_id': productId,
        'stock_bucket': stockBucket.apiValue,
        'counted_physical_qty': countedPhysicalQty,
        'expected_version': expectedVersion,
        'expected_system_balance': expectedSystemBalance,
        'reason': reason.trim(),
        'external_reference': trimmedRef != null && trimmedRef.isNotEmpty
            ? trimmedRef
            : null,
        if (correctionOfOperationId != null)
          'correction_of_operation_id': correctionOfOperationId,
      },
    );
    return StockOperationSubmitResult.fromJson(json);
  }

  @override
  Future<StockOperationPageResult> fetchStockOperations({
    int page = 1,
    int perPage = 25,
    int? productId,
    StockOperationType? operationType,
    StockBucket? stockBucket,
    String? dateFrom,
    String? dateTo,
  }) async {
    final json = await _apiClient.get(
      operationsEndpoint,
      queryParameters: <String, dynamic>{
        'page': page,
        'per_page': perPage,
        if (productId != null) 'product_id': productId,
        if (operationType != null) 'operation_type': operationType.apiValue,
        if (stockBucket != null) 'stock_bucket': stockBucket.apiValue,
        if (dateFrom != null && dateFrom.trim().isNotEmpty)
          'date_from': dateFrom.trim(),
        if (dateTo != null && dateTo.trim().isNotEmpty)
          'date_to': dateTo.trim(),
      },
    );
    return StockOperationPageResult.fromJson(json);
  }

  @override
  Future<StockOperation> fetchStockOperationDetail(int id) async {
    final json = await _apiClient.get('$operationsEndpoint/$id');
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons detail operasi stok tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" detail operasi stok tidak valid.',
      );
    }
    return StockOperation.fromJson(data['operation'] ?? data);
  }

  @override
  Future<InventoryProduct> updateProductCost({
    required int productId,
    required int version,
    required String latestCostPiece,
    required String reason,
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  }) async {
    final json = await _apiClient.patch(
      '/admin/products/$productId/cost',
      data: <String, dynamic>{
        'version': version,
        'latest_cost_piece': latestCostPiece,
        'reason': reason.trim(),
        'acknowledge_zero_cost': acknowledgeZeroCost,
        'acknowledge_below_cost': acknowledgeBelowCost,
      },
    );
    return _extractProduct(json);
  }

  @override
  Future<CostHistoryPageResult> fetchCostHistory({
    required int productId,
    int page = 1,
    int perPage = 25,
  }) async {
    final json = await _apiClient.get(
      '/admin/products/$productId/cost-history',
      queryParameters: <String, dynamic>{'page': page, 'per_page': perPage},
    );
    return CostHistoryPageResult.fromJson(json);
  }

  InventoryProduct _extractProduct(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons produk persediaan tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" produk persediaan tidak valid.',
      );
    }
    return InventoryProduct.fromJson(data['product'] ?? data);
  }
}

final inventoryRepositoryProvider = Provider<InventoryRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiInventoryRepository(apiClient: apiClient);
});
