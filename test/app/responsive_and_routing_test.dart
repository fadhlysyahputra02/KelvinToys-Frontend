import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/app/back_navigation.dart';
import 'package:kelvin_toys/app/router.dart';
import 'package:kelvin_toys/app/routes.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_client.dart';
import 'package:kelvin_toys/core/realtime/reverb_client.dart';
import 'package:kelvin_toys/core/widgets/app_snackbar.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/splash_gate.dart';
import 'package:kelvin_toys/features/customers/data/customers_repository.dart';
import 'package:kelvin_toys/features/customers/domain/customer.dart';
import 'package:kelvin_toys/features/inventory/data/inventory_repository.dart';
import 'package:kelvin_toys/features/inventory/domain/inventory_product.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';
import 'package:kelvin_toys/features/orders/data/orders_repository.dart';
import 'package:kelvin_toys/features/orders/domain/order.dart';
import 'package:kelvin_toys/features/orders/presentation/order_form_page.dart';
import 'package:kelvin_toys/features/orders/presentation/orders_controller.dart';
import 'package:kelvin_toys/features/products/data/products_repository.dart';
import 'package:kelvin_toys/features/reports/data/reports_repository.dart';
import 'package:kelvin_toys/features/returns/data/returns_repository.dart';
import 'package:kelvin_toys/features/returns/domain/sales_return.dart';
import 'package:kelvin_toys/features/sales/data/sales_repository.dart';
import 'package:kelvin_toys/features/sales/domain/sale.dart';
import 'package:kelvin_toys/features/sales_management/data/sales_management_repository.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_locations_repository.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';
import 'package:kelvin_toys/features/warehouse/data/warehouse_repository.dart';
import 'package:kelvin_toys/features/warehouse/domain/warehouse_models.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _FakeAuthRepo implements AuthRepository {
  _FakeAuthRepo(this.currentUser);

  UserAccount? currentUser;

  @override
  Future<UserAccount?> restoreSession() async => currentUser;

  @override
  Future<UserAccount> fetchMe() async => currentUser!;

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) async => currentUser!;

  @override
  Future<void> logout() async {
    currentUser = null;
  }
}

class _FakeCustomersRepo implements CustomersRepository {
  final List<Customer> items = const <Customer>[
    Customer(id: 1, name: 'Toko Bintang', isActive: true, version: 1),
    Customer(id: 2, name: 'Toko Pelangi', isActive: false, version: 1),
  ];

  int? lastPage;
  bool? lastStatus;
  int fetchCount = 0;

  @override
  Future<CustomerPageResult> fetchCustomers({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) async {
    fetchCount++;
    lastPage = page;
    lastStatus = isActive;
    final filtered = items
        .where((c) => isActive == null || c.isActive == isActive)
        .toList();
    return CustomerPageResult(
      items: filtered,
      pagination: PaginationMeta(
        currentPage: page,
        perPage: perPage,
        total: 50,
        lastPage: 2,
      ),
    );
  }

  @override
  Future<Customer> fetchCustomerDetail(int id) async =>
      items.firstWhere((c) => c.id == id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeInventoryRepo implements InventoryRepository {
  final List<int> fetchedDetailIds = <int>[];

  final product = const InventoryProduct(
    id: 42,
    itemCode: 'KT-042',
    name: 'Robot Mainan',
    piecesPerBox: 12,
    sellingPricePiece: '15000.00',
    sellingPriceBox: '170000.00',
    sellableStock: 24,
    reservedStock: 4,
    tempReservedStock: 0,
    availableStock: 20,
    inventoryRevision: 5,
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
  }) async => InventoryProductPageResult(
    items: <InventoryProduct>[product],
    pagination: const PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 1,
      lastPage: 1,
    ),
  );

  @override
  Future<InventoryProduct> fetchInventoryProductDetail(int id) async {
    fetchedDetailIds.add(id);
    return product;
  }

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
      perPage: 25,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeProductsRepo implements ProductsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrdersRepo implements OrdersRepository {
  @override
  Future<void> deleteDraftOrder({
    required int orderId,
    required bool asAdmin,
  }) => throw UnimplementedError();
  int releaseCalls = 0;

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
  }) async => const OrderPageResult(
    items: <Order>[],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  Future<OrderMutationResult> createDraft({
    required String idempotencyKey,
    int? customerId,
    String? customerName,
    String? notes,
    List<OrderItemInput> items = const <OrderItemInput>[],
  }) async => OrderMutationResult(
    order: Order(
      id: 99,
      orderNumber: 'ORD-099',
      status: OrderStatus.draft,
      version: 1,
      holdRevision: 1,
      customerId: null,
      customerType: null,
      customerNameSnapshot: null,
      notes: null,
      totalAmount: '0.00',
      owner: const OrderUserSummary(id: 2, name: 'Sales', username: 'sales'),
      updatedBy: null,
      cancelledBy: null,
      lastRevisionReason: null,
      cancellationReason: null,
      confirmedAt: null,
      cancelledAt: null,
      createdAt: DateTime(2026, 12, 15),
      updatedAt: DateTime(2026, 12, 15),
      items: const <OrderItem>[],
    ),
    idempotentReplay: false,
  );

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
    final order = Order(
      id: orderId,
      orderNumber: 'ORD-099',
      status: OrderStatus.draft,
      version: version + 1,
      holdRevision: 2,
      customerId: null,
      customerType: null,
      customerNameSnapshot: null,
      notes: null,
      totalAmount: '15000.00',
      owner: const OrderUserSummary(id: 2, name: 'Sales', username: 'sales'),
      updatedBy: null,
      cancelledBy: null,
      lastRevisionReason: null,
      cancellationReason: null,
      confirmedAt: null,
      cancelledAt: null,
      createdAt: DateTime(2026, 12, 15),
      updatedAt: DateTime(2026, 12, 15),
      items: const <OrderItem>[],
    );
    return HoldLineResult(
      order: order,
      hold: StockHold(
        id: 1,
        productId: productId,
        heldPieces: inputQuantity,
        status: 'active',
        holdRevision: 2,
        expiresAt: DateTime.now().add(const Duration(seconds: 180)),
      ),
      maxAvailablePieces: 20,
      serverTime: DateTime.now(),
      idempotentReplay: false,
    );
  }

