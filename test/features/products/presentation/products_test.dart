import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/app/router.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/products/data/products_repository.dart';
import 'package:kelvin_toys/features/products/domain/product.dart';
import 'package:kelvin_toys/features/products/presentation/products_controller.dart';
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
    final created = Product(
      id: 2,
      itemCode: itemCode.toUpperCase(),
      name: name,
      piecesPerBox: piecesPerBox,
      sellingPricePiece: sellingPricePiece,
      sellingPriceBox: sellingPriceBox,
      isActive: isActive,
      version: 1,
    );
    storedProducts.add(created);
    return created;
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
    final updated = Product(
      id: id,
      itemCode: itemCode.toUpperCase(),
      name: name,
      piecesPerBox: piecesPerBox,
      sellingPricePiece: sellingPricePiece,
      sellingPriceBox: sellingPriceBox,
      isActive: isActive,
      version: version + 1,
    );
    return updated;
  }

  @override
  Future<Product> updateProductStatus({
    required int id,
    required bool isActive,
    required int version,
  }) async {
    final existing = storedProducts.firstWhere((p) => p.id == id);
    return Product(
      id: existing.id,
      itemCode: existing.itemCode,
      name: existing.name,
      piecesPerBox: existing.piecesPerBox,
      sellingPricePiece: existing.sellingPricePiece,
      sellingPriceBox: existing.sellingPriceBox,
      isActive: isActive,
      version: version + 1,
    );
  }
}

const _adminUser = UserAccount(
  id: 1,
  name: 'Admin Toko',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
);

const _salesUser = UserAccount(
  id: 2,
  name: 'Budi Sales',
  username: 'budi_sales',
  role: UserRole.sales,
  isActive: true,
);

Widget _buildApp({
  required AuthRepository authRepository,
  required ProductsRepository productsRepository,
}) {
  return ProviderScope(
    overrides: [
      appConfigProvider.overrideWithValue(
        AppConfig.fromRaw('http://localhost:8000/api/v1'),
      ),
      authRepositoryProvider.overrideWithValue(authRepository),
      productsRepositoryProvider.overrideWithValue(productsRepository),
    ],
    child: const KelvinToysApp(),
  );
}

