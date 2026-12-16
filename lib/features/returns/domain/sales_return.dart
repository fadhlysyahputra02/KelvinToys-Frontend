import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../sales/domain/invoice.dart';
import '../../sales_management/domain/sales_page_result.dart';

enum ReturnInspectionStatus {
  pending,
  partial,
  completed;

  String get apiValue => switch (this) {
    ReturnInspectionStatus.pending => 'pending',
    ReturnInspectionStatus.partial => 'partial',
    ReturnInspectionStatus.completed => 'completed',
  };

  String get displayLabel => switch (this) {
    ReturnInspectionStatus.pending => 'Menunggu Pemeriksaan',
    ReturnInspectionStatus.partial => 'Sebagian Diperiksa',
    ReturnInspectionStatus.completed => 'Selesai Diperiksa',
  };

  static ReturnInspectionStatus fromApi(dynamic value) {
    return switch (value) {
      'pending' => ReturnInspectionStatus.pending,
      'partial' => ReturnInspectionStatus.partial,
      'completed' => ReturnInspectionStatus.completed,
      _ => throw const InvalidResponseFormatFailure(
        message: 'Status pemeriksaan retur tidak dikenal.',
      ),
    };
  }
}

enum ReturnRefundStatus {
  notRequired,
  pending,
  settled;

  String get apiValue => switch (this) {
    ReturnRefundStatus.notRequired => 'not_required',
    ReturnRefundStatus.pending => 'pending',
    ReturnRefundStatus.settled => 'settled',
  };

  String get displayLabel => switch (this) {
    ReturnRefundStatus.notRequired => 'Tidak Perlu Pengembalian Uang',
    ReturnRefundStatus.pending => 'Menunggu Pengembalian Uang',
    ReturnRefundStatus.settled => 'Pengembalian Uang Dicatat',
  };

  static ReturnRefundStatus fromApi(dynamic value) {
    return switch (value) {
      'not_required' => ReturnRefundStatus.notRequired,
      'pending' => ReturnRefundStatus.pending,
      'settled' => ReturnRefundStatus.settled,
      _ => throw const InvalidResponseFormatFailure(
        message: 'Status pengembalian uang retur tidak dikenal.',
      ),
    };
  }
}

enum ReturnOverallStatus {
  open,
  completed;

  String get displayLabel => switch (this) {
    ReturnOverallStatus.open => 'Belum Selesai',
    ReturnOverallStatus.completed => 'Selesai',
  };

  static ReturnOverallStatus fromApi(dynamic value) {
    return switch (value) {
      'open' => ReturnOverallStatus.open,
      'completed' => ReturnOverallStatus.completed,
      _ => ReturnOverallStatus.open,
    };
  }
}

enum RefundMethod {
  cash,
  transfer,
  mixed;

  String get displayLabel => switch (this) {
    RefundMethod.cash => 'Cash (Tunai)',
    RefundMethod.transfer => 'Transfer',
    RefundMethod.mixed => 'Cash + Transfer',
  };

  static RefundMethod? tryFromApi(dynamic value) {
    return switch (value) {
      'cash' => RefundMethod.cash,
      'transfer' => RefundMethod.transfer,
      'mixed' => RefundMethod.mixed,
      _ => null,
    };
  }
}

class ReturnableSaleItem {
  const ReturnableSaleItem({
    required this.saleItemId,
    required this.productId,
    required this.itemCode,
    required this.productName,
    required this.inputUnit,
    required this.inputQuantity,
    required this.piecesPerBox,
    required this.unitPriceSnapshot,
    required this.grossLineAmount,
    required this.discountAmount,
    required this.netLineAmount,
    required this.soldPieces,
    required this.previouslyReturnedPieces,
    required this.remainingReturnablePieces,
  });

  final int saleItemId;
  final int productId;
  final String itemCode;
  final String productName;
  final String inputUnit;
  final int inputQuantity;
  final int piecesPerBox;
  final String unitPriceSnapshot;
  final String grossLineAmount;
  final String discountAmount;
  final String netLineAmount;
  final int soldPieces;
  final int previouslyReturnedPieces;
  final int remainingReturnablePieces;

