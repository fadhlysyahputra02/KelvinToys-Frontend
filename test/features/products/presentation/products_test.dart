import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/core/theme/app_theme.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/products/data/products_repository.dart';
import 'package:kelvin_toys/features/products/domain/product.dart';
import 'package:kelvin_toys/features/products/presentation/product_form_page.dart';
import 'package:kelvin_toys/features/products/presentation/products_controller.dart';
import 'package:kelvin_toys/features/products/presentation/products_page.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository(this.currentUser);

  UserAccount? currentUser;

  @override
  Future<UserAccount?> restoreSession() async => currentUser;

  @override
  Future<UserAccount> fetchMe() async => currentUser!;

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> logout() async {
    currentUser = null;
  }
}

class _FakeProductsRepository implements ProductsRepository {
  Future<ProductPageResult> Function({
    int page,
    int perPage,
    String? search,
    bool? isActive,
  })?
  onFetchProducts;

  Future<Product> Function({
    required String itemCode,
    required String name,
    required int piecesPerBox,
    required String sellingPricePiece,
    required String sellingPriceBox,
    required bool isActive,
    required bool acknowledgeSimilarName,
  })?
  onCreateProduct;

  Future<Product> Function({
    required int id,
    required String itemCode,
    required String name,
    required int piecesPerBox,
    required String sellingPricePiece,
    required String sellingPriceBox,
    required bool isActive,
    required int version,
    required bool acknowledgeSimilarName,
  })?
  onUpdateProduct;

  final List<Product> storedProducts = <Product>[
    const Product(
      id: 1,
      itemCode: 'KT-001',
      name: 'Mobil Remote Control',
      piecesPerBox: 12,
      sellingPricePiece: '45000.50',
      sellingPriceBox: '510000.00',
      isActive: true,
      version: 1,
    ),
  ];

