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

class _FakeInventoryRepository implements InventoryRepository {
  Future<StockReceiptSubmitResult> Function({
    required String idempotencyKey,
    required List<StockReceiptItemInput> items,
    String? notes,
    required bool acknowledgeZeroCost,
    required bool acknowledgeBelowCost,
  })?
  onSubmitRestock;

  Future<InventoryProduct> Function({
    required int productId,
    required int version,
    required String latestCostPiece,
    required String reason,
    required bool acknowledgeZeroCost,
    required bool acknowledgeBelowCost,
  })?
  onUpdateCost;

  InventoryProduct adminProduct = const InventoryProduct(
    id: 10,
    itemCode: 'KT-EDU-01',
    name: 'Puzzle Kayu Angka',
    piecesPerBox: 12,
    sellingPricePiece: '15000.00',
    sellingPriceBox: '170000.00',
    sellableStock: 24,
    latestCostPiece: null,
    hasStockHistory: false,
    isActive: true,
    version: 1,
  );

  InventoryProduct salesProduct = const InventoryProduct(
    id: 10,
    itemCode: 'KT-EDU-01',
    name: 'Puzzle Kayu Angka',
    piecesPerBox: 12,
    sellingPricePiece: '15000.00',
    sellingPriceBox: '170000.00',
    sellableStock: 24,
    isActive: true,
  );

  bool forSales = false;

