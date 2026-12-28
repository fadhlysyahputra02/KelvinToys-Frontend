import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../sales_management/domain/sales_page_result.dart';

enum CostChangeSource {
  initialStock,
  restock,
  manualAdjustment;

  String get displayLabel => switch (this) {
    CostChangeSource.initialStock => 'Stok Awal',
    CostChangeSource.restock => 'Tambah Stok',
    CostChangeSource.manualAdjustment => 'Perubahan Manual',
  };

  static CostChangeSource fromApiValue(dynamic value) {
    return switch (value) {
      'initial_stock' => CostChangeSource.initialStock,
      'restock' => CostChangeSource.restock,
      'manual_adjustment' => CostChangeSource.manualAdjustment,
      _ => throw const InvalidResponseFormatFailure(
        message: 'Sumber perubahan modal tidak valid.',
      ),
    };
  }
}

class CostHistoryProductSummary {
  const CostHistoryProductSummary({
    required this.id,
    required this.itemCode,
    required this.name,
    required this.latestCostPiece,
  });

  final int id;
  final String itemCode;
  final String name;
  final String? latestCostPiece;

  factory CostHistoryProductSummary.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Ringkasan produk riwayat modal tidak valid.',
      );
    }
    final id = json['id'];
    final itemCode = json['item_code'];
    final name = json['name'];
    if (id is! int || itemCode is! String || name is! String) {
      throw const InvalidResponseFormatFailure(
        message: 'Field produk riwayat modal tidak sesuai kontrak.',
      );
    }
    String? latestCost;
    if (json['latest_cost_piece'] != null) {
      latestCost = DecimalPrice.parseBackendDecimal(json['latest_cost_piece']);
    }
    return CostHistoryProductSummary(
      id: id,
      itemCode: itemCode.trim(),
      name: name.trim(),
      latestCostPiece: latestCost,
    );
  }
}

class CostHistoryEntry {
  const CostHistoryEntry({
    required this.id,
    required this.productId,
    required this.costBefore,
    required this.costAfter,
    required this.changeSource,
    required this.referenceType,
    required this.referenceId,
    required this.reason,
    required this.actorName,
    required this.actorUsername,
    required this.createdAt,
  });

  final int id;
  final int productId;
  final String? costBefore;
  final String costAfter;
  final CostChangeSource changeSource;
  final String? referenceType;
  final int? referenceId;
  final String? reason;
  final String actorName;
  final String actorUsername;
  final DateTime? createdAt;

  factory CostHistoryEntry.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data entri riwayat modal tidak valid.',
      );
    }
    final id = json['id'];
    final productId = json['product_id'];
    final costBefore = json['cost_before'] == null
        ? null
        : DecimalPrice.parseBackendDecimal(json['cost_before']);
    final costAfter = DecimalPrice.parseBackendDecimal(json['cost_after']);
    final changeSource = CostChangeSource.fromApiValue(json['change_source']);
    final actor = json['actor'];

    if (id is! int ||
        (productId != null && productId is! int) ||
        costAfter == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field riwayat modal tidak sesuai kontrak.',
      );
    }

    final actorName = actor is Map<String, dynamic> && actor['name'] is String
        ? (actor['name'] as String).trim()
        : '-';
    final actorUsername =
        actor is Map<String, dynamic> && actor['username'] is String
        ? (actor['username'] as String).trim()
        : '-';

    return CostHistoryEntry(
      id: id,
      productId: productId is int ? productId : 0,
      costBefore: costBefore,
      costAfter: costAfter,
      changeSource: changeSource,
      referenceType: json['reference_type'] is String
          ? (json['reference_type'] as String).trim()
          : null,
      referenceId: json['reference_id'] is int
          ? json['reference_id'] as int
          : null,
      reason:
          json['reason'] is String &&
              (json['reason'] as String).trim().isNotEmpty
          ? (json['reason'] as String).trim()
          : null,
      actorName: actorName,
      actorUsername: actorUsername,
      createdAt: json['created_at'] is String
          ? DateTime.tryParse((json['created_at'] as String).trim())
          : null,
    );
  }
}

class CostHistoryPageResult {
  const CostHistoryPageResult({
    required this.product,
    required this.items,
    required this.pagination,
  });

  final CostHistoryProductSummary product;
  final List<CostHistoryEntry> items;
  final PaginationMeta pagination;

  factory CostHistoryPageResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons riwayat modal tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" riwayat modal tidak valid.',
      );
    }
    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "items" riwayat modal tidak valid.',
      );
    }

    return CostHistoryPageResult(
      product: CostHistoryProductSummary.fromJson(data['product']),
      items: rawItems.map(CostHistoryEntry.fromJson).toList(),
      pagination: PaginationMeta.fromJson(data['pagination']),
    );
  }
}
