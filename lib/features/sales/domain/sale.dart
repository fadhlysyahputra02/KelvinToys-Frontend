import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../inventory/domain/stock_receipt.dart';
import '../../orders/domain/order.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../../stock_locations/domain/stock_location.dart';

class FinalizeDiscountInput {
  const FinalizeDiscountInput({
    required this.orderItemId,
    required this.discountAmount,
  });

  final int orderItemId;
  final String discountAmount;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'order_item_id': orderItemId,
    'discount_amount': discountAmount,
  };
}

class FinalizePreviewItem {
  const FinalizePreviewItem({
    required this.orderItemId,
    required this.productId,
    required this.itemCodeSnapshot,
    required this.productNameSnapshot,
    required this.inputQuantity,
    required this.inputUnit,
    required this.snapshotPiecesPerBox,
    required this.totalPieces,
    required this.unitPriceSnapshot,
    required this.grossLineAmount,
    required this.discountAmount,
    required this.netLineAmount,
    this.latestCostPiece,
    this.lineCostTotal,
    this.lineGrossProfit,
    required this.belowCost,
    this.allocations = const <StockAllocation>[],
  });

  final int orderItemId;
  final int productId;
  final String itemCodeSnapshot;
  final String productNameSnapshot;
  final int inputQuantity;
  final StockInputUnit inputUnit;
  final int snapshotPiecesPerBox;
  final int totalPieces;
  final String unitPriceSnapshot;
  final String grossLineAmount;
  final String discountAmount;
  final String netLineAmount;
  final String? latestCostPiece;
  final String? lineCostTotal;
  final String? lineGrossProfit;
  final bool belowCost;
  final List<StockAllocation> allocations;

  factory FinalizePreviewItem.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Item preview finalisasi tidak valid.',
      );
    }
    final orderItemId = json['order_item_id'];
    final productId = json['product_id'];
    final itemCode = json['item_code_snapshot'] ?? json['item_code'];
    final name = json['product_name_snapshot'] ?? json['product_name'];
    final inputQty = json['input_quantity'];
    final inputUnit = StockInputUnit.fromApiValue(json['input_unit']);
    final ppb = json['snapshot_pieces_per_box'];
    final totalPcs = json['total_pieces'];
    final unitPrice = DecimalPrice.parseBackendDecimal(
      json['unit_price_snapshot'],
    );
    final gross = DecimalPrice.parseBackendDecimal(json['gross_line_amount']);
    final discount = DecimalPrice.parseBackendDecimal(json['discount_amount']);
    final net = DecimalPrice.parseBackendDecimal(json['net_line_amount']);

    if (orderItemId is! int ||
        (productId != null && productId is! int) ||
        itemCode is! String ||
        name is! String ||
        inputQty is! int ||
        ppb is! int ||
        totalPcs is! int ||
        unitPrice == null ||
        gross == null ||
        discount == null ||
        net == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field item preview finalisasi tidak sesuai kontrak.',
      );
    }

    return FinalizePreviewItem(
      orderItemId: orderItemId,
      productId: productId is int ? productId : 0,
      itemCodeSnapshot: itemCode.trim(),
      productNameSnapshot: name.trim(),
      inputQuantity: inputQty,
      inputUnit: inputUnit,
      snapshotPiecesPerBox: ppb,
      totalPieces: totalPcs,
      unitPriceSnapshot: unitPrice,
      grossLineAmount: gross,
      discountAmount: discount,
      netLineAmount: net,
      latestCostPiece: json['latest_cost_piece'] != null
          ? DecimalPrice.parseBackendDecimal(json['latest_cost_piece'])
          : null,
      lineCostTotal: json['line_cost_total'] != null
          ? DecimalPrice.parseBackendDecimal(json['line_cost_total'])
          : null,
      lineGrossProfit: json['line_gross_profit']?.toString(),
      belowCost: json['below_cost'] == true,
      allocations: StockAllocation.listFromJson(json['allocations']),
    );
  }
}

class FinalizePreviewTotals {
  const FinalizePreviewTotals({
    required this.grossTotal,
    required this.discountTotal,
    required this.netTotal,
    this.costTotal,
    this.grossProfit,
  });

  final String grossTotal;
  final String discountTotal;
  final String netTotal;
  final String? costTotal;
  final String? grossProfit;

