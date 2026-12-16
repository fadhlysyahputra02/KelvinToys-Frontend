import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../sales_management/domain/sales_page_result.dart';

enum ReportGrouping {
  day,
  month;

  String get apiValue => switch (this) {
    ReportGrouping.day => 'day',
    ReportGrouping.month => 'month',
  };

  String get displayLabel => switch (this) {
    ReportGrouping.day => 'Harian',
    ReportGrouping.month => 'Bulanan',
  };
}

class ReportMetadata {
  const ReportMetadata({
    required this.dateFrom,
    required this.dateTo,
    required this.businessTimezone,
    this.generatedAt,
    this.generatedAtBusinessDate,
    this.maxRangeDays,
  });

  final String dateFrom;
  final String dateTo;
  final String businessTimezone;
  final DateTime? generatedAt;
  final String? generatedAtBusinessDate;
  final int? maxRangeDays;

  factory ReportMetadata.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Metadata laporan tidak valid.',
      );
    }
    final rawGenerated = _asString(
      json['generated_at'] ?? json['as_of'] ?? json['fetched_at'],
    );
    String? businessDate;
    if (rawGenerated != null && rawGenerated.length >= 10) {
      final candidate = rawGenerated.substring(0, 10);
      if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(candidate)) {
        businessDate = candidate;
      }
    }
    return ReportMetadata(
      dateFrom: _asString(json['date_from']) ?? '-',
      dateTo: _asString(json['date_to']) ?? '-',
      businessTimezone:
          _asString(json['business_timezone'] ?? json['timezone']) ??
          'Asia/Jakarta',
      generatedAt: _parseDateTime(rawGenerated),
      generatedAtBusinessDate: businessDate,
      maxRangeDays: _asInt(json['max_range_days']),
    );
  }
}

class ReportProfitSummary {
  const ReportProfitSummary({
    required this.grossSalesBeforeDiscount,
    required this.salesDiscount,
    required this.salesAfterDiscount,
    required this.postedReturnValue,
    required this.netSales,
    required this.salesCogs,
    required this.returnCogsReversal,
    required this.netCogs,
    required this.grossProfit,
    this.grossMarginPercent,
    this.salesCount,
    this.returnCount,
    this.pcsSold,
    this.pcsReturned,
  });

  final String grossSalesBeforeDiscount;
  final String salesDiscount;
  final String salesAfterDiscount;
  final String postedReturnValue;
  final String netSales;
  final String salesCogs;
  final String returnCogsReversal;
  final String netCogs;
  final String grossProfit;
  final String? grossMarginPercent;
  final int? salesCount;
  final int? returnCount;
  final int? pcsSold;
  final int? pcsReturned;

  int? get netPcs => (pcsSold != null && pcsReturned != null)
      ? (pcsSold! - pcsReturned!)
      : null;

  bool get hasMissingCounts =>
      salesCount == null ||
      returnCount == null ||
      pcsSold == null ||
      pcsReturned == null;

  String get formattedMargin =>
      DecimalPrice.formatPercentId(grossMarginPercent);

  factory ReportProfitSummary.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Ringkasan laba kotor laporan tidak valid.',
      );
    }
    final grossBefore = DecimalPrice.parseSignedBackendDecimal(
      json['gross_sales_before_discount'] ?? json['gross_sales'],
    );
    final discount = DecimalPrice.parseSignedBackendDecimal(
      json['sales_discount'] ?? json['discount_total'],
    );
    final afterDiscount = DecimalPrice.parseSignedBackendDecimal(
      json['sales_after_discount'],
    );
    final returnVal = DecimalPrice.parseSignedBackendDecimal(
      json['posted_return_value'] ?? json['return_value'],
    );
    final netSales = DecimalPrice.parseSignedBackendDecimal(json['net_sales']);
    final netCogs = DecimalPrice.parseSignedBackendDecimal(json['net_cogs']);
    final grossProfit = DecimalPrice.parseSignedBackendDecimal(
      json['gross_profit'],
    );

    if (netSales == null || netCogs == null || grossProfit == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field ringkasan laba kotor tidak lengkap.',
      );
    }

    final rawMargin = json['gross_margin_percent'];
    final margin = _parseRawPercentString(rawMargin);

    return ReportProfitSummary(
      grossSalesBeforeDiscount: grossBefore ?? '0.00',
      salesDiscount: discount ?? '0.00',
      salesAfterDiscount: afterDiscount ?? '0.00',
      postedReturnValue: returnVal ?? '0.00',
      netSales: netSales,
      salesCogs:
          DecimalPrice.parseSignedBackendDecimal(json['sales_cogs']) ?? '0.00',
      returnCogsReversal:
          DecimalPrice.parseSignedBackendDecimal(
            json['return_cogs_reversal'],
          ) ??
          '0.00',
      netCogs: netCogs,
      grossProfit: grossProfit,
      grossMarginPercent: margin,
      salesCount: _parseOptionalInt(json['sale_count']),
      returnCount: _parseOptionalInt(json['return_document_count']),
      pcsSold: _parseOptionalInt(json['pcs_sold']),
      pcsReturned: _parseOptionalInt(json['pcs_returned']),
    );
  }
}

