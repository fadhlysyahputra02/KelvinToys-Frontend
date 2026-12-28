import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../inventory/domain/stock_receipt.dart';
import '../../orders/domain/order.dart';
import '../../stock_locations/domain/stock_location.dart';
import 'sale.dart';

class InvoiceStore {
  const InvoiceStore({required this.name, this.address, this.phone});

  final String name;
  final String? address;
  final String? phone;

  factory InvoiceStore.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data toko pada invoice tidak valid.',
      );
    }
    final name = json['name'];
    if (name is! String || name.trim().isEmpty) {
      throw const InvalidResponseFormatFailure(
        message: 'Nama toko pada invoice tidak valid.',
      );
    }
    final address = json['address'];
    final phone = json['phone'];
    return InvoiceStore(
      name: name.trim(),
      address: address is String && address.trim().isNotEmpty
          ? address.trim()
          : null,
      phone: phone is String && phone.trim().isNotEmpty ? phone.trim() : null,
    );
  }
}

class InvoiceItem {
  const InvoiceItem({
    required this.lineNumber,
    required this.itemCode,
    required this.name,
    required this.quantity,
    required this.unit,
    required this.piecesPerBox,
    required this.totalPieces,
    required this.unitPrice,
    required this.grossLineAmount,
    required this.discountAmount,
    required this.netLineAmount,
    this.allocations = const <StockAllocation>[],
  });

  final int lineNumber;
  final String itemCode;
  final String name;
  final int quantity;
  final StockInputUnit unit;
  final int piecesPerBox;
  final int totalPieces;
  final String unitPrice;
  final String grossLineAmount;
  final String discountAmount;
  final String netLineAmount;

  /// Alokasi per lokasi untuk checklist gudang terpisah. Struk konsumen
  /// tetap satu agregat dan tidak menampilkan rincian ini.
  final List<StockAllocation> allocations;

  factory InvoiceItem.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Item invoice tidak valid.',
      );
    }
    final lineNumber = json['line_number'];
    final itemCode = json['item_code'];
    final name = json['name'];
    final quantity = json['quantity'];
    final unit = StockInputUnit.fromApiValue(json['unit']);
    final ppb = json['pieces_per_box'];
    final totalPcs = json['total_pieces'];
    final unitPrice = DecimalPrice.parseBackendDecimal(json['unit_price']);
    final gross = DecimalPrice.parseBackendDecimal(json['gross_line_amount']);
    final discount = DecimalPrice.parseBackendDecimal(json['discount_amount']);
    final net = DecimalPrice.parseBackendDecimal(json['net_line_amount']);

    if (lineNumber is! int ||
        itemCode is! String ||
        name is! String ||
        quantity is! int ||
        ppb is! int ||
        totalPcs is! int ||
        unitPrice == null ||
        gross == null ||
        discount == null ||
        net == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field item invoice tidak sesuai kontrak.',
      );
    }

    return InvoiceItem(
      lineNumber: lineNumber,
      itemCode: itemCode.trim(),
      name: name.trim(),
      quantity: quantity,
      unit: unit,
      piecesPerBox: ppb,
      totalPieces: totalPcs,
      unitPrice: unitPrice,
      grossLineAmount: gross,
      discountAmount: discount,
      netLineAmount: net,
      allocations: StockAllocation.listFromJson(json['allocations']),
    );
  }
}

class InvoiceTotals {
  const InvoiceTotals({
    required this.subtotalBeforeDiscount,
    required this.discountTotal,
    required this.netTotal,
    required this.paymentMethod,
    required this.cashApplied,
    required this.transferAmount,
    required this.cashTendered,
    required this.changeAmount,
    this.transferReference,
    this.paidAt,
  });

  final String subtotalBeforeDiscount;
  final String discountTotal;
  final String netTotal;
  final PaymentMethod paymentMethod;
  final String cashApplied;
  final String transferAmount;
  final String cashTendered;
  final String changeAmount;
  final String? transferReference;
  final String? paidAt;

