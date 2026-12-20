import '../../../core/network/api_failure.dart';

/// Model role gudang: checklist pengambilan barang + barang qty-only.
/// Payload backend sengaja tanpa harga/modal untuk role ini.

enum WarehouseChecklistStatus {
  pending,
  inProgress,
  completed;

  String get displayLabel => switch (this) {
    WarehouseChecklistStatus.pending => 'Belum dicek',
    WarehouseChecklistStatus.inProgress => 'Sedang dicek',
    WarehouseChecklistStatus.completed => 'Selesai dicek',
  };

  static WarehouseChecklistStatus fromApiValue(dynamic value) {
    return switch (value) {
      'in_progress' => WarehouseChecklistStatus.inProgress,
      'completed' => WarehouseChecklistStatus.completed,
      _ => WarehouseChecklistStatus.pending,
    };
  }
}

class WarehouseActorRef {
  const WarehouseActorRef({required this.id, this.name, this.username});

  final int id;
  final String? name;
  final String? username;

  String get displayName {
    final n = name?.trim();
    if (n != null && n.isNotEmpty) return n;
    final u = username?.trim();
    if (u != null && u.isNotEmpty) return u;
    return 'Pengguna #$id';
  }

  static WarehouseActorRef? fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['id'] is! int) return null;
    return WarehouseActorRef(
      id: json['id'] as int,
      name: json['name'] is String ? json['name'] as String : null,
      username: json['username'] is String ? json['username'] as String : null,
    );
  }
}

class WarehouseChecklistSummary {
  const WarehouseChecklistSummary({
    required this.orderId,
    required this.orderNumber,
    required this.orderStatus,
    required this.customerName,
    required this.status,
    required this.totalItems,
    required this.checkedItems,
    this.salesOwner,
    this.saleNumber,
    this.confirmedAt,
    this.finalizedAt,
    this.completedBy,
    this.completedAt,
    this.notes,
  });

  final int orderId;
  final String orderNumber;

  /// `confirmed` (terkonfirmasi) atau `finalized` (final/lunas).
  final String orderStatus;
  final String customerName;
  final WarehouseChecklistStatus status;
  final int totalItems;
  final int checkedItems;
  final WarehouseActorRef? salesOwner;
  final String? saleNumber;
  final DateTime? confirmedAt;
  final DateTime? finalizedAt;
  final WarehouseActorRef? completedBy;
  final DateTime? completedAt;
  final String? notes;

  bool get isFinalized => orderStatus == 'finalized';
  bool get isCompleted => status == WarehouseChecklistStatus.completed;
  double get progress =>
      totalItems <= 0 ? 0 : (checkedItems / totalItems).clamp(0, 1).toDouble();

  String get orderStatusLabel =>
      isFinalized ? 'Final / Lunas' : 'Terkonfirmasi';

  factory WarehouseChecklistSummary.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data checklist gudang tidak valid.',
      );
    }
    final checklist = json['checklist'];
    if (json['order_id'] is! int || checklist is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field checklist gudang tidak valid.',
      );
    }
    return WarehouseChecklistSummary(
      orderId: json['order_id'] as int,
      orderNumber: _stringOr(json['order_number'], '-'),
      orderStatus: _stringOr(json['order_status'], 'confirmed'),
      customerName: _stringOr(json['customer_name_snapshot'], '-'),
      status: WarehouseChecklistStatus.fromApiValue(checklist['status']),
      totalItems: _intOr(checklist['total_items'], 0),
      checkedItems: _intOr(checklist['checked_items'], 0),
      salesOwner: WarehouseActorRef.fromJson(json['sales_owner']),
      saleNumber: json['sale_number'] is String
          ? json['sale_number'] as String
          : null,
      confirmedAt: _dateOrNull(json['confirmed_at']),
      finalizedAt: _dateOrNull(json['finalized_at']),
      completedBy: WarehouseActorRef.fromJson(checklist['completed_by']),
      completedAt: _dateOrNull(checklist['completed_at']),
      notes: json['notes'] is String ? json['notes'] as String : null,
    );
  }
}

class WarehouseChecklistItem {
  const WarehouseChecklistItem({
    required this.id,
    required this.productId,
    required this.itemCode,
    required this.productName,
    required this.inputQuantity,
    required this.inputUnit,
    required this.snapshotPiecesPerBox,
    required this.totalPieces,
    required this.isChecked,
    this.checkedBy,
    this.checkedAt,
  });