  @override
  Future<InventoryProductPageResult> fetchInventoryProducts({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) async {
    return InventoryProductPageResult(
      items: <InventoryProduct>[forSales ? salesProduct : adminProduct],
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
    return forSales ? salesProduct : adminProduct;
  }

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
    if (onSubmitRestock != null) {
      return onSubmitRestock!(
        idempotencyKey: idempotencyKey,
        items: items,
        notes: notes,
        acknowledgeZeroCost: acknowledgeZeroCost,
        acknowledgeBelowCost: acknowledgeBelowCost,
      );
    }
    return StockReceiptSubmitResult(
      receipt: StockReceipt(
        id: 1,
        receiptNumber: 'RCV-001',
        type: StockReceiptType.restock,
        notes: notes,
        actorName: 'Admin',
        actorUsername: 'admin',
        postedAt: null,
        createdAt: null,
      ),
      idempotentReplay: false,
    );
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
        perPage: 25,
        total: 0,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<StockReceipt> fetchReceiptDetail(int id) => throw UnimplementedError();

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
        perPage: 25,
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
      perPage: 25,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  Future<StockOperation> fetchStockOperationDetail(int id) =>
      throw UnimplementedError();

  @override
  Future<InventoryProduct> updateProductCost({
    required int productId,
    required int version,
    required String latestCostPiece,
    required String reason,
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  }) async {
    if (onUpdateCost != null) {
      return onUpdateCost!(
        productId: productId,
        version: version,
        latestCostPiece: latestCostPiece,
        reason: reason,
        acknowledgeZeroCost: acknowledgeZeroCost,
        acknowledgeBelowCost: acknowledgeBelowCost,
      );
    }
    return adminProduct;
  }

  @override
  Future<CostHistoryPageResult> fetchCostHistory({
    required int productId,
    int page = 1,
    int perPage = 25,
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
  name: 'Budi Sales',
  username: 'budi_sales',
  role: UserRole.sales,
  isActive: true,
);

Widget _buildApp({
  required AuthRepository authRepository,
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
      inventoryRepositoryProvider.overrideWithValue(inventoryRepository),
    ],
    child: const KelvinToysApp(),
  );
}

void main() {
  group('Tahap 4A Persediaan & Modal', () {
    testWidgets(
      'sales sees sellable stock without modal/admin actions and cannot deep-link admin restock',
      (tester) async {
        final repo = _FakeInventoryRepository()..forSales = true;

        await tester.pumpWidget(
          _buildApp(
            authRepository: _FakeAuthRepository(_salesUser),
            inventoryRepository: repo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang & Stok'));
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel('Stok layak jual: 24 pcs'),
          findsOneWidget,
        );
        expect(find.textContaining('Modal'), findsNothing);
        expect(find.text('Input Stok Awal'), findsNothing);
        expect(find.text('Input Restock'), findsNothing);

        final element = tester.element(find.byType(KelvinToysApp));
        final container = ProviderScope.containerOf(element);
        container.read(appRouterProvider).go('/admin/inventory/restock');
        await tester.pumpAndSettle();

        expect(find.text('Kelvin Toys — Sales'), findsOneWidget);
      },
    );

    testWidgets(
      'admin restock preserves same idempotency_key across warning acknowledgement and timeout retry',
      (tester) async {
        final sentKeys = <String>[];
        var attempt = 0;

        final repo = _FakeInventoryRepository()
          ..onSubmitRestock =
              ({
                required String idempotencyKey,
                required List<StockReceiptItemInput> items,
                String? notes,
                required bool acknowledgeZeroCost,
                required bool acknowledgeBelowCost,
              }) async {
                attempt++;
                sentKeys.add(idempotencyKey);
                if (attempt == 1) {
                  throw const NetworkConnectionFailure(
                    isTimeout: true,
                    message: 'Waktu tunggu koneksi habis.',
                  );
                }
                if (attempt == 2 && !acknowledgeBelowCost) {
                  throw const BelowCostConfirmationFailure(
                    message: 'Harga jual di bawah modal.',
                    warnings: <BelowCostWarning>[
                      BelowCostWarning(
                        productId: 10,
                        itemCode: 'KT-EDU-01',
                        name: 'Puzzle Kayu Angka',
                        latestCostPiece: '20000.00',
                        piecesPerBox: 12,
                        expectedBoxCost: '240000.00',
                        sellingPricePiece: '15000.00',
                        sellingPriceBox: '170000.00',
                        pieceBelowCost: true,
                        boxBelowCost: true,
                      ),
                    ],
                  );
                }
                return StockReceiptSubmitResult(
                  receipt: StockReceipt(
                    id: 15,
                    receiptNumber: 'RCV-015',
                    type: StockReceiptType.restock,
                    notes: notes,
                    actorName: 'Admin',
                    actorUsername: 'admin',
                    postedAt: null,
                    createdAt: null,
                  ),
                  idempotentReplay: false,
                );
              };

        await tester.pumpWidget(
          _buildApp(
            authRepository: _FakeAuthRepository(_adminUser),
            inventoryRepository: repo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang & Stok'));
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel('Modal terbaru: Belum ditetapkan'),
          findsOneWidget,
        );

        final element = tester.element(find.byType(KelvinToysApp));
        ProviderScope.containerOf(
          element,
        ).read(appRouterProvider).push('/admin/inventory/restock');
        await tester.pumpAndSettle();

        // Select product via server-side lookup
        await tester.tap(find.text('Pilih Barang (Cari Server-Side)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('KT-EDU-01 — Puzzle Kayu Angka'));
        await tester.pumpAndSettle();

        // Switch unit to Dus (box) and enter quantity 2 -> preview 24 pcs
        await tester.tap(find.text('Pcs'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dus').last);
        await tester.pumpAndSettle();

        final qtyField = find.widgetWithText(TextFormField, 'Jumlah (Dus)');
        await tester.enterText(qtyField, '2');
        final costField = find.widgetWithText(
          TextFormField,
          'Modal penerimaan per pcs',
        );
        await tester.enterText(costField, '20000');
        await tester.pumpAndSettle();

        expect(
          find.text('Preview konversi: 24 pcs • Nilai penerimaan: Rp 480.000'),
          findsOneWidget,
        );

        await tester.ensureVisible(find.text('Simpan Tambah Stok'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Simpan Tambah Stok'));
        await tester.pumpAndSettle();

        expect(find.text('Konfirmasi Tambah Stok'), findsOneWidget);
        await tester.tap(find.text('Posting Dokumen'));
        await tester.pumpAndSettle();

        // Attempt 1 timed out: form inputs preserved, ambiguous error shown
        expect(find.text('Cek Dokumen Penerimaan'), findsOneWidget);
        expect(find.text('Simpan Ulang'), findsOneWidget);
        expect(sentKeys, hasLength(1));

        // Retry with Simpan Ulang -> Attempt 2 returns BELOW_COST_CONFIRMATION_REQUIRED
        await tester.tap(find.text('Simpan Ulang'));
        await tester.pumpAndSettle();
        expect(
          find.text('Peringatan Harga Jual di Bawah Modal'),
          findsOneWidget,
        );

        // Acknowledge -> Attempt 3 succeeds with exact same idempotency_key
        await tester.tap(find.text('Tetap Lanjut'));
        await tester.pumpAndSettle();

        expect(sentKeys, hasLength(3));
        expect(sentKeys.toSet(), hasLength(1));
        expect(find.text('Barang & Stok'), findsOneWidget);
      },
    );

    testWidgets('logout clears inventory list state', (tester) async {
      final repo = _FakeInventoryRepository();

      await tester.pumpWidget(
        _buildApp(
          authRepository: _FakeAuthRepository(_adminUser),
          inventoryRepository: repo,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Barang & Stok'));
      await tester.pumpAndSettle();
      expect(find.text('Puzzle Kayu Angka'), findsOneWidget);

      final element = tester.element(find.byType(KelvinToysApp));
      final container = ProviderScope.containerOf(element);

      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keluar'));
      await tester.pumpAndSettle();

      expect(
        container.read(inventoryProductsControllerProvider).items,
        isEmpty,
      );
    });
  });
}