class ReportPaymentRefundMovements {
  const ReportPaymentRefundMovements({
    required this.cashReceivedApplied,
    required this.transferReceived,
    required this.cashRefunded,
    required this.transferRefunded,
    required this.netCashMovement,
    required this.netTransferMovement,
  }) : _backendTotalNetMovement = null;

  final String cashReceivedApplied;
  final String transferReceived;
  final String cashRefunded;
  final String transferRefunded;
  final String netCashMovement;
  final String netTransferMovement;

  /// Sum of net cash movement and net transfer movement in exact `BigInt` decimal
  /// arithmetic (or backend-provided `total_net_movement` if present).
  String get totalNetMovement =>
      _backendTotalNetMovement ??
      DecimalPrice.sumSignedDecimals([netCashMovement, netTransferMovement]);

  final String? _backendTotalNetMovement;

  const ReportPaymentRefundMovements._internal({
    required this.cashReceivedApplied,
    required this.transferReceived,
    required this.cashRefunded,
    required this.transferRefunded,
    required this.netCashMovement,
    required this.netTransferMovement,
    String? backendTotalNetMovement,
  }) : _backendTotalNetMovement = backendTotalNetMovement;

  factory ReportPaymentRefundMovements.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data pergerakan pembayaran/pengembalian uang tidak valid.',
      );
    }
    return ReportPaymentRefundMovements._internal(
      cashReceivedApplied:
          DecimalPrice.parseSignedBackendDecimal(
            json['cash_received_applied'] ?? json['cash_received'],
          ) ??
          '0.00',
      transferReceived:
          DecimalPrice.parseSignedBackendDecimal(json['transfer_received']) ??
          '0.00',
      cashRefunded:
          DecimalPrice.parseSignedBackendDecimal(json['cash_refunded']) ??
          '0.00',
      transferRefunded:
          DecimalPrice.parseSignedBackendDecimal(json['transfer_refunded']) ??
          '0.00',
      netCashMovement:
          DecimalPrice.parseSignedBackendDecimal(json['net_cash_movement']) ??
          '0.00',
      netTransferMovement:
          DecimalPrice.parseSignedBackendDecimal(
            json['net_transfer_movement'],
          ) ??
          '0.00',
      backendTotalNetMovement: DecimalPrice.parseSignedBackendDecimal(
        json['total_net_movement'],
      ),
    );
  }
}

class ReportCurrentPendingRefunds {
  const ReportCurrentPendingRefunds({
    required this.label,
    this.asOf,
    required this.pendingReturnCount,
    required this.pendingRefundAmount,
  });

  final String label;
  final DateTime? asOf;
  final int pendingReturnCount;
  final String pendingRefundAmount;

  factory ReportCurrentPendingRefunds.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data pengembalian uang tertunda saat ini tidak valid.',
      );
    }
    return ReportCurrentPendingRefunds(
      label: _asString(json['label']) ?? 'Pengembalian uang tertunda saat ini',
      asOf: _parseDateTime(json['as_of']),
      pendingReturnCount: _asInt(json['pending_return_count']) ?? 0,
      pendingRefundAmount:
          DecimalPrice.parseSignedBackendDecimal(
            json['pending_refund_amount'],
          ) ??
          '0.00',
    );
  }
}

class ReportSummaryData {
  const ReportSummaryData({
    required this.metadata,
    required this.profitSummary,
    required this.movements,
    this.currentPendingRefunds,
  });

  final ReportMetadata metadata;
  final ReportProfitSummary profitSummary;
  final ReportPaymentRefundMovements movements;
  final ReportCurrentPendingRefunds? currentPendingRefunds;

