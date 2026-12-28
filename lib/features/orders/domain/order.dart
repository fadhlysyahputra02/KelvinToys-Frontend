import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../inventory/domain/stock_receipt.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../../stock_locations/domain/stock_location.dart';

enum OrderStatus {
  draft,
  confirmed,
  finalized,
  cancelled;

  String get apiValue => switch (this) {
    OrderStatus.draft => 'draft',
    OrderStatus.confirmed => 'confirmed',
    OrderStatus.finalized => 'finalized',
    OrderStatus.cancelled => 'cancelled',
  };

  String get displayLabel => switch (this) {
    OrderStatus.draft => 'Draft',
    OrderStatus.confirmed => 'Dikonfirmasi (Booking)',
    OrderStatus.finalized => 'Selesai (Final)',
    OrderStatus.cancelled => 'Dibatalkan',
  };

  static OrderStatus fromApiValue(dynamic value) {
    return switch (value) {
      'draft' => OrderStatus.draft,
      'confirmed' => OrderStatus.confirmed,
      'finalized' => OrderStatus.finalized,
      'cancelled' => OrderStatus.cancelled,
      _ => throw const InvalidResponseFormatFailure(
        message: 'Status pesanan tidak valid.',
      ),
    };
  }
}

enum OrderCustomerType {
  master,
  manual;

  static OrderCustomerType? tryFromApiValue(dynamic value) {
    return switch (value) {
      'master' => OrderCustomerType.master,
      'manual' => OrderCustomerType.manual,
      _ => null,
    };
  }
}

class OrderUserSummary {
  const OrderUserSummary({
    required this.id,
    required this.name,
    required this.username,
  });

  final int id;
  final String name;
  final String username;

  static OrderUserSummary? tryFromJson(dynamic json) {
    if (json is! Map<String, dynamic>) return null;
    final id = json['id'];
    final name = json['name'];
    if (id is! int || name is! String || name.trim().isEmpty) return null;
    final username = json['username'];
    return OrderUserSummary(
      id: id,
      name: name.trim(),
      username: username is String ? username.trim() : '-',
    );
  }
}

class OrderItem {
  const OrderItem({
    required this.id,
    required this.productId,
    required this.itemCode,
    required this.productName,
    required this.inputQuantity,
    required this.inputUnit,
    required this.snapshotPiecesPerBox,
    required this.totalPieces,
    required this.unitPriceSnapshot,
    required this.lineTotal,
    this.reservedPieces = 0,
    this.allocations = const <StockAllocation>[],
  });

  final int id;
  final int productId;
  final String itemCode;
  final String productName;
  final int inputQuantity;
  final StockInputUnit inputUnit;
  final int snapshotPiecesPerBox;
  final int totalPieces;
  final String unitPriceSnapshot;
  final String lineTotal;
  final int reservedPieces;

  /// Alokasi store dulu lalu gudang luar (diputuskan backend).
  final List<StockAllocation> allocations;

  String get formattedUnitPrice => DecimalPrice.formatIdr(unitPriceSnapshot);
  String get formattedLineTotal => DecimalPrice.formatIdr(lineTotal);