  factory FinalizePreviewTotals.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Total preview finalisasi tidak valid.',
      );
    }
    final gross = DecimalPrice.parseBackendDecimal(json['gross_total']);
    final discount = DecimalPrice.parseBackendDecimal(json['discount_total']);
    final net = DecimalPrice.parseBackendDecimal(json['net_total']);
    if (gross == null || discount == null || net == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field total preview finalisasi tidak sesuai kontrak.',
      );
    }
    return FinalizePreviewTotals(
      grossTotal: gross,
      discountTotal: discount,
      netTotal: net,
      costTotal: json['cost_total'] != null
          ? DecimalPrice.parseBackendDecimal(json['cost_total'])
          : null,
      grossProfit: json['gross_profit']?.toString(),
    );
  }
}

class FinalizePreview {
  const FinalizePreview({
    required this.orderId,
    required this.orderNumber,
    required this.status,
    required this.version,
    required this.owner,
    required this.customerId,
    required this.customerType,
    required this.customerNameSnapshot,
    required this.previewFingerprint,
    required this.items,
    required this.totals,
    required this.unsetCostItems,
    required this.belowCostItems,
  });

  final int orderId;
  final String orderNumber;
  final OrderStatus status;
  final int version;
  final OrderUserSummary? owner;
  final int? customerId;
  final OrderCustomerType? customerType;
  final String? customerNameSnapshot;
  final String previewFingerprint;
  final List<FinalizePreviewItem> items;
  final FinalizePreviewTotals totals;
  final List<Map<String, dynamic>> unsetCostItems;
  final List<Map<String, dynamic>> belowCostItems;

  String get displayCustomerName {
    final name = customerNameSnapshot?.trim();
    if (name != null && name.isNotEmpty) return name;
    return '-';
  }

  factory FinalizePreview.fromEnvelope(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons preview finalisasi tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" preview finalisasi tidak valid.',
      );
    }
    return FinalizePreview.fromJson(data['preview'] ?? data);
  }

  factory FinalizePreview.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data preview finalisasi tidak valid.',
      );
    }
    final orderId = json['order_id'];
    final orderNumber = json['order_number'];
    final status = OrderStatus.fromApiValue(json['status']);
    final version = json['version'];
    final fingerprint = json['preview_fingerprint'];
    final rawItems = json['items'];
    if (orderId is! int ||
        orderNumber is! String ||
        version is! int ||
        fingerprint is! String ||
        rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Field preview finalisasi tidak sesuai kontrak.',
      );
    }

    final warnings = json['warnings'];
    final unsetCost =
        warnings is Map<String, dynamic> && warnings['unset_cost_items'] is List
        ? (warnings['unset_cost_items'] as List)
              .whereType<Map<String, dynamic>>()
              .toList()
        : const <Map<String, dynamic>>[];
    final belowCost =
        warnings is Map<String, dynamic> && warnings['below_cost_items'] is List
        ? (warnings['below_cost_items'] as List)
              .whereType<Map<String, dynamic>>()
              .toList()
        : const <Map<String, dynamic>>[];

    final rawName = json['customer_name_snapshot'];
    return FinalizePreview(
      orderId: orderId,
      orderNumber: orderNumber.trim(),
      status: status,
      version: version,
      owner: OrderUserSummary.tryFromJson(json['owner']),
      customerId: json['customer_id'] is int
          ? json['customer_id'] as int
          : null,
      customerType: OrderCustomerType.tryFromApiValue(json['customer_type']),
      customerNameSnapshot: rawName is String && rawName.trim().isNotEmpty
          ? rawName.trim()
          : null,
      previewFingerprint: fingerprint.trim(),
      items: rawItems.map(FinalizePreviewItem.fromJson).toList(),
      totals: FinalizePreviewTotals.fromJson(json['totals']),
      unsetCostItems: unsetCost,
      belowCostItems: belowCost,
    );
  }
}

enum PaymentMethod {
  cash,
  transfer,
  mixed;

  String get apiValue => switch (this) {
    PaymentMethod.cash => 'cash',
    PaymentMethod.transfer => 'transfer',
    PaymentMethod.mixed => 'mixed',
  };

  String get displayLabel => switch (this) {
    PaymentMethod.cash => 'Tunai (Cash)',
    PaymentMethod.transfer => 'Transfer',
    PaymentMethod.mixed => 'Campuran (Cash + Transfer)',
  };

  static PaymentMethod fromApiValue(dynamic value) {
    return switch (value) {
      'cash' => PaymentMethod.cash,
      'transfer' => PaymentMethod.transfer,
      'mixed' => PaymentMethod.mixed,
      _ => throw const InvalidResponseFormatFailure(
        message: 'Metode pembayaran tidak valid.',
      ),
    };
  }
}

class SalePayment {
  const SalePayment({
    required this.paymentMethod,
    required this.transferAmount,
    required this.cashTendered,
    required this.cashApplied,
    required this.changeAmount,
    this.transferReference,
    this.paidAt,
  });

