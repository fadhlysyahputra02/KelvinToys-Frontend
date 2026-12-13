import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../domain/product.dart';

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
  });

  Future<Product> updateProductStatus({
    required int id,
    required bool isActive,
    required int version,
  });
}

class ApiProductsRepository implements ProductsRepository {
  const ApiProductsRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String baseEndpoint = '/products';
  static const String adminEndpoint = '/admin/products';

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
