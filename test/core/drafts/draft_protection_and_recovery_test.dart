import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/app/router.dart';
import 'package:kelvin_toys/app/routes.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/drafts/form_draft_coordinator.dart';
import 'package:kelvin_toys/core/drafts/local_draft_manager.dart';
import 'package:kelvin_toys/core/drafts/local_draft_record.dart';
import 'package:kelvin_toys/core/drafts/storage/local_draft_storage.dart';
import 'package:kelvin_toys/core/network/api_client.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/core/network/connection_status.dart';
import 'package:kelvin_toys/core/network/platform/platform_auth_delegate.dart';
import 'package:kelvin_toys/core/network/platform/platform_connection_monitor.dart';
import 'package:kelvin_toys/core/realtime/reverb_client.dart';
import 'package:kelvin_toys/core/recovery/recovery_repository.dart';
import 'package:kelvin_toys/core/widgets/app_snackbar.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/auth/presentation/splash_gate.dart';
import 'package:kelvin_toys/features/connection/data/connection_repository.dart';
import 'package:kelvin_toys/features/connection/domain/health_status.dart';
import 'package:kelvin_toys/features/customers/data/customers_repository.dart';
import 'package:kelvin_toys/features/employees/data/employees_repository.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_locations_repository.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';
import 'package:kelvin_toys/features/customers/domain/customer.dart';
import 'package:kelvin_toys/features/inventory/data/inventory_repository.dart';
import 'package:kelvin_toys/features/inventory/domain/inventory_product.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';
import 'package:kelvin_toys/features/orders/data/orders_repository.dart';
import 'package:kelvin_toys/features/orders/domain/order.dart';
import 'package:kelvin_toys/features/orders/presentation/orders_controller.dart';
import 'package:kelvin_toys/features/products/data/products_repository.dart';
import 'package:kelvin_toys/features/products/domain/product.dart';
import 'package:kelvin_toys/features/reports/data/reports_repository.dart';
import 'package:kelvin_toys/features/returns/data/returns_repository.dart';
import 'package:kelvin_toys/features/returns/domain/sales_return.dart';
import 'package:kelvin_toys/features/sales/data/sales_repository.dart';
import 'package:kelvin_toys/features/sales/domain/sale.dart';
import 'package:kelvin_toys/features/sales_management/data/sales_management_repository.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

class _TestPlatformConnectionMonitor implements PlatformConnectionMonitor {
  _TestPlatformConnectionMonitor({
    this.tabInstanceId = 'tab-1',
    this.isBrowserOffline = false,
  });

  @override
  final String tabInstanceId;

  @override
  bool isBrowserOffline;

  final _controller = StreamController<bool>.broadcast();

  void emitBrowserOnline(bool online) {
    isBrowserOffline = !online;
    _controller.add(online);
  }

  @override
  Stream<bool> get onlineEvents => _controller.stream;

  @override
  void dispose() {
    _controller.close();
  }
}

class _FakePlatformAuthDelegate implements PlatformAuthDelegate {
  String? _token;

  @override
  bool get usesCookieSession => false;

  @override
  void configureDio(Dio dio) {}

  @override
  String? readXsrfToken() => null;

  @override
  Future<String?> readToken() async => _token;

  @override
  Future<void> saveToken(String token) async {
    _token = token;
  }

  @override
  Future<void> clearToken() async {
    _token = null;
  }

  @override
  String? get deviceName => 'test-device';
}

class _TestReverbClient implements ReverbClient {
  final _stateController = StreamController<ReverbConnectionState>.broadcast();
  final _eventsController =
      StreamController<InventoryAvailabilityEvent>.broadcast();
  ReverbConnectionState _state = ReverbConnectionState.connected;

  void emitState(ReverbConnectionState next) {
    _state = next;
    _stateController.add(next);
  }

  @override
  ReverbConnectionState get currentState => _state;

  @override
  String? get lastError => null;

  @override
  Stream<ReverbConnectionState> get connectionStateStream =>
      _stateController.stream;

  @override
  Stream<InventoryAvailabilityEvent> get availabilityEvents =>
      _eventsController.stream;

  @override
  Stream<NotificationCreatedEvent> get notificationEvents =>
      const Stream<NotificationCreatedEvent>.empty();

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> subscribe(String channel) async {}

  @override
  Future<void> unsubscribe(String channel) async {}

  @override
  void dispose() {
    _stateController.close();
    _eventsController.close();
  }
}

class _FakeAuthRepo implements AuthRepository {
  _FakeAuthRepo(this.user);

  UserAccount? user;

  @override
  Future<UserAccount?> restoreSession() async => user;

  @override
  Future<UserAccount> fetchMe() async => user!;

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) async => user!;

  @override
  Future<void> logout() async {
    user = null;
  }
}

class _FakeConnectionRepo implements ConnectionRepository {
  bool shouldSucceed = true;
  int probeCount = 0;

  @override
  Future<HealthStatus> checkHealth() async {
    probeCount++;
    if (!shouldSucceed) {
      throw const NetworkConnectionFailure(
        isTimeout: false,
        message: 'Tidak dapat terhubung ke /health.',
      );
    }
    return const HealthStatus(service: 'kelvin-toys-api', status: 'ok');
  }
}

class _FakeRecoveryRepo implements RecoveryRepository {
  RecoveryLookupResult? nextResult;
  final List<(RecoveryOperationType, String)> calls = [];

  @override
  Future<RecoveryLookupResult> lookupOperation({
    required RecoveryOperationType operation,
    required String idempotencyKey,
  }) async {
    calls.add((operation, idempotencyKey));
    return nextResult ??
        const RecoveryLookupResult(
          found: false,
          recoveryStatus: RecoveryLookupStatus.unknown,
          safeToRetrySameKey: false,
          safeToAssumeNotProcessed: false,
        );
  }
}

