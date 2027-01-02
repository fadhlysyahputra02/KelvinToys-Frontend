import '../../../core/utils/decimal_price.dart';

/// Data dashboard admin dari `GET /admin/dashboard`.
///
/// Angka uang disimpan sebagai string desimal kanonis (seperti model laporan)
/// agar format IDR konsisten; parsing menerima int, double, dan string.
class AdminDashboardData {
  const AdminDashboardData({
    required this.today,
    required this.last7Days,
    required this.lowStock,
    required this.pending,
    required this.topProducts,
    required this.recentSales,
  });

  final DashboardDaySummary today;
  final DashboardWeekSummary last7Days;
  final DashboardLowStock lowStock;
  final DashboardPending pending;
  final List<DashboardTopProduct> topProducts;
  final List<DashboardRecentSale> recentSales;

  factory AdminDashboardData.fromJson(Map<String, dynamic> json) {
    return AdminDashboardData(
      today: DashboardDaySummary.fromJson(_asMap(json['today'])),
      last7Days: DashboardWeekSummary.fromJson(_asMap(json['last_7_days'])),
      lowStock: DashboardLowStock.fromJson(_asMap(json['low_stock'])),
      pending: DashboardPending.fromJson(_asMap(json['pending'])),
      topProducts: _asList(
        json['top_products'],
      ).map(DashboardTopProduct.fromJson).toList(growable: false),
      recentSales: _asList(
        json['recent_sales'],
      ).map(DashboardRecentSale.fromJson).toList(growable: false),
    );
  }
}

class DashboardDaySummary {
  const DashboardDaySummary({
    required this.date,
    required this.netSales,
    required this.grossProfit,
    required this.transactions,
    required this.pcsSold,
  });

  final String? date;
  final String netSales;
  final String grossProfit;
  final int transactions;
  final int pcsSold;

  factory DashboardDaySummary.fromJson(Map<String, dynamic> json) {
    return DashboardDaySummary(
      date: _asString(json['date']),
      netSales: _asMoney(json['net_sales']),
      grossProfit: _asMoney(json['gross_profit']),
      transactions: _asInt(json['transactions']),
      pcsSold: _asInt(json['pcs_sold']),
    );
  }
}

class DashboardWeekSummary {
  const DashboardWeekSummary({
    required this.dateFrom,
    required this.dateTo,
    required this.netSales,
    required this.grossProfit,
    required this.transactions,
    required this.pcsSold,
    required this.daily,
  });

  final String? dateFrom;
  final String? dateTo;
  final String netSales;
  final String grossProfit;
  final int transactions;
  final int pcsSold;
  final List<DashboardDailyPoint> daily;

  factory DashboardWeekSummary.fromJson(Map<String, dynamic> json) {
    return DashboardWeekSummary(
      dateFrom: _asString(json['date_from']),
      dateTo: _asString(json['date_to']),
      netSales: _asMoney(json['net_sales']),
      grossProfit: _asMoney(json['gross_profit']),
      transactions: _asInt(json['transactions']),
      pcsSold: _asInt(json['pcs_sold']),
      daily: _asList(
        json['daily'],
      ).map(DashboardDailyPoint.fromJson).toList(growable: false),
    );
  }
}

class DashboardDailyPoint {
  const DashboardDailyPoint({
    required this.date,
    required this.netSales,
    required this.grossProfit,
    required this.transactions,
    this.recentSales = const <DashboardRecentSale>[],
  });

  final DateTime? date;
  final String netSales;
  final String grossProfit;
  final int transactions;

  /// Maksimal 10 transaksi final terakhir pada tanggal ini.
  final List<DashboardRecentSale> recentSales;

  double get netSalesValue => double.tryParse(netSales) ?? 0;

  factory DashboardDailyPoint.fromJson(Map<String, dynamic> json) {
    final rawDate = _asString(json['date']);
    return DashboardDailyPoint(
      date: rawDate == null ? null : DateTime.tryParse(rawDate),
      netSales: _asMoney(json['net_sales']),
      grossProfit: _asMoney(json['gross_profit']),
      transactions: _asInt(json['transactions']),
      recentSales: _asList(
        json['recent_sales'],
      ).map(DashboardRecentSale.fromJson).take(10).toList(growable: false),
    );
  }
}