  @override
  Future<void> releaseHolds({
    required int orderId,
    required int holdRevision,
  }) async {
    releaseCalls++;
  }

  @override
  Future<ProductBookingsSummary> fetchProductBookings(int productId) async =>
      const ProductBookingsSummary(
        productId: 42,
        itemCode: 'KT-042',
        productName: 'Robot Mainan',
        sellableStock: 24,
        reservedStock: 4,
        availableStock: 20,
        bookings: <ProductBookingEntry>[],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSalesRepo implements SalesRepository {
  @override
  Future<SalePageResult> fetchSales({
    int page = 1,
    int perPage = 25,
    String? search,
  }) async => const SalePageResult(
    items: <Sale>[],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeReturnsRepo implements ReturnsRepository {
  @override
  Future<ReturnPageResult> fetchReturns({
    int page = 1,
    int perPage = 25,
    int? saleId,
    ReturnInspectionStatus? inspectionStatus,
    ReturnRefundStatus? refundStatus,
    String? search,
    bool includeAdminCostFields = false,
  }) async => const ReturnPageResult(
    items: <SalesReturn>[],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeReportsRepo implements ReportsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSalesManagementRepo implements SalesManagementRepository {
  @override
  Future<SalesPageResult> fetchSales({
    int page = 1,
    int perPage = 15,
    String? search,
    bool? isActive,
  }) async => const SalesPageResult(
    items: <UserAccount>[],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 15,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// ApiClient yang selalu gagal mengambil /realtime-config, sehingga
/// WebSocketReverbClient fallback ke key tertanam tanpa jaringan sungguhan.
class _NoRealtimeConfigApiClient extends ApiClient {
  _NoRealtimeConfigApiClient(AppConfig config) : super(config: config);

  @override
  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParameters,
    bool notifyAuthFailure = true,
  }) async {
    throw Exception('realtime-config tidak tersedia');
  }
}

class _FakeWebSocketSink implements WebSocketSink {
  _FakeWebSocketSink(this._inner);
  final StreamSink<dynamic> _inner;

  @override
  void add(dynamic data) => _inner.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _inner.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<dynamic> stream) => _inner.addStream(stream);

  @override
  Future<void> close([int? closeCode, String? closeReason]) => _inner.close();

  @override
  Future<void> get done => _inner.done;
}

class _FakeWebSocketChannel implements WebSocketChannel {
  _FakeWebSocketChannel({
    required this.stream,
    required this.sink,
    required this.ready,
  });

  @override
  final Stream<dynamic> stream;

  @override
  final WebSocketSink sink;

  @override
  final Future<void> ready;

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

const _warehouseUser = UserAccount(
  id: 3,
  name: 'Admin Gudang A',
  username: 'gudang_a',
  role: UserRole.warehouseAdmin,
  isActive: true,
  stockLocationId: 2,
  stockLocationName: 'A',
);

class _FakeWarehouseRepo extends Fake implements WarehouseRepository {
  @override
  Future<WarehousePageResult<WarehouseChecklistSummary>> fetchChecklists({
    String status = 'pending',
    String? search,
    int page = 1,
    int perPage = 25,
  }) async => const WarehousePageResult(
    items: <WarehouseChecklistSummary>[],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  Future<WarehouseChecklistDetail> fetchChecklistDetail(int orderId) async =>
      WarehouseChecklistDetail(
        summary: WarehouseChecklistSummary(
          orderId: orderId,
          orderNumber: 'ORD-$orderId',
          orderStatus: 'confirmed',
          customerName: 'Toko Bintang',
          status: WarehouseChecklistStatus.pending,
          totalItems: 0,
          checkedItems: 0,
        ),
        items: const <WarehouseChecklistItem>[],
      );
}

class _FakeStockLocationsRepo implements StockLocationsRepository {
  @override
  Future<List<StockLocation>> fetchStockLocations() async =>
      const <StockLocation>[
        StockLocation(id: 1, name: 'Store', type: StockLocationType.store),
        StockLocation(id: 2, name: 'A', type: StockLocationType.external),
      ];

  @override
  Future<
    ({
      List<WarehouseProduct> items,
      PaginationMeta pagination,
      StockLocation? stockLocation,
    })
  >
  fetchExternalWarehouseProducts({
    String? search,
    bool? hasStock,
    int page = 1,
    int perPage = 25,
  }) async => (
    items: const <WarehouseProduct>[],
    pagination: const PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 0,
      lastPage: 1,
    ),
    stockLocation: const StockLocation(
      id: 2,
      name: 'A',
      type: StockLocationType.external,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _salesUser = UserAccount(
  id: 2,
  name: 'Budi Sales',
  username: 'budi_sales',
  role: UserRole.sales,
  isActive: true,
);

Widget _buildTestApp({
  required AuthRepository authRepo,
  CustomersRepository? customersRepo,
  InventoryRepository? inventoryRepo,
  ProductsRepository? productsRepo,
  OrdersRepository? ordersRepo,
  SalesRepository? salesRepo,
  ReturnsRepository? returnsRepo,
  ReportsRepository? reportsRepo,
  SalesManagementRepository? salesMgmtRepo,
  WebSocketChannelFactory? wsFactory,
  Future<void> Function()? exitAction,
  DateTime Function()? backClock,
}) {
  final config = AppConfig.fromRaw(
    'http://localhost:8000/api/v1',
    reverbAppKey: wsFactory != null ? 'test-key' : '',
    reverbHost: '127.0.0.1',
    reverbPort: '8081',
    reverbScheme: 'ws',
  );
  return ProviderScope(
    overrides: [
      splashDurationProvider.overrideWithValue(Duration.zero),
      if (exitAction != null)
        appExitActionProvider.overrideWithValue(exitAction),
      if (backClock != null) backExitClockProvider.overrideWithValue(backClock),
      appConfigProvider.overrideWithValue(config),
      apiClientProvider.overrideWithValue(_NoRealtimeConfigApiClient(config)),
      authRepositoryProvider.overrideWithValue(authRepo),
      warehouseRepositoryProvider.overrideWithValue(_FakeWarehouseRepo()),
      stockLocationsRepositoryProvider.overrideWithValue(
        _FakeStockLocationsRepo(),
      ),
      customersRepositoryProvider.overrideWithValue(
        customersRepo ?? _FakeCustomersRepo(),
      ),
      inventoryRepositoryProvider.overrideWithValue(
        inventoryRepo ?? _FakeInventoryRepo(),
      ),
      productsRepositoryProvider.overrideWithValue(
        productsRepo ?? _FakeProductsRepo(),
      ),
      ordersRepositoryProvider.overrideWithValue(
        ordersRepo ?? _FakeOrdersRepo(),
      ),
      salesRepositoryProvider.overrideWithValue(salesRepo ?? _FakeSalesRepo()),
      returnsRepositoryProvider.overrideWithValue(
        returnsRepo ?? _FakeReturnsRepo(),
      ),
      reportsRepositoryProvider.overrideWithValue(
        reportsRepo ?? _FakeReportsRepo(),
      ),
      salesManagementRepositoryProvider.overrideWithValue(
        salesMgmtRepo ?? _FakeSalesManagementRepo(),
      ),
      if (wsFactory != null)
        webSocketChannelFactoryProvider.overrideWithValue(wsFactory),
      holdDebounceDurationProvider.overrideWithValue(
        const Duration(milliseconds: 200),
      ),
      orderPollingIntervalProvider.overrideWithValue(Duration.zero),
    ],
    child: const KelvinToysApp(),
  );
}

void main() {
  group('URL Routing & Open Redirect Guard', () {
    test(
      'sanitizeInternalRedirect enforces role and blocks open redirects',
      () {
        expect(
          AppRoutes.sanitizeInternalRedirect(
            'https://evil.com/steal',
            role: UserRole.administrator,
          ),
          isNull,
        );
        expect(
          AppRoutes.sanitizeInternalRedirect(
            '//evil.com/steal',
            role: UserRole.administrator,
          ),
          isNull,
        );
        expect(
          AppRoutes.sanitizeInternalRedirect(
            '/masuk',
            role: UserRole.administrator,
          ),
          isNull,
        );
        expect(
          AppRoutes.sanitizeInternalRedirect(
            '/admin/laporan',
            role: UserRole.sales,
          ),
          isNull,
        );
        expect(
          AppRoutes.sanitizeInternalRedirect(
            '/admin/barang/42?tab=pergerakan',
            role: UserRole.administrator,
          ),
          '/admin/barang/42?tab=pergerakan',
        );
        expect(
          AppRoutes.sanitizeInternalRedirect(
            '/orders/15',
            role: UserRole.sales,
          ),
          '/sales/pesanan/15',
        );
      },
    );
  });

  group('Responsive Shell, Breakpoints & Role Menus', () {
    testWidgets(
      'Desktop (>=1024) shows full Admin sidebar, Tablet (800) shows NavigationRail, Mobile (390) shows bottom bar + Lainnya sheet',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(authRepo: _FakeAuthRepo(_adminUser)),
        );
        await tester.pumpAndSettle();

        // Desktop sidebar shows all 8 admin destinations.
        for (final label in const [
          'Beranda',
          'Barang & Stok',
          'Pelanggan',
          'Pesanan',
          'Riwayat Penjualan',
          'Retur',
          'Laporan',
          'Akun Karyawan',
        ]) {
          expect(find.text(label), findsWidgets);
        }
        expect(find.byType(NavigationRail), findsNothing);
        expect(find.byType(NavigationBar), findsNothing);

        // Resize to Tablet (800x600) -> NavigationRail
        await tester.binding.setSurfaceSize(const Size(800, 600));
        await tester.pumpAndSettle();
        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);

        // Resize to Mobile (390x844) -> Bottom NavigationBar + Lainnya sheet
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpAndSettle();
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.text('Lainnya'), findsOneWidget);

        await tester.tap(find.text('Lainnya'));
        await tester.pumpAndSettle();
        expect(find.text('Menu Lainnya'), findsOneWidget);
        expect(find.text('Akun Karyawan'), findsWidgets);
      },
    );

    testWidgets(
      'Sales role sees only permitted menus and cannot deep-link Admin routes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(authRepo: _FakeAuthRepo(_salesUser)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Laporan'), findsNothing);
        expect(find.text('Akun Karyawan'), findsNothing);
        expect(find.text('Pesanan'), findsOneWidget);

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);
        router.go(AppRoutes.adminReports);
        await tester.pumpAndSettle();
        expect(find.text('Kelvin Toys — Sales'), findsOneWidget);
      },
    );

    testWidgets(
      'CustomersPage renders compact DataTable on Desktop and Card layout on Mobile with URL filter/page sync',
      (tester) async {
        final customersRepo = _FakeCustomersRepo();
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(
            authRepo: _FakeAuthRepo(_adminUser),
            customersRepo: customersRepo,
          ),
        );
        await tester.pumpAndSettle();

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);
        router.go('/admin/pelanggan?status=aktif&page=2');
        await tester.pumpAndSettle();

        expect(customersRepo.lastStatus, isTrue);
        expect(customersRepo.lastPage, 2);
        expect(find.byType(DataTable), findsOneWidget);
        expect(find.text('Toko Bintang'), findsOneWidget);

        // Narrow window uses mobile cards without overflow.
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpAndSettle();
        expect(find.byType(DataTable), findsNothing);
        expect(find.text('Toko Bintang'), findsOneWidget);
        expect(find.text('ID: #1'), findsNothing);
      },
    );

    testWidgets(
      'Responsive form resize preserves TextEditingController inputs',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(authRepo: _FakeAuthRepo(_adminUser)),
        );
        await tester.pumpAndSettle();

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);
        router.go(AppRoutes.adminProductCreate);
        await tester.pumpAndSettle();

