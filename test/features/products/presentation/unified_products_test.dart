import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/app/router.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/splash_gate.dart';
import 'package:kelvin_toys/features/inventory/data/inventory_repository.dart';
import 'package:kelvin_toys/features/inventory/domain/cost_history.dart';
import 'package:kelvin_toys/features/inventory/domain/inventory_product.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_movement.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_operation.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';
import 'package:kelvin_toys/features/orders/data/orders_repository.dart';
import 'package:kelvin_toys/features/orders/domain/order.dart';
import 'package:kelvin_toys/features/orders/presentation/orders_controller.dart';
import 'package:kelvin_toys/features/inventory/presentation/inventory_products_controller.dart';
import 'package:kelvin_toys/features/products/data/products_repository.dart';
import 'package:kelvin_toys/features/products/domain/product.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository(this.user);

  UserAccount? user;

  @override
  Future<UserAccount?> restoreSession() async => user;

  @override
  Future<UserAccount> fetchMe() async => user!;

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

class _UnifiedFakeProductsRepo implements ProductsRepository {
  int legacyCreateCalls = 0;
  int unifiedCreateCalls = 0;
  int updateCalls = 0;
  final List<String> capturedKeys = <String>[];
  final List<InitialStockInput?> capturedInitialStocks = <InitialStockInput?>[];
  final List<String?> capturedLatestCosts = <String?>[];

  Future<UnifiedProductCreateResult> Function({
    required String idempotencyKey,
    required String itemCode,
    required String name,
    required int piecesPerBox,
    required String sellingPricePiece,
    required String sellingPriceBox,
    required bool isActive,
    String? latestCostPiece,
    InitialStockInput? initialStock,
    required bool acknowledgeSimilarName,
    required bool acknowledgeZeroCost,
    required bool acknowledgeBelowCost,
  })?
  onCreateUnified;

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
    legacyCreateCalls++;
    throw UnimplementedError();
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
    unifiedCreateCalls++;
    capturedKeys.add(idempotencyKey);
    capturedInitialStocks.add(initialStock);
    capturedLatestCosts.add(latestCostPiece);

    if (onCreateUnified != null) {
      return onCreateUnified!(
        idempotencyKey: idempotencyKey,
        itemCode: itemCode,
        name: name,
        piecesPerBox: piecesPerBox,
        sellingPricePiece: sellingPricePiece,
        sellingPriceBox: sellingPriceBox,
        isActive: isActive,
        latestCostPiece: latestCostPiece,
        initialStock: initialStock,
        acknowledgeSimilarName: acknowledgeSimilarName,
        acknowledgeZeroCost: acknowledgeZeroCost,
        acknowledgeBelowCost: acknowledgeBelowCost,
      );
    }

    return UnifiedProductCreateResult(
      product: InventoryProduct(
        id: 10,
        itemCode: itemCode.toUpperCase(),
        name: name,
        piecesPerBox: piecesPerBox,
        sellingPricePiece: sellingPricePiece,
        sellingPriceBox: sellingPriceBox,
        sellableStock: initialStock == null ? 0 : initialStock.inputQuantity,
        latestCostPiece: latestCostPiece,
        hasStockHistory: initialStock != null,
        isActive: isActive,
        version: 1,
      ),
      receipt: null,
      idempotentReplay: false,
    );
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
    updateCalls++;
    return Product(
      id: id,
      itemCode: itemCode,
      name: name,
      piecesPerBox: piecesPerBox,
      sellingPricePiece: sellingPricePiece,
      sellingPriceBox: sellingPriceBox,
      isActive: isActive,
      version: version + 1,
    );
  }

  @override
  Future<Product> updateProductStatus({
    required int id,
    required bool isActive,
    required int version,
  }) => throw UnimplementedError();

  @override
  Future<ProductDeleteResult> deleteProduct({
    required int id,
    required int version,
  }) => throw UnimplementedError();
}

class _UnifiedFakeInventoryRepo implements InventoryRepository {
  int restockCalls = 0;
  int costUpdateCalls = 0;
  bool forSales = false;

