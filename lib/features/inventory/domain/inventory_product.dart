import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../../stock_locations/domain/stock_location.dart';

class InventoryProduct {
  const InventoryProduct({
    required this.id,
    required this.itemCode,
    required this.name,
    required this.piecesPerBox,
    required this.sellingPricePiece,
    required this.sellingPriceBox,
    required this.sellableStock,
    this.reservedStock = 0,
    this.tempReservedStock = 0,
    this.availableStock,
    this.inventoryRevision = 0,
    this.unsellableStock,
    this.returnPendingInspectionStock,
    required this.isActive,
    this.latestCostPiece,
    this.hasStockHistory,
    this.canDelete,
    this.deleteBlockReason,
    this.stockLocations = const <ProductStockLocation>[],
    this.totalAvailablePieces,
    this.version,
    this.createdAt,
    this.updatedAt,
  });

  final int id;
  final String itemCode;
  final String name;
  final int piecesPerBox;
  final String sellingPricePiece;
  final String sellingPriceBox;
  final int sellableStock;
  final int reservedStock;
  final int tempReservedStock;
  final int? availableStock;
  final int inventoryRevision;

  /// Admin-only unsellable stock balance (`null` on sales responses).
  final int? unsellableStock;

  /// Admin-only stock awaiting return inspection (`null` on sales responses).
  final int? returnPendingInspectionStock;
  final bool isActive;

  int get effectiveAvailableStock =>
      totalAvailablePieces ??
      availableStock ??
      (stockLocations.isNotEmpty
          ? stockLocations.fold<int>(0, (sum, l) => sum + l.availablePieces)
          : sellableStock - reservedStock - tempReservedStock);

  /// Total qty semua lokasi (untuk keterangan total di daftar admin).
  int get totalQuantityPieces => stockLocations.isNotEmpty
      ? stockLocations.fold<int>(0, (sum, l) => sum + l.quantityPieces)
      : sellableStock;

  /// Nullable admin-only reference cost per piece (`null` means not set yet).
  final String? latestCostPiece;
  final bool? hasStockHistory;
  final bool? canDelete;
  final String? deleteBlockReason;

  /// Rincian stok per lokasi (store + gudang luar); kosong pada data lama.
  final List<ProductStockLocation> stockLocations;

  /// Total tersedia semua lokasi bila backend mengirimnya.
  final int? totalAvailablePieces;
  final int? version;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  String get formattedPricePiece => DecimalPrice.formatIdr(sellingPricePiece);
  String get formattedPriceBox => DecimalPrice.formatIdr(sellingPriceBox);
  String get formattedLatestCost => latestCostPiece == null
      ? 'Belum ditetapkan'
      : DecimalPrice.formatIdr(latestCostPiece!);

  factory InventoryProduct.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data persediaan produk tidak valid.',
      );
    }

    final id = json['id'];
    final itemCode = json['item_code'];
    final name = json['name'];
    final piecesPerBox = json['pieces_per_box'];
    final pricePiece = DecimalPrice.parseBackendDecimal(
      json['selling_price_piece'],
    );
    final priceBox = DecimalPrice.parseBackendDecimal(
      json['selling_price_box'],
    );
    final sellableStock = json['sellable_stock'];
    final isActive = json['is_active'];

    if (id is! int ||
        itemCode is! String ||
        itemCode.trim().isEmpty ||
        name is! String ||
        name.trim().isEmpty ||
        piecesPerBox is! int ||
        piecesPerBox < 1 ||
        (json['selling_price_piece'] != null && pricePiece == null) ||
        (json['selling_price_box'] != null && priceBox == null)) {
      throw const InvalidResponseFormatFailure(
        message: 'Field persediaan produk tidak sesuai kontrak.',
      );
    }

    String? latestCost;
    if (json.containsKey('latest_cost_piece') &&
        json['latest_cost_piece'] != null) {
      latestCost = DecimalPrice.parseBackendDecimal(json['latest_cost_piece']);
      if (latestCost == null) {
        throw const InvalidResponseFormatFailure(
          message: 'Field "latest_cost_piece" pada produk tidak valid.',
        );
      }
    }

    final rawHasHistory = json['has_stock_history'];
    final rawCanDelete = json['can_delete'];
    final rawDeleteBlockReason = json['delete_block_reason'];
    final rawVersion = json['version'];
    final rawUnsellable = json['unsellable_stock'];
    final rawPendingInspection =
        json['return_pending_inspection_stock'] ??
        json['return_pending_inspection'];
    final rawReserved = json['reserved_stock'];
    final rawTempReserved = json['temp_reserved_stock'];
    final rawAvailable = json['available_stock'];
    final rawInventoryRevision = json['inventory_revision'];

    return InventoryProduct(
      id: id,
      itemCode: itemCode.trim(),
      name: name.trim(),
      piecesPerBox: piecesPerBox,
      sellingPricePiece: pricePiece ?? '0',
      sellingPriceBox: priceBox ?? '0',
      sellableStock: sellableStock is int
          ? sellableStock
          : ProductStockLocation.listFromJson(
              json['stock_locations'],
            ).fold<int>(0, (sum, l) => sum + l.quantityPieces),
      reservedStock: rawReserved is int ? rawReserved : 0,
      tempReservedStock: rawTempReserved is int ? rawTempReserved : 0,
      availableStock: rawAvailable is int ? rawAvailable : null,
      inventoryRevision: rawInventoryRevision is int ? rawInventoryRevision : 0,
      unsellableStock: rawUnsellable is int ? rawUnsellable : null,
      returnPendingInspectionStock: rawPendingInspection is int
          ? rawPendingInspection
          : null,
      isActive: isActive is bool ? isActive : true,
      latestCostPiece: latestCost,
      hasStockHistory: rawHasHistory is bool ? rawHasHistory : null,
      canDelete: rawCanDelete is bool ? rawCanDelete : null,
      deleteBlockReason:
          rawDeleteBlockReason is String &&
              rawDeleteBlockReason.trim().isNotEmpty
          ? rawDeleteBlockReason.trim()
          : null,
      stockLocations: ProductStockLocation.listFromJson(
        json['stock_locations'],
      ),
      totalAvailablePieces: _intOrNull(
        json['total_available_pieces'] ??
            json['available_pieces'] ??
            json['total_available_stock'],
      ),
      version: rawVersion is int ? rawVersion : null,
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }

  static DateTime? _parseDateTime(dynamic value) {
    if (value is! String || value.trim().isEmpty) return null;
    return DateTime.tryParse(value.trim());
  }

  static int? _intOrNull(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }
}

class InventoryProductPageResult {
  const InventoryProductPageResult({
    required this.items,
    required this.pagination,
  });

  final List<InventoryProduct> items;
  final PaginationMeta pagination;

  factory InventoryProductPageResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons daftar persediaan tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" persediaan tidak valid.',
      );
    }
    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "items" persediaan tidak valid.',
      );
    }

    return InventoryProductPageResult(
      items: rawItems.map(InventoryProduct.fromJson).toList(),
      pagination: PaginationMeta.fromJson(data['pagination']),
    );
  }
}
