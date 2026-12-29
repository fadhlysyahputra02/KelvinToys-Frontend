import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/auth/presentation/splash_gate.dart';
import 'package:kelvin_toys/features/customers/data/customers_repository.dart';
import 'package:kelvin_toys/features/customers/domain/customer.dart';
import 'package:kelvin_toys/features/inventory/data/inventory_repository.dart';
import 'package:kelvin_toys/features/inventory/domain/cost_history.dart';
import 'package:kelvin_toys/features/inventory/domain/inventory_product.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_movement.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_operation.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';
import 'package:kelvin_toys/features/orders/data/orders_repository.dart';
import 'package:kelvin_toys/features/orders/domain/order.dart';
import 'package:kelvin_toys/features/orders/presentation/orders_controller.dart';
import 'package:kelvin_toys/features/products/data/products_repository.dart';
import 'package:kelvin_toys/features/products/domain/product.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository(this.user);

  UserAccount? user;
  int fetchMeCalls = 0;

  @override
  Future<UserAccount?> restoreSession() async => user;

  @override
  Future<UserAccount> fetchMe() async {
    fetchMeCalls++;
    return user!;
  }

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> logout() async {
    user = null;
  }
}

class _FakeInventoryRepo implements InventoryRepository {
  Future<InventoryProductPageResult> Function({
    int page,
    int perPage,
    String? search,
    bool? isActive,
  })?
  onFetchProducts;

  Future<InventoryProduct> Function(int id)? onFetchDetail;

  InventoryProduct detailProduct = const InventoryProduct(
    id: 1,
    itemCode: 'KT-DEL-01',
    name: 'Barang Hapus',
    piecesPerBox: 12,
    sellingPricePiece: '15000.00',
    sellingPriceBox: '170000.00',
    sellableStock: 0,
    latestCostPiece: null,
    hasStockHistory: false,
    canDelete: true,
    deleteBlockReason: null,
    isActive: true,
    version: 1,
  );