  String get originSnapshotLabel {
    if (inputUnit == 'box') {
      return '$inputQuantity dus ($soldPieces pcs @ $piecesPerBox pcs/dus)';
    }
    return '$soldPieces pcs';
  }

  factory ReturnableSaleItem.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Item penjualan retur tidak valid.',
      );
    }
    final saleItemId = _asInt(json['sale_item_id'] ?? json['id']);
    final productId = _asInt(json['product_id']) ?? 0;
    final soldPieces = _asInt(json['sold_pieces']);
    final prevReturned = _asInt(json['previously_returned_pieces']) ?? 0;
    final remaining = _asInt(json['remaining_returnable_pieces']);

    if (saleItemId == null || soldPieces == null || remaining == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field qty item penjualan retur tidak lengkap.',
      );
    }

    return ReturnableSaleItem(
      saleItemId: saleItemId,
      productId: productId,
      itemCode:
          _asString(json['item_code'] ?? json['item_code_snapshot']) ?? '',
      productName:
          _asString(json['product_name'] ?? json['product_name_snapshot']) ??
          'Produk #$productId',
      inputUnit: _asString(json['input_unit']) ?? 'piece',
      inputQuantity: _asInt(json['input_quantity']) ?? soldPieces,
      piecesPerBox:
          _asInt(json['pieces_per_box'] ?? json['pieces_per_box_snapshot']) ??
          1,
      unitPriceSnapshot:
          DecimalPrice.parseBackendDecimal(json['unit_price_snapshot']) ??
          '0.00',
      grossLineAmount:
          DecimalPrice.parseBackendDecimal(
            json['gross_line_amount'] ?? json['original_gross_line_amount'],
          ) ??
          '0.00',
      discountAmount:
          DecimalPrice.parseBackendDecimal(json['discount_amount']) ?? '0.00',
      netLineAmount:
          DecimalPrice.parseBackendDecimal(
            json['net_line_amount'] ?? json['original_net_line_amount'],
          ) ??
          '0.00',
      soldPieces: soldPieces,
      previouslyReturnedPieces: prevReturned,
      remainingReturnablePieces: remaining,
    );
  }
}

class ReturnableSaleSummary {
  const ReturnableSaleSummary({
    required this.saleId,
    required this.saleNumber,
    this.orderNumber,
    required this.customerName,
    this.salesOwnerName,
    this.soldAt,
    required this.grossSale,
    required this.postedReturnValue,
    required this.netSales,
    required this.refundDue,
    required this.refundPaid,
    required this.pendingRefund,
    this.items = const <ReturnableSaleItem>[],
  });

  final int saleId;
  final String saleNumber;
  final String? orderNumber;
  final String customerName;
  final String? salesOwnerName;
  final DateTime? soldAt;
  final String grossSale;
  final String postedReturnValue;
  final String netSales;
  final String refundDue;
  final String refundPaid;
  final String pendingRefund;
  final List<ReturnableSaleItem> items;

  factory ReturnableSaleSummary.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data penjualan retur tidak valid.',
      );
    }
    final saleId = _asInt(json['sale_id'] ?? json['id']);
    final saleNumber = _asString(
      json['sale_number'] ?? json['transaction_reference'],
    );
    if (saleId == null || saleNumber == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Identitas penjualan retur tidak lengkap.',
      );
    }

    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems.map(ReturnableSaleItem.fromJson).toList(growable: false)
        : const <ReturnableSaleItem>[];

    final salesOwner = json['sales_owner'];
    final salesOwnerName = salesOwner is Map<String, dynamic>
        ? _asString(salesOwner['name'])
        : _asString(json['sales_owner_name']);

    return ReturnableSaleSummary(
      saleId: saleId,
      saleNumber: saleNumber,
      orderNumber: _asString(json['order_number']),
      customerName:
          _asString(json['customer_name'] ?? json['customer_name_snapshot']) ??
          '-',
      salesOwnerName: salesOwnerName,
      soldAt: _parseDateTime(
        json['finalized_at'] ?? json['sold_at'] ?? json['created_at'],
      ),
      grossSale: DecimalPrice.parseBackendDecimal(json['gross_sale']) ?? '0.00',
      postedReturnValue:
          DecimalPrice.parseBackendDecimal(json['posted_return_value']) ??
          '0.00',
      netSales: DecimalPrice.parseBackendDecimal(json['net_sales']) ?? '0.00',
      refundDue: DecimalPrice.parseBackendDecimal(json['refund_due']) ?? '0.00',
      refundPaid:
          DecimalPrice.parseBackendDecimal(json['refund_paid']) ?? '0.00',
      pendingRefund:
          DecimalPrice.parseBackendDecimal(json['pending_refund']) ?? '0.00',
      items: items,
    );
  }
}

