import '../../inventory/domain/stock_receipt.dart';
import '../../stock_locations/domain/stock_location.dart';
import '../../warehouse/domain/warehouse_models.dart' as warehouse;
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
    this.locationId,
    this.locationName,
    this.locationType = StockLocationType.store,
    this.locationLabel,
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

  /// Lokasi pengambilan dokumen ini. Satu lokasi = satu struk checklist.
  final int? locationId;
  final String? locationName;
  final StockLocationType locationType;
  final String? locationLabel;

  /// `Stock Gudang Store` / `Stock Gudang Luar [nama]`.
  String get receiptLocationLabel => stockLocationReceiptLabel(
    type: locationType,
    name: locationName,
    backendLabel: locationLabel,
  );

  String get safePdfFilename {
    final sanitizedRef = transactionReference.replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '-',
    );
    final locationSuffix = locationType == StockLocationType.external
        ? '-gudang-luar-${(locationName ?? '').replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '-')}'
        : '';
    return 'checklist-$sanitizedRef$locationSuffix.pdf';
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

  /// Dokumen checklist per lokasi dari groups backend
  /// (`GET /warehouse/checklists/{orderId}`), sumber kebenaran print
  /// karena sale/invoice tetap agregat tanpa rincian lokasi.
  static List<WarehouseChecklistData> listFromGroups(
    InvoiceData invoice,
    List<warehouse.WarehouseChecklistLocationGroup> groups,
  ) {
    return groups
        .where((group) => group.items.isNotEmpty)
        .map((group) {
          final items = group.items
              .map(
                (item) => WarehouseChecklistItem(
                  lineNumber: 0,
                  itemCode: item.itemCode,
                  name: item.productName,
                  quantity: item.inputQuantity,
                  unit: item.inputUnit == 'box'
                      ? StockInputUnit.box
                      : StockInputUnit.pcs,
                  piecesPerBox: item.snapshotPiecesPerBox,
                  totalPieces: item.totalPieces,
                ),
              )
              .toList(growable: false);
          return WarehouseChecklistData(
            storeName: invoice.store.name,
            transactionReference: invoice.transactionReference,
            orderId: invoice.orderId,
            transactionAt: invoice.transactionAt ?? invoice.totals.paidAt,
            displayTimezone: invoice.displayTimezone,
            customerName: invoice.customerName,
            salesName: invoice.salesName,
            salesNameIsSnapshot: invoice.salesNameIsSnapshot,
            items: items,
            itemLineCount: items.length,
            totalPieces: items.fold<int>(
              0,
              (sum, item) => sum + item.totalPieces,
            ),
            hasReturns: invoice.hasReturns,
            locationId: group.location.id,
            locationName: group.location.name,
            locationType: group.location.type,
            locationLabel: group.location.label,
          );
        })
        .toList(growable: false);
  }

  /// Satu dokumen checklist per lokasi pengambilan.
  ///
  /// Alokasi item menentukan qty tiap lokasi (store dulu lalu gudang
  /// luar, sesuai backend). Item tanpa alokasi masuk Stock Gudang
  /// Store. Sisa qty yang belum teralokasi juga masuk store agar tidak
  /// ada barang yang hilang dari checklist. Struk konsumen tidak
  /// terpengaruh: tetap satu agregat.
  static List<WarehouseChecklistData> listFromInvoice(InvoiceData invoice) {
    final indexed = invoice.items.indexed.toList()
      ..sort((a, b) {
        final byLine = a.$2.lineNumber.compareTo(b.$2.lineNumber);
        return byLine != 0 ? byLine : a.$1.compareTo(b.$1);
      });

    final groups = <String, _ChecklistGroupBuilder>{};
    _ChecklistGroupBuilder groupFor({
      int? id,
      String? name,
      required StockLocationType type,
      String? label,
    }) {
      final key = '${type.apiValue}-${id ?? name ?? ''}';
      return groups.putIfAbsent(
        key,
        () => _ChecklistGroupBuilder(
          id: id,
          name: name,
          type: type,
          label: label,
        ),
      );
    }

    for (final entry in indexed) {
      final item = entry.$2;
      if (item.allocations.isEmpty) {
        groupFor(
          type: StockLocationType.store,
          name: 'Store',
        ).items.add(WarehouseChecklistItem.fromInvoiceItem(item));
        continue;
      }
      var allocated = 0;
      for (final allocation in item.allocations) {
        allocated += allocation.quantityPieces;
        final group = groupFor(
          id: allocation.stockLocationId,
          name: allocation.locationName,
          type: allocation.locationType,
          label: allocation.label,
        );
        // Qty lokasi itu saja. Bila seluruh item dari lokasi ini dan
        // satuannya dus, pertahankan tampilan dus seperti semula.
        if (allocation.quantityPieces == item.totalPieces) {
          group.items.add(WarehouseChecklistItem.fromInvoiceItem(item));
        } else {
          group.items.add(
            WarehouseChecklistItem(
              lineNumber: item.lineNumber,
              itemCode: item.itemCode,
              name: item.name,
              quantity: allocation.quantityPieces,
              unit: StockInputUnit.pcs,
              piecesPerBox: item.piecesPerBox,
              totalPieces: allocation.quantityPieces,
            ),
          );
        }
      }
      final remainder = item.totalPieces - allocated;
      if (remainder > 0) {
        groupFor(type: StockLocationType.store, name: 'Store').items.add(
          WarehouseChecklistItem(
            lineNumber: item.lineNumber,
            itemCode: item.itemCode,
            name: item.name,
            quantity: remainder,
            unit: StockInputUnit.pcs,
            piecesPerBox: item.piecesPerBox,
            totalPieces: remainder,
          ),
        );
      }
    }

    if (groups.isEmpty) {
      return <WarehouseChecklistData>[
        WarehouseChecklistData.fromInvoice(invoice),
      ];
    }

    final builders = groups.values.toList()
      ..sort((a, b) {
        final byType = (a.type == StockLocationType.store ? 0 : 1).compareTo(
          b.type == StockLocationType.store ? 0 : 1,
        );
        return byType != 0 ? byType : (a.id ?? 0).compareTo(b.id ?? 0);
      });

    return builders
        .map(
          (group) => WarehouseChecklistData(
            storeName: invoice.store.name,
            transactionReference: invoice.transactionReference,
            orderId: invoice.orderId,
            transactionAt: invoice.transactionAt ?? invoice.totals.paidAt,
            displayTimezone: invoice.displayTimezone,
            customerName: invoice.customerName,
            salesName: invoice.salesName,
            salesNameIsSnapshot: invoice.salesNameIsSnapshot,
            items: List.unmodifiable(group.items),
            itemLineCount: group.items.length,
            totalPieces: group.items.fold<int>(
              0,
              (sum, item) => sum + item.totalPieces,
            ),
            hasReturns: invoice.hasReturns,
            locationId: group.id,
            locationName: group.name,
            locationType: group.type,
            locationLabel: group.label,
          ),
        )
        .toList(growable: false);
  }
}

class _ChecklistGroupBuilder {
  _ChecklistGroupBuilder({
    required this.id,
    required this.name,
    required this.type,
    required this.label,
  });

  final int? id;
  final String? name;
  final StockLocationType type;
  final String? label;
  final List<WarehouseChecklistItem> items = <WarehouseChecklistItem>[];
}