  factory OrderItem.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data item pesanan tidak valid.',
      );
    }

    final id = json['id'];
    final productId = json['product_id'];
    final inputQty = json['input_quantity'];
    final inputUnit = StockInputUnit.fromApiValue(json['input_unit']);
    final ppb = json['snapshot_pieces_per_box'] ?? json['pieces_per_box'];
    final totalPcs = json['total_pieces'];
    final unitPrice = DecimalPrice.parseBackendDecimal(
      json['unit_price_snapshot'],
    );
    final lineTotal = DecimalPrice.parseBackendDecimal(json['line_total']);

    if (id is! int ||
        (productId != null && productId is! int) ||
        inputQty is! int ||
        ppb is! int ||
        totalPcs is! int ||
        unitPrice == null ||
        lineTotal == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field item pesanan tidak sesuai kontrak.',
      );
    }

    final product = json['product'];
    final itemCode =
        (json['item_code_snapshot'] ??
                json['product_code_snapshot'] ??
                json['item_code'] ??
                json['product_code'] ??
                (product is Map<String, dynamic> ? product['item_code'] : null))
            as String?;
    final productName =
        (json['product_name_snapshot'] ??
                json['product_name'] ??
                json['name'] ??
                (product is Map<String, dynamic> ? product['name'] : null))
            as String?;

    final rawReserved = json['reserved_pieces'];

    return OrderItem(
      id: id,
      productId: productId is int ? productId : 0,
      itemCode: itemCode?.trim().isNotEmpty == true
          ? itemCode!.trim()
          : '#$productId',
      productName: productName?.trim().isNotEmpty == true
          ? productName!.trim()
          : 'Produk #$productId',
      inputQuantity: inputQty,
      inputUnit: inputUnit,
      snapshotPiecesPerBox: ppb,
      totalPieces: totalPcs,
      unitPriceSnapshot: unitPrice,
      lineTotal: lineTotal,
      reservedPieces: rawReserved is int ? rawReserved : 0,
      allocations: StockAllocation.listFromJson(json['allocations']),
    );
  }
}

class Order {
  const Order({
    required this.id,
    required this.orderNumber,
    required this.status,
    required this.version,
    this.holdRevision = 1,
    this.saleId,
    required this.customerId,
    required this.customerType,
    required this.customerNameSnapshot,
    required this.notes,
    required this.totalAmount,
    required this.owner,
    required this.updatedBy,
    required this.cancelledBy,
    required this.lastRevisionReason,
    required this.cancellationReason,
    required this.confirmedAt,
    required this.cancelledAt,
    required this.createdAt,
    required this.updatedAt,
    required this.items,
  });

  final int id;
  final String orderNumber;
  final OrderStatus status;
  final int version;
  final int holdRevision;
  final int? saleId;
  final int? customerId;
  final OrderCustomerType? customerType;
  final String? customerNameSnapshot;
  final String? notes;
  final String totalAmount;
  final OrderUserSummary? owner;
  final OrderUserSummary? updatedBy;
  final OrderUserSummary? cancelledBy;
  final String? lastRevisionReason;
  final String? cancellationReason;
  final DateTime? confirmedAt;
  final DateTime? cancelledAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final List<OrderItem> items;

  String get formattedTotalAmount => DecimalPrice.formatIdr(totalAmount);

  String get displayCustomerName {
    final name = customerNameSnapshot?.trim();
    if (name != null && name.isNotEmpty) return name;
    return 'Belum dipilih';
  }

  factory Order.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data pesanan tidak valid.',
      );
    }

    final id = json['id'];
    final orderNumber = json['order_number'];
    final status = OrderStatus.fromApiValue(json['status']);
    final version = json['version'];
    final totalAmount = DecimalPrice.parseBackendDecimal(json['total_amount']);

    if (id is! int ||
        orderNumber is! String ||
        orderNumber.trim().isEmpty ||
        version is! int ||
        totalAmount == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field pesanan tidak sesuai kontrak.',
      );
    }

    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems.map(OrderItem.fromJson).toList()
        : const <OrderItem>[];

    final rawName = json['customer_name_snapshot'];
    final rawNotes = json['notes'];
    final rawRevReason =
        json['last_revision_reason'] ?? json['revision_reason'];
    final rawCancelReason =
        json['cancellation_reason'] ?? json['cancel_reason'];

    final rawHoldRevision = json['hold_revision'];
    return Order(
      id: id,
      orderNumber: orderNumber.trim(),
      status: status,
      version: version,
      holdRevision: rawHoldRevision is int ? rawHoldRevision : 1,
      saleId: json['sale_id'] is int ? json['sale_id'] as int : null,
      customerId: json['customer_id'] is int
          ? json['customer_id'] as int
          : null,
      customerType: OrderCustomerType.tryFromApiValue(json['customer_type']),
      customerNameSnapshot: rawName is String && rawName.trim().isNotEmpty
          ? rawName.trim()
          : null,
      notes: rawNotes is String && rawNotes.trim().isNotEmpty
          ? rawNotes.trim()
          : null,
      totalAmount: totalAmount,
      owner: OrderUserSummary.tryFromJson(json['owner'] ?? json['sales']),
      updatedBy: OrderUserSummary.tryFromJson(
        json['updated_by'] ?? json['revised_by'] ?? json['admin_modifier'],
      ),
      cancelledBy: OrderUserSummary.tryFromJson(json['cancelled_by']),
      lastRevisionReason:
          rawRevReason is String && rawRevReason.trim().isNotEmpty
          ? rawRevReason.trim()
          : null,
      cancellationReason:
          rawCancelReason is String && rawCancelReason.trim().isNotEmpty
          ? rawCancelReason.trim()
          : null,
      confirmedAt: _parseDate(json['confirmed_at']),
      cancelledAt: _parseDate(json['cancelled_at']),
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
      items: items,
    );
  }

  static DateTime? _parseDate(dynamic value) {
    if (value is String && value.trim().isNotEmpty) {
      return DateTime.tryParse(value.trim());
    }
    return null;
  }
}

