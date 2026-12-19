import '../../inventory/domain/stock_receipt.dart';
import 'invoice.dart';

/// Whitelisted non-monetary item view model for warehouse checklist printing.
///
/// Intentionally excludes prices, discounts, costs, and profit fields.
class WarehouseChecklistItem {
  const WarehouseChecklistItem({
    required this.lineNumber,
    required this.itemCode,
    required this.name,
    required this.quantity,
    required this.unit,
    required this.piecesPerBox,
    required this.totalPieces,
  });

  final int lineNumber;
  final String itemCode;
  final String name;
  final int quantity;
  final StockInputUnit unit;
  final int piecesPerBox;
  final int totalPieces;

  factory WarehouseChecklistItem.fromInvoiceItem(InvoiceItem item) {
    return WarehouseChecklistItem(
      lineNumber: item.lineNumber,
      itemCode: item.itemCode,
      name: item.name,
      quantity: item.quantity,
      unit: item.unit,
      piecesPerBox: item.piecesPerBox,
      totalPieces: item.totalPieces,
    );
  }
}

/// Minimal whitelisted view model for the warehouse checklist document.
///
/// Uses only safe finalized sale snapshot metadata and item quantities, with no
/// monetary, payment, cost, HPP, or profit fields.
class WarehouseChecklistData {
  const WarehouseChecklistData({
    required this.storeName,
    required this.transactionReference,
    required this.orderId,
    this.transactionAt,
    required this.displayTimezone,
    required this.customerName,
    this.salesName,
    required this.salesNameIsSnapshot,
    required this.items,
    required this.itemLineCount,
    required this.totalPieces,
    this.hasReturns = false,
  });

  final String storeName;
  final String transactionReference;
  final int orderId;
  final String? transactionAt;
  final String displayTimezone;
  final String customerName;
  final String? salesName;
  final bool salesNameIsSnapshot;
  final List<WarehouseChecklistItem> items;
  final int itemLineCount;
  final int totalPieces;
  final bool hasReturns;

  String get safePdfFilename {
    final sanitizedRef = transactionReference.replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '-',
    );
    return 'checklist-$sanitizedRef.pdf';
  }

  /// Maps a backend-filtered [InvoiceData] snapshot using a strict non-monetary
  /// field whitelist while preserving deterministic item order.
  factory WarehouseChecklistData.fromInvoice(InvoiceData invoice) {
    final indexed = invoice.items.indexed.toList()
      ..sort((a, b) {
        final byLine = a.$2.lineNumber.compareTo(b.$2.lineNumber);
        return byLine != 0 ? byLine : a.$1.compareTo(b.$1);
      });
    final mappedItems = indexed
        .map((entry) => WarehouseChecklistItem.fromInvoiceItem(entry.$2))
        .toList(growable: false);
    final totalPcs = mappedItems.fold<int>(
      0,
      (sum, item) => sum + item.totalPieces,
    );

    return WarehouseChecklistData(
      storeName: invoice.store.name,
      transactionReference: invoice.transactionReference,
      orderId: invoice.orderId,
      transactionAt: invoice.transactionAt ?? invoice.totals.paidAt,
      displayTimezone: invoice.displayTimezone,
      customerName: invoice.customerName,
      salesName: invoice.salesName,
      salesNameIsSnapshot: invoice.salesNameIsSnapshot,
      items: mappedItems,
      itemLineCount: mappedItems.length,
      totalPieces: totalPcs,
      hasReturns: invoice.hasReturns,
    );
  }
}