  InventoryProduct currentProduct = const InventoryProduct(
    id: 1,
    itemCode: 'KT-001',
    name: 'Mobil Remote Control',
    piecesPerBox: 12,
    sellingPricePiece: '45000.00',
    sellingPriceBox: '500000.00',
    sellableStock: 24,
    latestCostPiece: '30000.00',
    hasStockHistory: true,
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
    final item = forSales
        ? const InventoryProduct(
            id: 1,
            itemCode: 'KT-001',
            name: 'Mobil Remote Control',
            piecesPerBox: 12,
            sellingPricePiece: '45000.00',
            sellingPriceBox: '500000.00',
            sellableStock: 24,
            isActive: true,
          )
        : currentProduct;
    return InventoryProductPageResult(
      items: <InventoryProduct>[item],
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
    return currentProduct;
  }

  @override
  Future<StockReceiptPageResult> fetchReceipts({
    int page = 1,
    int perPage = 25,
    StockReceiptType? type,
    int? productId,
    String? dateFrom,
    String? dateTo,
  }) async {
    return const StockReceiptPageResult(
      items: <StockReceipt>[],
      pagination: PaginationMeta(
        currentPage: 1,
        perPage: 10,
        total: 0,
        lastPage: 1,
      ),
    );
  }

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
  }) async {
    return const StockMovementPageResult(
      items: <StockMovement>[],
      pagination: PaginationMeta(
        currentPage: 1,
        perPage: 10,
        total: 0,
        lastPage: 1,
      ),
    );
  }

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
  Future<CostHistoryPageResult> fetchCostHistory({
    required int productId,
    int page = 1,
    int perPage = 25,
  }) async {
    return const CostHistoryPageResult(
      product: CostHistoryProductSummary(
        id: 1,
        itemCode: 'KT-001',
        name: 'Mobil Remote Control',
        latestCostPiece: '30000.00',
      ),
      items: <CostHistoryEntry>[],
      pagination: PaginationMeta(
        currentPage: 1,
        perPage: 10,
        total: 0,
        lastPage: 1,
      ),
    );
  }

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
  }) async {
    restockCalls++;
    currentProduct = InventoryProduct(
      id: currentProduct.id,
      itemCode: currentProduct.itemCode,
      name: currentProduct.name,
      piecesPerBox: currentProduct.piecesPerBox,
      sellingPricePiece: currentProduct.sellingPricePiece,
      sellingPriceBox: currentProduct.sellingPriceBox,
      sellableStock: currentProduct.sellableStock + items.first.inputQuantity,
      latestCostPiece: currentProduct.latestCostPiece,
      hasStockHistory: true,
      isActive: currentProduct.isActive,
      version: (currentProduct.version ?? 1),
    );
    return StockReceiptSubmitResult(
      receipt: const StockReceipt(
        id: 1,
        receiptNumber: 'RCV-001',
        type: StockReceiptType.restock,
        notes: null,
        actorName: 'Admin',
        actorUsername: 'admin',
        postedAt: null,
        createdAt: null,
      ),
      idempotentReplay: false,
    );
  }

  @override
  Future<InventoryProduct> updateProductCost({
    required int productId,
    required int version,
    required String latestCostPiece,
    required String reason,
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  }) async {
    costUpdateCalls++;
    currentProduct = InventoryProduct(
      id: currentProduct.id,
      itemCode: currentProduct.itemCode,
      name: currentProduct.name,
      piecesPerBox: currentProduct.piecesPerBox,
      sellingPricePiece: currentProduct.sellingPricePiece,
      sellingPriceBox: currentProduct.sellingPriceBox,
      sellableStock: currentProduct.sellableStock,
      latestCostPiece: latestCostPiece,
      hasStockHistory: currentProduct.hasStockHistory,
      isActive: currentProduct.isActive,
      version: version + 1,
    );
    return currentProduct;
  }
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
  name: 'Budi Sales',
  username: 'budi_sales',
  role: UserRole.sales,
  isActive: true,
);

Widget _buildApp({
  required AuthRepository authRepository,
  required ProductsRepository productsRepository,
  required InventoryRepository inventoryRepository,
}) {
  return ProviderScope(
    overrides: [
      splashDurationProvider.overrideWithValue(Duration.zero),
      appConfigProvider.overrideWithValue(
        AppConfig.fromRaw('http://localhost:8000/api/v1'),
      ),
      authRepositoryProvider.overrideWithValue(authRepository),
      ordersRepositoryProvider.overrideWithValue(_NoopOrdersRepo()),
      orderPollingIntervalProvider.overrideWithValue(Duration.zero),
      productsRepositoryProvider.overrideWithValue(productsRepository),
      inventoryRepositoryProvider.overrideWithValue(inventoryRepository),
    ],
    child: const KelvinToysApp(),
  );
}