        final pricePieceField = find.widgetWithText(
          TextFormField,
          'Harga Jual per Pcs',
        );
        await tester.enterText(pricePieceField, '25000');
        await tester.pump();

        // Resize desktop -> mobile and verify entered value survives.
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpAndSettle();

        expect(find.text('25.000'), findsOneWidget);
      },
    );
  });

  group('Deep Link Refresh, Legacy Redirects, 404, Back & Hold Guard, Reverb', () {
    testWidgets(
      'Direct URL detail fetches by backend ID, legacy routes redirect, and unknown routes show 404 without loop',
      (tester) async {
        final invRepo = _FakeInventoryRepo();
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(
            authRepo: _FakeAuthRepo(_adminUser),
            inventoryRepo: invRepo,
          ),
        );
        await tester.pumpAndSettle();

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);

        // Deep link directly to detail URL (simulating browser refresh)
        router.go('/admin/barang/42');
        await tester.pumpAndSettle();
        expect(invRepo.fetchedDetailIds, contains(42));
        expect(find.text('Robot Mainan'), findsWidgets);

        // Legacy route redirect -> canonical route
        router.go('/admin/sales');
        await tester.pumpAndSettle();
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.adminEmployees,
        );

        // Unknown route -> 404 view without redirect loop
        router.go('/admin/tidak-ada-rute');
        await tester.pumpAndSettle();
        expect(find.text('Halaman Tidak Ditemukan'), findsOneWidget);

        // Browser back / pop returns cleanly
        router.go(AppRoutes.adminHome);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Akun Karyawan').last);
        await tester.pumpAndSettle();
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.adminEmployees,
        );
      },
    );

    testWidgets(
      'Unsaved form & active order hold trigger guard on Android/AppBar back and sidebar navigation, and sidebar does not recreate Reverb socket',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final ordersRepo = _FakeOrdersRepo();
        final openedUris = <Uri>[];
        final incoming = StreamController<dynamic>.broadcast();
        final outgoing = StreamController<dynamic>.broadcast();

        await tester.pumpWidget(
          _buildTestApp(
            authRepo: _FakeAuthRepo(_salesUser),
            ordersRepo: ordersRepo,
            wsFactory: (uri) {
              openedUris.add(uri);
              return _FakeWebSocketChannel(
                stream: incoming.stream,
                sink: _FakeWebSocketSink(outgoing.sink),
                ready: Future<void>.value(),
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(openedUris, hasLength(1));

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);

        // Navigate across sidebar destinations -> Reverb socket must NOT reopen
        await tester.tap(find.text('Barang & Stok').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pelanggan').first);
        await tester.pumpAndSettle();
        expect(openedUris, hasLength(1));

        // Open OrderFormPage, trigger a temporary hold, then try navigating via sidebar
        router.go(AppRoutes.salesOrderCreate);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Tambah Barang'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('KT-042 — Robot Mainan'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();

        // Click sidebar item while active hold exists -> prompts guard dialog
        await tester.tap(find.text('Beranda').first);
        await tester.pumpAndSettle();
        expect(find.text('Keluar dari Editor Draft?'), findsOneWidget);

        // Cancel stays on editor
        await tester.tap(find.text('Tetap di Halaman'));
        await tester.pumpAndSettle();
        expect(ordersRepo.releaseCalls, 0);

        // Confirm leaves and releases hold
        await tester.tap(find.text('Beranda').first);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Keluar'));
        await tester.pumpAndSettle();
        expect(ordersRepo.releaseCalls, 1);
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.salesHome,
        );
        expect(openedUris, hasLength(1));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        unawaited(incoming.close());
        unawaited(outgoing.close());
      },
    );

    testWidgets(
      'Direct URL refresh during AuthInitializing restores session and lands on intended detail URL by backend ID, and Android back triggers unsaved guard',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final restoreCompleter = Completer<UserAccount?>();
        final invRepo = _FakeInventoryRepo();
        final delayedAuthRepo = _DelayedAuthRepo(restoreCompleter);

        await tester.pumpWidget(
          _buildTestApp(authRepo: delayedAuthRepo, inventoryRepo: invRepo),
        );
        await tester.pump();

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);

        // Simulate browser refresh on detail URL while AuthInitializing
        router.go('/admin/barang/42');
        await tester.pump();
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.startup,
        );

        // Auth restore resolves -> redirects to intended detail route
        restoreCompleter.complete(_adminUser);
        await tester.pumpAndSettle();
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          '/admin/barang/42',
        );
        expect(invRepo.fetchedDetailIds, contains(42));

        // Open CustomerFormPage, edit name, then trigger Android system back
        router.push(AppRoutes.adminCustomerCreate);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Nama Pelanggan'),
          'Toko Uji Back',
        );
        await tester.pump();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Keluar dari Form Pelanggan?'), findsOneWidget);

        await tester.tap(find.text('Tetap di Halaman'));
        await tester.pumpAndSettle();
        expect(find.text('Toko Uji Back'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Keluar'));
        await tester.pumpAndSettle();
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          '/admin/barang/42',
        );
      },
    );

    testWidgets(
      'ReturnsListPage dropdown filters render without horizontal overflow on mobile and desktop',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(authRepo: _FakeAuthRepo(_adminUser)),
        );
        await tester.pumpAndSettle();

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);
        router.go('/admin/retur?inspection=pending&refund=not_required');
        await tester.pumpAndSettle();

        expect(find.text('Menunggu Pemeriksaan'), findsOneWidget);
        expect(find.text('Tidak Perlu Pengembalian Uang'), findsOneWidget);

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        await tester.pumpAndSettle();
        expect(find.text('Menunggu Pemeriksaan'), findsOneWidget);
      },
    );

    testWidgets(
      'Android SafeArea clears notification bar top inset without collision',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              padding: EdgeInsets.only(top: 44, bottom: 24),
            ),
            child: _buildTestApp(authRepo: _FakeAuthRepo(_adminUser)),
          ),
        );
        await tester.pumpAndSettle();

        final topLeft = tester.getTopLeft(find.text('Kelvin Toys').first);
        expect(topLeft.dy, greaterThanOrEqualTo(44));
      },
    );

    testWidgets(
      'Android Back returns to previous visited pages and requires double-back on front page',
      (tester) async {
        AppSnackBar.resetDeduplicationForTest();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var exitCalls = 0;
        var currentTime = DateTime.utc(2026, 12, 16, 10, 0, 0);

        await tester.pumpWidget(
          _buildTestApp(
            authRepo: _FakeAuthRepo(_adminUser),
            backClock: () => currentTime,
            exitAction: () async {
              exitCalls++;
            },
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);

        // Enter Pesanan then Pelanggan via standard context.go navigation.
        // Keduanya halaman paling depan (destinasi utama shell).
        await tester.tap(find.text('Pesanan').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.adminOrders,
        );

        await tester.tap(find.text('Pelanggan').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.adminCustomers,
        );

        // Back pertama di halaman depan Pelanggan -> snackbar, tidak
        // keluar aplikasi dan tidak pindah halaman.
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.text('Tekan kembali sekali lagi untuk menutup aplikasi'),
          findsOneWidget,
        );
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.adminCustomers,
        );
        expect(exitCalls, 0);

        // Back kedua dalam jendela 2 detik -> keluar aplikasi.
        currentTime = currentTime.add(const Duration(seconds: 1));
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(exitCalls, 1);

        // Halaman dalam/detail: back tetap kembali ke halaman
        // sebelumnya, bukan konfirmasi keluar.
        router.go(AppRoutes.adminCustomers);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        router.go('/admin/pelanggan/1');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          '/admin/pelanggan/1',
        );
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.adminCustomers,
        );
        expect(exitCalls, 1);
      },
    );

    testWidgets('Gudang: back pertama selalu snackbar di semua halaman utama, '
        'termasuk setelah pindah halaman lalu kembali Beranda', (tester) async {
      AppSnackBar.resetDeduplicationForTest();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var exitCalls = 0;
      var currentTime = DateTime.utc(2026, 12, 26, 2, 26, 0);
      AppSnackBar.nowProvider = () => currentTime;
      addTearDown(() => AppSnackBar.nowProvider = DateTime.now);

      await tester.pumpWidget(
        _buildTestApp(
          authRepo: _FakeAuthRepo(_warehouseUser),
          backClock: () => currentTime,
          exitAction: () async {
            exitCalls++;
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      final router = ProviderScope.containerOf(
        tester.element(find.byType(KelvinToysApp)),
      ).read(appRouterProvider);
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.warehouseHome,
      );

      Future<void> expectFirstBackShowsSnackbar(String path) async {
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.text('Tekan kembali sekali lagi untuk menutup aplikasi'),
          findsOneWidget,
          reason: path,
        );
        expect(router.routerDelegate.currentConfiguration.uri.path, path);
        expect(exitCalls, 0, reason: path);
        // Snackbar hilang dan jendela double-back lewat sebelum
        // pindah halaman, seperti pemakaian nyata.
        await tester.pump(const Duration(seconds: 3));
        currentTime = currentTime.add(const Duration(seconds: 1));
      }

      // Awal buka Beranda: back pertama snackbar.
      await expectFirstBackShowsSnackbar(AppRoutes.warehouseHome);

      // Pindah Checklist: back pertama tetap snackbar, tidak keluar.
      await tester.tap(find.text('Checklist').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.warehouseChecklists,
      );
      await expectFirstBackShowsSnackbar(AppRoutes.warehouseChecklists);

      // Halaman utama lain: Barang Gudang Luar juga snackbar.
      await tester.tap(find.text('Gudang Luar').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.warehouseProducts,
      );
      await expectFirstBackShowsSnackbar(AppRoutes.warehouseProducts);

      // Kembali Beranda: hitungan mulai lagi, back pertama snackbar,
      // back kedua dalam jendela baru keluar.
      await tester.tap(find.text('Beranda').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.warehouseHome,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Tekan kembali sekali lagi untuk menutup aplikasi'),
        findsOneWidget,
      );
      expect(exitCalls, 0);

      currentTime = currentTime.add(const Duration(seconds: 1));
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(exitCalls, 1);
    });

    testWidgets('Sales: back pertama selalu snackbar di semua halaman utama, '
        'termasuk setelah pindah halaman lalu kembali Beranda', (tester) async {
      AppSnackBar.resetDeduplicationForTest();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var exitCalls = 0;
      var currentTime = DateTime.utc(2026, 12, 26, 2, 30, 0);
      AppSnackBar.nowProvider = () => currentTime;
      addTearDown(() => AppSnackBar.nowProvider = DateTime.now);

      await tester.pumpWidget(
        _buildTestApp(
          authRepo: _FakeAuthRepo(_salesUser),
          backClock: () => currentTime,
          exitAction: () async {
            exitCalls++;
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      final router = ProviderScope.containerOf(
        tester.element(find.byType(KelvinToysApp)),
      ).read(appRouterProvider);
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.salesHome,
      );

      Future<void> expectFirstBackShowsSnackbar(String path) async {
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.text('Tekan kembali sekali lagi untuk menutup aplikasi'),
          findsOneWidget,
          reason: path,
        );
        expect(router.routerDelegate.currentConfiguration.uri.path, path);
        expect(exitCalls, 0, reason: path);
        await tester.pump(const Duration(seconds: 3));
        currentTime = currentTime.add(const Duration(seconds: 1));
      }

      await expectFirstBackShowsSnackbar(AppRoutes.salesHome);

      await tester.tap(find.text('Pesanan').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.salesOrders,
      );
      await expectFirstBackShowsSnackbar(AppRoutes.salesOrders);

      await tester.tap(find.text('Pelanggan').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.salesCustomers,
      );
      await expectFirstBackShowsSnackbar(AppRoutes.salesCustomers);

      await tester.tap(find.text('Beranda').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.salesHome,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Tekan kembali sekali lagi untuk menutup aplikasi'),
        findsOneWidget,
      );
      expect(exitCalls, 0);

      currentTime = currentTime.add(const Duration(seconds: 1));
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(exitCalls, 1);
    });

    testWidgets(
      'Admin fisik: halaman depan back snackbar, halaman dalam back kembali',
      (tester) async {
        AppSnackBar.resetDeduplicationForTest();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var exitCalls = 0;
        var currentTime = DateTime.utc(2026, 12, 26, 2, 40, 0);
        AppSnackBar.nowProvider = () => currentTime;
        addTearDown(() => AppSnackBar.nowProvider = DateTime.now);
        await tester.pumpWidget(
          _buildTestApp(
            authRepo: _FakeAuthRepo(_adminUser),
            backClock: () => currentTime,
            exitAction: () async => exitCalls++,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);

        Future<void> settle() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
        }

        Future<void> expectFrontBack(String path) async {
          router.go(path);
          await settle();
          expect(router.state.uri.path, path);
          await tester.binding.handlePopRoute();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(
            find.text('Tekan kembali sekali lagi untuk menutup aplikasi'),
            findsOneWidget,
            reason: 'front $path',
          );
          expect(router.state.uri.path, path);
          expect(exitCalls, 0, reason: 'front $path');
          await tester.pump(const Duration(seconds: 3));
          currentTime = currentTime.add(const Duration(seconds: 3));
        }

        for (final path in <String>[
          AppRoutes.adminHome,
          AppRoutes.adminProducts,
          AppRoutes.adminCustomers,
          AppRoutes.adminOrders,
          AppRoutes.adminReturns,
        ]) {
          await expectFrontBack(path);
        }

        Future<void> expectInnerBack(String front, String inner) async {
          router.go(front);
          await settle();
          router.push(inner);
          await settle();
          expect(router.state.uri.path, inner);
          await tester.binding.handlePopRoute();
          await settle();
          expect(router.state.uri.path, front, reason: 'inner $inner');
          expect(
            find.text('Tekan kembali sekali lagi untuk menutup aplikasi'),
            findsNothing,
            reason: 'inner $inner',
          );
          expect(exitCalls, 0, reason: 'inner $inner');
        }

        await expectInnerBack(
          AppRoutes.adminProducts,
          AppRoutes.adminProductCreate,
        );
        await expectInnerBack(
          AppRoutes.adminCustomers,
          AppRoutes.adminCustomerCreate,
        );
        await expectInnerBack(
          AppRoutes.adminCustomers,
          AppRoutes.adminCustomerDetail(1),
        );
      },
    );

    testWidgets('Sales: halaman dalam back kembali, bukan snackbar keluar', (
      tester,
    ) async {
      AppSnackBar.resetDeduplicationForTest();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var exitCalls = 0;
      var currentTime = DateTime.utc(2026, 12, 26, 2, 41, 0);
      AppSnackBar.nowProvider = () => currentTime;
      addTearDown(() => AppSnackBar.nowProvider = DateTime.now);

      Future<void> settle() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
      }

      // Sales: Pesanan (depan) -> push Tambah Pesanan (dalam) -> back.
      await tester.pumpWidget(
        _buildTestApp(
          authRepo: _FakeAuthRepo(_salesUser),
          backClock: () => currentTime,
          exitAction: () async => exitCalls++,
        ),
      );
      await settle();
      var router = ProviderScope.containerOf(
        tester.element(find.byType(KelvinToysApp)),
      ).read(appRouterProvider);
      router.go(AppRoutes.salesOrders);
      await settle();
      router.push(AppRoutes.salesOrderCreate);
      await settle();
      expect(router.state.uri.path, AppRoutes.salesOrderCreate);
      await tester.binding.handlePopRoute();
      await settle();
      expect(router.state.uri.path, AppRoutes.salesOrders);
      expect(
        find.text('Tekan kembali sekali lagi untuk menutup aplikasi'),
        findsNothing,
      );
      expect(exitCalls, 0);
    });

    testWidgets(
      'Gudang: detail checklist back kembali, Beranda back snackbar',
      (tester) async {
        AppSnackBar.resetDeduplicationForTest();
        await tester.binding.setSurfaceSize(const Size(800, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var exitCalls = 0;
        var currentTime = DateTime.utc(2026, 12, 26, 2, 42, 0);
        AppSnackBar.nowProvider = () => currentTime;
        addTearDown(() => AppSnackBar.nowProvider = DateTime.now);
        Future<void> settle() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
        }

        await tester.pumpWidget(
          _buildTestApp(
            authRepo: _FakeAuthRepo(_warehouseUser),
            backClock: () => currentTime,
            exitAction: () async => exitCalls++,
          ),
        );
        await settle();
        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);
        router.go(AppRoutes.warehouseChecklists);
        await settle();
        router.push(AppRoutes.warehouseChecklistDetail(4));
        await settle();
        expect(router.state.uri.path, AppRoutes.warehouseChecklistDetail(4));
        await tester.binding.handlePopRoute();
        await settle();
        expect(router.state.uri.path, AppRoutes.warehouseChecklists);
        expect(
          find.text('Tekan kembali sekali lagi untuk menutup aplikasi'),
          findsNothing,
        );
        router.go(AppRoutes.warehouseHome);
        await settle();
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.text('Tekan kembali sekali lagi untuk menutup aplikasi'),
          findsOneWidget,
        );
        expect(exitCalls, 0);
      },
    );

    testWidgets(
      'LoginPage prompts double-back confirmation before closing app',
      (tester) async {
        AppSnackBar.resetDeduplicationForTest();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var exitCalls = 0;
        var currentTime = DateTime.utc(2026, 12, 16, 11, 0, 0);

        await tester.pumpWidget(
          _buildTestApp(
            authRepo: _FakeAuthRepo(null),
            backClock: () => currentTime,
            exitAction: () async {
              exitCalls++;
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Masuk'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.text('Tekan kembali sekali lagi untuk menutup aplikasi'),
          findsOneWidget,
        );
        expect(exitCalls, 0);

        currentTime = currentTime.add(const Duration(seconds: 1));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(exitCalls, 1);
      },
    );

    testWidgets(
      'Refresh icon is replaced by pull-to-refresh and Ringkasan Persediaan colons align on single lines',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final customersRepo = _FakeCustomersRepo();
        final invRepo = _FakeInventoryRepo();

        await tester.pumpWidget(
          _buildTestApp(
            authRepo: _FakeAuthRepo(_adminUser),
            customersRepo: customersRepo,
            inventoryRepo: invRepo,
          ),
        );
        await tester.pumpAndSettle();

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);

        // CustomersPage: no Icons.refresh button, pull-to-refresh reloads data
        router.go(AppRoutes.adminCustomers);
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.refresh), findsNothing);
        expect(find.byType(RefreshIndicator), findsOneWidget);
        final initialFetchCount = customersRepo.fetchCount;

        await tester.fling(
          find.byType(SingleChildScrollView).first,
          const Offset(0, 320),
          1000,
        );
        await tester.pumpAndSettle();
        expect(customersRepo.fetchCount, greaterThan(initialFetchCount));

        // UnifiedProductDetailPage: aligned ':' colons & single-line rows + pull-to-refresh
        router.go('/admin/barang/42');
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.refresh), findsNothing);
        expect(find.text('Ringkasan Persediaan & Modal'), findsOneWidget);

        final colons = find.text(':').evaluate().toList();
        expect(colons.length, greaterThanOrEqualTo(7));
        final firstDx = tester.getTopLeft(find.text(':').first).dx;
        for (var i = 1; i < colons.length; i++) {
          expect(
            tester.getTopLeft(find.text(':').at(i)).dx,
            moreOrLessEquals(firstDx, epsilon: 0.5),
          );
        }

        // Single-line verification: label & value remain single-line height (< 28px)
        expect(
          tester.getSize(find.text('Menunggu inspeksi retur')).height,
          lessThan(28),
        );

        final detailCountBefore = invRepo.fetchedDetailIds.length;
        await tester.fling(
          find.byType(SingleChildScrollView).first,
          const Offset(0, 320),
          1000,
        );
        await tester.pumpAndSettle();
        expect(invRepo.fetchedDetailIds.length, greaterThan(detailCountBefore));
      },
    );
  });
}

class _DelayedAuthRepo implements AuthRepository {
  _DelayedAuthRepo(this._completer);
  final Completer<UserAccount?> _completer;

  @override
  Future<UserAccount?> restoreSession() => _completer.future;

  @override
  Future<UserAccount> fetchMe() async => _adminUser;

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) async => _adminUser;

  @override
  Future<void> logout() async {}
}
