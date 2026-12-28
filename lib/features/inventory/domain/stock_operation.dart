import '../../../core/network/api_failure.dart';
import '../../sales_management/domain/sales_page_result.dart';
import 'inventory_product.dart';
import 'stock_receipt.dart';

enum StockBucket {
  sellable,
  unsellable;

  String get apiValue => switch (this) {
    StockBucket.sellable => 'sellable',
    StockBucket.unsellable => 'unsellable',
  };

  String get displayLabel => switch (this) {
    StockBucket.sellable => 'Layak Jual',
    StockBucket.unsellable => 'Tidak Layak Jual',
  };

  static StockBucket? tryFromApiValue(dynamic value) {
    return switch (value) {
      'sellable' => StockBucket.sellable,
      'unsellable' => StockBucket.unsellable,
      _ => null,
    };
  }

  static StockBucket fromApiValue(dynamic value) {
    final parsed = tryFromApiValue(value);
    if (parsed == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Kelompok stok pada respons tidak valid.',
      );
    }
    return parsed;
  }
}

enum StockOperationType {
  markUnsellable,
  receiveUnsellable,
  restoreSellable,
  writeOffUnsellable,
  stockAdjustment;

  String get apiValue => switch (this) {
    StockOperationType.markUnsellable => 'mark_unsellable',
    StockOperationType.receiveUnsellable => 'receive_unsellable',
    StockOperationType.restoreSellable => 'restore_sellable',
    StockOperationType.writeOffUnsellable => 'write_off_unsellable',
    StockOperationType.stockAdjustment => 'stock_adjustment',
  };

  String get displayLabel => switch (this) {
    StockOperationType.markUnsellable => 'Tandai Tidak Layak Jual',
    StockOperationType.receiveUnsellable => 'Terima Barang Tidak Layak',
    StockOperationType.restoreSellable => 'Kembalikan ke Layak Jual',
    StockOperationType.writeOffUnsellable => 'Keluarkan Barang Tidak Layak',
    StockOperationType.stockAdjustment => 'Koreksi Stok Fisik',
  };

  bool get isTransfer =>
      this == StockOperationType.markUnsellable ||
      this == StockOperationType.restoreSellable;

  static StockOperationType fromApiValue(dynamic value) {
    return switch (value) {
      'mark_unsellable' => StockOperationType.markUnsellable,
      'receive_unsellable' => StockOperationType.receiveUnsellable,
      'restore_sellable' => StockOperationType.restoreSellable,
      'write_off_unsellable' => StockOperationType.writeOffUnsellable,
      'stock_adjustment' => StockOperationType.stockAdjustment,
      _ => throw const InvalidResponseFormatFailure(
        message: 'Jenis operasi stok tidak valid.',
      ),
    };
  }
}

class StockOperationMovement {
  const StockOperationMovement({
    required this.id,
    required this.productId,
    required this.stockBucket,
    required this.movementType,
    required this.quantityDelta,
    required this.balanceBefore,
    required this.balanceAfter,
    this.referenceType,
    this.referenceId,
    this.pairGroupId,
  });

  final int id;
  final int productId;
  final StockBucket stockBucket;
  final String movementType;
  final int quantityDelta;
  final int balanceBefore;
  final int balanceAfter;
  final String? referenceType;
  final int? referenceId;
  final String? pairGroupId;

  factory StockOperationMovement.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data movement operasi stok tidak valid.',
      );
    }
    final id = json['id'];
    final productId = json['product_id'];
    final bucket = StockBucket.fromApiValue(json['stock_bucket']);
    final movementType = json['movement_type'];
    final quantityDelta = json['quantity_delta'];
    final balanceBefore = json['balance_before'];
    final balanceAfter = json['balance_after'];

    if (id is! int ||
        (productId != null && productId is! int) ||
        movementType is! String ||
        movementType.trim().isEmpty ||
        quantityDelta is! int ||
        balanceBefore is! int ||
        balanceAfter is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Field movement operasi stok tidak sesuai kontrak.',
      );
    }

    return StockOperationMovement(
      id: id,
      productId: productId is int ? productId : 0,
      stockBucket: bucket,
      movementType: movementType.trim(),
      quantityDelta: quantityDelta,
      balanceBefore: balanceBefore,
      balanceAfter: balanceAfter,
      referenceType: json['reference_type'] is String
          ? (json['reference_type'] as String).trim()
          : null,
      referenceId: json['reference_id'] is int
          ? json['reference_id'] as int
          : null,
      pairGroupId: json['pair_group_id'] is String
          ? (json['pair_group_id'] as String).trim()
          : null,
    );
  }
}

class StockOperation {
  const StockOperation({
    required this.id,
    required this.operationNumber,
    required this.operationType,
    required this.productId,
    required this.productCode,
    required this.productName,
    required this.stockBucket,
    required this.inputQuantity,
    required this.inputUnit,
    required this.snapshotPiecesPerBox,
    required this.totalPieces,
    required this.countedPhysicalQty,
    required this.systemBalanceBefore,
    required this.systemBalanceAfter,
    required this.deltaPieces,
    required this.noOp,
    required this.reason,
    required this.externalReference,
    required this.correctionOfOperationId,
    required this.actorName,
    required this.actorUsername,
    required this.postedAt,
    required this.createdAt,
    required this.movements,
  });

