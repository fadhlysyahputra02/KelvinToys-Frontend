import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../sales_management/domain/sales_page_result.dart';

enum StockReceiptType {
  initialStock,
  restock;

  String get apiValue => switch (this) {
    StockReceiptType.initialStock => 'initial_stock',
    StockReceiptType.restock => 'restock',
  };

  String get displayLabel => switch (this) {
    StockReceiptType.initialStock => 'Stok Awal',
    StockReceiptType.restock => 'Tambah Stok',
  };

  static StockReceiptType fromApiValue(dynamic value) {
    return switch (value) {
      'initial_stock' => StockReceiptType.initialStock,
      'restock' => StockReceiptType.restock,
      _ => throw const InvalidResponseFormatFailure(
        message: 'Jenis dokumen penerimaan tidak valid.',
      ),
    };
  }
}

enum StockInputUnit {
  pcs,
  box;

  String get apiValue => switch (this) {
    StockInputUnit.pcs => 'pcs',
    StockInputUnit.box => 'box',
  };

  String get displayLabel => switch (this) {
    StockInputUnit.pcs => 'Pcs',
    StockInputUnit.box => 'Dus',
  };

  static StockInputUnit fromApiValue(dynamic value) {
    return switch (value) {
      'pcs' => StockInputUnit.pcs,
      'box' => StockInputUnit.box,
      _ => throw const InvalidResponseFormatFailure(
        message: 'Satuan input penerimaan tidak valid.',
      ),
    };
  }
}

class StockReceiptItemInput {
  const StockReceiptItemInput({
    required this.productId,
    required this.inputQuantity,
    required this.inputUnit,
    required this.unitCostPiece,
    required this.setAsLatestCost,
    this.expectedPiecesPerBox,
  });

  final int productId;
  final int inputQuantity;
  final StockInputUnit inputUnit;
  final int? expectedPiecesPerBox;
  final String unitCostPiece;
  final bool setAsLatestCost;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'product_id': productId,
      'input_quantity': inputQuantity,
      'input_unit': inputUnit.apiValue,
      if (inputUnit == StockInputUnit.box && expectedPiecesPerBox != null)
        'expected_pieces_per_box': expectedPiecesPerBox,
      'unit_cost_piece': unitCostPiece,
      'set_as_latest_cost': setAsLatestCost,
    };
  }
}

class StockReceiptItem {
  const StockReceiptItem({
    required this.id,
    required this.productId,
    required this.productCode,
    required this.productName,
    required this.inputQuantity,
    required this.inputUnit,
    required this.snapshotPiecesPerBox,
    required this.totalPieces,
    required this.unitCostPiece,
    required this.lineTotalCost,
    required this.setAsLatestCost,
  });

  final int id;
  final int productId;
  final String productCode;
  final String productName;
  final int inputQuantity;
  final StockInputUnit inputUnit;
  final int snapshotPiecesPerBox;
  final int totalPieces;
  final String unitCostPiece;
  final String lineTotalCost;
  final bool setAsLatestCost;

  factory StockReceiptItem.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Item dokumen penerimaan tidak valid.',
      );
    }
    final id = json['id'];
    final productId = json['product_id'];
    final product = json['product'];
    final inputQuantity = json['input_quantity'];
    final inputUnit = StockInputUnit.fromApiValue(json['input_unit']);
    final snapshotPieces = json['snapshot_pieces_per_box'];
    final totalPieces = json['total_pieces'];
    final unitCost = DecimalPrice.parseBackendDecimal(json['unit_cost_piece']);
    final lineTotal = DecimalPrice.parseBackendDecimal(json['line_total_cost']);
    final setAsLatestCost = json['set_as_latest_cost'];

    if (id is! int ||
        (productId != null && productId is! int) ||
        inputQuantity is! int ||
        snapshotPieces is! int ||
        totalPieces is! int ||
        unitCost == null ||
        lineTotal == null ||
        setAsLatestCost is! bool) {
      throw const InvalidResponseFormatFailure(
        message: 'Field item dokumen penerimaan tidak sesuai kontrak.',
      );
    }

    final code =
        product is Map<String, dynamic> && product['item_code'] is String
        ? (product['item_code'] as String).trim()
        : (json['item_code_snapshot'] is String
              ? (json['item_code_snapshot'] as String).trim()
              : '#$productId');
    final name = product is Map<String, dynamic> && product['name'] is String
        ? (product['name'] as String).trim()
        : (json['product_name_snapshot'] is String
              ? (json['product_name_snapshot'] as String).trim()
              : 'Produk #$productId');

    return StockReceiptItem(
      id: id,
      productId: productId is int ? productId : 0,
      productCode: code,
      productName: name,
      inputQuantity: inputQuantity,
      inputUnit: inputUnit,
      snapshotPiecesPerBox: snapshotPieces,
      totalPieces: totalPieces,
      unitCostPiece: unitCost,
      lineTotalCost: lineTotal,
      setAsLatestCost: setAsLatestCost,
    );
  }
}