  @override
  Future<InventoryProductPageResult> fetchInventoryProducts({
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
    return InventoryProductPageResult(
      items: <InventoryProduct>[detailProduct],
      pagination: PaginationMeta(
        currentPage: page,
        perPage: perPage,
        total: 1,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<InventoryProduct> fetchInventoryProductDetail(int id) async {
    if (onFetchDetail != null) return onFetchDetail!(id);
    return detailProduct;
  }

  @override
  Future<CostHistoryPageResult> fetchCostHistory({
    required int productId,
    int page = 1,
    int perPage = 25,
  }) async => const CostHistoryPageResult(
    product: CostHistoryProductSummary(
      id: 1,
      itemCode: 'KT-DEL-01',
      name: 'Barang Hapus',
      latestCostPiece: null,
    ),
    items: <CostHistoryEntry>[],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 10,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  Future<StockMovementPageResult> fetchMovements({
    int page = 1,
    int perPage = 25,
    int? productId,
    StockReceiptType? movementType,
    StockBucket? stockBucket,
    String? dateFrom,
    String? dateTo,
    String? movementTypeValue,
    int? stockLocationId,
    String? search,
  }) async => const StockMovementPageResult(
    items: <StockMovement>[],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 10,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  Future<StockMovementPageResult> fetchAdminGudangMovements({
    int page = 1,
    int perPage = 25,
    int? productId,
    String? dateFrom,
    String? dateTo,
    String? movementTypeValue,
    int? stockLocationId,
    String? search,
  }) => fetchMovements(
    page: page,
    perPage: perPage,
    productId: productId,
    dateFrom: dateFrom,
    dateTo: dateTo,
    movementTypeValue: movementTypeValue,
    stockLocationId: stockLocationId,
    search: search,
  );

  @override
  Future<StockOperationSubmitResult> submitStockConditionOperation({
    required StockOperationType operationType,
    required String idempotencyKey,
    required int productId,
    required int inputQuantity,
    required StockInputUnit inputUnit,
    int? expectedPiecesPerBox,
    required String reason,
    String? externalReference,
    int? correctionOfOperationId,
  }) => throw UnimplementedError();

  @override
  Future<StockOperationSubmitResult> submitStockAdjustment({
    required String idempotencyKey,
    required int productId,
    required StockBucket stockBucket,
    required int countedPhysicalQty,
    required int expectedVersion,
    required int expectedSystemBalance,
    required String reason,
    String? externalReference,
    int? correctionOfOperationId,
  }) => throw UnimplementedError();

  @override
  Future<StockOperationPageResult> fetchStockOperations({
    int page = 1,
    int perPage = 25,
    int? productId,
    StockOperationType? operationType,
    StockBucket? stockBucket,
    String? dateFrom,
    String? dateTo,
  }) async => const StockOperationPageResult(
    items: <StockOperation>[],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 10,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  Future<StockOperation> fetchStockOperationDetail(int id) =>
      throw UnimplementedError();

  @override
  Future<StockReceiptPageResult> fetchReceipts({
    int page = 1,
    int perPage = 25,
    StockReceiptType? type,
    int? productId,
    String? dateFrom,
    String? dateTo,
  }) async => const StockReceiptPageResult(
    items: <StockReceipt>[],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 10,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  Future<StockReceipt> fetchReceiptDetail(int id) => throw UnimplementedError();

  @override
  Future<StockReceiptSubmitResult> submitInitialStock({
    required String idempotencyKey,
    required List<StockReceiptItemInput> items,
    String? notes,
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  }) => throw UnimplementedError();

  @override
  Future<StockReceiptSubmitResult> submitRestock({
    required String idempotencyKey,
    required List<StockReceiptItemInput> items,
    String? notes,
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  }) => throw UnimplementedError();

  @override
  Future<InventoryProduct> updateProductCost({
    required int productId,
    required int version,
    required String latestCostPiece,
    required String reason,
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  }) => throw UnimplementedError();
}

class _FakeProductsRepo implements ProductsRepository {
  int deleteCalls = 0;
  int? lastDeletedVersion;
  Future<ProductDeleteResult> Function(int id, int version)? onDelete;
  final List<String> createIdempotencyKeys = <String>[];
  Future<UnifiedProductCreateResult> Function({
    required String idempotencyKey,
    required String itemCode,
    required String name,
  })?
  onCreateUnified;

  @override
  Future<ProductDeleteResult> deleteProduct({
    required int id,
    required int version,
  }) async {
    deleteCalls++;
    lastDeletedVersion = version;
    if (onDelete != null) return onDelete!(id, version);
    return ProductDeleteResult(deleted: true, id: id, itemCode: 'KT-DEL-01');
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
  }) => throw UnimplementedError();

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
    createIdempotencyKeys.add(idempotencyKey);
    if (onCreateUnified != null) {
      return onCreateUnified!(
        idempotencyKey: idempotencyKey,
        itemCode: itemCode,
        name: name,
      );
    }
    throw UnimplementedError();
  }

  @override
  Future<Product> fetchProductDetail(int id) => throw UnimplementedError();

  @override
  Future<ProductPageResult> fetchProducts({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) => throw UnimplementedError();

  @override
  Future<Product> updateProduct({
    required String itemCode,
    required String name,
    required int piecesPerBox,
    required String sellingPricePiece,
    required String sellingPriceBox,
    required bool isActive,
    required int version,
    required int id,
    bool acknowledgeSimilarName = false,
    bool acknowledgeBelowCost = false,
  }) => throw UnimplementedError();

  @override
  Future<Product> updateProductStatus({
    required int id,
    required bool isActive,
    required int version,
  }) => throw UnimplementedError();
}

class _FakeCustomersRepo implements CustomersRepository {
  Future<CustomerPageResult> Function({int page})? onFetch;

  @override
  Future<CustomerPageResult> fetchCustomers({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) async {
    if (onFetch != null) return onFetch!(page: page);
    return const CustomerPageResult(
      items: <Customer>[
        Customer(id: 1, name: 'Bintang Mainan', isActive: true, version: 1),
      ],
      pagination: PaginationMeta(
        currentPage: 1,
        perPage: 25,
        total: 1,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<Customer> createCustomer({
    required String name,
    required bool isActive,
    bool acknowledgeSimilarName = false,
  }) => throw UnimplementedError();

  @override
  Future<Customer> fetchCustomerDetail(int id) => throw UnimplementedError();

  @override
  Future<Customer> updateCustomerName({
    required int id,
    required String name,
    required int version,
    bool acknowledgeSimilarName = false,
  }) => throw UnimplementedError();

  @override
  Future<Customer> updateCustomerStatus({
    required int id,
    required bool isActive,
    required int version,
  }) => throw UnimplementedError();
}

class _NoopOrdersRepo implements OrdersRepository {
  @override
  Future<void> deleteDraftOrder({
    required int orderId,
    required bool asAdmin,
  }) => throw UnimplementedError();
  @override
  Future<ProductBookingsSummary> fetchProductBookings(int productId) async =>
      const ProductBookingsSummary(
        productId: 0,
        itemCode: '',
        productName: '',
        sellableStock: 0,
        reservedStock: 0,
        availableStock: 0,
        bookings: <ProductBookingEntry>[],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
  name: 'Sales Lapangan',
  username: 'sales',
  role: UserRole.sales,
  isActive: true,
);

Widget _buildApp({
  required _FakeAuthRepository authRepo,
  required _FakeInventoryRepo inventoryRepo,
  required _FakeProductsRepo productsRepo,
  required _FakeCustomersRepo customersRepo,
}) {
  return ProviderScope(
    overrides: [
      splashDurationProvider.overrideWithValue(Duration.zero),
      appConfigProvider.overrideWithValue(
        AppConfig.fromRaw('http://localhost:8000/api/v1'),
      ),
      authRepositoryProvider.overrideWithValue(authRepo),
      ordersRepositoryProvider.overrideWithValue(_NoopOrdersRepo()),
      orderPollingIntervalProvider.overrideWithValue(Duration.zero),
      inventoryRepositoryProvider.overrideWithValue(inventoryRepo),
      productsRepositoryProvider.overrideWithValue(productsRepo),
      customersRepositoryProvider.overrideWithValue(customersRepo),
    ],
    child: const KelvinToysApp(),
  );
}

void main() {
  group('List persistence & Hapus Barang', () {
    testWidgets(
      'lists do NOT disappear when periodic auth/me returns the same user, and refresh error preserves existing items',
      (tester) async {
        final authRepo = _FakeAuthRepository(_adminUser);
        var productFetchCount = 0;
        final inventoryRepo = _FakeInventoryRepo()
          ..onFetchProducts =
              ({
                int page = 1,
                int perPage = 25,
                String? search,
                bool? isActive,
              }) async {
                productFetchCount++;
                if (productFetchCount == 2) {
                  throw const NetworkConnectionFailure(
                    isTimeout: true,
                    message: 'Koneksi refresh terputus.',
                  );
                }
                return const InventoryProductPageResult(
                  items: <InventoryProduct>[
                    InventoryProduct(
                      id: 1,
                      itemCode: 'KT-001',
                      name: 'Produk Tetap Tampil',
                      piecesPerBox: 12,
                      sellingPricePiece: '10000.00',
                      sellingPriceBox: '110000.00',
                      sellableStock: 5,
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
                );
              };

        final customersRepo = _FakeCustomersRepo();

        await tester.pumpWidget(
          _buildApp(
            authRepo: authRepo,
            inventoryRepo: inventoryRepo,
            productsRepo: _FakeProductsRepo(),
            customersRepo: customersRepo,
          ),
        );
        await tester.pumpAndSettle();

        // Open Barang & Stok
        await tester.tap(find.text('Barang & Stok'));
        await tester.pumpAndSettle();
        expect(find.text('Produk Tetap Tampil'), findsOneWidget);

        // Simulate periodic auth/me check returning the SAME user
        final element = tester.element(find.byType(KelvinToysApp));
        final container = ProviderScope.containerOf(element);
        await container
            .read(authControllerProvider.notifier)
            .checkActiveSession();
        await tester.pumpAndSettle();

        expect(authRepo.fetchMeCalls, 1);
        expect(find.text('Produk Tetap Tampil'), findsOneWidget);

        // Refresh fails with network error -> existing items MUST remain visible
        await tester.tap(find.byTooltip('Muat Ulang'));
        await tester.pumpAndSettle();
        expect(find.text('Produk Tetap Tampil'), findsOneWidget);
        expect(find.text('Koneksi refresh terputus.'), findsOneWidget);

        // Navigate back and open Customer Langganan
        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pelanggan Langganan'));
        await tester.pumpAndSettle();
        expect(find.text('Bintang Mainan'), findsOneWidget);

        // Periodic auth/me check again -> customer list MUST remain visible
        await container
            .read(authControllerProvider.notifier)
            .checkActiveSession();
        await tester.pumpAndSettle();
        expect(find.text('Bintang Mainan'), findsOneWidget);
      },
    );

    testWidgets(
      'Hapus Barang: cancel does not call API, konfirmasi hard delete riwayat tetap tampil, and successful delete on last page steps back',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final productsRepo = _FakeProductsRepo();
        var deleted = false;
        final requestedPages = <int>[];

        final inventoryRepo = _FakeInventoryRepo()
          ..onFetchProducts =
              ({
                int page = 1,
                int perPage = 25,
                String? search,
                bool? isActive,
              }) async {
                requestedPages.add(page);
                if (!deleted && page == 2) {
                  return const InventoryProductPageResult(
                    items: <InventoryProduct>[
                      InventoryProduct(
                        id: 1,
                        itemCode: 'KT-DEL-01',
                        name: 'Barang Hapus',
                        piecesPerBox: 12,
                        sellingPricePiece: '15000.00',
                        sellingPriceBox: '170000.00',
                        sellableStock: 0,
                        hasStockHistory: false,
                        canDelete: true,
                        isActive: true,
                        version: 1,
                      ),
                    ],
                    pagination: PaginationMeta(
                      currentPage: 2,
                      perPage: 25,
                      total: 26,
                      lastPage: 2,
                    ),
                  );
                }
                if (deleted && page == 2) {
                  return const InventoryProductPageResult(
                    items: <InventoryProduct>[],
                    pagination: PaginationMeta(
                      currentPage: 2,
                      perPage: 25,
                      total: 25,
                      lastPage: 1,
                    ),
                  );
                }
                return const InventoryProductPageResult(
                  items: <InventoryProduct>[
                    InventoryProduct(
                      id: 99,
                      itemCode: 'KT-099',
                      name: 'Barang Halaman 1',
                      piecesPerBox: 12,
                      sellingPricePiece: '15000.00',
                      sellingPriceBox: '170000.00',
                      sellableStock: 10,
                      hasStockHistory: true,
                      canDelete: false,
                      isActive: true,
                      version: 1,
                    ),
                  ],
                  pagination: PaginationMeta(
                    currentPage: 1,
                    perPage: 25,
                    total: 26,
                    lastPage: 2,
                  ),
                );
              };

        await tester.pumpWidget(
          _buildApp(
            authRepo: _FakeAuthRepository(_adminUser),
            inventoryRepo: inventoryRepo,
            productsRepo: productsRepo,
            customersRepo: _FakeCustomersRepo(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang & Stok'));
        await tester.pumpAndSettle();

        // Move to page 2
        await tester.tap(find.text('Berikutnya'));
        await tester.pumpAndSettle();
        expect(find.text('Barang Hapus'), findsOneWidget);

        // Open detail
        await tester.tap(find.text('Barang Hapus'));
        await tester.pumpAndSettle();

        // Cancel delete -> must NOT call API
        await tester.tap(find.text('Hapus Barang'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'Hapus permanen barang KT-DEL-01 — Barang Hapus?',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('Riwayat transaksi yang sudah ada tetap ada'),
          findsOneWidget,
        );
        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();
        expect(productsRepo.deleteCalls, 0);

        // Confirm delete -> calls API with version 1, pops back, and page 2 empty steps back to page 1
        await tester.tap(find.text('Hapus Barang'));
        await tester.pumpAndSettle();
        deleted = true;
        await tester.tap(find.widgetWithText(FilledButton, 'Hapus Barang'));
        await tester.pumpAndSettle();

        expect(productsRepo.deleteCalls, 1);
        expect(productsRepo.lastDeletedVersion, 1);
        expect(find.text('Barang Halaman 1'), findsOneWidget);
        expect(requestedPages.last, 1);
      },
    );

    testWidgets(
      'Hapus Barang ditolak pesanan aktif (422 PRODUCT_DELETE_BLOCKED) menampilkan pesan backend',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final productsRepo = _FakeProductsRepo()
          ..onDelete = (id, version) async {
            throw const ProductDeleteBlockedFailure(
              message:
                  'Barang masih dipakai pesanan aktif ORD-123 sehingga '
                  'belum dapat dihapus.',
            );
          };

        await tester.pumpWidget(
          _buildApp(
            authRepo: _FakeAuthRepository(_adminUser),
            inventoryRepo: _FakeInventoryRepo(),
            productsRepo: productsRepo,
            customersRepo: _FakeCustomersRepo(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang & Stok'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Barang Hapus'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Hapus Barang'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Hapus Barang'));
        await tester.pumpAndSettle();

        expect(find.text('Barang Tidak Dapat Dihapus'), findsOneWidget);
        expect(
          find.textContaining('masih dipakai pesanan aktif ORD-123'),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(FilledButton, 'Nonaktifkan Barang'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Reusing itemCode after hard delete gets new product id without inheriting old cache, and 410 resets idempotency key',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var currentProduct = const InventoryProduct(
          id: 1,
          itemCode: 'KT-REUSE-01',
          name: 'Barang Lama',
          piecesPerBox: 12,
          sellingPricePiece: '15000.00',
          sellingPriceBox: '170000.00',
          sellableStock: 0,
          hasStockHistory: false,
          canDelete: true,
          isActive: true,
          version: 1,
        );
        var isDeleted = false;
        var createAttempts = 0;

        final productsRepo = _FakeProductsRepo()
          ..onDelete = (id, version) async {
            isDeleted = true;
            return ProductDeleteResult(
              deleted: true,
              id: id,
              itemCode: 'KT-REUSE-01',
            );
          }
          ..onCreateUnified =
              ({
                required String idempotencyKey,
                required String itemCode,
                required String name,
              }) async {
                createAttempts++;
                if (createAttempts == 1) {
                  throw const IdempotencyResourceDeletedFailure(
                    message:
                        'Barang untuk permintaan sebelumnya sudah dihapus.',
                  );
                }
                const created = InventoryProduct(
                  id: 2,
                  itemCode: 'KT-REUSE-01',
                  name: 'Barang Baru',
                  piecesPerBox: 6,
                  sellingPricePiece: '20000.00',
                  sellingPriceBox: '115000.00',
                  sellableStock: 0,
                  hasStockHistory: false,
                  canDelete: true,
                  isActive: true,
                  version: 1,
                );
                currentProduct = created;
                isDeleted = false;
                return const UnifiedProductCreateResult(
                  product: created,
                  receipt: null,
                  idempotentReplay: false,
                );
              };

        final inventoryRepo = _FakeInventoryRepo()
          ..onFetchProducts =
              ({
                int page = 1,
                int perPage = 25,
                String? search,
                bool? isActive,
              }) async {
                return InventoryProductPageResult(
                  items: isDeleted
                      ? const <InventoryProduct>[]
                      : <InventoryProduct>[currentProduct],
                  pagination: PaginationMeta(
                    currentPage: 1,
                    perPage: 25,
                    total: isDeleted ? 0 : 1,
                    lastPage: 1,
                  ),
                );
              }
          ..onFetchDetail = (id) async {
            expect(id, currentProduct.id);
            return currentProduct;
          };

        await tester.pumpWidget(
          _buildApp(
            authRepo: _FakeAuthRepository(_adminUser),
            inventoryRepo: inventoryRepo,
            productsRepo: productsRepo,
            customersRepo: _FakeCustomersRepo(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang & Stok'));
        await tester.pumpAndSettle();
        expect(find.text('Barang Lama'), findsOneWidget);

        // Hard delete old product id=1
        await tester.tap(find.text('Barang Lama'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hapus Barang'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Hapus Barang'));
        await tester.pumpAndSettle();
        expect(find.text('Barang Lama'), findsNothing);

        // Create new product with same itemCode -> first attempt hits 410 and resets key, second succeeds
        await tester.tap(find.text('Tambah Barang'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Kode Item'),
          'KT-REUSE-01',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Nama Barang'),
          'Barang Baru',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Isi Pcs per Dus'),
          '6',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Harga Jual per Pcs'),
          '20000',
        );
        await tester.enterText(
          find.widgetWithText(
            TextFormField,
            'Harga Jual per Dus (Total 1 Dus)',
          ),
          '115000',
        );

        await tester.tap(find.text('Simpan Barang'));
        await tester.pumpAndSettle();
        expect(
          find.text('Barang untuk permintaan sebelumnya sudah dihapus.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Simpan Barang'));
        await tester.pumpAndSettle();

        expect(productsRepo.createIdempotencyKeys.length, 2);
        expect(
          productsRepo.createIdempotencyKeys[0],
          isNot(productsRepo.createIdempotencyKeys[1]),
        );

        // Detail of new product uses id=2 and shows Barang Baru, not Barang Lama
        expect(find.text('Barang Baru'), findsOneWidget);
        expect(find.text('Barang Lama'), findsNothing);
      },
    );

    testWidgets('Sales role cannot see Hapus Barang button', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _buildApp(
          authRepo: _FakeAuthRepository(_salesUser),
          inventoryRepo: _FakeInventoryRepo(),
          productsRepo: _FakeProductsRepo(),
          customersRepo: _FakeCustomersRepo(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Barang & Stok'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Barang Hapus'));
      await tester.pumpAndSettle();

      expect(find.text('Hapus Barang'), findsNothing);
      expect(find.text('Nonaktifkan'), findsNothing);
    });
  });
}
