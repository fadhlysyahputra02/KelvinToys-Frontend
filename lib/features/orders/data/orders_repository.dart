import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../../inventory/domain/stock_receipt.dart';
import '../domain/order.dart';

abstract interface class OrdersRepository {
  Future<OrderPageResult> fetchOrders({
    int page = 1,
    int perPage = 25,
    OrderStatus? status,
    int? ownerId,
    int? customerId,
    String? search,
    String? dateFrom,
    String? dateTo,
  });

  Future<Order> fetchOrderDetail(int id);

  Future<OrderMutationResult> createDraft({
    required String idempotencyKey,
    int? customerId,
    String? customerName,
    String? notes,
    List<OrderItemInput> items = const <OrderItemInput>[],
  });

  Future<HoldLineResult> putHoldLine({
    required int orderId,
    required String idempotencyKey,
    required int version,
    required int productId,
    required int inputQuantity,
    required StockInputUnit inputUnit,
    int? expectedPiecesPerBox,
    String? expectedUnitPrice,
  });

  Future<HoldHeartbeatResult> sendHoldHeartbeat(int orderId);

  Future<OrderMutationResult> reacquireHolds({
    required int orderId,
    required String idempotencyKey,
    required int version,
  });

  Future<void> releaseHolds({required int orderId, required int holdRevision});

  Future<OrderMutationResult> updateDraft({
    required int orderId,
    required int version,
    int? customerId,
    String? customerName,
    String? notes,
    required List<OrderItemInput> items,
  });

  Future<OrderMutationResult> confirmOrder({
    required int orderId,
    required String idempotencyKey,
    required int version,
  });

  Future<OrderMutationResult> adminReviseOrder({
    required int orderId,
    required String idempotencyKey,
    required int version,
    required String reason,
    int? customerId,
    String? customerName,
    String? notes,
    required List<OrderItemInput> items,
  });

  Future<OrderMutationResult> adminCancelOrder({
    required int orderId,
    required String idempotencyKey,
    required int version,
    required String reason,
  });

  /// Menghapus permanen draft pesanan.
  ///
  /// Sales pemilik memakai `DELETE /orders/{id}`; admin utama memakai
  /// `DELETE /admin/orders/{id}` ([asAdmin] true). Backend yang
  /// menegakkan kepemilikan/toko dan status draft; hold stok draft
  /// dilepas oleh backend.
  Future<void> deleteDraftOrder({required int orderId, required bool asAdmin});

  Future<ProductBookingsSummary> fetchProductBookings(int productId);
}

class ApiOrdersRepository implements OrdersRepository {
  const ApiOrdersRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String ordersEndpoint = '/orders';
  static const String adminOrdersEndpoint = '/admin/orders';

  final ApiClient _apiClient;

  @override
  Future<OrderPageResult> fetchOrders({
    int page = 1,
    int perPage = 25,
    OrderStatus? status,
    int? ownerId,
    int? customerId,
    String? search,
    String? dateFrom,
    String? dateTo,
  }) async {
    final json = await _apiClient.get(
      ordersEndpoint,
      queryParameters: <String, dynamic>{
        'page': page,
        'per_page': perPage,
        if (status != null) 'status': status.apiValue,
        if (ownerId != null) 'owner_id': ownerId,
        if (customerId != null) 'customer_id': customerId,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (dateFrom != null && dateFrom.trim().isNotEmpty)
          'date_from': dateFrom.trim(),
        if (dateTo != null && dateTo.trim().isNotEmpty)
          'date_to': dateTo.trim(),
      },
    );
    return OrderPageResult.fromJson(json);
  }