  @override
  Future<ProductPageResult> fetchProducts({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) async {
    if (onFetchProducts != null) {
      return onFetchProducts!(
        page: page,
        perPage: perPage,
        search: search,
        isActive: isActive,
      );
    }
    return ProductPageResult(
      items: List<Product>.from(storedProducts),
      pagination: PaginationMeta(
        currentPage: page,
        perPage: perPage,
        total: storedProducts.length,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<Product> fetchProductDetail(int id) async {
    return storedProducts.firstWhere((p) => p.id == id);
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
    if (onCreateProduct != null) {
      return onCreateProduct!(
        itemCode: itemCode,
        name: name,
        piecesPerBox: piecesPerBox,
        sellingPricePiece: sellingPricePiece,
        sellingPriceBox: sellingPriceBox,
        isActive: isActive,
        acknowledgeSimilarName: acknowledgeSimilarName,
      );
    }
    return storedProducts.first;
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
    if (onUpdateProduct != null) {
      return onUpdateProduct!(
        id: id,
        itemCode: itemCode,
        name: name,
        piecesPerBox: piecesPerBox,
        sellingPricePiece: sellingPricePiece,
        sellingPriceBox: sellingPriceBox,
        isActive: isActive,
        version: version,
        acknowledgeSimilarName: acknowledgeSimilarName,
      );
    }
    return storedProducts.first;
  }

  @override
  Future<Product> updateProductStatus({
    required int id,
    required bool isActive,
    required int version,
  }) async {
    return storedProducts.first;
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
  }) => throw UnimplementedError();

  @override
  Future<ProductDeleteResult> deleteProduct({
    required int id,
    required int version,
  }) => throw UnimplementedError();
}

const _adminUser = UserAccount(
  id: 1,
  name: 'Admin Toko',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
);

Widget _wrapPage({
  required Widget home,
  required ProductsRepository productsRepository,
}) {
  return ProviderScope(
    overrides: [
      appConfigProvider.overrideWithValue(
        AppConfig.fromRaw('http://localhost:8000/api/v1'),
      ),
      authRepositoryProvider.overrideWithValue(_FakeAuthRepository(_adminUser)),
      productsRepositoryProvider.overrideWithValue(productsRepository),
    ],
    child: MaterialApp(theme: AppTheme.light(), home: home),
  );
}

void main() {
  group('ProductsController & ProductFormPage regression', () {
    testWidgets(
      'debounces search, resets page on filter change, and ignores out-of-order stale responses',
      (tester) async {
        final firstCompleter = Completer<ProductPageResult>();
        final secondCompleter = Completer<ProductPageResult>();
        final requestedPages = <int>[];

        final productsRepo = _FakeProductsRepository()
          ..onFetchProducts =
              ({
                int page = 1,
                int perPage = 25,
                String? search,
                bool? isActive,
              }) {
                requestedPages.add(page);
                if (search == 'lama') return firstCompleter.future;
                if (search == 'baru') return secondCompleter.future;
                return Future<ProductPageResult>.value(
                  const ProductPageResult(
                    items: <Product>[],
                    pagination: PaginationMeta(
                      currentPage: 1,
                      perPage: 25,
                      total: 0,
                      lastPage: 1,
                    ),
                  ),
                );
              };

        await tester.pumpWidget(
          _wrapPage(
            home: const ProductsPage(),
            productsRepository: productsRepo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'lama');
        await tester.pump(const Duration(milliseconds: 450));

        await tester.enterText(find.byType(TextField), 'baru');
        await tester.pump(const Duration(milliseconds: 450));

        secondCompleter.complete(
          const ProductPageResult(
            items: <Product>[
              Product(
                id: 10,
                itemCode: 'KT-NEW',
                name: 'Barang Terbaru',
                piecesPerBox: 6,
                sellingPricePiece: '10000.00',
                sellingPriceBox: '55000.00',
                isActive: true,
                version: 1,
              ),
            ],
            pagination: PaginationMeta(
              currentPage: 1,
              perPage: 25,
              total: 1,
              lastPage: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Barang Terbaru'), findsOneWidget);

        firstCompleter.complete(
          const ProductPageResult(
            items: <Product>[
              Product(
                id: 9,
                itemCode: 'KT-OLD',
                name: 'Barang Lama',
                piecesPerBox: 6,
                sellingPricePiece: '5000.00',
                sellingPriceBox: '25000.00',
                isActive: true,
                version: 1,
              ),
            ],
            pagination: PaginationMeta(
              currentPage: 1,
              perPage: 25,
              total: 1,
              lastPage: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Barang Terbaru'), findsOneWidget);
        expect(find.text('Barang Lama'), findsNothing);
        expect(requestedPages.last, 1);

        final element = tester.element(find.byType(ProductsPage));
        final container = ProviderScope.containerOf(element);
        expect(container.read(productsControllerProvider).items, hasLength(1));
      },
    );

    testWidgets('handles 409 VERSION_CONFLICT in ProductFormPage', (
      tester,
    ) async {
      final productsRepo = _FakeProductsRepository()
        ..onUpdateProduct =
            ({
              required int id,
              required String itemCode,
              required String name,
              required int piecesPerBox,
              required String sellingPricePiece,
              required String sellingPriceBox,
              required bool isActive,
              required int version,
              required bool acknowledgeSimilarName,
            }) {
              return Future<Product>.error(
                const VersionConflictFailure(
                  message: 'Data barang telah diubah oleh admin lain.',
                  currentVersion: 2,
                  currentProductJson: <String, dynamic>{
                    'id': 1,
                    'item_code': 'KT-001',
                    'name': 'Mobil Remote Control Turbo',
                    'pieces_per_box': 12,
                    'selling_price_piece': '47500.25',
                    'selling_price_box': '510000.00',
                    'is_active': true,
                    'version': 2,
                  },
                ),
              );
            };

      await tester.pumpWidget(
        _wrapPage(
          home: const ProductFormPage(productId: 1),
          productsRepository: productsRepo,
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Simpan Perubahan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan Perubahan'));
      await tester.pumpAndSettle();

      expect(find.text('Data Sudah Diubah Pengguna Lain'), findsOneWidget);
      await tester.tap(find.text('Muat Ulang Data Terbaru'));
      await tester.pumpAndSettle();

      expect(find.text('Mobil Remote Control Turbo'), findsOneWidget);
    });
  });
}