class ReturnPreviewLine {
  const ReturnPreviewLine({
    required this.saleItemId,
    required this.itemCode,
    required this.productName,
    required this.soldPieces,
    required this.previouslyReturnedPieces,
    required this.remainingReturnablePieces,
    required this.returnPieces,
    required this.grossReturnAmount,
    required this.discountAllocated,
    required this.netRefundAmount,
    this.unitCostSnapshot,
    this.costReversalAmount,
  });

  final int saleItemId;
  final String itemCode;
  final String productName;
  final int soldPieces;
  final int previouslyReturnedPieces;
  final int remainingReturnablePieces;
  final int returnPieces;
  final String grossReturnAmount;
  final String discountAllocated;
  final String netRefundAmount;
  final String? unitCostSnapshot;
  final String? costReversalAmount;

  factory ReturnPreviewLine.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Baris preview retur tidak valid.',
      );
    }
    final saleItemId = _asInt(json['sale_item_id']);
    final returnPieces = _asInt(json['return_pieces']);
    final gross = DecimalPrice.parseBackendDecimal(json['gross_return_amount']);
    final discount = DecimalPrice.parseBackendDecimal(
      json['discount_allocated'],
    );
    final net = DecimalPrice.parseBackendDecimal(json['net_refund_amount']);

    if (saleItemId == null ||
        returnPieces == null ||
        gross == null ||
        discount == null ||
        net == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field baris preview retur tidak lengkap.',
      );
    }

    return ReturnPreviewLine(
      saleItemId: saleItemId,
      itemCode:
          _asString(json['item_code'] ?? json['item_code_snapshot']) ?? '',
      productName:
          _asString(json['product_name'] ?? json['product_name_snapshot']) ??
          'Item #$saleItemId',
      soldPieces: _asInt(json['sold_pieces']) ?? 0,
      previouslyReturnedPieces: _asInt(json['previously_returned_pieces']) ?? 0,
      remainingReturnablePieces:
          _asInt(json['remaining_returnable_pieces']) ?? 0,
      returnPieces: returnPieces,
      grossReturnAmount: gross,
      discountAllocated: discount,
      netRefundAmount: net,
      unitCostSnapshot: DecimalPrice.parseBackendDecimal(
        json['unit_cost_snapshot'],
      ),
      costReversalAmount: DecimalPrice.parseBackendDecimal(
        json['cost_reversal_amount'],
      ),
    );
  }
}

class ReturnPreview {
  const ReturnPreview({
    this.sale,
    required this.roundingRule,
    required this.lines,
    required this.totalReturnedPieces,
    required this.grossReturnTotal,
    required this.discountAllocatedTotal,
    required this.refundDue,
    required this.refundRequired,
    this.costReversalTotal,
    required this.previewFingerprint,
  });

  final ReturnableSaleSummary? sale;
  final String roundingRule;
  final List<ReturnPreviewLine> lines;
  final int totalReturnedPieces;
  final String grossReturnTotal;
  final String discountAllocatedTotal;
  final String refundDue;
  final bool refundRequired;
  final String? costReversalTotal;
  final String previewFingerprint;