  factory ReportSummaryData.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Payload ringkasan laporan tidak valid.',
      );
    }
    final metadata = json['metadata'] != null
        ? ReportMetadata.fromJson(json['metadata'])
        : ReportMetadata(
            dateFrom: _asString(json['date_from']) ?? '-',
            dateTo: _asString(json['date_to']) ?? '-',
            businessTimezone:
                _asString(json['business_timezone']) ?? 'Asia/Jakarta',
          );
    final profit = ReportProfitSummary.fromJson(json['profit_summary']);
    final movements = ReportPaymentRefundMovements.fromJson(
      json['payment_and_refund_movements'],
    );
    final pending = json['current_pending_refunds'] is Map<String, dynamic>
        ? ReportCurrentPendingRefunds.fromJson(json['current_pending_refunds'])
        : null;

    return ReportSummaryData(
      metadata: metadata,
      profitSummary: profit,
      movements: movements,
      currentPendingRefunds: pending,
    );
  }
}

class ReportTrendPoint {
  const ReportTrendPoint({
    required this.periodLabel,
    this.salesCount,
    this.returnCount,
    this.pcsSold,
    this.pcsReturned,
    required this.netSales,
    required this.netCogs,
    required this.grossProfit,
    this.grossMarginPercent,
    required this.netCashMovement,
    required this.netTransferMovement,
  });

  final String periodLabel;
  final int? salesCount;
  final int? returnCount;
  final int? pcsSold;
  final int? pcsReturned;
  final String netSales;
  final String netCogs;
  final String grossProfit;
  final String? grossMarginPercent;
  final String netCashMovement;
  final String netTransferMovement;

  String get formattedMargin =>
      DecimalPrice.formatPercentId(grossMarginPercent);

  factory ReportTrendPoint.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Baris tren laporan tidak valid.',
      );
    }
    return ReportTrendPoint(
      periodLabel:
          _asString(json['period_label'] ?? json['period'] ?? json['date']) ??
          '-',
      salesCount: _parseOptionalInt(json['sale_count']),
      returnCount: _parseOptionalInt(json['return_document_count']),
      pcsSold: _parseOptionalInt(json['pcs_sold']),
      pcsReturned: _parseOptionalInt(json['pcs_returned']),
      netSales:
          DecimalPrice.parseSignedBackendDecimal(json['net_sales']) ?? '0.00',
      netCogs:
          DecimalPrice.parseSignedBackendDecimal(json['net_cogs']) ?? '0.00',
      grossProfit:
          DecimalPrice.parseSignedBackendDecimal(json['gross_profit']) ??
          '0.00',
      grossMarginPercent: _parseRawPercentString(json['gross_margin_percent']),
      netCashMovement:
          DecimalPrice.parseSignedBackendDecimal(json['net_cash_movement']) ??
          '0.00',
      netTransferMovement:
          DecimalPrice.parseSignedBackendDecimal(
            json['net_transfer_movement'],
          ) ??
          '0.00',
    );
  }
}

class ReportSalesBreakdownRow {
  const ReportSalesBreakdownRow({
    required this.salesOwnerId,
    required this.salesName,
    required this.salesCount,
    required this.returnCount,
    required this.netSales,
    required this.netCogs,
    required this.grossProfit,
    this.grossMarginPercent,
  });

  final int salesOwnerId;
  final String salesName;
  final int salesCount;
  final int returnCount;
  final String netSales;
  final String netCogs;
  final String grossProfit;
  final String? grossMarginPercent;

  String get formattedMargin =>
      DecimalPrice.formatPercentId(grossMarginPercent);

  factory ReportSalesBreakdownRow.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Baris rekap sales tidak valid.',
      );
    }
    final rawMargin = json['gross_margin_percent'];
    return ReportSalesBreakdownRow(
      salesOwnerId: _asInt(json['sales_owner_id'] ?? json['sales_id']) ?? 0,
      salesName:
          _asString(
            json['sales_name'] ??
                json['sales_owner_name'] ??
                json['sales_owner_name_snapshot'],
          ) ??
          '-',
      salesCount: _asInt(json['sales_count']) ?? 0,
      returnCount: _asInt(json['return_count']) ?? 0,
      netSales:
          DecimalPrice.parseSignedBackendDecimal(json['net_sales']) ?? '0.00',
      netCogs:
          DecimalPrice.parseSignedBackendDecimal(json['net_cogs']) ?? '0.00',
      grossProfit:
          DecimalPrice.parseSignedBackendDecimal(json['gross_profit']) ??
          '0.00',
      grossMarginPercent: rawMargin == null
          ? null
          : DecimalPrice.parseSignedBackendDecimal(
              rawMargin is num ? rawMargin.toString() : rawMargin,
            ),
    );
  }
}

class ReportProductBreakdownRow {
  const ReportProductBreakdownRow({
    required this.productId,
    required this.itemCode,
    required this.productName,
    required this.pcsSold,
    required this.pcsReturned,
    required this.netPcs,
    required this.netSales,
    required this.netCogs,
    required this.grossProfit,
    this.grossMarginPercent,
  });

