import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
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

class _FakeProductsRepo implements ProductsRepository {
  @override
  Future<ProductDeleteResult> deleteProduct({
    required int id,
    required int version,
  }) => throw UnimplementedError();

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
  }) => throw UnimplementedError();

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
    required int id,
    required int version,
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

class _FakeInventoryRepo implements InventoryRepository {
  InventoryProduct product = const InventoryProduct(
    id: 10,
    itemCode: 'KT-COND-01',
    name: 'Mainan Kondisi',
    piecesPerBox: 12,
    sellingPricePiece: '15000.00',
    sellingPriceBox: '170000.00',
    sellableStock: 30,
    unsellableStock: 5,
    latestCostPiece: '10000.00',
    hasStockHistory: true,
    canDelete: false,
    isActive: true,
    version: 1,
  );

  final List<StockOperation> operations = <StockOperation>[];
  final List<String> conditionIdempotencyKeys = <String>[];
  final List<String> adjustIdempotencyKeys = <String>[];

  Future<StockOperationSubmitResult> Function({
    required StockOperationType operationType,
    required String idempotencyKey,
    required int productId,
    required int inputQuantity,
    required StockInputUnit inputUnit,
    int? expectedPiecesPerBox,
    required String reason,
    String? externalReference,
  })?
  onConditionOp;