  factory ReturnPreview.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Preview retur tidak valid.',
      );
    }
    final totals = json['totals'];
    final linesRaw = json['lines'];
    final fingerprint = _asString(json['preview_fingerprint']);

    if (totals is! Map<String, dynamic> ||
        linesRaw is! List ||
        fingerprint == null ||
        fingerprint.isEmpty) {
      throw const InvalidResponseFormatFailure(
        message: 'Struktur preview retur tidak sesuai kontrak.',
      );
    }

    final grossTotal = DecimalPrice.parseBackendDecimal(
      totals['gross_return_total'],
    );
    final discountTotal = DecimalPrice.parseBackendDecimal(
      totals['discount_allocated_total'],
    );
    final refundDue = DecimalPrice.parseBackendDecimal(totals['refund_due']);
    final totalReturnedPieces = _asInt(totals['total_returned_pieces']);

    if (grossTotal == null ||
        discountTotal == null ||
        refundDue == null ||
        totalReturnedPieces == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Ringkasan total preview retur tidak valid.',
      );
    }

    return ReturnPreview(
      sale: json['sale'] is Map<String, dynamic>
          ? ReturnableSaleSummary.fromJson(json['sale'])
          : null,
      roundingRule: _asString(json['rounding_rule']) ?? '',
      lines: linesRaw.map(ReturnPreviewLine.fromJson).toList(growable: false),
      totalReturnedPieces: totalReturnedPieces,
      grossReturnTotal: grossTotal,
      discountAllocatedTotal: discountTotal,
      refundDue: refundDue,
      refundRequired:
          totals['refund_required'] as bool? ?? !DecimalPrice.isZero(refundDue),
      costReversalTotal: DecimalPrice.parseBackendDecimal(
        totals['cost_reversal_total'],
      ),
      previewFingerprint: fingerprint,
    );
  }
}

class SalesReturnItem {
  const SalesReturnItem({
    required this.id,
    required this.saleItemId,
    required this.productId,
    required this.itemCode,
    required this.productName,
    required this.inputUnit,
    required this.piecesPerBox,
    required this.soldPieces,
    required this.returnPieces,
    required this.pendingInspectionPieces,
    required this.sellablePieces,
    required this.unsellablePieces,
    required this.grossReturnAmount,
    required this.discountAllocated,
    required this.netRefundAmount,
    this.unitCostSnapshot,
    this.costReversalAmount,
    this.conditionNotes,
    this.isProductActive = true,
  });

  final int id;
  final int saleItemId;
  final int productId;
  final String itemCode;
  final String productName;
  final String inputUnit;
  final int piecesPerBox;
  final int soldPieces;
  final int returnPieces;
  final int pendingInspectionPieces;
  final int sellablePieces;
  final int unsellablePieces;
  final String grossReturnAmount;
  final String discountAllocated;
  final String netRefundAmount;

  /// Admin-only fields; always `null` for sales responses.
  final String? unitCostSnapshot;
  final String? costReversalAmount;
  final String? conditionNotes;
  final bool isProductActive;