class OrderMutationResult {
  const OrderMutationResult({
    required this.order,
    required this.idempotentReplay,
  });

  final Order order;
  final bool idempotentReplay;

  factory OrderMutationResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons pesanan tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" pesanan tidak valid.',
      );
    }
    return OrderMutationResult(
      order: Order.fromJson(data['order'] ?? data),
      idempotentReplay: data['idempotent_replay'] == true,
    );
  }
}

class OrderPageResult {
  const OrderPageResult({required this.items, required this.pagination});

  final List<Order> items;
  final PaginationMeta pagination;

  factory OrderPageResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons daftar pesanan tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Struktur pagination daftar pesanan tidak sesuai.',
      );
    }
    final items = data['items'];
    final pagination = data['pagination'];
    if (items is! List || pagination is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Struktur pagination daftar pesanan tidak sesuai.',
      );
    }
    return OrderPageResult(
      items: items.map(Order.fromJson).toList(),
      pagination: PaginationMeta.fromJson(pagination),
    );
  }
}

class OrderItemInput {
  const OrderItemInput({
    required this.productId,
    required this.inputQuantity,
    required this.inputUnit,
    this.expectedPiecesPerBox,
    this.expectedUnitPrice,
  });

  final int productId;
  final int inputQuantity;
  final StockInputUnit inputUnit;
  final int? expectedPiecesPerBox;
  final String? expectedUnitPrice;

  Map<String, dynamic> toDraftJson() => <String, dynamic>{
    'product_id': productId,
    'input_quantity': inputQuantity,
    'input_unit': inputUnit.apiValue,
  };

  Map<String, dynamic> toAdminReviseJson() => <String, dynamic>{
    'product_id': productId,
    'input_quantity': inputQuantity,
    'input_unit': inputUnit.apiValue,
    if (expectedPiecesPerBox != null)
      'expected_pieces_per_box': expectedPiecesPerBox,
    if (expectedUnitPrice != null) 'expected_unit_price': expectedUnitPrice,
  };
}

class ProductBookingEntry {
  const ProductBookingEntry({
    required this.salesName,
    required this.reservedPieces,
  });

  final String salesName;
  final int reservedPieces;

  factory ProductBookingEntry.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data ringkasan booking tidak valid.',
      );
    }
    final salesName = json['sales_name'];
    final reservedPieces = json['reserved_pieces'];
    if (salesName is! String || reservedPieces is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Field ringkasan booking tidak sesuai kontrak.',
      );
    }
    return ProductBookingEntry(
      salesName: salesName.trim(),
      reservedPieces: reservedPieces,
    );
  }
}

class ProductBookingsSummary {
  const ProductBookingsSummary({
    required this.productId,
    required this.itemCode,
    required this.productName,
    required this.sellableStock,
    required this.reservedStock,
    required this.availableStock,
    required this.bookings,
  });

  final int productId;
  final String itemCode;
  final String productName;
  final int sellableStock;
  final int reservedStock;
  final int availableStock;
  final List<ProductBookingEntry> bookings;