class StockReceipt {
  const StockReceipt({
    required this.id,
    required this.receiptNumber,
    required this.type,
    required this.notes,
    required this.actorName,
    required this.actorUsername,
    required this.postedAt,
    required this.createdAt,
    this.items = const <StockReceiptItem>[],
  });

  final int id;
  final String receiptNumber;
  final StockReceiptType type;
  final String? notes;
  final String actorName;
  final String actorUsername;
  final DateTime? postedAt;
  final DateTime? createdAt;
  final List<StockReceiptItem> items;

  factory StockReceipt.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data dokumen penerimaan tidak valid.',
      );
    }

    final id = json['id'];
    final receiptNumber = json['receipt_number'];
    final type = StockReceiptType.fromApiValue(json['type']);
    final rawNotes = json['notes'];
    final createdBy = json['created_by'];

    if (id is! int ||
        receiptNumber is! String ||
        receiptNumber.trim().isEmpty) {
      throw const InvalidResponseFormatFailure(
        message: 'Field dokumen penerimaan tidak sesuai kontrak.',
      );
    }

    final actorName =
        createdBy is Map<String, dynamic> && createdBy['name'] is String
        ? (createdBy['name'] as String).trim()
        : '-';
    final actorUsername =
        createdBy is Map<String, dynamic> && createdBy['username'] is String
        ? (createdBy['username'] as String).trim()
        : '-';

    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems.map(StockReceiptItem.fromJson).toList()
        : const <StockReceiptItem>[];

    return StockReceipt(
      id: id,
      receiptNumber: receiptNumber.trim(),
      type: type,
      notes: rawNotes is String && rawNotes.trim().isNotEmpty
          ? rawNotes.trim()
          : null,
      actorName: actorName,
      actorUsername: actorUsername,
      postedAt: _parseDateTime(json['posted_at']),
      createdAt: _parseDateTime(json['created_at']),
      items: items,
    );
  }

  static DateTime? _parseDateTime(dynamic value) {
    if (value is! String || value.trim().isEmpty) return null;
    return DateTime.tryParse(value.trim());
  }
}

class StockReceiptSubmitResult {
  const StockReceiptSubmitResult({
    required this.receipt,
    required this.idempotentReplay,
  });

  final StockReceipt receipt;
  final bool idempotentReplay;

  factory StockReceiptSubmitResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons submit penerimaan tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" submit penerimaan tidak valid.',
      );
    }
    return StockReceiptSubmitResult(
      receipt: StockReceipt.fromJson(data['receipt']),
      idempotentReplay: data['idempotent_replay'] == true,
    );
  }
}

class StockReceiptPageResult {
  const StockReceiptPageResult({required this.items, required this.pagination});

  final List<StockReceipt> items;
  final PaginationMeta pagination;

  factory StockReceiptPageResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons daftar penerimaan tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" daftar penerimaan tidak valid.',
      );
    }
    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "items" daftar penerimaan tidak valid.',
      );
    }
    return StockReceiptPageResult(
      items: rawItems.map(StockReceipt.fromJson).toList(),
      pagination: PaginationMeta.fromJson(data['pagination']),
    );
  }
}