  final int id;
  final int productId;
  final String itemCode;
  final String productName;
  final int inputQuantity;

  /// `box` (dus) atau `pcs`.
  final String inputUnit;
  final int snapshotPiecesPerBox;
  final int totalPieces;
  final bool isChecked;
  final WarehouseActorRef? checkedBy;
  final DateTime? checkedAt;

  String get qtyLabel {
    final unit = inputUnit == 'box' ? 'dus' : 'pcs';
    if (inputUnit == 'box') {
      return '$inputQuantity $unit ($totalPieces pcs • $snapshotPiecesPerBox pcs/dus)';
    }
    return '$inputQuantity $unit';
  }

  factory WarehouseChecklistItem.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['id'] is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Item checklist gudang tidak valid.',
      );
    }
    return WarehouseChecklistItem(
      id: json['id'] as int,
      productId: _intOr(json['product_id'], 0),
      itemCode: _stringOr(json['item_code_snapshot'], '-'),
      productName: _stringOr(json['product_name_snapshot'], '-'),
      inputQuantity: _intOr(json['input_quantity'], 0),
      inputUnit: _stringOr(json['input_unit'], 'pcs'),
      snapshotPiecesPerBox: _intOr(json['snapshot_pieces_per_box'], 1),
      totalPieces: _intOr(json['total_pieces'], 0),
      isChecked: json['is_checked'] == true,
      checkedBy: WarehouseActorRef.fromJson(json['checked_by']),
      checkedAt: _dateOrNull(json['checked_at']),
    );
  }
}

class WarehouseChecklistDetail {
  const WarehouseChecklistDetail({required this.summary, required this.items});

  final WarehouseChecklistSummary summary;
  final List<WarehouseChecklistItem> items;

  bool get allChecked =>
      items.isNotEmpty && items.every((item) => item.isChecked);

  factory WarehouseChecklistDetail.fromJson(dynamic json) {
    final summary = WarehouseChecklistSummary.fromJson(json);
    final rawItems = (json as Map<String, dynamic>)['items'];
    return WarehouseChecklistDetail(
      summary: summary,
      items: rawItems is List
          ? rawItems.map(WarehouseChecklistItem.fromJson).toList()
          : const <WarehouseChecklistItem>[],
    );
  }
}

class WarehouseProduct {
  const WarehouseProduct({
    required this.id,
    required this.itemCode,
    required this.name,
    required this.piecesPerBox,
    required this.sellableStock,
    required this.reservedStock,
    required this.tempReservedStock,
    required this.availableStock,
    required this.unsellableStock,
    required this.isActive,
    required this.version,
  });

  final int id;
  final String itemCode;
  final String name;
  final int piecesPerBox;
  final int sellableStock;
  final int reservedStock;
  final int tempReservedStock;
  final int availableStock;
  final int unsellableStock;
  final bool isActive;
  final int version;

  /// Format qty pcs sebagai "X dus Y pcs" (atau "Y pcs" bila di bawah 1 dus).
  String formatQty(int pieces) {
    if (piecesPerBox <= 1) return '$pieces pcs';
    final boxes = pieces ~/ piecesPerBox;
    final rest = pieces % piecesPerBox;
    if (boxes == 0) return '$rest pcs';
    if (rest == 0) return '$boxes dus';
    return '$boxes dus $rest pcs';
  }

  factory WarehouseProduct.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['id'] is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Data barang gudang tidak valid.',
      );
    }
    return WarehouseProduct(
      id: json['id'] as int,
      itemCode: _stringOr(json['item_code'], '-'),
      name: _stringOr(json['name'], '-'),
      piecesPerBox: _intOr(json['pieces_per_box'], 1),
      sellableStock: _intOr(json['sellable_stock'], 0),
      reservedStock: _intOr(json['reserved_stock'], 0),
      tempReservedStock: _intOr(json['temp_reserved_stock'], 0),
      availableStock: _intOr(json['available_stock'], 0),
      unsellableStock: _intOr(json['unsellable_stock'], 0),
      isActive: json['is_active'] == true,
      version: _intOr(json['version'], 1),
    );
  }
}

String _stringOr(dynamic value, String fallback) {
  if (value is String && value.trim().isNotEmpty) return value.trim();
  return fallback;
}

int _intOr(dynamic value, int fallback) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return fallback;
}

DateTime? _dateOrNull(dynamic value) {
  if (value is! String || value.trim().isEmpty) return null;
  return DateTime.tryParse(value.trim());
}