  final PaymentMethod paymentMethod;
  final String transferAmount;
  final String cashTendered;
  final String cashApplied;
  final String changeAmount;
  final String? transferReference;
  final DateTime? paidAt;

  factory SalePayment.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data pembayaran penjualan tidak valid.',
      );
    }
    final method = PaymentMethod.fromApiValue(json['payment_method']);
    final transfer = DecimalPrice.parseBackendDecimal(json['transfer_amount']);
    final tendered = DecimalPrice.parseBackendDecimal(json['cash_tendered']);
    final applied = DecimalPrice.parseBackendDecimal(json['cash_applied']);
    final change = DecimalPrice.parseBackendDecimal(json['change_amount']);
    if (transfer == null ||
        tendered == null ||
        applied == null ||
        change == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field pembayaran penjualan tidak sesuai kontrak.',
      );
    }
    final rawRef = json['transfer_reference'];
    return SalePayment(
      paymentMethod: method,
      transferAmount: transfer,
      cashTendered: tendered,
      cashApplied: applied,
      changeAmount: change,
      transferReference: rawRef is String && rawRef.trim().isNotEmpty
          ? rawRef.trim()
          : null,
      paidAt: json['paid_at'] is String
          ? DateTime.tryParse((json['paid_at'] as String).trim())
          : null,
    );
  }
}

class SaleItem {
  const SaleItem({
    required this.id,
    required this.productId,
    required this.itemCodeSnapshot,
    required this.productNameSnapshot,
    required this.inputQuantity,
    required this.inputUnit,
    required this.snapshotPiecesPerBox,
    required this.totalPieces,
    required this.unitPriceSnapshot,
    required this.grossLineAmount,
    required this.discountAmount,
    required this.netLineAmount,
    this.unitCostSnapshot,
    this.lineCostTotal,
    this.lineGrossProfit,
    this.allocations = const <StockAllocation>[],
  });

  final int id;
  final int productId;
  final String itemCodeSnapshot;
  final String productNameSnapshot;
  final int inputQuantity;
  final StockInputUnit inputUnit;
  final int snapshotPiecesPerBox;
  final int totalPieces;
  final String unitPriceSnapshot;
  final String grossLineAmount;
  final String discountAmount;
  final String netLineAmount;
  // Admin-only fields; always null on sales responses.
  final String? unitCostSnapshot;
  final String? lineCostTotal;
  final String? lineGrossProfit;

  /// Alokasi per lokasi; riwayat tetap tampil walau barang dihapus.
  final List<StockAllocation> allocations;

  factory SaleItem.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data item penjualan tidak valid.',
      );
    }
    final id = json['id'] ?? json['order_item_id'] ?? 0;
    final productId = json['product_id'];
    final code = json['item_code_snapshot'] ?? json['item_code'];
    final name = json['product_name_snapshot'] ?? json['product_name'];
    final qty = json['input_quantity'];
    final unit = StockInputUnit.fromApiValue(json['input_unit']);
    final ppb = json['snapshot_pieces_per_box'];
    final totalPcs = json['total_pieces'];
    final price = DecimalPrice.parseBackendDecimal(json['unit_price_snapshot']);
    final gross = DecimalPrice.parseBackendDecimal(json['gross_line_amount']);
    final discount = DecimalPrice.parseBackendDecimal(json['discount_amount']);
    final net = DecimalPrice.parseBackendDecimal(json['net_line_amount']);

    if (id is! int ||
        (productId != null && productId is! int) ||
        code is! String ||
        name is! String ||
        qty is! int ||
        ppb is! int ||
        totalPcs is! int ||
        price == null ||
        gross == null ||
        discount == null ||
        net == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field item penjualan tidak sesuai kontrak.',
      );
    }
    return SaleItem(
      id: id,
      productId: productId is int ? productId : 0,
      itemCodeSnapshot: code.trim(),
      productNameSnapshot: name.trim(),
      inputQuantity: qty,
      inputUnit: unit,
      snapshotPiecesPerBox: ppb,
      totalPieces: totalPcs,
      unitPriceSnapshot: price,
      grossLineAmount: gross,
      discountAmount: discount,
      netLineAmount: net,
      unitCostSnapshot: json['unit_cost_snapshot'] != null
          ? DecimalPrice.parseBackendDecimal(json['unit_cost_snapshot'])
          : null,
      lineCostTotal: json['line_cost_total'] != null
          ? DecimalPrice.parseBackendDecimal(json['line_cost_total'])
          : null,
      lineGrossProfit: json['line_gross_profit']?.toString(),
      allocations: StockAllocation.listFromJson(json['allocations']),
    );
  }
}

