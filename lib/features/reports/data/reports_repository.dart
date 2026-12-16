import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../../returns/domain/sales_return.dart';
import '../../sales/domain/sale.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../domain/report_models.dart';

final reportsRepositoryProvider = Provider<ReportsRepository>((ref) {
  return DioReportsRepository(apiClient: ref.watch(apiClientProvider));
});

abstract class ReportsRepository {
  Future<ReportSummaryData> fetchSummary({
    String? dateFrom,
    String? dateTo,
    int? salesId,
  });

  Future<List<ReportTrendPoint>> fetchTrends({
    String? dateFrom,
    String? dateTo,
    required ReportGrouping grouping,
    int? salesId,
  });

  Future<List<ReportSalesBreakdownRow>> fetchBySales({
    String? dateFrom,
    String? dateTo,
    int? salesId,
  });

  Future<ReportProductPageResult> fetchByProduct({
    String? dateFrom,
    String? dateTo,
    int? salesId,
    int page = 1,
    int perPage = 25,
    String sortBy = 'net_sales',
    String sortDir = 'desc',
  });

  Future<SalePageResult> fetchSalesDetail({
    String? dateFrom,
    String? dateTo,
    int? salesId,
    int page = 1,
    int perPage = 25,
    String sortBy = 'finalized_at',
    String sortDir = 'desc',
  });

  Future<ReturnPageResult> fetchReturnsDetail({
    String? dateFrom,
    String? dateTo,
    int? salesId,
    int page = 1,
    int perPage = 25,
    String sortBy = 'posted_at',
    String sortDir = 'desc',
  });
}

class DioReportsRepository implements ReportsRepository {
  DioReportsRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  final ApiClient _apiClient;

  Map<String, dynamic> _baseQuery({
    String? dateFrom,
    String? dateTo,
    int? salesId,
  }) {
    return <String, dynamic>{
      if (dateFrom != null && dateFrom.trim().isNotEmpty)
        'date_from': dateFrom.trim(),
      if (dateTo != null && dateTo.trim().isNotEmpty) 'date_to': dateTo.trim(),
      if (salesId != null) 'sales_id': salesId,
    };
  }

  @override
  Future<ReportSummaryData> fetchSummary({
    String? dateFrom,
    String? dateTo,
    int? salesId,
  }) async {
    final envelope = await _apiClient.get(
      '/admin/reports/summary',
      queryParameters: _baseQuery(
        dateFrom: dateFrom,
        dateTo: dateTo,
        salesId: salesId,
      ),
    );
    return ReportSummaryData.fromJson(_extractDataMap(envelope));
  }

  @override
  Future<List<ReportTrendPoint>> fetchTrends({
    String? dateFrom,
    String? dateTo,
    required ReportGrouping grouping,
    int? salesId,
  }) async {
    final query = _baseQuery(
      dateFrom: dateFrom,
      dateTo: dateTo,
      salesId: salesId,
    )..['grouping'] = grouping.apiValue;

    final envelope = await _apiClient.get(
      '/admin/reports/trends',
      queryParameters: query,
    );
    final data = _extractDataMap(envelope);
    final rawItems = data['items'] ?? data['trends'] ?? data['points'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Struktur data tren laporan tidak sesuai kontrak.',
      );
    }
    return rawItems.map(ReportTrendPoint.fromJson).toList(growable: false);
  }

  @override
  Future<List<ReportSalesBreakdownRow>> fetchBySales({
    String? dateFrom,
    String? dateTo,
    int? salesId,
  }) async {
    final envelope = await _apiClient.get(
      '/admin/reports/by-sales',
      queryParameters: _baseQuery(
        dateFrom: dateFrom,
        dateTo: dateTo,
        salesId: salesId,
      ),
    );
    final data = _extractDataMap(envelope);
    final rawItems = data['items'] ?? data['sales'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Struktur data rekap sales tidak sesuai kontrak.',
      );
    }
    return rawItems
        .map(ReportSalesBreakdownRow.fromJson)
        .toList(growable: false);
  }

  @override
  Future<ReportProductPageResult> fetchByProduct({
    String? dateFrom,
    String? dateTo,
    int? salesId,
    int page = 1,
    int perPage = 25,
    String sortBy = 'net_sales',
    String sortDir = 'desc',
  }) async {
    final query =
        _baseQuery(dateFrom: dateFrom, dateTo: dateTo, salesId: salesId)
          ..['page'] = page
          ..['per_page'] = perPage
          ..['sort_by'] = sortBy
          ..['sort_dir'] = sortDir;

    final envelope = await _apiClient.get(
      '/admin/reports/by-product',
      queryParameters: query,
    );
    final data = _extractDataMap(envelope);
    final rawItems = data['items'];
    final rawPagination = data['pagination'];
    if (rawItems is! List || rawPagination is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Struktur pagination rekap produk tidak sesuai kontrak.',
      );
    }
    return ReportProductPageResult(
      items: rawItems
          .map(ReportProductBreakdownRow.fromJson)
          .toList(growable: false),
      pagination: PaginationMeta.fromJson(rawPagination),
    );
  }

  @override
  Future<SalePageResult> fetchSalesDetail({
    String? dateFrom,
    String? dateTo,
    int? salesId,
    int page = 1,
    int perPage = 25,
    String sortBy = 'finalized_at',
    String sortDir = 'desc',
  }) async {
    final query =
        _baseQuery(dateFrom: dateFrom, dateTo: dateTo, salesId: salesId)
          ..['page'] = page
          ..['per_page'] = perPage
          ..['sort_by'] = sortBy
          ..['sort_dir'] = sortDir;

    final envelope = await _apiClient.get(
      '/admin/reports/sales',
      queryParameters: query,
    );
    final data = _extractDataMap(envelope);
    final rawItems = data['items'];
    final rawPagination = data['pagination'];
    if (rawItems is! List || rawPagination is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Struktur pagination detail penjualan tidak sesuai kontrak.',
      );
    }
    return SalePageResult(
      items: rawItems.map(Sale.fromJson).toList(growable: false),
      pagination: PaginationMeta.fromJson(rawPagination),
    );
  }

  @override
  Future<ReturnPageResult> fetchReturnsDetail({
    String? dateFrom,
    String? dateTo,
    int? salesId,
    int page = 1,
    int perPage = 25,
    String sortBy = 'posted_at',
    String sortDir = 'desc',
  }) async {
    final query =
        _baseQuery(dateFrom: dateFrom, dateTo: dateTo, salesId: salesId)
          ..['page'] = page
          ..['per_page'] = perPage
          ..['sort_by'] = sortBy
          ..['sort_dir'] = sortDir;

    final envelope = await _apiClient.get(
      '/admin/reports/returns',
      queryParameters: query,
    );
    final data = _extractDataMap(envelope);
    final rawItems = data['items'];
    final rawPagination = data['pagination'];
    if (rawItems is! List || rawPagination is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Struktur pagination detail retur tidak sesuai kontrak.',
      );
    }
    return ReturnPageResult(
      items: rawItems
          .map(
            (item) => SalesReturn.fromJson(item, includeAdminCostFields: true),
          )
          .toList(growable: false),
      pagination: PaginationMeta.fromJson(rawPagination),
    );
  }

  Map<String, dynamic> _extractDataMap(Map<String, dynamic> envelope) {
    final data = envelope['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Payload data laporan dari server tidak valid.',
      );
    }
    return data;
  }
}