  Future<StockOperationSubmitResult> Function({
    required String idempotencyKey,
    required int productId,
    required StockBucket stockBucket,
    required int countedPhysicalQty,
    required int expectedVersion,
    required int expectedSystemBalance,
    required String reason,
  })?
  onAdjustOp;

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
      items: <InventoryProduct>[product],
      pagination: const PaginationMeta(
        currentPage: 1,
        perPage: 25,
        total: 1,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<InventoryProduct> fetchInventoryProductDetail(int id) async => product;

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
  }) async {
    conditionIdempotencyKeys.add(idempotencyKey);
    if (onConditionOp != null) {
      return onConditionOp!(
        operationType: operationType,
        idempotencyKey: idempotencyKey,
        productId: productId,
        inputQuantity: inputQuantity,
        inputUnit: inputUnit,
        expectedPiecesPerBox: expectedPiecesPerBox,
        reason: reason,
        externalReference: externalReference,
      );
    }
    throw UnimplementedError();
  }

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
  }) async {
    adjustIdempotencyKeys.add(idempotencyKey);
    if (onAdjustOp != null) {
      return onAdjustOp!(
        idempotencyKey: idempotencyKey,
        productId: productId,
        stockBucket: stockBucket,
        countedPhysicalQty: countedPhysicalQty,
        expectedVersion: expectedVersion,
        expectedSystemBalance: expectedSystemBalance,
        reason: reason,
      );
    }
    throw UnimplementedError();
  }

  @override
  Future<StockOperationPageResult> fetchStockOperations({
    int page = 1,
    int perPage = 25,
    int? productId,
    StockOperationType? operationType,
    StockBucket? stockBucket,
    String? dateFrom,
    String? dateTo,
  }) async {
    return StockOperationPageResult(
      items: operations,
      pagination: PaginationMeta(
        currentPage: 1,
        perPage: perPage,
        total: operations.length,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<StockOperation> fetchStockOperationDetail(int id) =>
      throw UnimplementedError();

  @override
  Future<CostHistoryPageResult> fetchCostHistory({
    required int productId,
    int page = 1,
    int perPage = 25,
  }) async => const CostHistoryPageResult(
    product: CostHistoryProductSummary(
      id: 10,
      itemCode: 'KT-COND-01',
      name: 'Mainan Kondisi',
      latestCostPiece: '10000.00',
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
  name: 'Admin Utama',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
);

const _salesUser = UserAccount(
  id: 2,
  name: 'Sales Toko',
  username: 'sales',
  role: UserRole.sales,
  isActive: true,
);

Widget _buildApp({
  required AuthRepository authRepo,
  required InventoryRepository inventoryRepo,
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
      productsRepositoryProvider.overrideWithValue(_FakeProductsRepo()),
    ],
    child: const KelvinToysApp(),
  );
}

void main() {
  group('Tahap 4B Domain Parsing', () {
    test(
      'parses unsellable_stock for admin, null for sales, and parses paired movements & no_op',
      () {
        final adminProd = InventoryProduct.fromJson(<String, dynamic>{
          'id': 10,
          'item_code': 'KT-COND-01',
          'name': 'Mainan Kondisi',
          'pieces_per_box': 12,
          'selling_price_piece': '15000.00',
          'selling_price_box': '170000.00',
          'sellable_stock': 18,
          'unsellable_stock': 12,
          'latest_cost_piece': '10000.00',
          'is_active': true,
          'version': 2,
        });
        expect(adminProd.unsellableStock, 12);

        final salesProd = InventoryProduct.fromJson(<String, dynamic>{
          'id': 10,
          'item_code': 'KT-COND-01',
          'name': 'Mainan Kondisi',
          'pieces_per_box': 12,
          'selling_price_piece': '15000.00',
          'selling_price_box': '170000.00',
          'sellable_stock': 18,
          'is_active': true,
        });
        expect(salesProd.unsellableStock, isNull);

        final submitResult = StockOperationSubmitResult.fromJson(
          <String, dynamic>{
            'success': true,
            'data': <String, dynamic>{
              'operation': <String, dynamic>{
                'id': 5,
                'operation_number': 'OPR-20261214134000-XY12AB',
                'operation_type': 'mark_unsellable',
                'product_id': 10,
                'product': <String, dynamic>{
                  'id': 10,
                  'item_code': 'KT-COND-01',
                  'name': 'Mainan Kondisi',
                },
                'stock_bucket': null,
                'input_quantity': 1,
                'input_unit': 'box',
                'snapshot_pieces_per_box': 12,
                'total_pieces': 12,
                'counted_physical_qty': null,
                'system_balance_before': null,
                'system_balance_after': null,
                'delta_pieces': null,
                'no_op': false,
                'reason': 'Dus penyok di gudang',
                'external_reference': null,
                'correction_of_operation_id': null,
                'actor': <String, dynamic>{
                  'id': 1,
                  'name': 'Admin Utama',
                  'username': 'admin_kelvin',
                },
                'posted_at': '2026-12-14T13:40:00+00:00',
                'created_at': '2026-12-14T13:40:00+00:00',
                'movements': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 21,
                    'product_id': 10,
                    'stock_bucket': 'sellable',
                    'movement_type': 'mark_unsellable',
                    'quantity_delta': -12,
                    'balance_before': 30,
                    'balance_after': 18,
                    'pair_group_id': 'pair-1',
                  },
                  <String, dynamic>{
                    'id': 22,
                    'product_id': 10,
                    'stock_bucket': 'unsellable',
                    'movement_type': 'mark_unsellable',
                    'quantity_delta': 12,
                    'balance_before': 0,
                    'balance_after': 12,
                    'pair_group_id': 'pair-1',
                  },
                ],
              },
              'product': <String, dynamic>{
                'id': 10,
                'item_code': 'KT-COND-01',
                'name': 'Mainan Kondisi',
                'pieces_per_box': 12,
                'selling_price_piece': '15000.00',
                'selling_price_box': '170000.00',
                'sellable_stock': 18,
                'unsellable_stock': 12,
                'latest_cost_piece': '10000.00',
                'is_active': true,
                'version': 2,
              },
              'idempotent_replay': false,
            },
          },
        );
        expect(submitResult.operation.movements.length, 2);
        expect(submitResult.operation.operationType.isTransfer, isTrue);
        expect(submitResult.product.unsellableStock, 12);

        final movement = StockMovement.fromJson(<String, dynamic>{
          'id': 99,
          'product_id': 10,
          'stock_bucket': 'unsellable',
          'movement_type': 'stock_adjustment',
          'quantity_delta': -2,
          'balance_before': 5,
          'balance_after': 3,
        });
        expect(movement.stockBucket, StockBucket.unsellable);
        expect(movement.movementTypeLabel, 'Koreksi Stok Fisik');
      },
    );
  });

  group('Tahap 4B UI & Flows', () {
    testWidgets(
      'Mark Unsellable: shows balances, conversion preview, confirmation, retries timeout with same key, updates balance & grouped history without altering cost',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var attempts = 0;
        final repo = _FakeInventoryRepo();
        repo.onConditionOp =
            ({
              required StockOperationType operationType,
              required String idempotencyKey,
              required int productId,
              required int inputQuantity,
              required StockInputUnit inputUnit,
              int? expectedPiecesPerBox,
              required String reason,
              String? externalReference,
            }) async {
              attempts++;
              if (attempts == 1) {
                throw const NetworkConnectionFailure(
                  isTimeout: true,
                  message: 'Timeout',
                );
              }
              const updatedProduct = InventoryProduct(
                id: 10,
                itemCode: 'KT-COND-01',
                name: 'Mainan Kondisi',
                piecesPerBox: 12,
                sellingPricePiece: '15000.00',
                sellingPriceBox: '170000.00',
                sellableStock: 18,
                unsellableStock: 17,
                latestCostPiece: '10000.00',
                hasStockHistory: true,
                canDelete: false,
                isActive: true,
                version: 2,
              );
              final op = StockOperation(
                id: 5,
                operationNumber: 'OPR-20261214-01',
                operationType: StockOperationType.markUnsellable,
                productId: 10,
                productCode: 'KT-COND-01',
                productName: 'Mainan Kondisi',
                stockBucket: null,
                inputQuantity: inputQuantity,
                inputUnit: inputUnit,
                snapshotPiecesPerBox: 12,
                totalPieces: 12,
                countedPhysicalQty: null,
                systemBalanceBefore: null,
                systemBalanceAfter: null,
                deltaPieces: null,
                noOp: false,
                reason: reason,
                externalReference: externalReference,
                correctionOfOperationId: null,
                actorName: 'Admin Utama',
                actorUsername: 'admin',
                postedAt: DateTime(2026, 12, 14, 13, 40),
                createdAt: DateTime(2026, 12, 14, 13, 40),
                movements: const <StockOperationMovement>[
                  StockOperationMovement(
                    id: 21,
                    productId: 10,
                    stockBucket: StockBucket.sellable,
                    movementType: 'mark_unsellable',
                    quantityDelta: -12,
                    balanceBefore: 30,
                    balanceAfter: 18,
                    pairGroupId: 'pair-1',
                  ),
                  StockOperationMovement(
                    id: 22,
                    productId: 10,
                    stockBucket: StockBucket.unsellable,
                    movementType: 'mark_unsellable',
                    quantityDelta: 12,
                    balanceBefore: 5,
                    balanceAfter: 17,
                    pairGroupId: 'pair-1',
                  ),
                ],
              );
              repo.product = updatedProduct;
              repo.operations.insert(0, op);
              return StockOperationSubmitResult(
                operation: op,
                product: updatedProduct,
                idempotentReplay: false,
              );
            };

        await tester.pumpWidget(
          _buildApp(
            authRepo: _FakeAuthRepository(_adminUser),
            inventoryRepo: repo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang & Stok'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mainan Kondisi'));
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel('Stok layak jual: 30 pcs'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Stok tidak layak jual: 5 pcs'),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.text('Kondisi Barang & Penyesuaian Stok'),
        );
        await tester.tap(find.text('Kondisi Barang & Penyesuaian Stok'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Tandai Tidak Layak Jual'));
        await tester.pumpAndSettle();

        // Switch unit to Dus (1 dus = 12 pcs)
        await tester.tap(find.text('Pcs'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dus').last);
        await tester.pumpAndSettle();

        expect(find.textContaining('Konversi: 12 pcs'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Alasan *'),
          'Dus penyok di gudang',
        );

        await tester.ensureVisible(
          find.text('Konfirmasi Tandai Tidak Layak Jual'),
        );
        await tester.tap(find.text('Konfirmasi Tandai Tidak Layak Jual'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('Stok layak jual 30 -> 18 pcs.'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('Stok tidak layak jual 5 -> 17 pcs.'),
          ),
          findsOneWidget,
        );

        // First attempt times out -> inputs preserved & ambiguous message shown
        await tester.tap(find.widgetWithText(FilledButton, 'Konfirmasi'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Status penyimpanan belum dapat dipastikan'),
          findsOneWidget,
        );

        // Retry with same payload -> uses identical idempotency key
        await tester.ensureVisible(
          find.text('Konfirmasi Tandai Tidak Layak Jual'),
        );
        await tester.tap(find.text('Konfirmasi Tandai Tidak Layak Jual'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Konfirmasi'));
        await tester.pumpAndSettle();

        expect(repo.conditionIdempotencyKeys.length, 2);
        expect(
          repo.conditionIdempotencyKeys[0],
          repo.conditionIdempotencyKeys[1],
        );
        expect(
          find.bySemanticsLabel('Stok layak jual: 18 pcs'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Stok tidak layak jual: 17 pcs'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Modal terbaru: Rp 10.000'),
          findsOneWidget,
        );

        // Open Kondisi & Koreksi tab -> shows grouped transfer operation
        await tester.ensureVisible(find.text('Kondisi & Koreksi'));
        await tester.tap(find.text('Kondisi & Koreksi'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Transfer Kondisi (Total fisik tetap)'),
          findsOneWidget,
        );
        expect(find.text('OPR-20261214-01'), findsOneWidget);
      },
    );

    testWidgets(
      'Koreksi Stok Fisik: handles STOCK_SNAPSHOT_CONFLICT by reloading balance & clearing stale count, and handles zero-delta no_op',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var adjustAttempt = 0;
        final repo = _FakeInventoryRepo();
        repo.onAdjustOp =
            ({
              required String idempotencyKey,
              required int productId,
              required StockBucket stockBucket,
              required int countedPhysicalQty,
              required int expectedVersion,
              required int expectedSystemBalance,
              required String reason,
            }) async {
              adjustAttempt++;
              if (adjustAttempt == 1) {
                repo.product = const InventoryProduct(
                  id: 10,
                  itemCode: 'KT-COND-01',
                  name: 'Mainan Kondisi',
                  piecesPerBox: 12,
                  sellingPricePiece: '15000.00',
                  sellingPriceBox: '170000.00',
                  sellableStock: 28,
                  unsellableStock: 5,
                  latestCostPiece: '10000.00',
                  hasStockHistory: true,
                  canDelete: false,
                  isActive: true,
                  version: 2,
                );
                throw const StockSnapshotConflictFailure(
                  message: 'Saldo berubah oleh user lain.',
                  currentVersion: 2,
                  currentBucketBalance: 28,
                );
              }

              final op = StockOperation(
                id: 9,
                operationNumber: 'OPR-ADJ-009',
                operationType: StockOperationType.stockAdjustment,
                productId: 10,
                productCode: 'KT-COND-01',
                productName: 'Mainan Kondisi',
                stockBucket: stockBucket,
                inputQuantity: null,
                inputUnit: null,
                snapshotPiecesPerBox: null,
                totalPieces: null,
                countedPhysicalQty: countedPhysicalQty,
                systemBalanceBefore: 28,
                systemBalanceAfter: 28,
                deltaPieces: 0,
                noOp: true,
                reason: reason,
                externalReference: null,
                correctionOfOperationId: null,
                actorName: 'Admin Utama',
                actorUsername: 'admin',
                postedAt: DateTime(2026, 12, 14, 14, 0),
                createdAt: DateTime(2026, 12, 14, 14, 0),
                movements: const <StockOperationMovement>[],
              );
              repo.operations.insert(0, op);
              return StockOperationSubmitResult(
                operation: op,
                product: repo.product,
                idempotentReplay: false,
              );
            };

        await tester.pumpWidget(
          _buildApp(
            authRepo: _FakeAuthRepository(_adminUser),
            inventoryRepo: repo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang & Stok'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mainan Kondisi'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.text('Kondisi Barang & Penyesuaian Stok'),
        );
        await tester.tap(find.text('Kondisi Barang & Penyesuaian Stok'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Koreksi Stok Fisik'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(
            TextFormField,
            'Jumlah Fisik Hasil Hitung (pcs) *',
          ),
          '27',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Alasan Koreksi *'),
          'Stock opname rak A',
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Selisih: -3 pcs'), findsOneWidget);

        await tester.ensureVisible(find.text('Simpan Koreksi Stok'));
        await tester.tap(find.text('Simpan Koreksi Stok'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Konfirmasi'));
        await tester.pumpAndSettle();

        // Snapshot conflict reloaded balance to 28 and cleared the stale count '27'
        expect(find.text('28 pcs'), findsOneWidget);
        expect(
          find.textContaining('Saldo terbaru dimuat ulang'),
          findsOneWidget,
        );
        final countField = tester.widget<TextFormField>(
          find.widgetWithText(
            TextFormField,
            'Jumlah Fisik Hasil Hitung (pcs) *',
          ),
        );
        expect(countField.controller?.text, isEmpty);

        // Re-enter physical count = 28 (zero delta / no_op)
        await tester.enterText(
          find.widgetWithText(
            TextFormField,
            'Jumlah Fisik Hasil Hitung (pcs) *',
          ),
          '28',
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'Selisih: 0 pcs (pemeriksaan tanpa pergerakan stok',
          ),
          findsOneWidget,
        );

        await tester.ensureVisible(find.text('Simpan Koreksi Stok'));
        await tester.tap(find.text('Simpan Koreksi Stok'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Konfirmasi'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Pemeriksaan tercatat tanpa selisih'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Sales role does not see Stok Tidak Layak Jual or any condition/adjustment actions',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _FakeInventoryRepo();
        repo.product = const InventoryProduct(
          id: 10,
          itemCode: 'KT-COND-01',
          name: 'Mainan Kondisi',
          piecesPerBox: 12,
          sellingPricePiece: '15000.00',
          sellingPriceBox: '170000.00',
          sellableStock: 18,
          unsellableStock: null,
          latestCostPiece: null,
          isActive: true,
        );

        await tester.pumpWidget(
          _buildApp(
            authRepo: _FakeAuthRepository(_salesUser),
            inventoryRepo: repo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang & Stok'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mainan Kondisi'));
        await tester.pumpAndSettle();

        expect(find.text('Stok Layak Jual'), findsOneWidget);
        expect(find.textContaining('Tidak Layak Jual'), findsNothing);
        expect(find.text('Kondisi Barang & Penyesuaian Stok'), findsNothing);
      },
    );
  });
}
