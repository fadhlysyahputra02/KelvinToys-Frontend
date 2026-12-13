import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../sales_management/domain/sales_page_result.dart';

class Product {
  const Product({
    required this.id,
    required this.itemCode,
    required this.name,
    required this.piecesPerBox,
    required this.sellingPricePiece,
    required this.sellingPriceBox,
    required this.isActive,
    required this.version,
    this.createdAt,
    this.updatedAt,
  });

  final int id;
  final String itemCode;
  final String name;
  final int piecesPerBox;
  final String sellingPricePiece;
  final String sellingPriceBox;
  final bool isActive;
  final int version;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  String get formattedPricePiece => DecimalPrice.formatIdr(sellingPricePiece);
  String get formattedPriceBox => DecimalPrice.formatIdr(sellingPriceBox);

  factory Product.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data barang pada respons server tidak valid.',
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
    final isActive = json['is_active'];
    final version = json['version'];

    if (id is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "id" barang tidak valid.',
      );
    }
    if (itemCode is! String || itemCode.trim().isEmpty) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "item_code" barang tidak valid.',
      );
    }
    if (name is! String || name.trim().isEmpty) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "name" barang tidak valid.',
      );
    }
    if (piecesPerBox is! int || piecesPerBox < 1) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "pieces_per_box" barang tidak valid.',
      );
    }
    if (pricePiece == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "selling_price_piece" barang tidak valid.',
      );
    }
    if (priceBox == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "selling_price_box" barang tidak valid.',
      );
    }
    if (isActive is! bool) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "is_active" barang tidak valid.',
      );
    }
    if (version is! int || version < 1) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "version" barang tidak valid.',
      );
    }

    return Product(
      id: id,
      itemCode: itemCode.trim(),
      name: name.trim(),
      piecesPerBox: piecesPerBox,
      sellingPricePiece: pricePiece,
      sellingPriceBox: priceBox,
      isActive: isActive,
      version: version,
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }

  static DateTime? _parseDateTime(dynamic value) {
    if (value is! String || value.trim().isEmpty) return null;
    return DateTime.tryParse(value.trim());
  }
}

class ProductPageResult {
  const ProductPageResult({required this.items, required this.pagination});

  final List<Product> items;
  final PaginationMeta pagination;

  factory ProductPageResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons daftar barang tidak sesuai kontrak.',
      );
    }

    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" daftar barang tidak valid.',
      );
    }

    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "items" daftar barang tidak valid.',
      );
    }

    return ProductPageResult(
      items: rawItems.map(Product.fromJson).toList(),
      pagination: PaginationMeta.fromJson(data['pagination']),
    );
  }
}