class _FakeProductsRepo implements ProductsRepository {
  int unifiedCreateCalls = 0;
  final List<String> receivedKeys = [];
  bool throwTimeoutOnce = false;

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
    receivedKeys.add(idempotencyKey);
    if (throwTimeoutOnce) {
      throwTimeoutOnce = false;
      throw const NetworkConnectionFailure(
        isTimeout: true,
        message: 'Waktu tunggu habis.',
      );
    }
    return UnifiedProductCreateResult(
      product: InventoryProduct(
        id: 77,
        itemCode: itemCode.trim(),
        name: name.trim(),
        piecesPerBox: piecesPerBox,
        sellingPricePiece: sellingPricePiece,
        sellingPriceBox: sellingPriceBox,
        latestCostPiece: latestCostPiece,
        sellableStock: 0,
        reservedStock: 0,
        tempReservedStock: 0,
        availableStock: 0,
        inventoryRevision: 1,
        isActive: isActive,
        version: 1,
      ),
      receipt: null,
      idempotentReplay: receivedKeys.length > 1,
    );
  }

  @override
  Future<ProductPageResult> fetchProducts({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) async => const ProductPageResult(
    items: [],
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

class _FakeInventoryRepo implements InventoryRepository {
  InventoryProduct product = const InventoryProduct(
    id: 42,
    itemCode: 'KT-042',
    name: 'Robot Mainan',
    piecesPerBox: 12,
    sellingPricePiece: '15000.00',
    sellingPriceBox: '170000.00',
    latestCostPiece: '10000.00',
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
    items: [product],
    pagination: const PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 1,
      lastPage: 1,
    ),
  );

  @override
  Future<InventoryProduct> fetchInventoryProductDetail(int id) async => product;

  @override
  Future<StockReceiptPageResult> fetchReceipts({
    int page = 1,
    int perPage = 25,
    StockReceiptType? type,
    int? productId,
    String? dateFrom,
    String? dateTo,
  }) async => const StockReceiptPageResult(
    items: [],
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

class _FakeCustomersRepo implements CustomersRepository {
  @override
  Future<CustomerPageResult> fetchCustomers({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) async => const CustomerPageResult(
    items: [Customer(id: 1, name: 'Toko Bintang', isActive: true, version: 1)],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 1,
      lastPage: 1,
    ),
  );

  @override
  Future<Customer> fetchCustomerDetail(int id) async =>
      const Customer(id: 1, name: 'Toko Bintang', isActive: true, version: 1);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrdersRepo implements OrdersRepository {
  @override
  Future<void> deleteDraftOrder({
    required int orderId,
    required bool asAdmin,
  }) => throw UnimplementedError();
  int putHoldCalls = 0;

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
    items: [],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 0,
      lastPage: 1,
    ),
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
    putHoldCalls++;
    throw UnimplementedError();
  }

  @override
  Future<ProductBookingsSummary> fetchProductBookings(int productId) async =>
      ProductBookingsSummary(
        productId: productId,
        itemCode: 'KT-042',
        productName: 'Robot Mainan',
        sellableStock: 24,
        reservedStock: 4,
        availableStock: 20,
        bookings: const [],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSalesRepo implements SalesRepository {
  FinalizePreview preview = FinalizePreview(
    orderId: 55,
    orderNumber: 'ORD-055',
    status: OrderStatus.confirmed,
    version: 3,
    previewFingerprint: 'fp-v3',
    customerId: 1,
    customerType: OrderCustomerType.master,
    customerNameSnapshot: 'Toko Bintang',
    owner: const OrderUserSummary(id: 2, name: 'Budi Sales', username: 'budi'),
    items: const [
      FinalizePreviewItem(
        orderItemId: 1,
        productId: 42,
        itemCodeSnapshot: 'KT-042',
        productNameSnapshot: 'Robot Mainan',
        inputQuantity: 2,
        inputUnit: StockInputUnit.pcs,
        snapshotPiecesPerBox: 12,
        totalPieces: 2,
        unitPriceSnapshot: '15000.00',
        grossLineAmount: '30000.00',
        discountAmount: '0.00',
        netLineAmount: '30000.00',
        latestCostPiece: '10000.00',
        lineCostTotal: '20000.00',
        belowCost: false,
      ),
    ],
    totals: const FinalizePreviewTotals(
      grossTotal: '30000.00',
      discountTotal: '0.00',
      netTotal: '30000.00',
      costTotal: '20000.00',
    ),
    unsetCostItems: const [],
    belowCostItems: const [],
  );

  bool throwDisconnectOnFinalize = false;
  int finalizeCalls = 0;

  @override
  Future<FinalizePreview> previewFinalize({
    required int orderId,
    List<FinalizeDiscountInput> discounts = const [],
  }) async => preview;

  @override
  Future<FinalizeSaleResult> submitFinalize({
    required int orderId,
    required String idempotencyKey,
    required int expectedVersion,
    required String previewFingerprint,
    List<FinalizeDiscountInput> discounts = const [],
    bool acknowledgeBelowCost = false,
    required String transferAmount,
    required String cashTendered,
    String? transferReference,
    String? notes,
  }) async {
    finalizeCalls++;
    if (throwDisconnectOnFinalize) {
      throw const NetworkConnectionFailure(
        isTimeout: false,
        message: 'Koneksi terputus sebelum menerima respons server.',
      );
    }
    throw UnimplementedError();
  }

  @override
  Future<SalePageResult> fetchSales({
    int page = 1,
    int perPage = 25,
    String? search,
  }) async => const SalePageResult(
    items: [],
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
    required bool includeAdminCostFields,
  }) async => const ReturnPageResult(
    items: [],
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

class _FakeSalesMgmtRepo implements SalesManagementRepository {
  bool throwTimeoutOnCreate = false;

  @override
  Future<SalesPageResult> fetchSales({
    int page = 1,
    int perPage = 15,
    String? search,
    bool? isActive,
  }) async => const SalesPageResult(
    items: [],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 15,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  Future<UserAccount> createSales({
    required String name,
    required String username,
    required String password,
    required bool isActive,
  }) async {
    if (throwTimeoutOnCreate) {
      throw const NetworkConnectionFailure(
        isTimeout: true,
        message: 'Timeout saat membuat akun sales.',
      );
    }
    return UserAccount(
      id: 99,
      name: name,
      username: username,
      role: UserRole.sales,
      isActive: isActive,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEmployeesRepo implements EmployeesRepository {
  bool throwTimeoutOnCreate = false;

  @override
  Future<({List<UserAccount> items, PaginationMeta pagination})>
  fetchEmployees({
    int page = 1,
    int perPage = 15,
    String? search,
    bool? isActive,
  }) async => (
    items: const <UserAccount>[],
    pagination: const PaginationMeta(
      currentPage: 1,
      perPage: 15,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  Future<UserAccount> createEmployee({
    required String name,
    required String username,
    required String password,
    required Set<UserAccess> accesses,
    required bool isActive,
    int? stockLocationId,
  }) async {
    if (throwTimeoutOnCreate) {
      throw const NetworkConnectionFailure(
        isTimeout: true,
        message: 'Timeout saat membuat akun karyawan.',
      );
    }
    return UserAccount(
      id: 99,
      name: name,
      username: username,
      role: UserRole.sales,
      isActive: isActive,
      accesses: accesses,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStockLocationsRepo implements StockLocationsRepository {
  @override
  Future<List<StockLocation>> fetchStockLocations() async =>
      const <StockLocation>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeReportsRepo implements ReportsRepository {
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
  name: 'Budi Sales',
  username: 'budi_sales',
  role: UserRole.sales,
  isActive: true,
);

void main() {
  group('1. Connection status & API vs WebSocket distinction', () {
    test(
      '401/403/422 are NOT treated as offline; WS disconnect keeps REST active',
      () async {
        final outcomes = StreamController<ApiNetworkOutcome>.broadcast();
        final monitor = _TestPlatformConnectionMonitor();
        final reverb = _TestReverbClient();
        final connRepo = _FakeConnectionRepo();

        final container = ProviderContainer(
          overrides: [
            splashDurationProvider.overrideWithValue(Duration.zero),
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            apiNetworkOutcomeStreamProvider.overrideWithValue(outcomes),
            platformConnectionMonitorProvider.overrideWithValue(monitor),
            reverbClientProvider.overrideWithValue(reverb),
            connectionRepositoryProvider.overrideWithValue(connRepo),
          ],
        );
        addTearDown(() {
          outcomes.close();
          monitor.dispose();
          reverb.dispose();
          container.dispose();
        });

        expect(
          container.read(connectionStatusProvider).apiReachability,
          ApiReachability.unknown,
        );

        // First healthy API response marks online
        outcomes.add(const ApiNetworkOutcome(kind: ApiOutcomeKind.success));
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(connectionStatusProvider).apiReachability,
          ApiReachability.online,
        );

        // WebSocket drops while REST API stays online
        reverb.emitState(ReverbConnectionState.disconnected);
        await Future<void>.delayed(Duration.zero);
        final wsOnly = container.read(connectionStatusProvider);
        expect(wsOnly.isApiHealthy, isTrue);
        expect(wsOnly.isApiOffline, isFalse);
        expect(wsOnly.isRealtimeOnlyDisconnected, isTrue);
        expect(wsOnly.statusLabel, 'Pembaruan stok mungkin sedikit terlambat');

        // HTTP 422/401/403 (httpResponseError) keeps API reachable
        outcomes.add(
          const ApiNetworkOutcome(kind: ApiOutcomeKind.networkUnreachable),
        );
        await Future<void>.delayed(Duration.zero);
        expect(container.read(connectionStatusProvider).isApiOffline, isTrue);

        outcomes.add(
          const ApiNetworkOutcome(kind: ApiOutcomeKind.httpResponseError),
        );
        await Future<void>.delayed(Duration.zero);
        expect(container.read(connectionStatusProvider).isApiHealthy, isTrue);

        // Server 5xx or timeout marks degraded ("Layanan sedang mengalami gangguan."), not offline
        outcomes.add(const ApiNetworkOutcome(kind: ApiOutcomeKind.serverError));
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(connectionStatusProvider).apiReachability,
          ApiReachability.degraded,
        );
        expect(container.read(connectionStatusProvider).isApiOffline, isFalse);
        expect(
          container.read(connectionStatusProvider).statusLabel,
          'Layanan terganggu',
        );
      },
    );

    test(
      'Browser online event probes /health before declaring API healthy',
      () async {
        final monitor = _TestPlatformConnectionMonitor(isBrowserOffline: true);
        final connRepo = _FakeConnectionRepo()..shouldSucceed = false;
        final reverb = _TestReverbClient();
        final outcomes = StreamController<ApiNetworkOutcome>.broadcast();

        final container = ProviderContainer(
          overrides: [
            splashDurationProvider.overrideWithValue(Duration.zero),
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            apiNetworkOutcomeStreamProvider.overrideWithValue(outcomes),
            platformConnectionMonitorProvider.overrideWithValue(monitor),
            reverbClientProvider.overrideWithValue(reverb),
            connectionRepositoryProvider.overrideWithValue(connRepo),
          ],
        );
        addTearDown(() {
          outcomes.close();
          monitor.dispose();
          reverb.dispose();
          container.dispose();
        });

        // Starts unknown before /health probe settles
        expect(
          container.read(connectionStatusProvider).apiReachability,
          ApiReachability.unknown,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(connectionStatusProvider).isApiOffline, isTrue);
        final countAfterInitialProbe = connRepo.probeCount;

        // Wi-Fi reconnects in browser, but backend /health is still unreachable
        monitor.emitBrowserOnline(true);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(connRepo.probeCount, countAfterInitialProbe + 1);
        expect(container.read(connectionStatusProvider).isApiOffline, isTrue);

        // Backend comes back online -> probe succeeds -> Online
        connRepo.shouldSucceed = true;
        final ok = await container
            .read(connectionStatusProvider.notifier)
            .probeHealth();
        expect(ok, isTrue);
        expect(container.read(connectionStatusProvider).isApiHealthy, isTrue);
      },
    );
  });

  group('2. Draft security, schema tolerance, TTL, auth & multi-tab isolation', () {
    test(
      'strips passwords/tokens/cookies and hides cost fields from sales',
      () {
        final adminSanitized = DraftSecuritySanitizer.sanitizeMap(
          <String, dynamic>{
            'name': 'Produk A',
            'password': 'secret',
            'bearer_token': 'tok-123',
            'xsrf': 'x',
            'latest_cost_piece': '12000.00',
            'nested': {'cookie_value': 'abc', 'qty': 5},
          },
          roleApiValue: 'administrator',
        );
        expect(adminSanitized.containsKey('password'), isFalse);
        expect(adminSanitized.containsKey('bearer_token'), isFalse);
        expect(adminSanitized.containsKey('xsrf'), isFalse);
        expect(adminSanitized['latest_cost_piece'], '12000.00');
        expect(
          (adminSanitized['nested'] as Map).containsKey('cookie_value'),
          isFalse,
        );

        final salesSanitized =
            DraftSecuritySanitizer.sanitizeMap(<String, dynamic>{
              'notes': 'Catatan sales',
              'latest_cost_piece': '12000.00',
              'unit_cost_piece': '12000.00',
              'cost_total': '24000.00',
            }, roleApiValue: 'sales');
        expect(salesSanitized.containsKey('latest_cost_piece'), isFalse);
        expect(salesSanitized.containsKey('unit_cost_piece'), isFalse);
        expect(salesSanitized.containsKey('cost_total'), isFalse);
        expect(salesSanitized['notes'], 'Catatan sales');
      },
    );

    test(
      'handles old schema v0 without crashing and drops invalid/future schemas',
      () {
        final oldV0 = LocalDraftRecord.tryFromJson(<String, dynamic>{
          'env_namespace': 'http://localhost:8000/api/v1',
          'user_id': 1,
          'role': 'administrator',
          'form_type': 'product_unified_create',
          'schema_version': 0,
          'updated_at': '2026-12-16T01:00:00Z',
          'expires_at': '2026-12-17T01:00:00Z',
          'fields': {'name': 'Mainan Jadul'},
        });
        expect(oldV0, isNotNull);
        expect(oldV0!.schemaVersion, currentDraftSchemaVersion);
        expect(oldV0.fields['name'], 'Mainan Jadul');

        final futureSchema = LocalDraftRecord.tryFromJson(<String, dynamic>{
          'env_namespace': 'http://localhost:8000/api/v1',
          'user_id': 1,
          'role': 'administrator',
          'form_type': 'product_unified_create',
          'schema_version': 999,
          'updated_at': '2026-12-16T01:00:00Z',
          'expires_at': '2026-12-17T01:00:00Z',
        });
        expect(futureSchema, isNull);
      },
    );

    test(
      'isolates users, environments, enforces 24h TTL, and handles session rules',
      () async {
        final backing = <String, Map<String, dynamic>>{};
        var fakeNow = DateTime.utc(2026, 12, 16, 10, 0);
        final authRepo = _FakeAuthRepo(_adminUser);
        final storage = MemoryLocalDraftStorage(backingMap: backing);

        ProviderContainer makeContainer(String apiUrl, AuthRepository repo) {
          return ProviderContainer(
            overrides: [
              splashDurationProvider.overrideWithValue(Duration.zero),
              appConfigProvider.overrideWithValue(AppConfig.fromRaw(apiUrl)),
              localDraftStorageProvider.overrideWithValue(storage),
              clockProvider.overrideWithValue(() => fakeNow),
              authRepositoryProvider.overrideWithValue(repo),
              platformAuthDelegateProvider.overrideWithValue(
                _FakePlatformAuthDelegate(),
              ),
              platformConnectionMonitorProvider.overrideWithValue(
                _TestPlatformConnectionMonitor(),
              ),
              reverbClientProvider.overrideWithValue(_TestReverbClient()),
            ],
          );
        }

        // Staging Admin saves a draft
        final stagingContainer = makeContainer(
          'https://staging.kelvintoys.id/api/v1',
          authRepo,
        );
        stagingContainer.read(localDraftManagerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          stagingContainer.read(authControllerProvider),
          isA<AuthAuthenticated>(),
        );

        final saved = await stagingContainer
            .read(localDraftManagerProvider.notifier)
            .saveDraft(
              formType: DraftFormType.productUnifiedCreate,
              localDraftId: 'new-tab-1',
              fields: {'item_code': 'STG-001', 'name': 'Barang Staging'},
            );
        expect(
          stagingContainer.read(localDraftManagerProvider).unfinishedCount,
          1,
        );

        // Production Admin sees ZERO drafts from staging
        final prodContainer = makeContainer(
          'https://api.kelvintoys.id/api/v1',
          _FakeAuthRepo(_adminUser),
        );
        prodContainer.read(localDraftManagerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          prodContainer.read(localDraftManagerProvider).unfinishedCount,
          0,
        );
        prodContainer.dispose();

        // Sales user on staging sees ZERO drafts from Admin user
        final salesContainer = makeContainer(
          'https://staging.kelvintoys.id/api/v1',
          _FakeAuthRepo(_salesUser),
        );
        salesContainer.read(localDraftManagerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          salesContainer.read(localDraftManagerProvider).unfinishedCount,
          0,
        );
        salesContainer.dispose();

        // Ordinary session expiration hides draft in UI, keeps record on disk,
        // and restores for same user within 24h TTL
        stagingContainer
            .read(authFailureEventsProvider)
            .add(const UnauthenticatedFailure(message: 'Sesi berakhir.'));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          stagingContainer.read(localDraftManagerProvider).unfinishedCount,
          0,
        );
        expect(backing.containsKey(saved.recordKey), isTrue);

        await stagingContainer
            .read(authControllerProvider.notifier)
            .login(username: 'admin', password: 'pw');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          stagingContainer.read(localDraftManagerProvider).unfinishedCount,
          1,
        );

        // SESSION_REPLACED clears UI AND purges persisted drafts
        stagingContainer
            .read(authFailureEventsProvider)
            .add(const SessionReplacedFailure());
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          stagingContainer.read(localDraftManagerProvider).unfinishedCount,
          0,
        );
        expect(backing.containsKey(saved.recordKey), isFalse);

        // TTL expiration after 24h purges old drafts automatically
        await stagingContainer
            .read(authControllerProvider.notifier)
            .login(username: 'admin', password: 'pw');
        await stagingContainer
            .read(localDraftManagerProvider.notifier)
            .saveDraft(
              formType: DraftFormType.customerForm,
              localDraftId: 'new-cust',
              fields: {'name': 'Toko Lama'},
            );
        fakeNow = fakeNow.add(const Duration(hours: 25));
        await stagingContainer
            .read(localDraftManagerProvider.notifier)
            .refreshForAuthenticatedUser(_adminUser);
        expect(
          stagingContainer.read(localDraftManagerProvider).unfinishedCount,
          0,
        );
        expect(backing, isEmpty);

        stagingContainer.dispose();
      },
    );

    test(
      'multi-tab revision check prevents silent overwrite & cleanup deletes exact key',
      () async {
        final backing = <String, Map<String, dynamic>>{};
        final storage = MemoryLocalDraftStorage(backingMap: backing);

        final tabA = ProviderContainer(
          overrides: [
            splashDurationProvider.overrideWithValue(Duration.zero),
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            localDraftStorageProvider.overrideWithValue(storage),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_adminUser)),
            platformConnectionMonitorProvider.overrideWithValue(
              _TestPlatformConnectionMonitor(tabInstanceId: 'tab-A'),
            ),
            reverbClientProvider.overrideWithValue(_TestReverbClient()),
          ],
        );
        final tabB = ProviderContainer(
          overrides: [
            splashDurationProvider.overrideWithValue(Duration.zero),
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            localDraftStorageProvider.overrideWithValue(storage),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_adminUser)),
            platformConnectionMonitorProvider.overrideWithValue(
              _TestPlatformConnectionMonitor(tabInstanceId: 'tab-B'),
            ),
            reverbClientProvider.overrideWithValue(_TestReverbClient()),
          ],
        );
        addTearDown(() {
          tabA.dispose();
          tabB.dispose();
        });

        tabA.read(localDraftManagerProvider);
        tabB.read(localDraftManagerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Create forms in different tabs keep separate keys
        final coordCreateA =
            FormDraftCoordinator(
              container: tabA,
              formType: DraftFormType.productUnifiedCreate,
            )..attachPayloadBuilder(
              () => (
                fields: {'item_code': 'A-1'},
                versionSnapshot: null,
                summaryTitle: 'Tab A',
              ),
            );
        final coordCreateB =
            FormDraftCoordinator(
              container: tabB,
              formType: DraftFormType.productUnifiedCreate,
            )..attachPayloadBuilder(
              () => (
                fields: {'item_code': 'B-1'},
                versionSnapshot: null,
                summaryTitle: 'Tab B',
              ),
            );
        await coordCreateA.flushSaveNow();
        await coordCreateB.flushSaveNow();
        expect(backing.length, 2);

        // Cleaning up Tab A removes ONLY Tab A, keeping Tab B
        await coordCreateA.markSubmitSucceededAndClearDraft();
        expect(backing.length, 1);
        expect(backing.values.first['tab_instance_id'], 'tab-B');

        // Same existing resource edited in Tab A and Tab B detects revision conflict
        final coordEditA =
            FormDraftCoordinator(
              container: tabA,
              formType: DraftFormType.customerForm,
              resourceId: 5,
            )..attachPayloadBuilder(
              () => (
                fields: {'name': 'Versi Tab A'},
                versionSnapshot: {'version': 1},
                summaryTitle: 'Customer 5',
              ),
            );
        final coordEditB =
            FormDraftCoordinator(
              container: tabB,
              formType: DraftFormType.customerForm,
              resourceId: 5,
            )..attachPayloadBuilder(
              () => (
                fields: {'name': 'Versi Tab B'},
                versionSnapshot: {'version': 1},
                summaryTitle: 'Customer 5',
              ),
            );
        await coordEditA.flushSaveNow();
        expect(await coordEditB.checkForRecoverableDraft(), isNotNull);
        coordEditB.acceptRecoverableDraft();

        // Tab A saves a newer revision while Tab B still holds expectedStoredRevision=1
        await coordEditA.flushSaveNow();
        final savedInB = await coordEditB.flushSaveNow();
        expect(savedInB, isFalse);
        expect(coordEditB.isRevisionConflict, isTrue);

        coordCreateA.dispose();
        coordCreateB.dispose();
        coordEditA.dispose();
        coordEditB.dispose();
      },
    );
  });

  Widget buildWidgetApp({
    required Map<String, Map<String, dynamic>> backing,
    required AuthRepository authRepo,
    AppConfig? customConfig,
    PlatformConnectionMonitor? monitor,
    LocalDraftStorage? customStorage,
    ProductsRepository? productsRepo,
    InventoryRepository? inventoryRepo,
    CustomersRepository? customersRepo,
    OrdersRepository? ordersRepo,
    SalesRepository? salesRepo,
    ReturnsRepository? returnsRepo,
    SalesManagementRepository? salesMgmtRepo,
    EmployeesRepository? employeesRepo,
    RecoveryRepository? recoveryRepo,
    ConnectionRepository? connectionRepo,
    StreamController<ApiNetworkOutcome>? apiOutcomes,
    _TestReverbClient? reverbClient,
    Duration autosaveDelay = Duration.zero,
  }) {
    return ProviderScope(
      overrides: [
        splashDurationProvider.overrideWithValue(Duration.zero),
        appConfigProvider.overrideWithValue(
          customConfig ?? AppConfig.fromRaw('http://localhost:8000/api/v1'),
        ),
        localDraftStorageProvider.overrideWithValue(
          customStorage ?? MemoryLocalDraftStorage(backingMap: backing),
        ),
        draftAutosaveDebounceProvider.overrideWithValue(autosaveDelay),
        platformConnectionMonitorProvider.overrideWithValue(
          monitor ?? _TestPlatformConnectionMonitor(),
        ),
        if (apiOutcomes != null)
          apiNetworkOutcomeStreamProvider.overrideWithValue(apiOutcomes),
        reverbClientProvider.overrideWithValue(
          reverbClient ?? _TestReverbClient(),
        ),
        authRepositoryProvider.overrideWithValue(authRepo),
        connectionRepositoryProvider.overrideWithValue(
          connectionRepo ?? _FakeConnectionRepo(),
        ),
        recoveryRepositoryProvider.overrideWithValue(
          recoveryRepo ?? _FakeRecoveryRepo(),
        ),
        productsRepositoryProvider.overrideWithValue(
          productsRepo ?? _FakeProductsRepo(),
        ),
        inventoryRepositoryProvider.overrideWithValue(
          inventoryRepo ?? _FakeInventoryRepo(),
        ),
        customersRepositoryProvider.overrideWithValue(
          customersRepo ?? _FakeCustomersRepo(),
        ),
        ordersRepositoryProvider.overrideWithValue(
          ordersRepo ?? _FakeOrdersRepo(),
        ),
        salesRepositoryProvider.overrideWithValue(
          salesRepo ?? _FakeSalesRepo(),
        ),
        returnsRepositoryProvider.overrideWithValue(
          returnsRepo ?? _FakeReturnsRepo(),
        ),
        salesManagementRepositoryProvider.overrideWithValue(
          salesMgmtRepo ?? _FakeSalesMgmtRepo(),
        ),
        employeesRepositoryProvider.overrideWithValue(
          employeesRepo ?? _FakeEmployeesRepo(),
        ),
        stockLocationsRepositoryProvider.overrideWithValue(
          _FakeStockLocationsRepo(),
        ),
        reportsRepositoryProvider.overrideWithValue(_FakeReportsRepo()),
        orderPollingIntervalProvider.overrideWithValue(Duration.zero),
      ],
      child: const KelvinToysApp(),
    );
  }

  group('3. End-to-end widget protection & recovery flows', () {
    testWidgets(
      'offline before submit blocks API, saves local draft banner, and restores across restart',
      (tester) async {
        AppSnackBar.resetDeduplicationForTest();
        final backing = <String, Map<String, dynamic>>{};
        final productsRepo = _FakeProductsRepo();
        final monitor = _TestPlatformConnectionMonitor(isBrowserOffline: true);

        await tester.pumpWidget(
          buildWidgetApp(
            backing: backing,
            authRepo: _FakeAuthRepo(_adminUser),
            monitor: monitor,
            connectionRepo: _FakeConnectionRepo()..shouldSucceed = false,
            productsRepo: productsRepo,
          ),
        );
        await tester.pumpAndSettle();

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);
        router.go(AppRoutes.adminProductCreate);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Kode Item'),
          'KT-900',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Nama Barang'),
          'Puzzle Kayu',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Isi Pcs per Dus'),
          '10',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Harga Jual per Pcs'),
          '15000',
        );
        await tester.enterText(
          find.widgetWithText(
            TextFormField,
            'Harga Jual per Dus (Total 1 Dus)',
          ),
          '145000',
        );
        await tester.pumpAndSettle();

        expect(find.text('Menunggu koneksi untuk menyimpan'), findsOneWidget);

        // Wait for the initial transition snackbar to clear so bottom CTA is unobstructed.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Simpan Barang'));
        await tester.tap(find.text('Simpan Barang'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.textContaining(
              'Koneksi terputus. Isian tersimpan di perangkat.',
            ),
          ),
          findsOneWidget,
        );
        expect(productsRepo.unifiedCreateCalls, 0);
        expect(backing.length, 1);

        // Simulate app/browser restart using same persisted storage & tab ID
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        final monitorRestarted = _TestPlatformConnectionMonitor(
          isBrowserOffline: false,
        );
        await tester.pumpWidget(
          buildWidgetApp(
            backing: backing,
            authRepo: _FakeAuthRepo(_adminUser),
            monitor: monitorRestarted,
            productsRepo: productsRepo,
          ),
        );
        await tester.pumpAndSettle();

        // Home lists unfinished draft per account
        expect(find.textContaining('Isian Belum Selesai (1)'), findsOneWidget);

        await tester.tap(find.text('Lanjutkan'));
        await tester.pumpAndSettle();

        expect(find.text('Lanjutkan isian'), findsOneWidget);
        expect(find.text('Buang isian'), findsOneWidget);

        await tester.tap(find.text('Lanjutkan isian'));
        await tester.pumpAndSettle();

        expect(find.text('Puzzle Kayu'), findsOneWidget);
        expect(find.text('KT-900'), findsOneWidget);
      },
    );

    testWidgets(
      'storage unavailable / quota exceeded shows warning and retry button',
      (tester) async {
        final backing = <String, Map<String, dynamic>>{};
        final storage = MemoryLocalDraftStorage(backingMap: backing)
          ..simulateQuotaExceeded = true;
        await tester.pumpWidget(
          buildWidgetApp(
            backing: backing,
            authRepo: _FakeAuthRepo(_adminUser),
            customStorage: storage,
          ),
        );
        await tester.pumpAndSettle();

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);
        router.go(AppRoutes.adminCustomerCreate);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Nama Pelanggan'),
          'Toko Quota Test',
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Isian belum tersimpan di perangkat. Jangan tutup halaman.',
          ),
          findsOneWidget,
        );
        expect(find.text('Coba simpan kembali'), findsOneWidget);

        // Quota clears -> retry local save succeeds and clears error alert
        storage.simulateQuotaExceeded = false;
        await tester.tap(find.text('Coba simpan kembali'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Isian belum tersimpan di perangkat. Jangan tutup halaman.',
          ),
          findsNothing,
        );
        expect(backing, isNotEmpty);
      },
    );

    testWidgets(
      'timeout/disconnect preserves idempotency key, lookup succeeds & cleans up',
      (tester) async {
        final backing = <String, Map<String, dynamic>>{};
        final productsRepo = _FakeProductsRepo()..throwTimeoutOnce = true;
        final recoveryRepo = _FakeRecoveryRepo();

        await tester.pumpWidget(
          buildWidgetApp(
            backing: backing,
            authRepo: _FakeAuthRepo(_adminUser),
            productsRepo: productsRepo,
            recoveryRepo: recoveryRepo,
          ),
        );
        await tester.pumpAndSettle();

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);
        router.go(AppRoutes.adminProductCreate);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Kode Item'),
          'KT-77',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Nama Barang'),
          'Mobil Balap',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Isi Pcs per Dus'),
          '12',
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
          '220000',
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Simpan Barang'));
        await tester.tap(find.text('Simpan Barang'));
        await tester.pumpAndSettle();

        expect(productsRepo.unifiedCreateCalls, 1);
        await tester.ensureVisible(
          find.text('Hasil penyimpanan belum dapat dipastikan.'),
        );
        expect(
          find.text('Hasil penyimpanan belum dapat dipastikan.'),
          findsOneWidget,
        );
        expect(find.text('Periksa hasil'), findsOneWidget);
        expect(find.text('Kirim ulang dengan key sama'), findsOneWidget);

        // First lookup returns unknown -> key & payload preserved
        await tester.ensureVisible(find.text('Periksa hasil'));
        await tester.tap(find.text('Periksa hasil'));
        await tester.pumpAndSettle();
        expect(recoveryRepo.calls.length, 1);
        expect(
          recoveryRepo.calls.first.$1,
          RecoveryOperationType.unifiedProductCreate,
        );
        expect(recoveryRepo.calls.first.$2, productsRepo.receivedKeys.first);

        // Manual retry sends the EXACT same idempotency_key -> succeeds cleanly
        await tester.ensureVisible(find.text('Kirim ulang dengan key sama'));
        await tester.tap(find.text('Kirim ulang dengan key sama'));
        await tester.pumpAndSettle();

        expect(productsRepo.unifiedCreateCalls, 2);
        expect(productsRepo.receivedKeys[0], productsRepo.receivedKeys[1]);
        expect(backing, isEmpty);
      },
    );

    testWidgets(
      'finalize cash handover ambiguity warns not to hand over cash twice & supports recovery',
      (tester) async {
        final backing = <String, Map<String, dynamic>>{};
        final salesRepo = _FakeSalesRepo()..throwDisconnectOnFinalize = true;

        await tester.pumpWidget(
          buildWidgetApp(
            backing: backing,
            authRepo: _FakeAuthRepo(_adminUser),
            salesRepo: salesRepo,
          ),
        );
        await tester.pumpAndSettle();

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);
        router.go(AppRoutes.adminOrderFinalize(55));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Uang Tunai Diterima (Rp) *'),
          '50000',
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Selesaikan Penjualan'));
        await tester.tap(find.text('Selesaikan Penjualan'));
        await tester.pumpAndSettle();

        // Confirm physical cash handover dialog
        await tester.tap(find.text('Selesaikan Penjualan').last);
        await tester.pumpAndSettle();

        expect(salesRepo.finalizeCalls, 1);
        expect(
          find.text('Hasil penyimpanan belum dapat dipastikan.'),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'JANGAN menyerahkan atau mengembalikan uang sekali lagi',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'employee password creation NEVER stores password in local draft store',
      (tester) async {
        final backing = <String, Map<String, dynamic>>{};
        final employeesRepo = _FakeEmployeesRepo()..throwTimeoutOnCreate = true;

        await tester.pumpWidget(
          buildWidgetApp(
            backing: backing,
            authRepo: _FakeAuthRepo(_adminUser),
            employeesRepo: employeesRepo,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);
        router.go(AppRoutes.adminEmployees);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));

        await tester.tap(find.text('Tambah Karyawan'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Nama Lengkap'),
          'Siti Sales',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Username'),
          'siti',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Password Awal'),
          'SuperRahasia123',
        );
        await tester.tap(find.byKey(const ValueKey('employee-access-sales')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Simpan'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('password tidak disimpan di outbox lokal'),
          findsOneWidget,
        );
        expect(backing, isEmpty);
      },
    );

    testWidgets(
      'explicit logout with unfinished draft prompts confirmation and clears drafts',
      (tester) async {
        final backing = <String, Map<String, dynamic>>{};
        final authRepo = _FakeAuthRepo(_adminUser);

        await tester.pumpWidget(
          buildWidgetApp(backing: backing, authRepo: authRepo),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        );
        await container
            .read(localDraftManagerProvider.notifier)
            .saveDraft(
              formType: DraftFormType.customerForm,
              localDraftId: 'new-logout-test',
              fields: {'name': 'Toko Sebelum Logout'},
            );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Keluar'));
        await tester.pumpAndSettle();

        expect(find.text('Keluar & Hapus Draft Lokal?'), findsOneWidget);
        await tester.tap(find.text('Keluar & Hapus Draft'));
        await tester.pumpAndSettle();

        expect(backing, isEmpty);
        expect(find.text('Masuk'), findsOneWidget);
      },
    );

    testWidgets(
      'OrderFormPage offline qty shows "Belum ditahan" and calls zero hold APIs',
      (tester) async {
        final backing = <String, Map<String, dynamic>>{};
        final ordersRepo = _FakeOrdersRepo();
        final monitor = _TestPlatformConnectionMonitor(isBrowserOffline: true);

        await tester.pumpWidget(
          buildWidgetApp(
            backing: backing,
            authRepo: _FakeAuthRepo(_salesUser),
            monitor: monitor,
            ordersRepo: ordersRepo,
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        );
        // Pre-populate a restored offline order draft for salesUser
        await container
            .read(localDraftManagerProvider.notifier)
            .saveDraft(
              formType: DraftFormType.orderForm,
              localDraftId: 'new-draft-tab-1',
              fields: {
                'is_admin_revise': false,
                'use_master_customer': false,
                'manual_customer_name': 'Toko Offline',
                'lines': [
                  {
                    'product_id': 42,
                    'item_code': 'KT-042',
                    'product_name': 'Robot Mainan',
                    'pieces_per_box': 12,
                    'selling_price_piece': '15000.00',
                    'selling_price_box': '170000.00',
                    'input_quantity': 3,
                    'input_unit': 'pcs',
                  },
                ],
              },
            );

        container.read(appRouterProvider).go(AppRoutes.salesOrderCreate);
        await tester.pumpAndSettle();

        expect(find.text('Lanjutkan isian'), findsOneWidget);
        await tester.tap(find.text('Lanjutkan isian'));
        await tester.pumpAndSettle();

        expect(find.text('Belum ditahan'), findsOneWidget);
        expect(find.text('Ditahan sementara'), findsNothing);
        expect(ordersRepo.putHoldCalls, 0);
      },
    );
  });

  group('4. UI calm state, transition notifications, and accessibility', () {
    testWidgets(
      'healthy online state hides status/WebSocket/device-saved clutter and autosave shows no snackbar',
      (tester) async {
        AppSnackBar.resetDeduplicationForTest();
        final backing = <String, Map<String, dynamic>>{};
        final outcomes = StreamController<ApiNetworkOutcome>.broadcast();
        addTearDown(outcomes.close);

        await tester.pumpWidget(
          buildWidgetApp(
            backing: backing,
            authRepo: _FakeAuthRepo(_adminUser),
            apiOutcomes: outcomes,
          ),
        );
        await tester.pumpAndSettle();

        // Unknown startup state must not show false offline banner or snackbar
        expect(find.text('Koneksi terputus.'), findsNothing);
        expect(find.text('Online'), findsNothing);

        // Transition to healthy online stays calm
        outcomes.add(const ApiNetworkOutcome(kind: ApiOutcomeKind.success));
        await tester.pumpAndSettle();
        expect(find.text('Online'), findsNothing);
        expect(find.text('API aktif'), findsNothing);
        expect(find.textContaining('WebSocket'), findsNothing);
        expect(find.textContaining('Reverb'), findsNothing);

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);
        router.go(AppRoutes.adminCustomerCreate);
        await tester.pumpAndSettle();

        expect(find.text('Tersimpan di server'), findsNothing);
        expect(find.text('Belum ada perubahan lokal'), findsNothing);

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Nama Pelanggan'),
          'Toko Tenang',
        );
        await tester.pumpAndSettle();

        // Autosave persisted silently with zero snackbar and no persistent device-saved pill
        expect(backing, isNotEmpty);
        expect(find.textContaining('Tersimpan di perangkat'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
      },
    );

    testWidgets(
      'connection transitions show deduplicated snackbars, distinguish 5xx vs offline, WS disconnect stays online, and logout clears snackbars',
      (tester) async {
        AppSnackBar.resetDeduplicationForTest();
        final backing = <String, Map<String, dynamic>>{};
        final outcomes = StreamController<ApiNetworkOutcome>.broadcast();
        final reverb = _TestReverbClient();
        addTearDown(() {
          outcomes.close();
          reverb.dispose();
        });

        await tester.pumpWidget(
          buildWidgetApp(
            backing: backing,
            authRepo: _FakeAuthRepo(_adminUser),
            customConfig: AppConfig.fromRaw(
              'http://localhost:8000/api/v1',
              reverbAppKey: 'key1',
              reverbHost: 'localhost',
              reverbPort: '8081',
              reverbScheme: 'http',
            ),
            apiOutcomes: outcomes,
            reverbClient: reverb,
          ),
        );
        await tester.pumpAndSettle();

        // Mark online first
        outcomes.add(const ApiNetworkOutcome(kind: ApiOutcomeKind.success));
        await tester.pumpAndSettle();

        // WebSocket drops while API is healthy -> NO offline snackbar/banner, shows subtle tooltip
        reverb.emitState(ReverbConnectionState.disconnected);
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
        expect(
          find.byTooltip('Pembaruan stok mungkin sedikit terlambat.'),
          findsOneWidget,
        );

        // API offline transition -> ONE snackbar
        outcomes.add(
          const ApiNetworkOutcome(kind: ApiOutcomeKind.networkUnreachable),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Koneksi terputus.'), findsOneWidget);

        // Reconnect transition -> ONE snackbar
        outcomes.add(const ApiNetworkOutcome(kind: ApiOutcomeKind.success));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Koneksi kembali tersedia.'), findsOneWidget);

        // Server 5xx transition -> degraded notice, NOT offline
        outcomes.add(const ApiNetworkOutcome(kind: ApiOutcomeKind.serverError));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Layanan sedang mengalami gangguan.'), findsOneWidget);

        // Explicit logout clears any visible snackbar immediately
        await tester.tap(find.text('Keluar'));
        await tester.pumpAndSettle();
        expect(find.text('Layanan sedang mengalami gangguan.'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
      },
    );

    testWidgets(
      'small Android screen (320x568) with 1.3x text scaling renders forms without overflow',
      (tester) async {
        AppSnackBar.resetDeduplicationForTest();
        await tester.binding.setSurfaceSize(const Size(320, 568));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final backing = <String, Map<String, dynamic>>{};
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(1.3),
            ),
            child: buildWidgetApp(
              backing: backing,
              authRepo: _FakeAuthRepo(_adminUser),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final router = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        ).read(appRouterProvider);

        router.go(AppRoutes.adminProductCreate);
        await tester.pumpAndSettle();
        expect(find.text('Informasi barang'), findsOneWidget);
        expect(find.text('Modal dan harga'), findsOneWidget);

        router.go(AppRoutes.adminOrderCreate);
        await tester.pumpAndSettle();
        expect(find.text('Pelanggan'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