void main() {
  group('Unified Barang & Stok', () {
    testWidgets(
      'sales sees unified Barang & Stok without modal, legacy /inventory redirects, and /admin/products/new is blocked',
      (tester) async {
        final inventoryRepo = _UnifiedFakeInventoryRepo()..forSales = true;

        await tester.pumpWidget(
          _buildApp(
            authRepository: _FakeAuthRepository(_salesUser),
            productsRepository: _UnifiedFakeProductsRepo(),
            inventoryRepository: inventoryRepo,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Barang & Stok'), findsOneWidget);
        await tester.tap(find.text('Barang & Stok'));
        await tester.pumpAndSettle();

        expect(find.text('Mobil Remote Control'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Stok layak jual: 24 pcs'),
          findsOneWidget,
        );
        expect(find.textContaining('Modal'), findsNothing);
        expect(find.text('Tambah Barang'), findsNothing);

        final element = tester.element(find.byType(KelvinToysApp));
        final container = ProviderScope.containerOf(element);

        // Legacy /inventory redirects to /products
        container.read(appRouterProvider).go('/inventory');
        await tester.pumpAndSettle();
        expect(find.text('Barang & Stok'), findsOneWidget);

        // Deep link to /admin/products/new is blocked for sales
        container.read(appRouterProvider).go('/admin/products/new');
        await tester.pumpAndSettle();
        expect(find.text('Kelvin Toys — Sales'), findsOneWidget);
      },
    );

    testWidgets(
      'unified create Case A (no cost, no stock) and Case C (atomic box initial stock + warnings + same idempotency_key)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final productsRepo = _UnifiedFakeProductsRepo();
        var attempt = 0;
        productsRepo.onCreateUnified =
            ({
              required String idempotencyKey,
              required String itemCode,
              required String name,
              required int piecesPerBox,
              required String sellingPricePiece,
              required String sellingPriceBox,
              required bool isActive,
              String? latestCostPiece,
              InitialStockInput? initialStock,
              required bool acknowledgeSimilarName,
              required bool acknowledgeZeroCost,
              required bool acknowledgeBelowCost,
            }) async {
              attempt++;
              if (itemCode == 'KT-UNI-C' && attempt == 2) {
                throw const NetworkConnectionFailure(
                  isTimeout: true,
                  message: 'Timeout.',
                );
              }
              if (itemCode == 'KT-UNI-C' && !acknowledgeSimilarName) {
                throw const SimilarNameConfirmationFailure(
                  message: 'Nama mirip.',
                  candidates: <SimilarProductCandidate>[
                    SimilarProductCandidate(
                      id: 1,
                      itemCode: 'KT-001',
                      name: 'Mobil Miniatur Lama',
                      isActive: true,
                    ),
                  ],
                );
              }
              return UnifiedProductCreateResult(
                product: InventoryProduct(
                  id: 10,
                  itemCode: itemCode,
                  name: name,
                  piecesPerBox: piecesPerBox,
                  sellingPricePiece: sellingPricePiece,
                  sellingPriceBox: sellingPriceBox,
                  sellableStock: initialStock == null ? 0 : 24,
                  latestCostPiece: latestCostPiece,
                  hasStockHistory: initialStock != null,
                  isActive: isActive,
                  version: 1,
                ),
                receipt: null,
                idempotentReplay: false,
              );
            };

        await tester.pumpWidget(
          _buildApp(
            authRepository: _FakeAuthRepository(_adminUser),
            productsRepository: productsRepo,
            inventoryRepository: _UnifiedFakeInventoryRepo(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang & Stok'));
        await tester.pumpAndSettle();

        // Case A: without modal & without initial stock
        await tester.tap(find.text('Tambah Barang'));
        await tester.pumpAndSettle();

        // Urutan field: modal paling atas/pertama, lalu harga per pcs,
        // terakhir harga per dus.
        final modalLabel = find.text('Modal Acuan per Pcs (Opsional)');
        final pricePieceLabel = find.text('Harga Jual per Pcs');
        final priceBoxLabel = find.text('Harga Jual per Dus (Total 1 Dus)');
        expect(modalLabel, findsOneWidget);
        expect(pricePieceLabel, findsOneWidget);
        expect(priceBoxLabel, findsOneWidget);
        expect(
          tester.getTopLeft(modalLabel).dx,
          lessThan(tester.getTopLeft(pricePieceLabel).dx),
        );
        expect(
          tester.getTopLeft(priceBoxLabel).dy,
          greaterThan(tester.getTopLeft(pricePieceLabel).dy),
        );

        final fieldsA = find.byType(TextFormField);
        await tester.enterText(fieldsA.at(0), 'KT-UNI-A');
        await tester.enterText(fieldsA.at(1), 'Balon Warna');
        await tester.enterText(fieldsA.at(2), '100');
        // fieldsA.at(3) = modal (opsional, dikosongkan)
        await tester.enterText(fieldsA.at(4), '1000');
        await tester.enterText(fieldsA.at(5), '90000');

        await tester.ensureVisible(find.text('Simpan Barang'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Simpan Barang'));
        await tester.pumpAndSettle();

        expect(productsRepo.legacyCreateCalls, 0);
        expect(productsRepo.unifiedCreateCalls, 1);
        expect(productsRepo.capturedLatestCosts.first, isNull);
        expect(productsRepo.capturedInitialStocks.first, isNull);

        // Case C: with initial stock enabled -> modal required, then timeout + similar name with SAME idempotency_key
        await tester.tap(find.text('Tambah Barang'));
        await tester.pumpAndSettle();

        final fieldsC = find.byType(TextFormField);
        await tester.enterText(fieldsC.at(0), 'KT-UNI-C');
        await tester.enterText(fieldsC.at(1), 'Mobil Miniatur');
        await tester.enterText(fieldsC.at(2), '12');
        // fieldsC.at(3) = modal, diisi belakangan di bawah
        await tester.enterText(fieldsC.at(4), '25000');
        await tester.enterText(fieldsC.at(5), '280000');

        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        expect(
          find.byType(DropdownButtonFormField<StockInputUnit>),
          findsOneWidget,
        );

        // Submit without modal -> validation error
        await tester.tap(find.text('Simpan Barang'));
        await tester.pumpAndSettle();
        expect(
          find.text('Modal acuan wajib diisi saat menambahkan stok awal.'),
          findsOneWidget,
        );

        // Enter modal & 2 box
        await tester.ensureVisible(fieldsC.at(3));
        await tester.enterText(fieldsC.at(3), '18000');
        await tester.tap(find.text('Pcs'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dus').last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Jumlah (Dus)'),
          '2',
        );
        await tester.pumpAndSettle();
        expect(find.text('Preview total stok awal: 24 pcs'), findsOneWidget);

        await tester.ensureVisible(find.text('Simpan Barang'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Simpan Barang'));
        await tester.pumpAndSettle();

        // Attempt 2 timed out -> Simpan Ulang with same key
        expect(find.text('Simpan Ulang'), findsOneWidget);
        await tester.tap(find.text('Simpan Ulang'));
        await tester.pumpAndSettle();

        // Attempt 3 triggered similar name -> Tetap Simpan with same key
        expect(find.text('Nama Barang Mirip Ditemukan'), findsOneWidget);
        await tester.tap(find.text('Tetap Simpan'));
        await tester.pumpAndSettle();

        expect(productsRepo.legacyCreateCalls, 0);
        expect(productsRepo.unifiedCreateCalls, 4);
        final caseCKeys = productsRepo.capturedKeys.sublist(1);
        expect(caseCKeys.toSet(), hasLength(1));
      },
    );

    testWidgets(
      'existing product page separates edit/restock/cost actions, guards unsaved draft, and clears cache on logout',
      (tester) async {
        final productsRepo = _UnifiedFakeProductsRepo();
        final inventoryRepo = _UnifiedFakeInventoryRepo();

        await tester.pumpWidget(
          _buildApp(
            authRepository: _FakeAuthRepository(_adminUser),
            productsRepository: productsRepo,
            inventoryRepository: inventoryRepo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang & Stok'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Mobil Remote Control'));
        await tester.pumpAndSettle();

        // Saldo stok read-only; no "Ganti total stok"
        expect(
          find.bySemanticsLabel('Stok layak jual: 24 pcs'),
          findsOneWidget,
        );
        expect(find.textContaining('Ganti total stok'), findsNothing);

        // Edit name creates unsaved draft -> trying to open Tambah Stok warns
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Nama Barang'),
          'Mobil Remote Control V2',
        );
        await tester.ensureVisible(find.text('Tambah Stok'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tambah Stok'));
        await tester.pumpAndSettle();
        expect(find.text('Perubahan Belum Disimpan'), findsOneWidget);

        await tester.tap(find.text('Batalkan Draft'));
        await tester.pumpAndSettle();
        expect(find.text('Form Tambah Stok'), findsOneWidget);

        // Only restock runs, not edit or cost update
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Modal penerimaan per pcs'),
          '31000',
        );
        await tester.ensureVisible(find.text('Konfirmasi Tambah Stok'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Konfirmasi Tambah Stok'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Konfirmasi'));
        await tester.pumpAndSettle();

        expect(inventoryRepo.restockCalls, 1);
        expect(productsRepo.updateCalls, 0);
        expect(inventoryRepo.costUpdateCalls, 0);

        // Logout clears unified list cache
        final element = tester.element(find.byType(KelvinToysApp));
        final container = ProviderScope.containerOf(element);
        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Keluar'));
        await tester.pumpAndSettle();

        expect(
          container.read(inventoryProductsControllerProvider).items,
          isEmpty,
        );
      },
    );
  });
}