  factory SalesReturnItem.fromJson(
    dynamic json, {
    required bool includeAdminCostFields,
  }) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Item dokumen retur tidak valid.',
      );
    }
    final id = _asInt(
      json['id'] ??
          json['sales_return_item_id'] ??
          json['return_item_id'] ??
          json['sale_item_id'],
    );
    final returnPieces = _asInt(
      json['return_pieces'] ??
          json['returned_pieces'] ??
          json['qty_returned'] ??
          json['quantity'],
    );
    if (returnPieces == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field item dokumen retur tidak lengkap.',
      );
    }
    final resolvedId = id ?? 0;

    return SalesReturnItem(
      id: resolvedId,
      saleItemId: _asInt(json['sale_item_id']) ?? 0,
      productId: _asInt(json['product_id']) ?? 0,
      itemCode:
          _asString(json['item_code'] ?? json['item_code_snapshot']) ?? '',
      productName:
          _asString(json['product_name'] ?? json['product_name_snapshot']) ??
          'Item #$resolvedId',
      inputUnit: _asString(json['input_unit']) ?? 'piece',
      piecesPerBox:
          _asInt(json['pieces_per_box'] ?? json['pieces_per_box_snapshot']) ??
          1,
      soldPieces: _asInt(json['sold_pieces']) ?? returnPieces,
      returnPieces: returnPieces,
      pendingInspectionPieces: _asInt(json['pending_inspection_pieces']) ?? 0,
      sellablePieces: _asInt(json['sellable_pieces']) ?? 0,
      unsellablePieces: _asInt(json['unsellable_pieces']) ?? 0,
      grossReturnAmount:
          DecimalPrice.parseBackendDecimal(json['gross_return_amount']) ??
          '0.00',
      discountAllocated:
          DecimalPrice.parseBackendDecimal(json['discount_allocated']) ??
          '0.00',
      netRefundAmount:
          DecimalPrice.parseBackendDecimal(json['net_refund_amount']) ?? '0.00',
      unitCostSnapshot: includeAdminCostFields
          ? DecimalPrice.parseBackendDecimal(json['unit_cost_snapshot'])
          : null,
      costReversalAmount: includeAdminCostFields
          ? DecimalPrice.parseBackendDecimal(json['cost_reversal_amount'])
          : null,
      conditionNotes: _asString(json['condition_notes']),
      isProductActive: json['is_product_active'] as bool? ?? true,
    );
  }
}

class SalesReturn {
  const SalesReturn({
    required this.id,
    required this.returnNumber,
    required this.saleId,
    required this.saleNumber,
    this.orderNumber,
    required this.customerName,
    this.salesOwnerId,
    this.salesOwnerName,
    this.processedByName,
    required this.status,
    required this.inspectionStatus,
    required this.refundStatus,
    required this.overallStatus,
    required this.version,
    required this.reason,
    this.notes,
    required this.totalReturnedPieces,
    required this.grossReturnTotal,
    required this.discountAllocatedTotal,
    required this.refundDue,
    required this.refundPaid,
    this.refundMethod,
    this.refundCashAmount,
    this.refundTransferAmount,
    this.refundTransferReference,
    this.refundNotes,
    this.refundedByName,
    this.refundedAt,
    this.costReversalTotal,
    this.createdAt,
    this.updatedAt,
    this.items = const <SalesReturnItem>[],
  });

  final int id;
  final String returnNumber;
  final int saleId;
  final String saleNumber;
  final String? orderNumber;
  final String customerName;
  final int? salesOwnerId;
  final String? salesOwnerName;
  final String? processedByName;
  final String status;
  final ReturnInspectionStatus inspectionStatus;
  final ReturnRefundStatus refundStatus;
  final ReturnOverallStatus overallStatus;
  final int version;
  final String reason;
  final String? notes;
  final int totalReturnedPieces;
  final String grossReturnTotal;
  final String discountAllocatedTotal;
  final String refundDue;
  final String refundPaid;
  final RefundMethod? refundMethod;
  final String? refundCashAmount;
  final String? refundTransferAmount;
  final String? refundTransferReference;
  final String? refundNotes;
  final String? refundedByName;
  final DateTime? refundedAt;

  /// Admin-only cost reversal total; always `null` for sales responses.
  final String? costReversalTotal;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final List<SalesReturnItem> items;