  @override
  Future<Order> fetchOrderDetail(int id) async {
    final json = await _apiClient.get('$ordersEndpoint/$id');
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons detail pesanan tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" detail pesanan tidak valid.',
      );
    }
    return Order.fromJson(data['order'] ?? data);
  }

  @override
  Future<OrderMutationResult> createDraft({
    required String idempotencyKey,
    int? customerId,
    String? customerName,
    String? notes,
    List<OrderItemInput> items = const <OrderItemInput>[],
  }) async {
    final trimmedName = customerName?.trim();
    final trimmedNotes = notes?.trim();
    final json = await _apiClient.post(
      ordersEndpoint,
      data: <String, dynamic>{
        'idempotency_key': idempotencyKey,
        'customer_id': customerId,
        'customer_name':
            customerId == null && trimmedName != null && trimmedName.isNotEmpty
            ? trimmedName
            : null,
        'notes': trimmedNotes != null && trimmedNotes.isNotEmpty
            ? trimmedNotes
            : null,
        'items': items.map((i) => i.toDraftJson()).toList(),
      },
    );
    return OrderMutationResult.fromJson(json);
  }

  @override
  Future<HoldLineResult> putHoldLine({
    required int orderId,
    required String idempotencyKey,
    required int version,
    required int productId,
    required int inputQuantity,
    required StockInputUnit inputUnit,
    int? expectedPiecesPerBox,
    String? expectedUnitPrice,
  }) async {
    final json = await _apiClient.put(
      '$ordersEndpoint/$orderId/hold-line',
      data: <String, dynamic>{
        'idempotency_key': idempotencyKey,
        'version': version,
        'product_id': productId,
        'input_quantity': inputQuantity,
        'input_unit': inputUnit.apiValue,
        if (expectedPiecesPerBox != null)
          'expected_pieces_per_box': expectedPiecesPerBox,
        if (expectedUnitPrice != null) 'expected_unit_price': expectedUnitPrice,
      },
    );
    return HoldLineResult.fromJson(json);
  }

  @override
  Future<HoldHeartbeatResult> sendHoldHeartbeat(int orderId) async {
    final json = await _apiClient.post(
      '$ordersEndpoint/$orderId/hold/heartbeat',
      data: const <String, dynamic>{},
    );
    return HoldHeartbeatResult.fromJson(json);
  }

  @override
  Future<OrderMutationResult> reacquireHolds({
    required int orderId,
    required String idempotencyKey,
    required int version,
  }) async {
    final json = await _apiClient.post(
      '$ordersEndpoint/$orderId/hold/reacquire',
      data: <String, dynamic>{
        'idempotency_key': idempotencyKey,
        'version': version,
      },
    );
    return OrderMutationResult.fromJson(json);
  }

  @override
  Future<void> releaseHolds({
    required int orderId,
    required int holdRevision,
  }) async {
    await _apiClient.post(
      '$ordersEndpoint/$orderId/hold/release',
      data: <String, dynamic>{'hold_revision': holdRevision},
    );
  }

  @override
  Future<OrderMutationResult> updateDraft({
    required int orderId,
    required int version,
    int? customerId,
    String? customerName,
    String? notes,
    required List<OrderItemInput> items,
  }) async {
    final trimmedName = customerName?.trim();
    final trimmedNotes = notes?.trim();
    final json = await _apiClient.patch(
      '$ordersEndpoint/$orderId',
      data: <String, dynamic>{
        'version': version,
        'customer_id': customerId,
        'customer_name':
            customerId == null && trimmedName != null && trimmedName.isNotEmpty
            ? trimmedName
            : null,
        'notes': trimmedNotes != null && trimmedNotes.isNotEmpty
            ? trimmedNotes
            : null,
        'items': items.map((i) => i.toDraftJson()).toList(),
      },
    );
    return OrderMutationResult.fromJson(json);
  }

  @override
  Future<OrderMutationResult> confirmOrder({
    required int orderId,
    required String idempotencyKey,
    required int version,
  }) async {
    final json = await _apiClient.post(
      '$ordersEndpoint/$orderId/confirm',
      data: <String, dynamic>{
        'idempotency_key': idempotencyKey,
        'version': version,
      },
    );
    return OrderMutationResult.fromJson(json);
  }

  @override
  Future<OrderMutationResult> adminReviseOrder({
    required int orderId,
    required String idempotencyKey,
    required int version,
    required String reason,
    int? customerId,
    String? customerName,
    String? notes,
    required List<OrderItemInput> items,
  }) async {
    final trimmedName = customerName?.trim();
    final trimmedNotes = notes?.trim();
    final json = await _apiClient.patch(
      '$adminOrdersEndpoint/$orderId',
      data: <String, dynamic>{
        'idempotency_key': idempotencyKey,
        'version': version,
        'reason': reason.trim(),
        if (customerId != null || trimmedName != null) ...<String, dynamic>{
          'customer_id': customerId,
          'customer_name':
              customerId == null &&
                  trimmedName != null &&
                  trimmedName.isNotEmpty
              ? trimmedName
              : null,
        },
        if (notes != null)
          'notes': trimmedNotes != null && trimmedNotes.isNotEmpty
              ? trimmedNotes
              : null,
        'items': items.map((i) => i.toAdminReviseJson()).toList(),
      },
    );
    return OrderMutationResult.fromJson(json);
  }

  @override
  Future<OrderMutationResult> adminCancelOrder({
    required int orderId,
    required String idempotencyKey,
    required int version,
    required String reason,
  }) async {
    final json = await _apiClient.post(
      '$adminOrdersEndpoint/$orderId/cancel',
      data: <String, dynamic>{
        'idempotency_key': idempotencyKey,
        'version': version,
        'reason': reason.trim(),
      },
    );
    return OrderMutationResult.fromJson(json);
  }

  @override
  Future<void> deleteDraftOrder({
    required int orderId,
    required bool asAdmin,
  }) async {
    final endpoint = asAdmin ? adminOrdersEndpoint : ordersEndpoint;
    final json = await _apiClient.delete('$endpoint/$orderId');
    // Backend boleh menjawab 200/204: body kosong diterima, tetapi body
    // JSON yang menyatakan gagal tidak boleh dianggap berhasil.
    if (json is Map<String, dynamic> && json['success'] == false) {
      final message = json['message'];
      throw InvalidResponseFormatFailure(
        message: message is String && message.trim().isNotEmpty
            ? message.trim()
            : 'Draft pesanan gagal dihapus.',
      );
    }
  }

  @override
  Future<ProductBookingsSummary> fetchProductBookings(int productId) async {
    final json = await _apiClient.get('/products/$productId/bookings');
    return ProductBookingsSummary.fromJson(json);
  }
}

final ordersRepositoryProvider = Provider<OrdersRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiOrdersRepository(apiClient: apiClient);
});
