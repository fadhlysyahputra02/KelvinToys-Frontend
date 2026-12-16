import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../domain/sales_return.dart';

final returnsRepositoryProvider = Provider<ReturnsRepository>((ref) {
  return DioReturnsRepository(apiClient: ref.watch(apiClientProvider));
});

abstract class ReturnsRepository {
  Future<ReturnableSaleSummary> fetchSaleReturnable(int saleId);

  Future<ReturnPreview> previewReturn({
    required int saleId,
    required List<Map<String, dynamic>> items,
  });

  Future<SalesReturn> createReturn({
    required int saleId,
    required String idempotencyKey,
    required String previewFingerprint,
    required String reason,
    String? notes,
    required List<Map<String, dynamic>> items,
  });

  Future<ReturnPageResult> fetchReturns({
    int page = 1,
    int perPage = 25,
    int? saleId,
    ReturnInspectionStatus? inspectionStatus,
    ReturnRefundStatus? refundStatus,
    String? search,
    required bool includeAdminCostFields,
  });

  Future<SalesReturn> fetchReturnDetail(
    int returnId, {
    required bool includeAdminCostFields,
  });

  Future<SalesReturn> settleRefund({
    required int returnId,
    required String idempotencyKey,
    required int expectedVersion,
    required String cashAmount,
    required String transferAmount,
    String? transferReference,
    String? notes,
  });

  Future<SalesReturn> inspectReturn({
    required int returnId,
    required String idempotencyKey,
    required int expectedVersion,
    String? notes,
    required List<Map<String, dynamic>> items,
  });

  Future<ReturnReceiptData> fetchReturnReceipt(int returnId);
}

class DioReturnsRepository implements ReturnsRepository {
  DioReturnsRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<ReturnableSaleSummary> fetchSaleReturnable(int saleId) async {
    final envelope = await _apiClient.get('/admin/sales/$saleId/returnable');
    final data = _extractDataMap(envelope);
    final rawSale = data['sale'] ?? data['returnable'];
    if (rawSale is Map<String, dynamic>) {
      final merged = Map<String, dynamic>.from(rawSale);
      merged['items'] ??=
          merged['lines'] ??
          merged['returnable_items'] ??
          merged['sale_items'] ??
          data['items'] ??
          data['lines'] ??
          data['returnable_items'] ??
          data['sale_items'];
      return ReturnableSaleSummary.fromJson(merged);
    }
    final normalized = Map<String, dynamic>.from(data);
    normalized['items'] ??=
        normalized['lines'] ??
        normalized['returnable_items'] ??
        normalized['sale_items'];
    return ReturnableSaleSummary.fromJson(normalized);
  }

  @override
  Future<ReturnPreview> previewReturn({
    required int saleId,
    required List<Map<String, dynamic>> items,
  }) async {
    final envelope = await _apiClient.post(
      '/admin/sales/$saleId/returns/preview',
      data: <String, dynamic>{'items': items},
    );
    final data = _extractDataMap(envelope);
    return ReturnPreview.fromJson(data['preview'] ?? data);
  }

  @override
  Future<SalesReturn> createReturn({
    required int saleId,
    required String idempotencyKey,
    required String previewFingerprint,
    required String reason,
    String? notes,
    required List<Map<String, dynamic>> items,
  }) async {
    final payload = <String, dynamic>{
      'idempotency_key': idempotencyKey,
      'preview_fingerprint': previewFingerprint,
      'reason': reason,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      'items': items,
    };
    final envelope = await _apiClient.post(
      '/admin/sales/$saleId/returns',
      data: payload,
    );
    final data = _extractDataMap(envelope);
    return SalesReturn.fromJson(
      _unwrapReturnPayload(data),
      includeAdminCostFields: true,
    );
  }

