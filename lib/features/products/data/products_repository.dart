import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../../inventory/domain/inventory_product.dart';
import '../../inventory/domain/stock_receipt.dart';
import '../domain/product.dart';

class InitialStockInput {
  const InitialStockInput({
    required this.inputQuantity,
    required this.inputUnit,
    this.notes,
  });

  final int inputQuantity;
  final StockInputUnit inputUnit;
  final String? notes;

  Map<String, dynamic> toJson() {
    final trimmedNotes = notes?.trim();
    return <String, dynamic>{
      'input_quantity': inputQuantity,
      'input_unit': inputUnit.apiValue,
      if (trimmedNotes != null && trimmedNotes.isNotEmpty)
        'notes': trimmedNotes,
    };
  }
}

class UnifiedProductCreateResult {
  const UnifiedProductCreateResult({
    required this.product,
    required this.receipt,
    required this.idempotentReplay,
  });

  final InventoryProduct product;
  final StockReceipt? receipt;
  final bool idempotentReplay;

  factory UnifiedProductCreateResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message:
            'Format respons pembuatan barang terpadu tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" pembuatan barang terpadu tidak valid.',
      );
    }
    return UnifiedProductCreateResult(
      product: InventoryProduct.fromJson(data['product']),
      receipt: data['receipt'] == null
          ? null
          : StockReceipt.fromJson(data['receipt']),
      idempotentReplay: data['idempotent_replay'] == true,
    );
  }
}

class ProductDeleteResult {
  const ProductDeleteResult({
    required this.deleted,
    required this.id,
    required this.itemCode,
  });

  final bool deleted;
  final int id;
  final String itemCode;

  factory ProductDeleteResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons hapus barang tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    // Hard delete: backend boleh hanya mengembalikan pesan sukses.
    if (data == null) {
      return const ProductDeleteResult(deleted: true, id: 0, itemCode: '');
    }
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" hapus barang tidak valid.',
      );
    }
    final deleted = data['deleted'];
    final id = data['id'] ?? data['product_id'];
    final itemCode = data['item_code'];
    return ProductDeleteResult(
      deleted: deleted is bool ? deleted : true,
      id: id is int ? id : 0,
      itemCode: itemCode is String ? itemCode.trim() : '',
    );
  }
}

abstract interface class ProductsRepository {
  Future<ProductPageResult> fetchProducts({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  });

  Future<Product> fetchProductDetail(int id);

  Future<Product> createProduct({
    required String itemCode,
    required String name,
    required int piecesPerBox,
    required String sellingPricePiece,
    required String sellingPriceBox,
    required bool isActive,
    bool acknowledgeSimilarName = false,
  });

  Future<UnifiedProductCreateResult> createUnifiedProduct({
    required String idempotencyKey,
    required String itemCode,
    required String name,
    required int piecesPerBox,
    required String sellingPricePiece,
    required String sellingPriceBox,
    bool isActive = true,
    String? latestCostPiece,
    InitialStockInput? initialStock,
    bool acknowledgeSimilarName = false,
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  });

  Future<Product> updateProduct({
    required int id,
    required String itemCode,
    required String name,
    required int piecesPerBox,
    required String sellingPricePiece,
    required String sellingPriceBox,
    required bool isActive,
    required int version,
    bool acknowledgeSimilarName = false,
    bool acknowledgeBelowCost = false,
  });

  Future<Product> updateProductStatus({
    required int id,
    required bool isActive,
    required int version,
  });

  Future<ProductDeleteResult> deleteProduct({
    required int id,
    required int version,
  });
}

class ApiProductsRepository implements ProductsRepository {
  const ApiProductsRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String baseEndpoint = '/products';
  static const String adminEndpoint = '/admin/products';
  static const String unifiedCreateEndpoint = '/admin/products/unified';

  final ApiClient _apiClient;

