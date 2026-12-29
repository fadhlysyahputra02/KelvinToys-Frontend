import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_client.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/core/realtime/reverb_client.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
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
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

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
  }) => throw UnimplementedError();

  @override
  Future<void> logout() async {
    user = null;
  }
}

class _FakeReverbClient implements ReverbClient {
  final _stateController = StreamController<ReverbConnectionState>.broadcast();
  final _eventsController =
      StreamController<InventoryAvailabilityEvent>.broadcast();

  ReverbConnectionState _state = ReverbConnectionState.disconnected;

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

  void emitState(ReverbConnectionState next) {
    _state = next;
    _stateController.add(next);
  }

  void emitEvent(InventoryAvailabilityEvent event) {
    _eventsController.add(event);
  }

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async =>
      emitState(ReverbConnectionState.disconnected);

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

class _FakeInventoryRepo implements InventoryRepository {
  int fetchListCalls = 0;
  InventoryProduct product = const InventoryProduct(
    id: 10,
    itemCode: 'KT-HOLD-01',
    name: 'Boneka Hold',
    piecesPerBox: 10,
    sellingPricePiece: '10000.00',
    sellingPriceBox: '95000.00',
    sellableStock: 10,
    reservedStock: 0,
    tempReservedStock: 0,
    availableStock: 10,
    inventoryRevision: 2,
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
    fetchListCalls++;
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
    items: <Customer>[],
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

class _FakeProductsRepo implements ProductsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLiveHoldOrdersRepo implements OrdersRepository {
  @override
  Future<void> deleteDraftOrder({
    required int orderId,
    required bool asAdmin,
  }) => throw UnimplementedError();
  int createDraftCalls = 0;
  final List<int> holdQuantitiesSent = <int>[];
  final List<int> holdVersionsSent = <int>[];
  int heartbeatCalls = 0;
  int reacquireCalls = 0;
  int releaseCalls = 0;
  int? lastReleasedHoldRevision;
  int version = 1;
  int holdRevision = 1;

  Future<HoldLineResult> Function(int qty, int ver)? onPutHoldLine;
  Future<HoldHeartbeatResult> Function()? onHeartbeat;

  Order _makeOrder(int qty) => Order(
    id: 1,
    orderNumber: 'ORD-HOLD-001',
    status: OrderStatus.draft,
    version: version,
    holdRevision: holdRevision,
    customerId: null,
    customerType: null,
    customerNameSnapshot: null,
    notes: null,
    totalAmount: '${qty * 10000}.00',
    owner: const OrderUserSummary(id: 2, name: 'Sales A', username: 'sales_a'),
    updatedBy: null,
    cancelledBy: null,
    lastRevisionReason: null,
    cancellationReason: null,
    confirmedAt: null,
    cancelledAt: null,
    createdAt: DateTime(2026, 12, 14, 15, 0),
    updatedAt: DateTime(2026, 12, 14, 15, 0),
    items: qty == 0
        ? const <OrderItem>[]
        : <OrderItem>[
            OrderItem(
              id: 1,
              productId: 10,
              itemCode: 'KT-HOLD-01',
              productName: 'Boneka Hold',
              inputQuantity: qty,
              inputUnit: StockInputUnit.pcs,
              snapshotPiecesPerBox: 10,
              totalPieces: qty,
              unitPriceSnapshot: '10000.00',
              lineTotal: '${qty * 10000}.00',
            ),
          ],
  );

  @override
  Future<OrderMutationResult> createDraft({
    required String idempotencyKey,
    int? customerId,
    String? customerName,
    String? notes,
    List<OrderItemInput> items = const <OrderItemInput>[],
  }) async {
    createDraftCalls++;
    return OrderMutationResult(order: _makeOrder(0), idempotentReplay: false);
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
    this.version++;
    return OrderMutationResult(
      order: _makeOrder(items.isEmpty ? 0 : items.first.inputQuantity),
      idempotentReplay: false,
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
    holdQuantitiesSent.add(inputQuantity);
    holdVersionsSent.add(version);
    if (onPutHoldLine != null) {
      return onPutHoldLine!(inputQuantity, version);
    }
    this.version++;
    holdRevision++;
    final order = _makeOrder(inputQuantity);
    return HoldLineResult(
      order: order,
      hold: inputQuantity == 0
          ? null
          : StockHold(
              id: 5,
              productId: productId,
              heldPieces: inputQuantity,
              status: 'active',
              holdRevision: holdRevision,
              expiresAt: DateTime.now().add(const Duration(seconds: 180)),
            ),
      maxAvailablePieces: 10,
      serverTime: DateTime.now(),
      idempotentReplay: false,
    );
  }

  @override
  Future<HoldHeartbeatResult> sendHoldHeartbeat(int orderId) async {
    heartbeatCalls++;
    if (onHeartbeat != null) return onHeartbeat!();
    return HoldHeartbeatResult(
      orderId: orderId,
      activeHoldsCount: 1,
      expiresAt: DateTime.now().add(const Duration(seconds: 180)),
      serverTime: DateTime.now(),
    );
  }

  @override
  Future<OrderMutationResult> reacquireHolds({
    required int orderId,
    required String idempotencyKey,
    required int version,
  }) async {
    reacquireCalls++;
    this.version++;
    holdRevision++;
    return OrderMutationResult(
      order: _makeOrder(holdQuantitiesSent.last),
      idempotentReplay: false,
    );
  }

  @override
  Future<void> releaseHolds({
    required int orderId,
    required int holdRevision,
  }) async {
    releaseCalls++;
    lastReleasedHoldRevision = holdRevision;
  }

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

  List<ProductBookingEntry> bookings = const <ProductBookingEntry>[];

  @override
  Future<ProductBookingsSummary> fetchProductBookings(int productId) async =>
      ProductBookingsSummary(
        productId: 10,
        itemCode: 'KT-HOLD-01',
        productName: 'Boneka Hold',
        sellableStock: 10,
        reservedStock: 0,
        availableStock: 10,
        bookings: bookings,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _salesA = UserAccount(
  id: 2,
  name: 'Sales A',
  username: 'sales_a',
  role: UserRole.sales,
  isActive: true,
);

void main() {
  group('Reverb AppConfig', () {
    test(
      'builds public WebSocket URI without secrets and returns null if key missing',
      () {
        final noReverb = AppConfig.fromRaw('http://localhost:8000/api/v1');
        expect(noReverb.hasReverbConfig, isFalse);
        expect(noReverb.reverbWebSocketUri, isNull);

        final localWs = AppConfig.fromRaw(
          'http://localhost:8000/api/v1',
          reverbAppKey: 'kelvin-public-key',
        );
        expect(localWs.hasReverbConfig, isTrue);
        expect(
          localWs.reverbWebSocketUri.toString(),
          contains('ws://localhost:8080/app/kelvin-public-key'),
        );

        final prodWss = AppConfig.fromRaw(
          'https://api.kelvintoys.id/api/v1',
          reverbAppKey: 'kelvin-public-key',
        );
        expect(
          prodWss.reverbWebSocketUri.toString(),
          contains('wss://api.kelvintoys.id:443/app/kelvin-public-key'),
        );
      },
    );
  });

  group('Auto Temporary Hold & Heartbeat', () {
    testWidgets(
      'Debounces 500ms, creates draft once, 6->3 reduces hold, rejected increase keeps accepted hold, heartbeat expiration & reacquire, and release on save draft',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final ordersRepo = _FakeLiveHoldOrdersRepo();
        final reverb = _FakeReverbClient();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              splashDurationProvider.overrideWithValue(Duration.zero),
              appConfigProvider.overrideWithValue(
                AppConfig.fromRaw('http://localhost:8000/api/v1'),
              ),
              authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_salesA)),
              ordersRepositoryProvider.overrideWithValue(ordersRepo),
              inventoryRepositoryProvider.overrideWithValue(
                _FakeInventoryRepo(),
              ),
              customersRepositoryProvider.overrideWithValue(
                _FakeCustomersRepo(),
              ),
              productsRepositoryProvider.overrideWithValue(_FakeProductsRepo()),
              reverbClientProvider.overrideWithValue(reverb),
              holdDebounceDurationProvider.overrideWithValue(
                const Duration(milliseconds: 500),
              ),
              holdHeartbeatIntervalProvider.overrideWithValue(
                const Duration(milliseconds: 400),
              ),
              orderPollingIntervalProvider.overrideWithValue(Duration.zero),
            ],
            child: const KelvinToysApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Buat Pesanan'));
        await tester.pumpAndSettle();

        // Add product (schedules 500ms debounce, initial qty 1)
        await tester.tap(find.text('Tambah Barang'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('KT-HOLD-01 — Boneka Hold'));
        await tester.pumpAndSettle();

        // Type '6' immediately before 500ms elapses -> coalesced, draft NOT created yet
        await tester.enterText(find.widgetWithText(TextFormField, 'Qty'), '6');
        await tester.pump(const Duration(milliseconds: 200));
        expect(ordersRepo.createDraftCalls, 0);
        expect(ordersRepo.holdQuantitiesSent, isEmpty);

        // After 500ms debounce -> draft created ONCE, hold requested for 6
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        expect(ordersRepo.createDraftCalls, 1);
        expect(ordersRepo.holdQuantitiesSent, <int>[6]);
        expect(find.text('Ditahan sementara'), findsOneWidget);
        expect(find.textContaining('Hold draft ini: 6 pcs'), findsOneWidget);
        expect(
          find.textContaining('Tersedia untuk tambahan: 4 pcs'),
          findsOneWidget,
        );

        // Reduce 6 -> 3 sends absolute qty 3
        await tester.enterText(find.widgetWithText(TextFormField, 'Qty'), '3');
        await tester.pump(const Duration(milliseconds: 550));
        await tester.pump();
        expect(ordersRepo.createDraftCalls, 1);
        expect(ordersRepo.holdQuantitiesSent, <int>[6, 3]);
        expect(find.textContaining('Hold draft ini: 3 pcs'), findsOneWidget);

        // Increase to 15 -> rejected 422 (another sales holds 4 pcs so maxAvailablePieces = 6), keeps accepted hold of 3 pcs
        ordersRepo.bookings = const <ProductBookingEntry>[
          ProductBookingEntry(salesName: 'Sales B', reservedPieces: 4),
        ];
        ordersRepo.onPutHoldLine = (qty, ver) async {
          throw InsufficientAvailableStockFailure(
            message: 'Stok hanya tersisa 6 pcs.',
            maxAvailablePieces: 6,
            acceptedOrderJson: <String, dynamic>{
              'id': 1,
              'order_number': 'ORD-HOLD-001',
              'status': 'draft',
              'version': ordersRepo.version,
              'hold_revision': ordersRepo.holdRevision,
              'total_amount': '30000.00',
              'items': const <dynamic>[],
            },
            acceptedHoldJson: <String, dynamic>{
              'id': 5,
              'product_id': 10,
              'held_pieces': 3,
              'status': 'active',
              'hold_revision': ordersRepo.holdRevision,
            },
          );
        };
        await tester.enterText(find.widgetWithText(TextFormField, 'Qty'), '15');
        await tester.pump(const Duration(milliseconds: 550));
        await tester.pump();
        expect(find.text('Gagal menahan stok'), findsOneWidget);
        expect(find.textContaining('Hold/booking lain: 4 pcs'), findsOneWidget);
        expect(
          find.textContaining('Tersedia untuk tambahan: 3 pcs'),
          findsOneWidget,
        );
        expect(
          find.text(
            'stok tidak mencukupi karena ditahan Sales B sebanyak: 4 pcs',
          ),
          findsOneWidget,
        );

        // Restore valid hold of 3, then simulate heartbeat 409 HOLD_EXPIRED
        ordersRepo.onPutHoldLine = null;
        await tester.enterText(find.widgetWithText(TextFormField, 'Qty'), '3');
        await tester.pump(const Duration(milliseconds: 550));
        await tester.pump();
        expect(find.text('Ditahan sementara'), findsOneWidget);

        ordersRepo.onHeartbeat = () async {
          throw const HoldExpiredFailure(
            message: 'Hold kedaluwarsa.',
            expiredProductIds: <int>[10],
          );
        };
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pump();
        expect(ordersRepo.heartbeatCalls, greaterThanOrEqualTo(1));
        expect(find.text('Hold kedaluwarsa'), findsOneWidget);
        // No separate reacquire button: the banner directs Sales to the
        // single Cek Ketersediaan button in Daftar Barang.
        expect(find.text('Ambil Ulang Hold'), findsNothing);
        expect(
          find.textContaining('Tekan Cek Ketersediaan di Daftar Barang'),
          findsOneWidget,
        );
        expect(find.text('Cek Ketersediaan'), findsOneWidget);

        // Cek Ketersediaan reacquires the expired hold without a qty edit
        await tester.ensureVisible(find.text('Cek Ketersediaan'));
        await tester.tap(find.text('Cek Ketersediaan'));
        await tester.pump();
        await tester.pump();
        expect(ordersRepo.reacquireCalls, 1);
        expect(find.text('Ditahan sementara'), findsOneWidget);
        expect(find.text('Hold kedaluwarsa'), findsNothing);

        // Save Draft releases hold with current holdRevision without deleting draft
        await tester.ensureVisible(find.text('Simpan Draft'));
        await tester.tap(find.text('Simpan Draft'));
        await tester.pumpAndSettle();
        expect(ordersRepo.releaseCalls, 1);
        expect(ordersRepo.lastReleasedHoldRevision, ordersRepo.holdRevision);
      },
    );

    testWidgets(
      'Cek Ketersediaan button requests hold for entered qty without changing qty again',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final ordersRepo = _FakeLiveHoldOrdersRepo();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              splashDurationProvider.overrideWithValue(Duration.zero),
              appConfigProvider.overrideWithValue(
                AppConfig.fromRaw('http://localhost:8000/api/v1'),
              ),
              authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_salesA)),
              ordersRepositoryProvider.overrideWithValue(ordersRepo),
              inventoryRepositoryProvider.overrideWithValue(
                _FakeInventoryRepo(),
              ),
              customersRepositoryProvider.overrideWithValue(
                _FakeCustomersRepo(),
              ),
              productsRepositoryProvider.overrideWithValue(_FakeProductsRepo()),
              reverbClientProvider.overrideWithValue(_FakeReverbClient()),
              holdDebounceDurationProvider.overrideWithValue(
                const Duration(milliseconds: 500),
              ),
              holdHeartbeatIntervalProvider.overrideWithValue(Duration.zero),
              orderPollingIntervalProvider.overrideWithValue(Duration.zero),
            ],
            child: const KelvinToysApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Buat Pesanan'));
        await tester.pumpAndSettle();
        expect(find.text('Cek Ketersediaan'), findsOneWidget);

        await tester.tap(find.text('Tambah Barang'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('KT-HOLD-01 — Boneka Hold'));
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextFormField, 'Qty'), '8');

        // Click before the qty debounce fires. The explicit check must send
        // the already-entered qty once, with no further qty edit.
        await tester.tap(find.text('Cek Ketersediaan'));
        await tester.pump();
        await tester.pump();

        expect(ordersRepo.holdQuantitiesSent, <int>[8]);
        expect(find.text('Ditahan sementara'), findsOneWidget);
        expect(find.textContaining('Hold draft ini: 8 pcs'), findsOneWidget);
        expect(find.text('Belum ditahan'), findsNothing);
      },
    );
  });

  group('Realtime Reverb & Fallback Polling', () {
    testWidgets(
      'Ignores stale inventory_revision, refreshes on newer revision, and suppresses fallback polling when connected',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final invRepo = _FakeInventoryRepo();
        final reverb = _FakeReverbClient()
          ..emitState(ReverbConnectionState.connected);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              splashDurationProvider.overrideWithValue(Duration.zero),
              appConfigProvider.overrideWithValue(
                AppConfig.fromRaw('http://localhost:8000/api/v1'),
              ),
              authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_salesA)),
              inventoryRepositoryProvider.overrideWithValue(invRepo),
              ordersRepositoryProvider.overrideWithValue(
                _FakeLiveHoldOrdersRepo(),
              ),
              reverbClientProvider.overrideWithValue(reverb),
              orderPollingIntervalProvider.overrideWithValue(
                const Duration(milliseconds: 200),
              ),
            ],
            child: const KelvinToysApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Barang & Stok'));
        await tester.pumpAndSettle();
        final callsAfterLoad = invRepo.fetchListCalls;

        // While connected, fallback polling interval passes without polling
        await tester.pump(const Duration(milliseconds: 300));
        expect(invRepo.fetchListCalls, callsAfterLoad);

        // Stale event (revision 2 <= local 2) is ignored
        reverb.emitEvent(
          const InventoryAvailabilityEvent(
            productId: 10,
            inventoryRevision: 2,
            reason: 'hold_updated',
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(invRepo.fetchListCalls, callsAfterLoad);

        // Newer event (revision 3 > local 2) triggers coalesced refresh
        reverb.emitEvent(
          const InventoryAvailabilityEvent(
            productId: 10,
            inventoryRevision: 3,
            reason: 'hold_updated',
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        expect(invRepo.fetchListCalls, callsAfterLoad + 1);

        // Disconnect -> fallback polling resumes
        reverb.emitState(ReverbConnectionState.disconnected);
        await tester.pump(const Duration(milliseconds: 250));
        expect(invRepo.fetchListCalls, greaterThan(callsAfterLoad + 1));
      },
    );

    testWidgets(
      'KelvinToysApp eagerly initializes reverbClientProvider and connects on post-login home route after session restore',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final openedUris = <Uri>[];
        final incoming = StreamController<dynamic>.broadcast();
        final outgoing = StreamController<dynamic>.broadcast();
        final readyCompleter = Completer<void>()..complete();
        final config = AppConfig.fromRaw(
          'http://localhost:8000/api/v1',
          reverbAppKey: '59a154c157d767bf89bb',
          reverbHost: '127.0.0.1',
          reverbPort: '8081',
          reverbScheme: 'ws',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              splashDurationProvider.overrideWithValue(Duration.zero),
              appConfigProvider.overrideWithValue(config),
              // /realtime-config tidak tersedia: connect fallback ke key
              // tertanam tanpa menunggu jaringan sungguhan.
              apiClientProvider.overrideWithValue(
                _NoRealtimeConfigApiClient(config),
              ),
              authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_salesA)),
              webSocketChannelFactoryProvider.overrideWithValue((uri) {
                openedUris.add(uri);
                return _FakeWebSocketChannel(
                  stream: incoming.stream,
                  sink: _FakeWebSocketSink(outgoing.sink),
                  ready: readyCompleter.future,
                );
              }),
            ],
            child: const KelvinToysApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Still on SalesHomePage (did not navigate to /products or /orders/new).
        expect(find.text('Kelvin Toys — Sales'), findsOneWidget);
        expect(openedUris, hasLength(1));
        expect(
          openedUris.single.toString(),
          'ws://127.0.0.1:8081/app/59a154c157d767bf89bb'
          '?protocol=7&client=js&version=8.4.0&flash=false',
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        unawaited(incoming.close());
        unawaited(outgoing.close());
      },
    );

    test(
      'WebSocketReverbClient records lastError on connection failure and clears it on connection_established',
      () async {
        final incoming = StreamController<dynamic>.broadcast();
        final outgoing = StreamController<dynamic>.broadcast();
        final readyCompleter = Completer<void>();
        addTearDown(() async {
          await incoming.close();
          await outgoing.close();
        });

        final config = AppConfig.fromRaw(
          'http://localhost:8000/api/v1',
          reverbAppKey: '59a154c157d767bf89bb',
          reverbHost: '127.0.0.1',
          reverbPort: '8081',
          reverbScheme: 'ws',
        );
        final apiClient = _NoRealtimeConfigApiClient(config);
        var attempt = 0;

        final client = WebSocketReverbClient(
          config: config,
          apiClient: apiClient,
          channelFactory: (_) {
            attempt++;
            if (attempt == 1) {
              return _FakeWebSocketChannel(
                stream: incoming.stream,
                sink: _FakeWebSocketSink(outgoing.sink),
                ready: readyCompleter.future,
              );
            }
            return _FakeWebSocketChannel(
              stream: incoming.stream,
              sink: _FakeWebSocketSink(outgoing.sink),
              ready: Future<void>.value(),
            );
          },
        );
        addTearDown(client.dispose);

        await client.connect();
        final failure = WebSocketChannelException(
          'WebSocket connection failed.',
        );
        readyCompleter.completeError(failure);
        await Future<void>.delayed(Duration.zero);

        expect(client.currentState, ReverbConnectionState.error);
        expect(client.lastError, contains('WebSocket connection failed.'));

        await client.disconnect();
        expect(client.lastError, isNull);
        expect(client.currentState, ReverbConnectionState.disconnected);

        await client.connect();
        incoming.add(
          '{"event":"pusher:connection_established","data":"{\\"socket_id\\":\\"123.456\\"}"}',
        );
        await Future<void>.delayed(Duration.zero);

        expect(client.currentState, ReverbConnectionState.connected);
        expect(client.lastError, isNull);
      },
    );
  });
}

/// ApiClient yang selalu gagal mengambil /realtime-config, sehingga
/// WebSocketReverbClient fallback ke key tertanam.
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
