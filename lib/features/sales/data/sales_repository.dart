import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../domain/invoice.dart';
import '../domain/sale.dart';

abstract interface class SalesRepository {
  Future<FinalizePreview> previewFinalize({
    required int orderId,
    List<FinalizeDiscountInput> discounts = const <FinalizeDiscountInput>[],
  });

  Future<FinalizeSaleResult> submitFinalize({
    required int orderId,
    required String idempotencyKey,
    required int expectedVersion,
    required String previewFingerprint,
    List<FinalizeDiscountInput> discounts = const <FinalizeDiscountInput>[],
    bool acknowledgeBelowCost = false,
    required String transferAmount,
    required String cashTendered,
    String? transferReference,
    String? notes,
  });

  Future<SalePageResult> fetchSales({
    int page = 1,
    int perPage = 25,
    String? search,
  });

  Future<Sale> fetchSaleDetail(int saleId);

  Future<InvoiceData> fetchSaleInvoice(int saleId);

  Future<InvoiceData> fetchOrderInvoice(int orderId);

  Future<void> recordInvoiceEvent({
    required int saleId,
    required String action,
    String? channel,
  });
}

class ApiSalesRepository implements SalesRepository {
  const ApiSalesRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String salesEndpoint = '/sales';
  static const String adminOrdersEndpoint = '/admin/orders';

  final ApiClient _apiClient;

  @override
  Future<FinalizePreview> previewFinalize({
    required int orderId,
    List<FinalizeDiscountInput> discounts = const <FinalizeDiscountInput>[],
  }) async {
    final json = await _apiClient.post(
      '$adminOrdersEndpoint/$orderId/finalize-preview',
      data: <String, dynamic>{
        'discounts': discounts.map((d) => d.toJson()).toList(),
      },
    );
    return FinalizePreview.fromEnvelope(json);
  }

  @override
  Future<FinalizeSaleResult> submitFinalize({
    required int orderId,
    required String idempotencyKey,
    required int expectedVersion,
    required String previewFingerprint,
    List<FinalizeDiscountInput> discounts = const <FinalizeDiscountInput>[],
    bool acknowledgeBelowCost = false,
    required String transferAmount,
    required String cashTendered,
    String? transferReference,
    String? notes,
  }) async {
    final trimmedRef = transferReference?.trim();
    final trimmedNotes = notes?.trim();
    final json = await _apiClient.post(
      '$adminOrdersEndpoint/$orderId/finalize',
      data: <String, dynamic>{
        'idempotency_key': idempotencyKey,
        'expected_version': expectedVersion,
        'preview_fingerprint': previewFingerprint,
        'discounts': discounts.map((d) => d.toJson()).toList(),
        'acknowledge_below_cost': acknowledgeBelowCost,
        'payment': <String, dynamic>{
          'transfer_amount': transferAmount,
          'cash_tendered': cashTendered,
          if (trimmedRef != null && trimmedRef.isNotEmpty)
            'transfer_reference': trimmedRef,
        },
        if (trimmedNotes != null && trimmedNotes.isNotEmpty)
          'notes': trimmedNotes,
      },
    );
    return FinalizeSaleResult.fromJson(json);
  }

  @override
  Future<SalePageResult> fetchSales({
    int page = 1,
    int perPage = 25,
    String? search,
  }) async {
    final json = await _apiClient.get(
      salesEndpoint,
      queryParameters: <String, dynamic>{
        'page': page,
        'per_page': perPage,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return SalePageResult.fromJson(json);
  }

  @override
  Future<Sale> fetchSaleDetail(int saleId) async {
    final json = await _apiClient.get('$salesEndpoint/$saleId');
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons detail penjualan tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" detail penjualan tidak valid.',
      );
    }
    return Sale.fromJson(data['sale'] ?? data);
  }

  @override
  Future<InvoiceData> fetchSaleInvoice(int saleId) async {
    final json = await _apiClient.get('/admin/sales/$saleId/invoice');
    return InvoiceData.fromEnvelope(json);
  }

  @override
  Future<InvoiceData> fetchOrderInvoice(int orderId) async {
    final json = await _apiClient.get('/admin/orders/$orderId/invoice');
    return InvoiceData.fromEnvelope(json);
  }

  @override
  Future<void> recordInvoiceEvent({
    required int saleId,
    required String action,
    String? channel,
  }) async {
    await _apiClient.post(
      '/admin/sales/$saleId/invoice-events',
      data: <String, dynamic>{
        'action': action,
        if (channel != null) 'channel': channel,
      },
    );
  }
}

final salesRepositoryProvider = Provider<SalesRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiSalesRepository(apiClient: apiClient);
});