  final int productId;
  final String itemCode;
  final String productName;
  final int pcsSold;
  final int pcsReturned;
  final int netPcs;
  final String netSales;
  final String netCogs;
  final String grossProfit;
  final String? grossMarginPercent;

  String get formattedMargin =>
      DecimalPrice.formatPercentId(grossMarginPercent);

  factory ReportProductBreakdownRow.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Baris rekap produk tidak valid.',
      );
    }
    final productId = _asInt(json['product_id']);
    if (productId == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field product_id pada rekap produk wajib ada.',
      );
    }
    final rawMargin = json['gross_margin_percent'];
    return ReportProductBreakdownRow(
      productId: productId,
      itemCode:
          _asString(json['item_code'] ?? json['item_code_snapshot']) ?? '',
      productName:
          _asString(json['product_name'] ?? json['product_name_snapshot']) ??
          'Produk #$productId',
      pcsSold: _asInt(json['pcs_sold']) ?? 0,
      pcsReturned: _asInt(json['pcs_returned']) ?? 0,
      netPcs: _asInt(json['net_pcs']) ?? 0,
      netSales:
          DecimalPrice.parseSignedBackendDecimal(json['net_sales']) ?? '0.00',
      netCogs:
          DecimalPrice.parseSignedBackendDecimal(json['net_cogs']) ?? '0.00',
      grossProfit:
          DecimalPrice.parseSignedBackendDecimal(json['gross_profit']) ??
          '0.00',
      grossMarginPercent: rawMargin == null
          ? null
          : DecimalPrice.parseSignedBackendDecimal(
              rawMargin is num ? rawMargin.toString() : rawMargin,
            ),
    );
  }
}

class ReportProductPageResult {
  const ReportProductPageResult({
    required this.items,
    required this.pagination,
  });

  final List<ReportProductBreakdownRow> items;
  final PaginationMeta pagination;
}

int? _parseOptionalInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is String) {
    final parsed = int.tryParse(value.trim());
    if (parsed != null) return parsed;
  }
  throw const InvalidResponseFormatFailure(
    message: 'Tipe data jumlah transaksi/barang tidak sesuai kontrak.',
  );
}

String? _parseRawPercentString(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toString();
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    if (RegExp(r'^-?\d+(?:\.\d+)?$').hasMatch(trimmed)) {
      return trimmed;
    }
  }
  throw const InvalidResponseFormatFailure(
    message: 'Format persentase laba kotor tidak sesuai kontrak.',
  );
}

const _indonesianMonths = <int, String>{
  1: 'Januari',
  2: 'Februari',
  3: 'Maret',
  4: 'April',
  5: 'Mei',
  6: 'Juni',
  7: 'Juli',
  8: 'Agustus',
  9: 'September',
  10: 'Oktober',
  11: 'November',
  12: 'Desember',
};

String formatIndonesianDateYmd(String rawYmd) {
  final parts = rawYmd.trim().split('-');
  if (parts.length != 3) return rawYmd;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null ||
      m == null ||
      d == null ||
      !_indonesianMonths.containsKey(m)) {
    return rawYmd;
  }
  return '$d ${_indonesianMonths[m]} $y';
}

String formatIndonesianDateRangeYmd(String dateFrom, String dateTo) {
  final p1 = dateFrom.trim().split('-');
  final p2 = dateTo.trim().split('-');
  if (p1.length == 3 && p2.length == 3) {
    final y1 = int.tryParse(p1[0]);
    final m1 = int.tryParse(p1[1]);
    final d1 = int.tryParse(p1[2]);
    final y2 = int.tryParse(p2[0]);
    final m2 = int.tryParse(p2[1]);
    final d2 = int.tryParse(p2[2]);
    if (y1 != null &&
        m1 != null &&
        d1 != null &&
        y2 != null &&
        m2 != null &&
        d2 != null &&
        _indonesianMonths.containsKey(m1) &&
        _indonesianMonths.containsKey(m2)) {
      if (y1 == y2 && m1 == m2 && d1 == d2) {
        return '$d1 ${_indonesianMonths[m1]} $y1';
      }
      if (y1 == y2 && m1 == m2) {
        return '$d1–$d2 ${_indonesianMonths[m1]} $y1';
      }
      return '$d1 ${_indonesianMonths[m1]} $y1 – $d2 ${_indonesianMonths[m2]} $y2';
    }
  }
  return '$dateFrom s/d $dateTo';
}

int? _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

String? _asString(dynamic value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

DateTime? _parseDateTime(dynamic value) {
  if (value is! String || value.trim().isEmpty) return null;
  return DateTime.tryParse(value.trim());
}
