import '../../../core/network/api_failure.dart';
import '../../sales_management/domain/sales_page_result.dart';
import 'stock_operation.dart';

class StockMovement {
  const StockMovement({
    required this.id,
    required this.productId,
    required this.productCode,
    required this.productName,
    required this.movementType,
    required this.quantityDelta,
    required this.balanceBefore,
    required this.balanceAfter,
    required this.referenceType,
    required this.referenceId,
    required this.actorName,
    required this.actorUsername,
    required this.notes,
    required this.createdAt,
    this.stockBucket,
    this.pairGroupId,
  });

  final int id;
  final int productId;
  final String productCode;
  final String productName;
  final String movementType;
  final int quantityDelta;
  final int balanceBefore;
  final int balanceAfter;
  final String? referenceType;
  final int? referenceId;
  final String actorName;
  final String actorUsername;
  final String? notes;
  final DateTime? createdAt;
  final StockBucket? stockBucket;
  final String? pairGroupId;

  String get movementTypeLabel => switch (movementType) {
    'initial_stock' => 'Stok Awal',
    'restock' => 'Tambah Stok',
    'mark_unsellable' => 'Tandai Tidak Layak Jual',
    'receive_unsellable' => 'Terima Barang Tidak Layak',
    'restore_sellable' => 'Kembalikan ke Layak Jual',
    'write_off_unsellable' => 'Keluarkan Barang Tidak Layak',
    'stock_adjustment' => 'Koreksi Stok Fisik',
    'sale' => 'Penjualan',
    _ => movementType,
  };

  factory StockMovement.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data movement stok tidak valid.',
      );
    }
    final id = json['id'];
    final productId = json['product_id'];
    final product = json['product'];
    final rawMovementType = json['movement_type'];
    final quantityDelta = json['quantity_delta'];
    final balanceBefore = json['balance_before'];
    final balanceAfter = json['balance_after'];
    final actor = json['actor'];

    if (id is! int ||
        (productId != null && productId is! int) ||
        rawMovementType is! String ||
        rawMovementType.trim().isEmpty ||
        quantityDelta is! int ||
        balanceBefore is! int ||
        balanceAfter is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Field movement stok tidak sesuai kontrak.',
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

    final actorName = actor is Map<String, dynamic> && actor['name'] is String
        ? (actor['name'] as String).trim()
        : '-';
    final actorUsername =
        actor is Map<String, dynamic> && actor['username'] is String
        ? (actor['username'] as String).trim()
        : '-';

    return StockMovement(
      id: id,
      productId: productId is int ? productId : 0,
      productCode: code,
      productName: name,
      movementType: rawMovementType.trim(),
      quantityDelta: quantityDelta,
      balanceBefore: balanceBefore,
      balanceAfter: balanceAfter,
      referenceType: json['reference_type'] is String
          ? (json['reference_type'] as String).trim()
          : null,
      referenceId: json['reference_id'] is int
          ? json['reference_id'] as int
          : null,
      actorName: actorName,
      actorUsername: actorUsername,
      notes:
          json['notes'] is String && (json['notes'] as String).trim().isNotEmpty
          ? (json['notes'] as String).trim()
          : null,
      createdAt: json['created_at'] is String
          ? DateTime.tryParse((json['created_at'] as String).trim())
          : null,
      stockBucket: StockBucket.tryFromApiValue(json['stock_bucket']),
      pairGroupId: json['pair_group_id'] is String
          ? (json['pair_group_id'] as String).trim()
          : null,
    );
  }
}

class StockMovementPageResult {
  const StockMovementPageResult({
    required this.items,
    required this.pagination,
  });

  final List<StockMovement> items;
  final PaginationMeta pagination;

  factory StockMovementPageResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons riwayat movement tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" riwayat movement tidak valid.',
      );
    }
    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "items" riwayat movement tidak valid.',
      );
    }
    return StockMovementPageResult(
      items: rawItems.map(StockMovement.fromJson).toList(),
      pagination: PaginationMeta.fromJson(data['pagination']),
    );
  }
}