  factory SalesReturn.fromJson(
    dynamic json, {
    required bool includeAdminCostFields,
  }) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data retur tidak valid.',
      );
    }
    final id = _asInt(json['id'] ?? json['return_id']);
    final returnNumber = _asString(json['return_number']);
    final saleId = _asInt(json['sale_id']) ?? 0;
    final saleNumber =
        _asString(json['sale_number'] ?? json['transaction_reference']) ?? '-';
    final version = _asInt(json['version']) ?? 1;

    if (id == null || returnNumber == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Identitas dokumen retur tidak lengkap.',
      );
    }

    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
              .map(
                (item) => SalesReturnItem.fromJson(
                  item,
                  includeAdminCostFields: includeAdminCostFields,
                ),
              )
              .toList(growable: false)
        : const <SalesReturnItem>[];

    final salesOwner = json['sales_owner'];
    final processedBy = json['processed_by'];
    final refundedBy = json['refunded_by'];

    return SalesReturn(
      id: id,
      returnNumber: returnNumber,
      saleId: saleId,
      saleNumber: saleNumber,
      orderNumber: _asString(json['order_number']),
      customerName:
          _asString(json['customer_name'] ?? json['customer_name_snapshot']) ??
          '-',
      salesOwnerId: salesOwner is Map<String, dynamic>
          ? _asInt(salesOwner['id'])
          : _asInt(json['sales_owner_id']),
      salesOwnerName: salesOwner is Map<String, dynamic>
          ? _asString(salesOwner['name'])
          : _asString(json['sales_owner_name']),
      processedByName: processedBy is Map<String, dynamic>
          ? _asString(processedBy['name'])
          : _asString(json['processed_by_name']),
      status: _asString(json['status']) ?? 'posted',
      inspectionStatus: ReturnInspectionStatus.fromApi(
        json['inspection_status'],
      ),
      refundStatus: ReturnRefundStatus.fromApi(json['refund_status']),
      overallStatus: ReturnOverallStatus.fromApi(json['overall_status']),
      version: version,
      reason: _asString(json['reason']) ?? '-',
      notes: _asString(json['notes']),
      totalReturnedPieces: _asInt(json['total_returned_pieces']) ?? 0,
      grossReturnTotal:
          DecimalPrice.parseBackendDecimal(json['gross_return_total']) ??
          '0.00',
      discountAllocatedTotal:
          DecimalPrice.parseBackendDecimal(json['discount_allocated_total']) ??
          '0.00',
      refundDue: DecimalPrice.parseBackendDecimal(json['refund_due']) ?? '0.00',
      refundPaid:
          DecimalPrice.parseBackendDecimal(json['refund_paid']) ?? '0.00',
      refundMethod: RefundMethod.tryFromApi(json['refund_method']),
      refundCashAmount: DecimalPrice.parseBackendDecimal(
        json['refund_cash_amount'],
      ),
      refundTransferAmount: DecimalPrice.parseBackendDecimal(
        json['refund_transfer_amount'],
      ),
      refundTransferReference: _asString(json['refund_transfer_reference']),
      refundNotes: _asString(json['refund_notes']),
      refundedByName: refundedBy is Map<String, dynamic>
          ? _asString(refundedBy['name'])
          : _asString(json['refunded_by_name']),
      refundedAt: _parseDateTime(json['refunded_at']),
      costReversalTotal: includeAdminCostFields
          ? DecimalPrice.parseBackendDecimal(json['cost_reversal_total'])
          : null,
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
      items: items,
    );
  }
}

class ReturnPageResult {
  const ReturnPageResult({required this.items, required this.pagination});

  final List<SalesReturn> items;
  final PaginationMeta pagination;
}

class ReturnReceiptItem {
  const ReturnReceiptItem({
    required this.lineNumber,
    required this.itemCode,
    required this.productName,
    required this.returnPieces,
    required this.grossReturnAmount,
    required this.discountAllocated,
    required this.netRefundAmount,
    required this.sellablePieces,
    required this.unsellablePieces,
    required this.pendingInspectionPieces,
  });

  final int lineNumber;
  final String itemCode;
  final String productName;
  final int returnPieces;
  final String grossReturnAmount;
  final String discountAllocated;
  final String netRefundAmount;
  final int sellablePieces;
  final int unsellablePieces;
  final int pendingInspectionPieces;