void main() {
  group('Tahap 3A Master Barang', () {
    testWidgets(
      'sales sees active products without admin actions and is blocked from admin form deep link',
      (tester) async {
        final productsRepo = _FakeProductsRepository();

        await tester.pumpWidget(
          _buildApp(
            authRepository: _FakeAuthRepository(_salesUser),
            productsRepository: productsRepo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang'));
        await tester.pumpAndSettle();

        expect(find.text('Master Barang'), findsOneWidget);
        expect(find.text('Mobil Remote Control'), findsOneWidget);
        expect(find.text('Tambah Barang'), findsNothing);
        expect(find.text('Ubah'), findsNothing);
        expect(find.text('Nonaktifkan'), findsNothing);

        final element = tester.element(find.byType(KelvinToysApp));
        final container = ProviderScope.containerOf(element);
        container.read(appRouterProvider).go('/admin/products/new');
        await tester.pumpAndSettle();

        expect(find.text('Kelvin Toys — Sales'), findsOneWidget);
      },
    );

    testWidgets(
      'debounces search, resets page on filter change, and ignores out-of-order stale responses',
      (tester) async {
        final firstCompleter = Completer<ProductPageResult>();
        final secondCompleter = Completer<ProductPageResult>();
        final requestedSearches = <String?>[];
        final requestedPages = <int>[];

        final productsRepo = _FakeProductsRepository()
          ..onFetchProducts =
              ({
                int page = 1,
                int perPage = 25,
                String? search,
                bool? isActive,
              }) {
                requestedSearches.add(search);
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
          _buildApp(
            authRepository: _FakeAuthRepository(_adminUser),
            productsRepository: productsRepo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'lama');
        await tester.pump(const Duration(milliseconds: 450));

        await tester.enterText(find.byType(TextField), 'baru');
        await tester.pump(const Duration(milliseconds: 450));

        // Newer response completes first.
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

        // Older slow response completes later and MUST be ignored.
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
      },
    );

    testWidgets(
      'form validates fields, does not overwrite box price, handles duplicate code, similar name confirmation, and prevents duplicate submit',
      (tester) async {
        final ackFlags = <bool>[];
        final createCompleter = Completer<Product>();
        var callCount = 0;

        final productsRepo = _FakeProductsRepository()
          ..onCreateProduct =
              ({
                required String itemCode,
                required String name,
                required int piecesPerBox,
                required String sellingPricePiece,
                required String sellingPriceBox,
                required bool isActive,
                required bool acknowledgeSimilarName,
              }) {
                callCount++;
                ackFlags.add(acknowledgeSimilarName);
                if (itemCode == 'DUP-01') {
                  return Future<Product>.error(
                    const ValidationFailure(
                      message: 'Validasi gagal.',
                      fieldErrors: <String, List<String>>{
                        'item_code': <String>['Kode item sudah digunakan.'],
                      },
                    ),
                  );
                }
                if (!acknowledgeSimilarName) {
                  return Future<Product>.error(
                    const SimilarNameConfirmationFailure(
                      message: 'Nama mirip ditemukan.',
                      candidates: <SimilarProductCandidate>[
                        SimilarProductCandidate(
                          id: 1,
                          itemCode: 'KT-001',
                          name: 'Mobil Remote Control',
                          isActive: true,
                        ),
                      ],
                    ),
                  );
                }
                return createCompleter.future;
              };

        await tester.pumpWidget(
          _buildApp(
            authRepository: _FakeAuthRepository(_adminUser),
            productsRepository: productsRepo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Tambah Barang'));
        await tester.pumpAndSettle();

        // Empty validation
        await tester.ensureVisible(find.text('Simpan Barang'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Simpan Barang'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Kode item wajib diisi.'));
        await tester.pumpAndSettle();
        expect(find.text('Kode item wajib diisi.'), findsOneWidget);

        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'DUP-01');
        await tester.enterText(fields.at(1), 'Mobil Remote');
        await tester.enterText(fields.at(2), '12');
        await tester.enterText(fields.at(4), '500000');
        await tester.enterText(fields.at(3), '45.000,50');

        // Changing piece price must NOT overwrite box price.
        expect(
          tester.widget<TextFormField>(fields.at(4)).controller?.text,
          '500000',
        );

        // Duplicate code error shown on field
        await tester.ensureVisible(find.text('Simpan Barang'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Simpan Barang'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(fields.at(0));
        await tester.pumpAndSettle();
        expect(find.text('Kode item sudah digunakan.'), findsOneWidget);

        // Change to unique code -> triggers similar name dialog
        await tester.enterText(fields.at(0), 'KT-002');
        await tester.ensureVisible(find.text('Simpan Barang'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Simpan Barang'));
        await tester.pumpAndSettle();

        expect(find.text('Nama Barang Mirip Ditemukan'), findsOneWidget);
        expect(find.text('Kode: KT-001'), findsOneWidget);

        // Tap Tetap Simpan -> sends with acknowledge_similar_name: true and prevents duplicate submit
        await tester.tap(find.text('Tetap Simpan'));
        await tester.pump();
        await tester.tap(find.byType(FilledButton).first, warnIfMissed: false);
        await tester.pump();

        expect(ackFlags, <bool>[false, false, true]);
        expect(callCount, 3);

        createCompleter.complete(
          const Product(
            id: 2,
            itemCode: 'KT-002',
            name: 'Mobil Remote',
            piecesPerBox: 12,
            sellingPricePiece: '45000.50',
            sellingPriceBox: '500000.00',
            isActive: true,
            version: 1,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Master Barang'), findsOneWidget);
      },
    );

    testWidgets(
      'handles 409 VERSION_CONFLICT by offering reload without silent overwrite',
      (tester) async {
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
          _buildApp(
            authRepository: _FakeAuthRepository(_adminUser),
            productsRepository: productsRepo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Ubah'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Simpan Perubahan'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Simpan Perubahan'));
        await tester.pumpAndSettle();

        expect(find.text('Data Sudah Diubah Pengguna Lain'), findsOneWidget);
        await tester.tap(find.text('Muat Ulang Data Terbaru'));
        await tester.pumpAndSettle();

        expect(find.text('Mobil Remote Control Turbo'), findsOneWidget);
      },
    );

    testWidgets('logout clears product list state', (tester) async {
      final productsRepo = _FakeProductsRepository();

      await tester.pumpWidget(
        _buildApp(
          authRepository: _FakeAuthRepository(_adminUser),
          productsRepository: productsRepo,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Barang'));
      await tester.pumpAndSettle();
      expect(find.text('Mobil Remote Control'), findsOneWidget);

      final element = tester.element(find.byType(KelvinToysApp));
      final container = ProviderScope.containerOf(element);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keluar'));
      await tester.pumpAndSettle();

      expect(container.read(productsControllerProvider).items, isEmpty);
    });
  });
}