  factory ProductBookingsSummary.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons ringkasan booking tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" ringkasan booking tidak valid.',
      );
    }
    final product = data['product'];
    if (product is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "product" ringkasan booking tidak valid.',
      );
    }
    final id = product['id'];
    final itemCode = product['item_code'];
    final name = product['name'];
    final sellable = product['sellable_stock'];
    final reserved = product['reserved_stock'];
    final available = product['available_stock'];
    if (id is! int ||
        itemCode is! String ||
        name is! String ||
        sellable is! int ||
        reserved is! int ||
        available is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Field produk pada ringkasan booking tidak sesuai kontrak.',
      );
    }
    final rawBookings = data['bookings'];
    final bookings = rawBookings is List
        ? rawBookings.map(ProductBookingEntry.fromJson).toList()
        : const <ProductBookingEntry>[];

    return ProductBookingsSummary(
      productId: id,
      itemCode: itemCode.trim(),
      productName: name.trim(),
      sellableStock: sellable,
      reservedStock: reserved,
      availableStock: available,
      bookings: bookings,
    );
  }
}

class StockHold {
  const StockHold({
    required this.id,
    required this.productId,
    required this.heldPieces,
    required this.status,
    required this.holdRevision,
    required this.expiresAt,
  });

  final int id;
  final int productId;
  final int heldPieces;
  final String status;
  final int holdRevision;
  final DateTime? expiresAt;

  bool get isActive => status == 'active';

  static StockHold? tryFromJson(dynamic json) {
    if (json is! Map<String, dynamic>) return null;
    final id = json['id'];
    final productId = json['product_id'];
    final heldPieces = json['held_pieces'];
    final status = json['status'];
    final holdRevision = json['hold_revision'];
    if (id is! int ||
        productId is! int ||
        heldPieces is! int ||
        status is! String ||
        holdRevision is! int) {
      return null;
    }
    return StockHold(
      id: id,
      productId: productId,
      heldPieces: heldPieces,
      status: status.trim(),
      holdRevision: holdRevision,
      expiresAt: json['expires_at'] is String
          ? DateTime.tryParse((json['expires_at'] as String).trim())
          : null,
    );
  }
}

class HoldLineResult {
  const HoldLineResult({
    required this.order,
    required this.hold,
    required this.maxAvailablePieces,
    required this.serverTime,
    required this.idempotentReplay,
  });

  final Order order;
  final StockHold? hold;
  final int? maxAvailablePieces;
  final DateTime? serverTime;
  final bool idempotentReplay;

  factory HoldLineResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons hold stok tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" hold stok tidak valid.',
      );
    }
    return HoldLineResult(
      order: Order.fromJson(data['order']),
      hold: StockHold.tryFromJson(data['hold']),
      maxAvailablePieces: data['max_available_pieces'] is int
          ? data['max_available_pieces'] as int
          : null,
      serverTime: data['server_time'] is String
          ? DateTime.tryParse((data['server_time'] as String).trim())
          : null,
      idempotentReplay: data['idempotent_replay'] == true,
    );
  }
}

class HoldHeartbeatResult {
  const HoldHeartbeatResult({
    required this.orderId,
    required this.activeHoldsCount,
    required this.expiresAt,
    required this.serverTime,
  });

  final int orderId;
  final int activeHoldsCount;
  final DateTime? expiresAt;
  final DateTime? serverTime;

  factory HoldHeartbeatResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons heartbeat hold tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" heartbeat hold tidak valid.',
      );
    }
    final orderId = data['order_id'];
    final activeCount = data['active_holds_count'];
    if (orderId is! int || activeCount is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Field heartbeat hold tidak sesuai kontrak.',
      );
    }
    return HoldHeartbeatResult(
      orderId: orderId,
      activeHoldsCount: activeCount,
      expiresAt: data['expires_at'] is String
          ? DateTime.tryParse((data['expires_at'] as String).trim())
          : null,
      serverTime: data['server_time'] is String
          ? DateTime.tryParse((data['server_time'] as String).trim())
          : null,
    );
  }
}