  factory ReturnReceiptItem.fromJson(dynamic json, int fallbackNumber) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Baris bukti retur tidak valid.',
      );
    }
    return ReturnReceiptItem(
      lineNumber: _asInt(json['line_number']) ?? fallbackNumber,
      itemCode:
          _asString(json['item_code'] ?? json['item_code_snapshot']) ?? '',
      productName:
          _asString(json['product_name'] ?? json['product_name_snapshot']) ??
          'Item #$fallbackNumber',
      returnPieces: _asInt(json['return_pieces']) ?? 0,
      grossReturnAmount:
          DecimalPrice.parseBackendDecimal(json['gross_return_amount']) ??
          '0.00',
      discountAllocated:
          DecimalPrice.parseBackendDecimal(json['discount_allocated']) ??
          '0.00',
      netRefundAmount:
          DecimalPrice.parseBackendDecimal(json['net_refund_amount']) ?? '0.00',
      sellablePieces: _asInt(json['sellable_pieces']) ?? 0,
      unsellablePieces: _asInt(json['unsellable_pieces']) ?? 0,
      pendingInspectionPieces: _asInt(json['pending_inspection_pieces']) ?? 0,
    );
  }
}

class ReturnReceiptData {
  const ReturnReceiptData({
    required this.documentTitle,
    required this.store,
    required this.returnId,
    required this.returnNumber,
    required this.saleNumber,
    this.orderNumber,
    required this.returnedAt,
    required this.customerName,
    this.salesOwnerName,
    this.processedByName,
    required this.reason,
    this.notes,
    required this.inspectionStatus,
    required this.refundStatus,
    required this.overallStatus,
    required this.items,
    required this.grossReturnTotal,
    required this.discountAllocatedTotal,
    required this.refundDue,
    required this.refundPaid,
    this.refundMethod,
    this.refundCashAmount,
    this.refundTransferAmount,
    this.refundTransferReference,
    this.refundedAt,
    this.refundedByName,
  });

  final String documentTitle;
  final InvoiceStore store;
  final int returnId;
  final String returnNumber;
  final String saleNumber;
  final String? orderNumber;
  final DateTime returnedAt;
  final String customerName;
  final String? salesOwnerName;
  final String? processedByName;
  final String reason;
  final String? notes;
  final ReturnInspectionStatus inspectionStatus;
  final ReturnRefundStatus refundStatus;
  final ReturnOverallStatus overallStatus;
  final List<ReturnReceiptItem> items;
  final String grossReturnTotal;
  final String discountAllocatedTotal;
  final String refundDue;
  final String refundPaid;
  final RefundMethod? refundMethod;
  final String? refundCashAmount;
  final String? refundTransferAmount;
  final String? refundTransferReference;
  final DateTime? refundedAt;
  final String? refundedByName;