class DashboardLowStock {
  const DashboardLowStock({
    required this.threshold,
    required this.count,
    required this.items,
  });

  final int threshold;
  final int count;
  final List<DashboardLowStockItem> items;

  factory DashboardLowStock.fromJson(Map<String, dynamic> json) {
    return DashboardLowStock(
      threshold: _asInt(json['threshold'], fallback: 12),
      count: _asInt(json['count']),
      items: _asList(
        json['items'],
      ).map(DashboardLowStockItem.fromJson).toList(growable: false),
    );
  }
}

class DashboardLowStockItem {
  const DashboardLowStockItem({
    required this.id,
    required this.itemCode,
    required this.name,
    required this.sellableStock,
    required this.availableStock,
  });

  final int id;
  final String itemCode;
  final String name;
  final int sellableStock;
  final int availableStock;

  factory DashboardLowStockItem.fromJson(Map<String, dynamic> json) {
    return DashboardLowStockItem(
      id: _asInt(json['id']),
      itemCode: _asString(json['item_code']) ?? '-',
      name: _asString(json['name']) ?? '-',
      sellableStock: _asInt(json['sellable_stock']),
      availableStock: _asInt(json['available_stock']),
    );
  }
}

class DashboardPending {
  const DashboardPending({
    required this.ordersConfirmed,
    required this.returnsPendingInspection,
    required this.warehouseChecklistsUnfinished,
  });

  final int ordersConfirmed;
  final int returnsPendingInspection;
  final int warehouseChecklistsUnfinished;

  factory DashboardPending.fromJson(Map<String, dynamic> json) {
    return DashboardPending(
      ordersConfirmed: _asInt(json['orders_confirmed']),
      returnsPendingInspection: _asInt(json['returns_pending_inspection']),
      warehouseChecklistsUnfinished: _asInt(
        json['warehouse_checklists_unfinished'],
      ),
    );
  }
}

class DashboardTopProduct {
  const DashboardTopProduct({
    required this.productId,
    required this.itemCode,
    required this.name,
    required this.pcsSold,
    required this.netSales,
  });

  final int productId;
  final String itemCode;
  final String name;
  final int pcsSold;
  final String netSales;

  factory DashboardTopProduct.fromJson(Map<String, dynamic> json) {
    return DashboardTopProduct(
      productId: _asInt(json['product_id']),
      itemCode: _asString(json['item_code']) ?? '-',
      name: _asString(json['name']) ?? '-',
      pcsSold: _asInt(json['pcs_sold']),
      netSales: _asMoney(json['net_sales']),
    );
  }
}

class DashboardRecentSale {
  const DashboardRecentSale({
    required this.id,
    required this.invoiceNumber,
    this.orderNumber,
    this.status,
    required this.finalizedAt,
    required this.customerName,
    required this.salesName,
    required this.netTotal,
  });

  final int id;
  final String invoiceNumber;
  final String? orderNumber;
  final String? status;
  final DateTime? finalizedAt;
  final String? customerName;
  final String? salesName;
  final String netTotal;

  factory DashboardRecentSale.fromJson(Map<String, dynamic> json) {
    final rawFinalized = _asString(json['finalized_at']);
    return DashboardRecentSale(
      id: _asInt(json['id']),
      invoiceNumber: _asString(json['invoice_number']) ?? '-',
      orderNumber: _asString(json['order_number']),
      status: _asString(json['status']),
      finalizedAt: rawFinalized == null
          ? null
          : DateTime.tryParse(rawFinalized)?.toLocal(),
      customerName: _asString(json['customer_name']),
      salesName: _asString(json['sales_name']),
      netTotal: _asMoney(json['net_total']),
    );
  }
}

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, dynamic>();
  return const <String, dynamic>{};
}

List<Map<String, dynamic>> _asList(dynamic value) {
  if (value is! List) return const <Map<String, dynamic>>[];
  return value.map(_asMap).toList(growable: false);
}

String? _asString(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

int _asInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) {
    return int.tryParse(value.trim()) ??
        double.tryParse(value.trim())?.round() ??
        fallback;
  }
  return fallback;
}

String _asMoney(dynamic value) {
  final normalized = value is double
      ? DecimalPrice.parseSignedBackendDecimal(value.toStringAsFixed(2))
      : DecimalPrice.parseSignedBackendDecimal(value);
  return normalized ?? '0.00';
}