  @override
  Future<ProductPageResult> fetchProducts({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) async {
    final query = <String, dynamic>{
      'page': page,
      'per_page': perPage,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      if (isActive != null) 'is_active': isActive ? '1' : '0',
      if (sortBy != null && sortBy.isNotEmpty) 'sort_by': sortBy,
      if (sortDir != null && sortDir.isNotEmpty) 'sort_dir': sortDir,
    };

    final json = await _apiClient.get(baseEndpoint, queryParameters: query);
    return ProductPageResult.fromJson(json);
  }

  @override
  Future<Product> fetchProductDetail(int id) async {
    final json = await _apiClient.get('$baseEndpoint/$id');
    return _extractProduct(json);
  }

  @override
  Future<Product> createProduct({
    required String itemCode,
    required String name,
    required int piecesPerBox,
    required String sellingPricePiece,
    required String sellingPriceBox,
    required bool isActive,
    bool acknowledgeSimilarName = false,
  }) async {
    final json = await _apiClient.post(
      adminEndpoint,
      data: <String, dynamic>{
        'item_code': itemCode.trim(),
        'name': name.trim(),
        'pieces_per_box': piecesPerBox,
        'selling_price_piece': sellingPricePiece,
        'selling_price_box': sellingPriceBox,
        'is_active': isActive,
        if (acknowledgeSimilarName) 'acknowledge_similar_name': true,
      },
    );
    return _extractProduct(json);
  }

  @override
  Future<UnifiedProductCreateResult> createUnifiedProduct({
    required String idempotencyKey,
    required String itemCode,
    required String name,
    required int piecesPerBox,
    required String sellingPricePiece,
    required String sellingPriceBox,
    bool isActive = true,
    String? latestCostPiece,
    InitialStockInput? initialStock,
    bool acknowledgeSimilarName = false,
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  }) async {
    final json = await _apiClient.post(
      unifiedCreateEndpoint,
      data: <String, dynamic>{
        'idempotency_key': idempotencyKey.trim(),
        'item_code': itemCode.trim(),
        'name': name.trim(),
        'pieces_per_box': piecesPerBox,
        'selling_price_piece': sellingPricePiece,
        'selling_price_box': sellingPriceBox,
        'is_active': isActive,
        if (latestCostPiece != null) 'latest_cost_piece': latestCostPiece,
        if (initialStock != null) 'initial_stock': initialStock.toJson(),
        if (acknowledgeSimilarName) 'acknowledge_similar_name': true,
        if (acknowledgeZeroCost) 'acknowledge_zero_cost': true,
        if (acknowledgeBelowCost) 'acknowledge_below_cost': true,
      },
    );
    return UnifiedProductCreateResult.fromJson(json);
  }

  @override
  Future<Product> updateProduct({
    required int id,
    required String itemCode,
    required String name,
    required int piecesPerBox,
    required String sellingPricePiece,
    required String sellingPriceBox,
    required bool isActive,
    required int version,
    bool acknowledgeSimilarName = false,
    bool acknowledgeBelowCost = false,
  }) async {
    final json = await _apiClient.patch(
      '$adminEndpoint/$id',
      data: <String, dynamic>{
        'item_code': itemCode.trim(),
        'name': name.trim(),
        'pieces_per_box': piecesPerBox,
        'selling_price_piece': sellingPricePiece,
        'selling_price_box': sellingPriceBox,
        'is_active': isActive,
        'version': version,
        if (acknowledgeSimilarName) 'acknowledge_similar_name': true,
        if (acknowledgeBelowCost) 'acknowledge_below_cost': true,
      },
    );
    return _extractProduct(json);
  }

  @override
  Future<Product> updateProductStatus({
    required int id,
    required bool isActive,
    required int version,
  }) async {
    final json = await _apiClient.patch(
      '$adminEndpoint/$id/status',
      data: <String, dynamic>{'is_active': isActive, 'version': version},
    );
    return _extractProduct(json);
  }

  @override
  Future<ProductDeleteResult> deleteProduct({
    required int id,
    required int version,
  }) async {
    final json = await _apiClient.delete(
      '$adminEndpoint/$id',
      data: <String, dynamic>{'version': version},
    );
    return ProductDeleteResult.fromJson(json);
  }

  Product _extractProduct(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons data barang tidak sesuai kontrak.',
      );
    }

    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" barang tidak valid.',
      );
    }

    final productJson = data['product'] ?? data;
    return Product.fromJson(productJson);
  }
}

final productsRepositoryProvider = Provider<ProductsRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiProductsRepository(apiClient: apiClient);
});