  String get safePdfFilename {
    final sanitized = returnNumber.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '-');
    return 'bukti-retur-$sanitized.pdf';
  }

  factory ReturnReceiptData.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data bukti retur tidak valid.',
      );
    }

    final returnObj = json['return'] is Map<String, dynamic>
        ? json['return'] as Map<String, dynamic>
        : json['header'] is Map<String, dynamic>
        ? json['header'] as Map<String, dynamic>
        : json;
    final totalsObj = json['totals'] is Map<String, dynamic>
        ? json['totals'] as Map<String, dynamic>
        : returnObj;
    final refundObj = json['refund'] is Map<String, dynamic>
        ? json['refund'] as Map<String, dynamic>
        : returnObj;

    final returnNumber = _asString(
      returnObj['return_number'] ??
          returnObj['return_reference'] ??
          json['return_number'] ??
          json['return_reference'],
    );
    final itemsRaw = json['items'] ?? returnObj['items'] ?? json['lines'];
    if (returnNumber == null || itemsRaw is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Struktur bukti retur tidak sesuai kontrak.',
      );
    }

    final storeRaw = json['store'];
    final store = storeRaw is Map<String, dynamic>
        ? InvoiceStore.fromJson(storeRaw)
        : const InvoiceStore(name: 'Kelvin Toys');

    final items = <ReturnReceiptItem>[];
    for (var i = 0; i < itemsRaw.length; i++) {
      items.add(ReturnReceiptItem.fromJson(itemsRaw[i], i + 1));
    }

    final salesOwner = returnObj['sales_owner'] ?? json['sales_owner'];
    final processedBy = returnObj['processed_by'] ?? json['processed_by'];
    final refundedBy = refundObj['refunded_by'] ?? json['refunded_by'];

    return ReturnReceiptData(
      documentTitle:
          _asString(json['document_title'] ?? returnObj['document_title']) ??
          'Bukti Retur',
      store: store,
      returnId:
          _asInt(returnObj['return_id'] ?? returnObj['id'] ?? json['id']) ?? 0,
      returnNumber: returnNumber,
      saleNumber:
          _asString(
            returnObj['sale_number'] ??
                returnObj['transaction_reference'] ??
                json['sale_number'] ??
                json['transaction_reference'],
          ) ??
          '-',
      orderNumber: _asString(returnObj['order_number'] ?? json['order_number']),
      returnedAt:
          _parseDateTime(
            returnObj['returned_at'] ??
                returnObj['created_at'] ??
                json['returned_at'] ??
                json['created_at'],
          ) ??
          DateTime.now(),
      customerName:
          _asString(
            returnObj['customer_name'] ??
                returnObj['customer_name_snapshot'] ??
                json['customer_name'] ??
                json['customer_name_snapshot'],
          ) ??
          '-',
      salesOwnerName: salesOwner is Map<String, dynamic>
          ? _asString(salesOwner['name'])
          : _asString(
              returnObj['sales_owner_name'] ?? json['sales_owner_name'],
            ),
      processedByName: processedBy is Map<String, dynamic>
          ? _asString(processedBy['name'])
          : _asString(
              returnObj['processed_by_name'] ?? json['processed_by_name'],
            ),
      reason: _asString(returnObj['reason'] ?? json['reason']) ?? '-',
      notes: _asString(returnObj['notes'] ?? json['notes']),
      inspectionStatus: ReturnInspectionStatus.fromApi(
        returnObj['inspection_status'] ?? json['inspection_status'],
      ),
      refundStatus: ReturnRefundStatus.fromApi(
        refundObj['refund_status'] ??
            returnObj['refund_status'] ??
            json['refund_status'],
      ),
      overallStatus: ReturnOverallStatus.fromApi(
        returnObj['overall_status'] ?? json['overall_status'],
      ),
      items: items,
      grossReturnTotal:
          DecimalPrice.parseBackendDecimal(
            totalsObj['gross_return_total'] ?? json['gross_return_total'],
          ) ??
          '0.00',
      discountAllocatedTotal:
          DecimalPrice.parseBackendDecimal(
            totalsObj['discount_allocated_total'] ??
                json['discount_allocated_total'],
          ) ??
          '0.00',
      refundDue:
          DecimalPrice.parseBackendDecimal(
            totalsObj['refund_due'] ??
                refundObj['refund_due'] ??
                json['refund_due'],
          ) ??
          '0.00',
      refundPaid:
          DecimalPrice.parseBackendDecimal(
            refundObj['refund_paid'] ??
                totalsObj['refund_paid'] ??
                json['refund_paid'],
          ) ??
          '0.00',
      refundMethod: RefundMethod.tryFromApi(
        refundObj['refund_method'] ?? json['refund_method'],
      ),
      refundCashAmount: DecimalPrice.parseBackendDecimal(
        refundObj['refund_cash_amount'] ??
            refundObj['cash_amount'] ??
            json['refund_cash_amount'],
      ),
      refundTransferAmount: DecimalPrice.parseBackendDecimal(
        refundObj['refund_transfer_amount'] ??
            refundObj['transfer_amount'] ??
            json['refund_transfer_amount'],
      ),
      refundTransferReference: _asString(
        refundObj['refund_transfer_reference'] ??
            refundObj['transfer_reference'] ??
            json['refund_transfer_reference'],
      ),
      refundedAt: _parseDateTime(
        refundObj['refunded_at'] ?? json['refunded_at'],
      ),
      refundedByName: refundedBy is Map<String, dynamic>
          ? _asString(refundedBy['name'])
          : _asString(
              refundObj['refunded_by_name'] ?? json['refunded_by_name'],
            ),
    );
  }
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
