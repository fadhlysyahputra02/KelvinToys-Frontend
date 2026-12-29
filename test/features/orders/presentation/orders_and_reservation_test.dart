import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/app/router.dart';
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
import 'package:kelvin_toys/features/orders/presentation/order_form_page.dart';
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

class _FakeCustomersRepo implements CustomersRepository {
  @override
  Future<CustomerPageResult> fetchCustomers({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) async {
    return const CustomerPageResult(
      items: <Customer>[
        Customer(id: 1, name: 'Toko Bintang', isActive: true, version: 1),
      ],
      pagination: PaginationMeta(
        currentPage: 1,
        perPage: 15,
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
    itemCode: 'KT-RES-01',
    name: 'Mainan Pesanan',
    piecesPerBox: 12,
    sellingPricePiece: '15000.00',
    sellingPriceBox: '170000.00',
    sellableStock: 10,
    reservedStock: 4,
    availableStock: 6,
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
    return InventoryProductPageResult(
      items: <InventoryProduct>[product],
      pagination: const PaginationMeta(
        currentPage: 1,
        perPage: 15,
        total: 1,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<InventoryProduct> fetchInventoryProductDetail(int id) async => product;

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
    throw const AdjustmentBelowReservedStockFailure(
      message: 'Selesaikan atau revisi booking terkait terlebih dahulu.',
    );
  }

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
  }) async => const CostHistoryPageResult(
    product: CostHistoryProductSummary(
      id: 10,
      itemCode: 'KT-RES-01',
      name: 'Mainan Pesanan',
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

class _FakeOrdersRepo implements OrdersRepository {
  @override
  Future<void> deleteDraftOrder({
    required int orderId,
    required bool asAdmin,
  }) => throw UnimplementedError();

  final List<Order> orders = <Order>[];
  int fetchOrdersCalls = 0;
  int createDraftCalls = 0;
  int confirmCalls = 0;
  int reviseCalls = 0;
  int cancelCalls = 0;
  String? lastReviseReason;
  String? lastCancelReason;

  Future<OrderMutationResult> Function(int orderId, int version)? onConfirm;

  @override
  Future<OrderPageResult> fetchOrders({
    int page = 1,
    int perPage = 25,
    OrderStatus? status,
    int? ownerId,
    int? customerId,
    String? search,
    String? dateFrom,
    String? dateTo,
  }) async {
    fetchOrdersCalls++;
    return OrderPageResult(
      items: List<Order>.from(orders),
      pagination: PaginationMeta(
        currentPage: 1,
        perPage: perPage,
        total: orders.length,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<Order> fetchOrderDetail(int id) async =>
      orders.firstWhere((o) => o.id == id);

  @override
  Future<OrderMutationResult> createDraft({
    required String idempotencyKey,
    int? customerId,
    String? customerName,
    String? notes,
    List<OrderItemInput> items = const <OrderItemInput>[],
  }) async {
    createDraftCalls++;
    final order = Order(
      id: 101,
      orderNumber: 'ORD-20261214-0101',
      status: OrderStatus.draft,
      version: 1,
      customerId: customerId,
      customerType: customerId != null
          ? OrderCustomerType.master
          : OrderCustomerType.manual,
      customerNameSnapshot: customerId != null ? 'Toko Bintang' : customerName,
      notes: notes,
      totalAmount: '15000.00',
      owner: const OrderUserSummary(
        id: 2,
        name: 'Sales Satu',
        username: 'sales1',
      ),
      updatedBy: null,
      cancelledBy: null,
      lastRevisionReason: null,
      cancellationReason: null,
      confirmedAt: null,
      cancelledAt: null,
      createdAt: DateTime(2026, 12, 14, 14, 0),
      updatedAt: DateTime(2026, 12, 14, 14, 0),
      items: items
          .map(
            (i) => OrderItem(
              id: 1,
              productId: i.productId,
              itemCode: 'KT-RES-01',
              productName: 'Mainan Pesanan',
              inputQuantity: i.inputQuantity,
              inputUnit: i.inputUnit,
              snapshotPiecesPerBox: 12,
              totalPieces: i.inputQuantity,
              unitPriceSnapshot: '15000.00',
              lineTotal: '15000.00',
            ),
          )
          .toList(),
    );
    orders
      ..clear()
      ..add(order);
    return OrderMutationResult(order: order, idempotentReplay: false);
  }

  @override
  Future<OrderMutationResult> updateDraft({
    required int orderId,
    required int version,
    int? customerId,
    String? customerName,
    String? notes,
    required List<OrderItemInput> items,
  }) async {
    final existing = orders.firstWhere((o) => o.id == orderId);
    final updated = Order(
      id: existing.id,
      orderNumber: existing.orderNumber,
      status: OrderStatus.draft,
      version: existing.version + 1,
      customerId: customerId,
      customerType: customerId != null
          ? OrderCustomerType.master
          : OrderCustomerType.manual,
      customerNameSnapshot: customerId != null ? 'Toko Bintang' : customerName,
      notes: notes,
      totalAmount: '15000.00',
      owner: existing.owner,
      updatedBy: null,
      cancelledBy: null,
      lastRevisionReason: null,
      cancellationReason: null,
      confirmedAt: null,
      cancelledAt: null,
      createdAt: existing.createdAt,
      updatedAt: DateTime.now(),
      items: existing.items,
    );
    orders[0] = updated;
    return OrderMutationResult(order: updated, idempotentReplay: false);
  }

  @override
  Future<OrderMutationResult> confirmOrder({
    required int orderId,
    required String idempotencyKey,
    required int version,
  }) async {
    confirmCalls++;
    if (onConfirm != null) return onConfirm!(orderId, version);
    final existing = orders.firstWhere((o) => o.id == orderId);
    final confirmed = Order(
      id: existing.id,
      orderNumber: existing.orderNumber,
      status: OrderStatus.confirmed,
      version: existing.version + 1,
      customerId: existing.customerId,
      customerType: existing.customerType,
      customerNameSnapshot: existing.customerNameSnapshot,
      notes: existing.notes,
      totalAmount: existing.totalAmount,
      owner: existing.owner,
      updatedBy: null,
      cancelledBy: null,
      lastRevisionReason: null,
      cancellationReason: null,
      confirmedAt: DateTime.now(),
      cancelledAt: null,
      createdAt: existing.createdAt,
      updatedAt: DateTime.now(),
      items: existing.items,
    );
    orders[0] = confirmed;
    return OrderMutationResult(order: confirmed, idempotentReplay: false);
  }

  @override
  Future<OrderMutationResult> adminReviseOrder({
    required int orderId,
    required String idempotencyKey,
    required int version,
    required String reason,
    int? customerId,
    String? customerName,
    String? notes,
    required List<OrderItemInput> items,
  }) async {
    reviseCalls++;
    lastReviseReason = reason;
    final existing = orders.firstWhere((o) => o.id == orderId);
    final revised = Order(
      id: existing.id,
      orderNumber: existing.orderNumber,
      status: OrderStatus.confirmed,
      version: existing.version + 1,
      customerId: existing.customerId,
      customerType: existing.customerType,
      customerNameSnapshot: existing.customerNameSnapshot,
      notes: notes ?? existing.notes,
      totalAmount: '30000.00',
      owner: existing.owner,
      updatedBy: const OrderUserSummary(
        id: 1,
        name: 'Admin Utama',
        username: 'admin',
      ),
      cancelledBy: null,
      lastRevisionReason: reason,
      cancellationReason: null,
      confirmedAt: existing.confirmedAt,
      cancelledAt: null,
      createdAt: existing.createdAt,
      updatedAt: DateTime.now(),
      items: existing.items,
    );
    orders[0] = revised;
    return OrderMutationResult(order: revised, idempotentReplay: false);
  }

  @override
  Future<OrderMutationResult> adminCancelOrder({
    required int orderId,
    required String idempotencyKey,
    required int version,
    required String reason,
  }) async {
    cancelCalls++;
    lastCancelReason = reason;
    final existing = orders.firstWhere((o) => o.id == orderId);
    final cancelled = Order(
      id: existing.id,
      orderNumber: existing.orderNumber,
      status: OrderStatus.cancelled,
      version: existing.version + 1,
      customerId: existing.customerId,
      customerType: existing.customerType,
      customerNameSnapshot: existing.customerNameSnapshot,
      notes: existing.notes,
      totalAmount: existing.totalAmount,
      owner: existing.owner,
      updatedBy: existing.updatedBy,
      cancelledBy: const OrderUserSummary(
        id: 1,
        name: 'Admin Utama',
        username: 'admin',
      ),
      lastRevisionReason: existing.lastRevisionReason,
      cancellationReason: reason,
      confirmedAt: existing.confirmedAt,
      cancelledAt: DateTime.now(),
      createdAt: existing.createdAt,
      updatedAt: DateTime.now(),
      items: existing.items,
    );
    orders[0] = cancelled;
    return OrderMutationResult(order: cancelled, idempotentReplay: false);
  }

  @override
  Future<ProductBookingsSummary> fetchProductBookings(int productId) async {
    return const ProductBookingsSummary(
      productId: 10,
      itemCode: 'KT-RES-01',
      productName: 'Mainan Pesanan',
      sellableStock: 10,
      reservedStock: 4,
      availableStock: 6,
      bookings: <ProductBookingEntry>[
        ProductBookingEntry(salesName: 'Sales Satu', reservedPieces: 4),
      ],
    );
  }

  @override
  Future<HoldLineResult> putHoldLine({
    required int orderId,
    required String idempotencyKey,
    required int version,
    required int productId,
    required int inputQuantity,
    required StockInputUnit inputUnit,
    int? expectedPiecesPerBox,
    String? expectedUnitPrice,
  }) async {
    final existing = orders.firstWhere((o) => o.id == orderId);
    final updated = Order(
      id: existing.id,
      orderNumber: existing.orderNumber,
      status: OrderStatus.draft,
      version: existing.version + 1,
      holdRevision: existing.holdRevision + 1,
      customerId: existing.customerId,
      customerType: existing.customerType,
      customerNameSnapshot: existing.customerNameSnapshot,
      notes: existing.notes,
      totalAmount: '15000.00',
      owner: existing.owner,
      updatedBy: null,
      cancelledBy: null,
      lastRevisionReason: null,
      cancellationReason: null,
      confirmedAt: null,
      cancelledAt: null,
      createdAt: existing.createdAt,
      updatedAt: DateTime.now(),
      items: inputQuantity == 0
          ? const <OrderItem>[]
          : <OrderItem>[
              OrderItem(
                id: 1,
                productId: productId,
                itemCode: 'KT-RES-01',
                productName: 'Mainan Pesanan',
                inputQuantity: inputQuantity,
                inputUnit: inputUnit,
                snapshotPiecesPerBox: 12,
                totalPieces: inputQuantity,
                unitPriceSnapshot: '15000.00',
                lineTotal: '15000.00',
              ),
            ],
    );
    orders[0] = updated;
    return HoldLineResult(
      order: updated,
      hold: inputQuantity == 0
          ? null
          : StockHold(
              id: 1,
              productId: productId,
              heldPieces: inputQuantity,
              status: 'active',
              holdRevision: updated.holdRevision,
              expiresAt: DateTime.now().add(const Duration(seconds: 180)),
            ),
      maxAvailablePieces: 6,
      serverTime: DateTime.now(),
      idempotentReplay: false,
    );
  }

  @override
  Future<HoldHeartbeatResult> sendHoldHeartbeat(int orderId) async =>
      HoldHeartbeatResult(
        orderId: orderId,
        activeHoldsCount: 1,
        expiresAt: DateTime.now().add(const Duration(seconds: 180)),
        serverTime: DateTime.now(),
      );

  @override
  Future<OrderMutationResult> reacquireHolds({
    required int orderId,
    required String idempotencyKey,
    required int version,
  }) => throw UnimplementedError();

  @override
  Future<void> releaseHolds({
    required int orderId,
    required int holdRevision,
  }) async {}
}

const _salesUser = UserAccount(
  id: 2,
  name: 'Sales Satu',
  username: 'sales1',
  role: UserRole.sales,
  isActive: true,
);

const _adminUser = UserAccount(
  id: 1,
  name: 'Admin Utama',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
);

Widget _buildApp({
  required AuthRepository authRepo,
  required OrdersRepository ordersRepo,
  InventoryRepository? inventoryRepo,
  Duration pollingInterval = Duration.zero,
}) {
  return ProviderScope(
    overrides: [
      splashDurationProvider.overrideWithValue(Duration.zero),
      appConfigProvider.overrideWithValue(
        AppConfig.fromRaw('http://localhost:8000/api/v1'),
      ),
      authRepositoryProvider.overrideWithValue(authRepo),
      ordersRepositoryProvider.overrideWithValue(ordersRepo),
      inventoryRepositoryProvider.overrideWithValue(
        inventoryRepo ?? _FakeInventoryRepo(),
      ),
      customersRepositoryProvider.overrideWithValue(_FakeCustomersRepo()),
      productsRepositoryProvider.overrideWithValue(_FakeProductsRepo()),
      orderPollingIntervalProvider.overrideWithValue(pollingInterval),
      holdHeartbeatIntervalProvider.overrideWithValue(Duration.zero),
    ],
    child: const KelvinToysApp(),
  );
}

void main() {
  group('Tahap 5A Domain Parsing', () {
    test(
      'parses Order, OrderItem decimals, InventoryProduct bookings, and ProductBookingsSummary',
      () {
        final prod = InventoryProduct.fromJson(<String, dynamic>{
          'id': 10,
          'item_code': 'KT-RES-01',
          'name': 'Mainan Pesanan',
          'pieces_per_box': 12,
          'selling_price_piece': '15000.00',
          'selling_price_box': '170000.00',
          'sellable_stock': 10,
          'reserved_stock': 6,
          'available_stock': 4,
          'is_active': true,
        });
        expect(prod.reservedStock, 6);
        expect(prod.effectiveAvailableStock, 4);

        final summary = ProductBookingsSummary.fromJson(<String, dynamic>{
          'success': true,
          'data': <String, dynamic>{
            'product': <String, dynamic>{
              'id': 10,
              'item_code': 'KT-RES-01',
              'name': 'Mainan Pesanan',
              'sellable_stock': 10,
              'reserved_stock': 6,
              'available_stock': 4,
            },
            'bookings': <Map<String, dynamic>>[
              <String, dynamic>{
                'sales_name': 'Sales Satu',
                'reserved_pieces': 6,
              },
            ],
          },
        });
        expect(summary.bookings.single.salesName, 'Sales Satu');
        expect(summary.bookings.single.reservedPieces, 6);

        final emptyPage = OrderPageResult.fromJson(<String, dynamic>{
          'success': true,
          'data': <String, dynamic>{
            'items': <dynamic>[],
            'pagination': <String, dynamic>{
              'current_page': 1,
              'per_page': 25,
              'total': 0,
              'last_page': 1,
            },
          },
        });
        expect(emptyPage.items, isEmpty);
        expect(emptyPage.pagination.total, 0);

        final populatedPage = OrderPageResult.fromJson(<String, dynamic>{
          'success': true,
          'data': <String, dynamic>{
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 1,
                'order_number': 'ORD-20261214140000-XXXXXX',
                'status': 'draft',
                'owner': <String, dynamic>{
                  'id': 2,
                  'name': 'Sales',
                  'username': 'sales1',
                },
                'customer_id': 1,
                'customer_type': 'master',
                'customer_name_snapshot': 'Toko Contoh',
                'total_amount': '60000.00',
                'notes': null,
                'revision_reason': null,
                'cancel_reason': null,
                'version': 1,
                'confirmed_at': null,
                'last_revised_at': null,
                'cancelled_at': null,
                'created_at': '2026-12-14T07:00:00+00:00',
                'updated_at': '2026-12-14T07:00:00+00:00',
              },
            ],
            'pagination': <String, dynamic>{
              'current_page': 1,
              'per_page': 25,
              'total': 1,
              'last_page': 1,
            },
          },
        });
        expect(populatedPage.items.length, 1);
        expect(
          populatedPage.items.single.orderNumber,
          'ORD-20261214140000-XXXXXX',
        );
        expect(populatedPage.items.single.formattedTotalAmount, 'Rp 60.000');
        expect(populatedPage.pagination.currentPage, 1);
      },
    );
  });

  group('Tahap 5A Sales & Admin Order Flows', () {
    testWidgets(
      'Sales create draft -> confirm failure preserves draft ID -> retry confirm succeeds & becomes read-only',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var confirmAttempts = 0;
        final ordersRepo = _FakeOrdersRepo();
        ordersRepo.onConfirm = (orderId, version) async {
          confirmAttempts++;
          if (confirmAttempts == 1) {
            throw const InsufficientAvailableStockFailure(
              message: 'Stok tersedia tidak cukup.',
              sellableStock: 10,
              reservedStock: 10,
              availableStock: 0,
              requestedPieces: 1,
            );
          }
          final existing = ordersRepo.orders.first;
          final confirmed = Order(
            id: existing.id,
            orderNumber: existing.orderNumber,
            status: OrderStatus.confirmed,
            version: existing.version + 1,
            customerId: existing.customerId,
            customerType: existing.customerType,
            customerNameSnapshot: existing.customerNameSnapshot,
            notes: existing.notes,
            totalAmount: existing.totalAmount,
            owner: existing.owner,
            updatedBy: null,
            cancelledBy: null,
            lastRevisionReason: null,
            cancellationReason: null,
            confirmedAt: DateTime(2026, 12, 14, 14, 5),
            cancelledAt: null,
            createdAt: existing.createdAt,
            updatedAt: DateTime(2026, 12, 14, 14, 5),
            items: existing.items,
          );
          ordersRepo.orders[0] = confirmed;
          return OrderMutationResult(order: confirmed, idempotentReplay: false);
        };

        await tester.pumpWidget(
          _buildApp(
            authRepo: _FakeAuthRepository(_salesUser),
            ordersRepo: ordersRepo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Buat Pesanan'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('otomatis ditahan sementara'),
          findsOneWidget,
        );

        // Pick master customer
        await tester.tap(find.text('Pilih Pelanggan'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Toko Bintang'));
        await tester.pumpAndSettle();
        expect(find.text('Toko Bintang'), findsWidgets);
        expect(find.text('ID #1 — Toko Bintang'), findsNothing);

        // Add product
        await tester.tap(find.text('Tambah Barang'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('KT-RES-01 — Mainan Pesanan'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 550));
        await tester.pumpAndSettle();

        // Attempt confirm -> createDraft succeeds (1), confirmOrder fails with INSUFFICIENT_AVAILABLE_STOCK
        await tester.ensureVisible(find.text('Konfirmasi Pesanan'));
        await tester.tap(find.text('Konfirmasi Pesanan'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Konfirmasi Pesanan'),
        );
        await tester.pumpAndSettle();

        expect(ordersRepo.createDraftCalls, 1);
        expect(ordersRepo.confirmCalls, 1);
        expect(find.text('Stok tersedia tidak cukup.'), findsOneWidget);

        // Retry confirm -> does NOT create a second draft!
        await tester.ensureVisible(find.text('Konfirmasi Pesanan'));
        await tester.tap(find.text('Konfirmasi Pesanan'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Konfirmasi Pesanan'),
        );
        await tester.pumpAndSettle();

        expect(ordersRepo.createDraftCalls, 1);
        expect(ordersRepo.confirmCalls, 2);

        // Order list shows confirmed order; open detail -> read-only for sales
        await tester.tap(find.text('Pesanan Saya'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ORD-20261214-0101'));
        await tester.pumpAndSettle();

        expect(find.text('Edit Draft'), findsNothing);
        expect(find.text('Batalkan Pesanan'), findsNothing);
        expect(find.text('Revisi Pesanan'), findsNothing);

        // Sales cannot deep-link /admin/orders/101/revise
        final container = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        );
        container.read(appRouterProvider).go('/admin/orders/101/revise');
        await tester.pumpAndSettle();
        expect(find.text('Kelvin Toys — Sales'), findsOneWidget);
      },
    );

    testWidgets(
      'Admin can revise and cancel confirmed order with mandatory reason, and logout clears order cache',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final ordersRepo = _FakeOrdersRepo()
          ..orders.add(
            Order(
              id: 101,
              orderNumber: 'ORD-20261214-0101',
              status: OrderStatus.confirmed,
              version: 2,
              customerId: 1,
              customerType: OrderCustomerType.master,
              customerNameSnapshot: 'Toko Bintang',
              notes: 'Kirim pagi',
              totalAmount: '15000.00',
              owner: const OrderUserSummary(
                id: 2,
                name: 'Sales Satu',
                username: 'sales1',
              ),
              updatedBy: null,
              cancelledBy: null,
              lastRevisionReason: null,
              cancellationReason: null,
              confirmedAt: DateTime(2026, 12, 14, 14, 0),
              cancelledAt: null,
              createdAt: DateTime(2026, 12, 14, 14, 0),
              updatedAt: DateTime(2026, 12, 14, 14, 0),
              items: const <OrderItem>[
                OrderItem(
                  id: 1,
                  productId: 10,
                  itemCode: 'KT-RES-01',
                  productName: 'Mainan Pesanan',
                  inputQuantity: 1,
                  inputUnit: StockInputUnit.pcs,
                  snapshotPiecesPerBox: 12,
                  totalPieces: 1,
                  unitPriceSnapshot: '15000.00',
                  lineTotal: '15000.00',
                  reservedPieces: 1,
                ),
              ],
            ),
          );

        final authRepo = _FakeAuthRepository(_adminUser);
        await tester.pumpWidget(
          _buildApp(authRepo: authRepo, ordersRepo: ordersRepo),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Semua Pesanan'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ORD-20261214-0101'));
        await tester.pumpAndSettle();

        // Revise confirmed order
        await tester.tap(find.text('Revisi Pesanan'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Alasan Revisi Admin *'),
          'Penyesuaian jumlah toko',
        );
        await tester.ensureVisible(find.text('Simpan Revisi Pesanan'));
        await tester.tap(find.text('Simpan Revisi Pesanan'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Simpan Revisi'));
        await tester.pumpAndSettle();

        expect(ordersRepo.reviseCalls, 1);
        expect(ordersRepo.lastReviseReason, 'Penyesuaian jumlah toko');
        expect(find.text('Terakhir diubah admin: Admin Utama'), findsOneWidget);
        expect(
          find.text('Pemilik pesanan (Sales): Sales Satu'),
          findsOneWidget,
        );

        // Cancel confirmed order
        await tester.tap(find.text('Batalkan Pesanan'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Alasan Pembatalan *'),
          'Dibatalkan pelanggan',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Batalkan Pesanan'));
        await tester.pumpAndSettle();

        expect(ordersRepo.cancelCalls, 1);
        expect(ordersRepo.lastCancelReason, 'Dibatalkan pelanggan');
        expect(find.text('Dibatalkan admin: Admin Utama'), findsOneWidget);

        // Logout clears ordersListControllerProvider state
        final container = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        );
        expect(container.read(ordersListControllerProvider).items, isNotEmpty);
        await container.read(authControllerProvider.notifier).logout();
        await tester.pumpAndSettle();
        expect(container.read(ordersListControllerProvider).items, isEmpty);
      },
    );

    testWidgets(
      'OrdersPage lightweight polling refreshes without clearing list and stops after logout',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final ordersRepo = _FakeOrdersRepo();
        await tester.pumpWidget(
          _buildApp(
            authRepo: _FakeAuthRepository(_salesUser),
            ordersRepo: ordersRepo,
            pollingInterval: const Duration(milliseconds: 500),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Pesanan Saya'));
        await tester.pumpAndSettle();

        final initialCalls = ordersRepo.fetchOrdersCalls;
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        expect(ordersRepo.fetchOrdersCalls, greaterThan(initialCalls));

        // Logout stops polling
        final container = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        );
        await container.read(authControllerProvider.notifier).logout();
        await tester.pumpAndSettle();
        final callsAtLogout = ordersRepo.fetchOrdersCalls;
        await tester.pump(const Duration(milliseconds: 600));
        expect(ordersRepo.fetchOrdersCalls, callsAtLogout);
      },
    );
  });
}