class Sale {
  const Sale({
    required this.id,
    required this.saleNumber,
    required this.orderId,
    required this.salesOwner,
    required this.finalizedBy,
    required this.customerId,
    required this.customerType,
    required this.customerNameSnapshot,
    required this.grossTotal,
    required this.discountTotal,
    required this.netTotal,
    this.costTotal,
    this.grossProfit,
    required this.payment,
    required this.items,
    this.notes,
    this.finalizedAt,
    this.createdAt,
  });

  final int id;
  final String saleNumber;
  final int orderId;
  final OrderUserSummary? salesOwner;
  final OrderUserSummary? finalizedBy;
  final int? customerId;
  final OrderCustomerType? customerType;
  final String? customerNameSnapshot;
  final String grossTotal;
  final String discountTotal;
  final String netTotal;
  // Admin-only; always null on sales responses.
  final String? costTotal;
  final String? grossProfit;
  final SalePayment payment;
  final List<SaleItem> items;
  final String? notes;

  /// When the sale was finalized, as sent by the API (`finalized_at`).
  final DateTime? finalizedAt;

  /// Record creation time, as sent by the API (`created_at`).
  final DateTime? createdAt;

  /// Best available sale date for display: finalization time first, then
  /// payment time, then record creation time.
  DateTime? get saleDate => finalizedAt ?? payment.paidAt ?? createdAt;

  String get displayCustomerName {
    final name = customerNameSnapshot?.trim();
    if (name != null && name.isNotEmpty) return name;
    return '-';
  }

  factory Sale.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data penjualan tidak valid.',
      );
    }
    final id = json['id'];
    final saleNumber = json['sale_number'];
    final orderId = json['order_id'];
    final gross = DecimalPrice.parseBackendDecimal(json['gross_total']);
    final discount = DecimalPrice.parseBackendDecimal(json['discount_total']);
    final net = DecimalPrice.parseBackendDecimal(json['net_total']);
    if (id is! int ||
        saleNumber is! String ||
        orderId is! int ||
        gross == null ||
        discount == null ||
        net == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field penjualan tidak sesuai kontrak.',
      );
    }
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems.map(SaleItem.fromJson).toList()
        : const <SaleItem>[];
    final rawName = json['customer_name_snapshot'];
    final rawNotes = json['notes'];

    return Sale(
      id: id,
      saleNumber: saleNumber.trim(),
      orderId: orderId,
      salesOwner: OrderUserSummary.tryFromJson(json['sales_owner']),
      finalizedBy: OrderUserSummary.tryFromJson(json['finalized_by']),
      customerId: json['customer_id'] is int
          ? json['customer_id'] as int
          : null,
      customerType: OrderCustomerType.tryFromApiValue(json['customer_type']),
      customerNameSnapshot: rawName is String && rawName.trim().isNotEmpty
          ? rawName.trim()
          : null,
      grossTotal: gross,
      discountTotal: discount,
      netTotal: net,
      costTotal: json['cost_total'] != null
          ? DecimalPrice.parseBackendDecimal(json['cost_total'])
          : null,
      grossProfit: json['gross_profit']?.toString(),
      payment: SalePayment.fromJson(json['payment']),
      items: items,
      notes: rawNotes is String && rawNotes.trim().isNotEmpty
          ? rawNotes.trim()
          : null,
      finalizedAt: json['finalized_at'] is String
          ? DateTime.tryParse((json['finalized_at'] as String).trim())
          : null,
      createdAt: json['created_at'] is String
          ? DateTime.tryParse((json['created_at'] as String).trim())
          : null,
    );
  }
}

class FinalizeSaleResult {
  const FinalizeSaleResult({
    required this.sale,
    required this.idempotentReplay,
  });

  final Sale sale;
  final bool idempotentReplay;

  factory FinalizeSaleResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons finalisasi penjualan tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" finalisasi penjualan tidak valid.',
      );
    }
    return FinalizeSaleResult(
      sale: Sale.fromJson(data['sale'] ?? data),
      idempotentReplay: data['idempotent_replay'] == true,
    );
  }
}

class SalePageResult {
  const SalePageResult({required this.items, required this.pagination});

  final List<Sale> items;
  final PaginationMeta pagination;

  factory SalePageResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons daftar penjualan tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Struktur pagination daftar penjualan tidak sesuai.',
      );
    }
    final items = data['items'];
    final pagination = data['pagination'];
    if (items is! List || pagination is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Struktur pagination daftar penjualan tidak sesuai.',
      );
    }
    return SalePageResult(
      items: items.map(Sale.fromJson).toList(),
      pagination: PaginationMeta.fromJson(pagination),
    );
  }
}