  factory InvoiceTotals.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Ringkasan total invoice tidak valid.',
      );
    }
    final subtotal = DecimalPrice.parseBackendDecimal(
      json['subtotal_before_discount'],
    );
    final discount = DecimalPrice.parseBackendDecimal(json['discount_total']);
    final net = DecimalPrice.parseBackendDecimal(json['net_total']);
    final method = PaymentMethod.fromApiValue(json['payment_method']);
    final cashApplied = DecimalPrice.parseBackendDecimal(json['cash_applied']);
    final transfer = DecimalPrice.parseBackendDecimal(json['transfer_amount']);
    final tendered = DecimalPrice.parseBackendDecimal(json['cash_tendered']);
    final change = DecimalPrice.parseBackendDecimal(json['change_amount']);

    if (subtotal == null ||
        discount == null ||
        net == null ||
        cashApplied == null ||
        transfer == null ||
        tendered == null ||
        change == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field total invoice tidak sesuai kontrak.',
      );
    }

    final rawRef = json['transfer_reference'];
    final rawPaidAt = json['paid_at'];
    return InvoiceTotals(
      subtotalBeforeDiscount: subtotal,
      discountTotal: discount,
      netTotal: net,
      paymentMethod: method,
      cashApplied: cashApplied,
      transferAmount: transfer,
      cashTendered: tendered,
      changeAmount: change,
      transferReference: rawRef is String && rawRef.trim().isNotEmpty
          ? rawRef.trim()
          : null,
      paidAt: rawPaidAt is String && rawPaidAt.trim().isNotEmpty
          ? rawPaidAt.trim()
          : null,
    );
  }
}

class InvoiceData {
  const InvoiceData({
    required this.store,
    required this.transactionId,
    required this.transactionReference,
    required this.orderId,
    this.transactionAt,
    required this.displayTimezone,
    required this.customerName,
    this.customerType,
    this.salesName,
    required this.salesNameIsSnapshot,
    required this.items,
    required this.itemCount,
    required this.totals,
    this.hasReturns = false,
  });

  final InvoiceStore store;
  final int transactionId;
  final String transactionReference;
  final int orderId;
  final String? transactionAt;
  final String displayTimezone;
  final String customerName;
  final OrderCustomerType? customerType;
  final String? salesName;
  final bool salesNameIsSnapshot;
  final List<InvoiceItem> items;
  final int itemCount;
  final InvoiceTotals totals;
  final bool hasReturns;

  /// Safe filename derived from internal reference/date, never raw customer name.
  String get safePdfFilename {
    final sanitizedRef = transactionReference.replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '-',
    );
    return 'invoice-$sanitizedRef.pdf';
  }

  /// Safe filename for combined customer invoice + warehouse checklist PDF.
  String get safeCombinedPdfFilename {
    final sanitizedRef = transactionReference.replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '-',
    );
    return 'invoice-checklist-$sanitizedRef.pdf';
  }

  factory InvoiceData.fromEnvelope(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons invoice tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" invoice tidak valid.',
      );
    }
    return InvoiceData.fromJson(data);
  }

  factory InvoiceData.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data invoice tidak valid.',
      );
    }
    final txId = json['transaction_id'];
    final txRef = json['transaction_reference'];
    final orderId = json['order_id'];
    final tz = json['display_timezone'];
    final customerName = json['customer_name'];
    final rawItems = json['items'];
    final itemCount = json['item_count'];

    if (txId is! int ||
        txRef is! String ||
        txRef.trim().isEmpty ||
        orderId is! int ||
        tz is! String ||
        customerName is! String ||
        rawItems is! List ||
        itemCount is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Field invoice tidak sesuai kontrak.',
      );
    }

    final rawTxAt = json['transaction_at'];
    final rawSales = json['sales_name'];
    final rawReturnCount = json['return_count'] ?? json['returns_count'];
    final hasReturns =
        json['has_returns'] == true ||
        (rawReturnCount is int && rawReturnCount > 0);

    return InvoiceData(
      store: InvoiceStore.fromJson(json['store']),
      transactionId: txId,
      transactionReference: txRef.trim(),
      orderId: orderId,
      transactionAt: rawTxAt is String && rawTxAt.trim().isNotEmpty
          ? rawTxAt.trim()
          : null,
      displayTimezone: tz.trim(),
      customerName: customerName.trim(),
      customerType: OrderCustomerType.tryFromApiValue(json['customer_type']),
      salesName: rawSales is String && rawSales.trim().isNotEmpty
          ? rawSales.trim()
          : null,
      salesNameIsSnapshot: json['sales_name_is_snapshot'] == true,
      items: rawItems.map(InvoiceItem.fromJson).toList(),
      itemCount: itemCount,
      totals: InvoiceTotals.fromJson(json['totals']),
      hasReturns: hasReturns,
    );
  }
}