  final int id;
  final String operationNumber;
  final StockOperationType operationType;
  final int productId;
  final String productCode;
  final String productName;
  final StockBucket? stockBucket;
  final int? inputQuantity;
  final StockInputUnit? inputUnit;
  final int? snapshotPiecesPerBox;
  final int? totalPieces;
  final int? countedPhysicalQty;
  final int? systemBalanceBefore;
  final int? systemBalanceAfter;
  final int? deltaPieces;
  final bool noOp;
  final String reason;
  final String? externalReference;
  final int? correctionOfOperationId;
  final String actorName;
  final String actorUsername;
  final DateTime? postedAt;
  final DateTime? createdAt;
  final List<StockOperationMovement> movements;

  factory StockOperation.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data operasi stok tidak valid.',
      );
    }

    final id = json['id'];
    final operationNumber = json['operation_number'];
    final operationType = StockOperationType.fromApiValue(
      json['operation_type'],
    );
    final productId = json['product_id'];
    final reason = json['reason'];

    if (id is! int ||
        operationNumber is! String ||
        operationNumber.trim().isEmpty ||
        (productId != null && productId is! int) ||
        reason is! String) {
      throw const InvalidResponseFormatFailure(
        message: 'Field operasi stok tidak sesuai kontrak.',
      );
    }

    final product = json['product'];
    final productCode =
        product is Map<String, dynamic> && product['item_code'] is String
        ? (product['item_code'] as String).trim()
        : (json['item_code_snapshot'] is String
              ? (json['item_code_snapshot'] as String).trim()
              : '#$productId');
    final productName =
        product is Map<String, dynamic> && product['name'] is String
        ? (product['name'] as String).trim()
        : (json['product_name_snapshot'] is String
              ? (json['product_name_snapshot'] as String).trim()
              : 'Produk #$productId');

    final actor = json['actor'];
    final actorName = actor is Map<String, dynamic> && actor['name'] is String
        ? (actor['name'] as String).trim()
        : '-';
    final actorUsername =
        actor is Map<String, dynamic> && actor['username'] is String
        ? (actor['username'] as String).trim()
        : '-';

    final rawUnit = json['input_unit'];
    final StockInputUnit? parsedUnit = rawUnit != null
        ? StockInputUnit.fromApiValue(rawUnit)
        : null;

    final rawMovements = json['movements'];
    final movements = rawMovements is List
        ? rawMovements.map(StockOperationMovement.fromJson).toList()
        : const <StockOperationMovement>[];

    return StockOperation(
      id: id,
      operationNumber: operationNumber.trim(),
      operationType: operationType,
      productId: productId is int ? productId : 0,
      productCode: productCode,
      productName: productName,
      stockBucket: StockBucket.tryFromApiValue(json['stock_bucket']),
      inputQuantity: json['input_quantity'] is int
          ? json['input_quantity'] as int
          : null,
      inputUnit: parsedUnit,
      snapshotPiecesPerBox: json['snapshot_pieces_per_box'] is int
          ? json['snapshot_pieces_per_box'] as int
          : null,
      totalPieces: json['total_pieces'] is int
          ? json['total_pieces'] as int
          : null,
      countedPhysicalQty: json['counted_physical_qty'] is int
          ? json['counted_physical_qty'] as int
          : null,
      systemBalanceBefore: json['system_balance_before'] is int
          ? json['system_balance_before'] as int
          : null,
      systemBalanceAfter: json['system_balance_after'] is int
          ? json['system_balance_after'] as int
          : null,
      deltaPieces: json['delta_pieces'] is int
          ? json['delta_pieces'] as int
          : null,
      noOp: json['no_op'] == true,
      reason: reason.trim(),
      externalReference:
          json['external_reference'] is String &&
              (json['external_reference'] as String).trim().isNotEmpty
          ? (json['external_reference'] as String).trim()
          : null,
      correctionOfOperationId: json['correction_of_operation_id'] is int
          ? json['correction_of_operation_id'] as int
          : null,
      actorName: actorName,
      actorUsername: actorUsername,
      postedAt: json['posted_at'] is String
          ? DateTime.tryParse((json['posted_at'] as String).trim())
          : null,
      createdAt: json['created_at'] is String
          ? DateTime.tryParse((json['created_at'] as String).trim())
          : null,
      movements: movements,
    );
  }
}

class StockOperationSubmitResult {
  const StockOperationSubmitResult({
    required this.operation,
    required this.product,
    required this.idempotentReplay,
  });

  final StockOperation operation;
  final InventoryProduct product;
  final bool idempotentReplay;

  factory StockOperationSubmitResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons operasi stok tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" operasi stok tidak valid.',
      );
    }
    return StockOperationSubmitResult(
      operation: StockOperation.fromJson(data['operation']),
      product: InventoryProduct.fromJson(data['product']),
      idempotentReplay: data['idempotent_replay'] == true,
    );
  }
}

class StockOperationPageResult {
  const StockOperationPageResult({
    required this.items,
    required this.pagination,
  });

  final List<StockOperation> items;
  final PaginationMeta pagination;

  factory StockOperationPageResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons riwayat operasi stok tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    final meta = json['meta'];
    if (data is! List || meta is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Struktur pagination riwayat operasi stok tidak sesuai.',
      );
    }
    return StockOperationPageResult(
      items: data.map(StockOperation.fromJson).toList(),
      pagination: PaginationMeta.fromJson(meta['pagination']),
    );
  }
}