  @override
  Future<ReturnPageResult> fetchReturns({
    int page = 1,
    int perPage = 25,
    int? saleId,
    ReturnInspectionStatus? inspectionStatus,
    ReturnRefundStatus? refundStatus,
    String? search,
    required bool includeAdminCostFields,
  }) async {
    final query = <String, dynamic>{'page': page, 'per_page': perPage};
    if (saleId != null) query['sale_id'] = saleId;
    if (inspectionStatus != null) {
      query['inspection_status'] = inspectionStatus.apiValue;
    }
    if (refundStatus != null) {
      query['refund_status'] = refundStatus.apiValue;
    }
    final trimmedSearch = search?.trim() ?? '';
    if (trimmedSearch.isNotEmpty) {
      query['search'] = trimmedSearch;
    }

    final envelope = await _apiClient.get('/returns', queryParameters: query);
    final data = _extractDataMap(envelope);
    final rawItems = data['items'];
    final rawPagination = data['pagination'];
    if (rawItems is! List || rawPagination is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Struktur pagination daftar retur tidak sesuai.',
      );
    }

    final items = rawItems
        .map(
          (item) => SalesReturn.fromJson(
            item,
            includeAdminCostFields: includeAdminCostFields,
          ),
        )
        .toList(growable: false);

    return ReturnPageResult(
      items: items,
      pagination: PaginationMeta.fromJson(rawPagination),
    );
  }

  @override
  Future<SalesReturn> fetchReturnDetail(
    int returnId, {
    required bool includeAdminCostFields,
  }) async {
    final envelope = await _apiClient.get('/returns/$returnId');
    final data = _extractDataMap(envelope);
    return SalesReturn.fromJson(
      _unwrapReturnPayload(data),
      includeAdminCostFields: includeAdminCostFields,
    );
  }

  @override
  Future<SalesReturn> settleRefund({
    required int returnId,
    required String idempotencyKey,
    required int expectedVersion,
    required String cashAmount,
    required String transferAmount,
    String? transferReference,
    String? notes,
  }) async {
    final payload = <String, dynamic>{
      'idempotency_key': idempotencyKey,
      'expected_version': expectedVersion,
      'cash_amount': cashAmount,
      'transfer_amount': transferAmount,
      if (transferReference != null && transferReference.trim().isNotEmpty)
        'transfer_reference': transferReference.trim(),
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    };
    final envelope = await _apiClient.post(
      '/admin/returns/$returnId/refund',
      data: payload,
    );
    final data = _extractDataMap(envelope);
    return SalesReturn.fromJson(
      _unwrapReturnPayload(data),
      includeAdminCostFields: true,
    );
  }

  @override
  Future<SalesReturn> inspectReturn({
    required int returnId,
    required String idempotencyKey,
    required int expectedVersion,
    String? notes,
    required List<Map<String, dynamic>> items,
  }) async {
    final payload = <String, dynamic>{
      'idempotency_key': idempotencyKey,
      'expected_version': expectedVersion,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      'items': items,
    };
    final envelope = await _apiClient.post(
      '/admin/returns/$returnId/inspect',
      data: payload,
    );
    final data = _extractDataMap(envelope);
    return SalesReturn.fromJson(
      _unwrapReturnPayload(data),
      includeAdminCostFields: true,
    );
  }

  @override
  Future<ReturnReceiptData> fetchReturnReceipt(int returnId) async {
    final envelope = await _apiClient.get('/admin/returns/$returnId/receipt');
    final data = _extractDataMap(envelope);
    return ReturnReceiptData.fromJson(data['receipt'] ?? data);
  }

  Map<String, dynamic> _unwrapReturnPayload(Map<String, dynamic> data) {
    final inner = data['return'] ?? data['sales_return'];
    if (inner is Map<String, dynamic>) {
      final merged = Map<String, dynamic>.from(inner);
      if (merged['items'] == null && data['items'] is List) {
        merged['items'] = data['items'];
      }
      return merged;
    }
    return data;
  }

  Map<String, dynamic> _extractDataMap(Map<String, dynamic> envelope) {
    final data = envelope['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Payload data retur dari server tidak valid.',
      );
    }
    return data;
  }
}
