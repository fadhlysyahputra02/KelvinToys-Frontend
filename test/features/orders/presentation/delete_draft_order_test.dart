import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/theme/app_theme.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/core/widgets/app_snackbar.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';
import 'package:kelvin_toys/features/orders/data/orders_repository.dart';
import 'package:kelvin_toys/features/orders/domain/order.dart';
import 'package:kelvin_toys/features/orders/presentation/order_detail_page.dart';
import 'package:kelvin_toys/features/orders/presentation/orders_controller.dart';
import 'package:kelvin_toys/features/orders/presentation/orders_page.dart';
import 'package:kelvin_toys/features/orders/presentation/widgets/delete_draft_order_dialog.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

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

Order _order({
  required int id,
  required OrderStatus status,
  int ownerId = 2,
  String ownerName = 'Sales Satu',
}) {
  return Order(
    id: id,
    orderNumber: 'ORD-20261229-000$id',
    status: status,
    version: 1,
    customerId: 1,
    customerType: OrderCustomerType.master,
    customerNameSnapshot: 'Toko Bintang',
    notes: null,
    totalAmount: '60000.00',
    owner: OrderUserSummary(
      id: ownerId,
      name: ownerName,
      username: 'sales$ownerId',
    ),
    updatedBy: null,
    cancelledBy: null,
    lastRevisionReason: null,
    cancellationReason: null,
    confirmedAt: status == OrderStatus.draft ? null : DateTime(2026, 12, 29),
    cancelledAt: null,
    createdAt: DateTime(2026, 12, 29, 9),
    updatedAt: DateTime(2026, 12, 29, 9),
    items: const <OrderItem>[
      OrderItem(
        id: 1,
        productId: 10,
        itemCode: 'KT-001',
        productName: 'Mainan Contoh',
        inputQuantity: 4,
        inputUnit: StockInputUnit.pcs,
        snapshotPiecesPerBox: 12,
        totalPieces: 4,
        unitPriceSnapshot: '15000.00',
        lineTotal: '60000.00',
      ),
    ],
  );
}

class _FakeAuthRepo implements AuthRepository {
  _FakeAuthRepo(this.user);

  final UserAccount user;

  @override
  Future<UserAccount?> restoreSession() async => user;

  @override
  Future<UserAccount> fetchMe() async => user;

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> logout() async {}
}

class _FakeOrdersRepo implements OrdersRepository {
  _FakeOrdersRepo(this.orders);

  final List<Order> orders;
  int deleteCalls = 0;
  bool? lastDeleteAsAdmin;
  int? lastDeletedOrderId;
  ApiFailure? deleteFailure;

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
    final filtered = orders
        .where((o) => status == null || o.status == status)
        .toList();
    return OrderPageResult(
      items: filtered,
      pagination: PaginationMeta(
        currentPage: page,
        perPage: perPage,
        total: filtered.length,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<Order> fetchOrderDetail(int id) async =>
      orders.firstWhere((o) => o.id == id);

  @override
  Future<void> deleteDraftOrder({
    required int orderId,
    required bool asAdmin,
  }) async {
    deleteCalls++;
    lastDeletedOrderId = orderId;
    lastDeleteAsAdmin = asAdmin;
    final failure = deleteFailure;
    if (failure != null) throw failure;
    orders.removeWhere((o) => o.id == orderId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Seperti router aplikasi asli: halaman pesanan baru dibangun setelah
/// sesi pulih, bukan saat auth masih initializing.
class _AuthGate extends ConsumerWidget {
  const _AuthGate({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (auth is! AuthAuthenticated) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return child;
  }
}

Widget _buildApp({
  required UserAccount user,
  required _FakeOrdersRepo ordersRepo,
  required String initialLocation,
}) {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/sales/pesanan',
        builder: (context, state) => const _AuthGate(child: OrdersPage()),
      ),
      GoRoute(
        path: '/sales/pesanan/:id',
        builder: (context, state) => _AuthGate(
          child: OrderDetailPage(
            orderId: int.parse(state.pathParameters['id']!),
          ),
        ),
      ),
      GoRoute(
        path: '/admin/pesanan',
        builder: (context, state) => const _AuthGate(child: OrdersPage()),
      ),
      GoRoute(
        path: '/admin/pesanan/:id',
        builder: (context, state) => _AuthGate(
          child: OrderDetailPage(
            orderId: int.parse(state.pathParameters['id']!),
          ),
        ),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      appConfigProvider.overrideWithValue(
        AppConfig.fromRaw('http://localhost:8000/api/v1'),
      ),
      authRepositoryProvider.overrideWithValue(_FakeAuthRepo(user)),
      ordersRepositoryProvider.overrideWithValue(ordersRepo),
      orderPollingIntervalProvider.overrideWithValue(Duration.zero),
    ],
    child: MaterialApp.router(
      theme: AppTheme.light(),
      scaffoldMessengerKey: rootScaffoldMessengerKey,
      routerConfig: router,
    ),
  );
}

Future<void> _pumpApp(
  WidgetTester tester, {
  required UserAccount user,
  required _FakeOrdersRepo ordersRepo,
  required String initialLocation,
  Size size = const Size(1000, 1400),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  AppSnackBar.resetDeduplicationForTest();
  await tester.pumpWidget(
    _buildApp(
      user: user,
      ordersRepo: ordersRepo,
      initialLocation: initialLocation,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('canDeleteDraftOrder', () {
    test('hanya draft untuk sales pemilik dan admin utama', () {
      final draft = _order(id: 1, status: OrderStatus.draft);
      expect(canDeleteDraftOrder(order: draft, user: _salesUser), isTrue);
      expect(canDeleteDraftOrder(order: draft, user: _adminUser), isTrue);

      const otherSales = UserAccount(
        id: 3,
        name: 'Sales Dua',
        username: 'sales2',
        role: UserRole.sales,
        isActive: true,
      );
      expect(canDeleteDraftOrder(order: draft, user: otherSales), isFalse);

      const warehouseAdmin = UserAccount(
        id: 4,
        name: 'Admin Gudang',
        username: 'gudang1',
        role: UserRole.warehouseAdmin,
        isActive: true,
      );
      expect(canDeleteDraftOrder(order: draft, user: warehouseAdmin), isFalse);

      for (final status in <OrderStatus>[
        OrderStatus.confirmed,
        OrderStatus.finalized,
        OrderStatus.cancelled,
      ]) {
        final order = _order(id: 2, status: status);
        expect(canDeleteDraftOrder(order: order, user: _salesUser), isFalse);
        expect(canDeleteDraftOrder(order: order, user: _adminUser), isFalse);
      }
    });
  });

  group('Hapus draft dari daftar pesanan', () {
    testWidgets('tombol hanya pada draft; Batal tidak menghapus', (
      tester,
    ) async {
      final ordersRepo = _FakeOrdersRepo(<Order>[
        _order(id: 1, status: OrderStatus.draft),
        _order(id: 2, status: OrderStatus.confirmed),
        _order(id: 3, status: OrderStatus.finalized),
      ]);
      await _pumpApp(
        tester,
        user: _salesUser,
        ordersRepo: ordersRepo,
        initialLocation: '/sales/pesanan',
      );

      expect(find.text('Hapus Draft'), findsOneWidget);

      await tester.tap(find.text('Hapus Draft'));
      await tester.pumpAndSettle();

      expect(find.text('Hapus Draft Pesanan?'), findsOneWidget);
      expect(find.text('Nomor draft: ORD-20261229-0001'), findsOneWidget);
      expect(find.text('Pelanggan: Toko Bintang'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Total: Rp 60.000'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('hold stoknya dilepas'), findsOneWidget);
      expect(find.textContaining('tidak bisa dibatalkan'), findsOneWidget);

      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();

      expect(ordersRepo.deleteCalls, 0);
      expect(find.text('ORD-20261229-0001'), findsOneWidget);
      expect(find.text('Hapus Draft'), findsOneWidget);
    });

    testWidgets('sukses: draft hilang dari daftar + snackbar', (tester) async {
      final ordersRepo = _FakeOrdersRepo(<Order>[
        _order(id: 1, status: OrderStatus.draft),
        _order(id: 2, status: OrderStatus.confirmed),
      ]);
      await _pumpApp(
        tester,
        user: _salesUser,
        ordersRepo: ordersRepo,
        initialLocation: '/sales/pesanan',
      );

      await tester.tap(find.text('Hapus Draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Hapus Draft'));
      await tester.pumpAndSettle();

      expect(ordersRepo.deleteCalls, 1);
      expect(ordersRepo.lastDeletedOrderId, 1);
      expect(ordersRepo.lastDeleteAsAdmin, isFalse);
      expect(find.text('ORD-20261229-0001'), findsNothing);
      expect(find.text('ORD-20261229-0002'), findsOneWidget);
      expect(
        find.text('Draft ORD-20261229-0001 berhasil dihapus.'),
        findsOneWidget,
      );
    });

    testWidgets('error backend: pesan tampil dan draft tetap ada', (
      tester,
    ) async {
      final ordersRepo =
          _FakeOrdersRepo(<Order>[_order(id: 1, status: OrderStatus.draft)])
            ..deleteFailure = const ForbiddenFailure(
              message: 'Draft ini bukan milik Anda.',
            );
      await _pumpApp(
        tester,
        user: _salesUser,
        ordersRepo: ordersRepo,
        initialLocation: '/sales/pesanan',
      );

      await tester.tap(find.text('Hapus Draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Hapus Draft'));
      await tester.pumpAndSettle();

      expect(ordersRepo.deleteCalls, 1);
      expect(find.text('ORD-20261229-0001'), findsOneWidget);
      expect(find.text('Hapus Draft'), findsOneWidget);
      expect(
        find.textContaining('gagal dihapus: Draft ini bukan milik Anda.'),
        findsOneWidget,
      );
    });

    testWidgets('admin utama menghapus draft sales lewat jalur admin', (
      tester,
    ) async {
      final ordersRepo = _FakeOrdersRepo(<Order>[
        _order(
          id: 1,
          status: OrderStatus.draft,
          ownerId: 9,
          ownerName: 'Sales Sembilan',
        ),
        _order(id: 2, status: OrderStatus.confirmed),
      ]);
      await _pumpApp(
        tester,
        user: _adminUser,
        ordersRepo: ordersRepo,
        initialLocation: '/admin/pesanan',
      );

      expect(find.text('Hapus Draft'), findsOneWidget);
      await tester.tap(find.text('Hapus Draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Hapus Draft'));
      await tester.pumpAndSettle();

      expect(ordersRepo.deleteCalls, 1);
      expect(ordersRepo.lastDeleteAsAdmin, isTrue);
      expect(find.text('ORD-20261229-0001'), findsNothing);
    });

    testWidgets('sales bukan pemilik tidak melihat tombol hapus', (
      tester,
    ) async {
      final ordersRepo = _FakeOrdersRepo(<Order>[
        _order(
          id: 1,
          status: OrderStatus.draft,
          ownerId: 9,
          ownerName: 'Sales Sembilan',
        ),
      ]);
      await _pumpApp(
        tester,
        user: _salesUser,
        ordersRepo: ordersRepo,
        initialLocation: '/sales/pesanan',
        size: const Size(390, 844),
      );

      expect(find.text('ORD-20261229-0001'), findsOneWidget);
      expect(find.text('Hapus Draft'), findsNothing);
    });
  });

  group('Hapus draft dari detail pesanan', () {
    testWidgets(
      'Batal tetap di detail; sukses kembali ke daftar dan draft hilang',
      (tester) async {
        final ordersRepo = _FakeOrdersRepo(<Order>[
          _order(id: 1, status: OrderStatus.draft),
          _order(id: 2, status: OrderStatus.confirmed),
        ]);
        await _pumpApp(
          tester,
          user: _salesUser,
          ordersRepo: ordersRepo,
          initialLocation: '/sales/pesanan',
          size: const Size(390, 844),
        );

        await tester.tap(find.text('ORD-20261229-0001'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Draft'), findsOneWidget);
        await tester.ensureVisible(find.text('Hapus Draft'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Hapus Draft'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();
        expect(ordersRepo.deleteCalls, 0);
        expect(find.text('Edit Draft'), findsOneWidget);

        await tester.ensureVisible(find.text('Hapus Draft'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hapus Draft'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Hapus Draft'));
        await tester.pumpAndSettle();

        expect(ordersRepo.deleteCalls, 1);
        expect(ordersRepo.lastDeleteAsAdmin, isFalse);
        // Kembali ke daftar: draft hilang, pesanan lain tetap, snackbar tampil.
        expect(find.text('Pesanan Saya'), findsOneWidget);
        expect(find.text('ORD-20261229-0001'), findsNothing);
        expect(find.text('ORD-20261229-0002'), findsOneWidget);
        expect(
          find.text('Draft ORD-20261229-0001 berhasil dihapus.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('error backend: tetap di detail dan error tampil', (
      tester,
    ) async {
      final ordersRepo =
          _FakeOrdersRepo(<Order>[_order(id: 1, status: OrderStatus.draft)])
            ..deleteFailure = const ValidationFailure(
              message: 'Draft sudah dikonfirmasi dan tidak bisa dihapus.',
            );
      await _pumpApp(
        tester,
        user: _adminUser,
        ordersRepo: ordersRepo,
        initialLocation: '/admin/pesanan/1',
      );

      await tester.ensureVisible(find.text('Hapus Draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus Draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Hapus Draft'));
      await tester.pumpAndSettle();

      expect(ordersRepo.deleteCalls, 1);
      expect(ordersRepo.lastDeleteAsAdmin, isTrue);
      expect(find.text('Edit Draft'), findsOneWidget);
      expect(
        find.textContaining(
          'gagal dihapus: Draft sudah dikonfirmasi dan tidak bisa dihapus.',
        ),
        findsWidgets,
      );
      // Tombol aktif lagi untuk mencoba ulang.
      await tester.scrollUntilVisible(find.text('Hapus Draft'), 200);
      await tester.pumpAndSettle();
      final button = tester.widget<OutlinedButton>(
        find.ancestor(
          of: find.text('Hapus Draft'),
          matching: find.byWidgetPredicate((w) => w is OutlinedButton),
        ),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('detail terkonfirmasi/final tidak ada tombol hapus', (
      tester,
    ) async {
      for (final status in <OrderStatus>[
        OrderStatus.confirmed,
        OrderStatus.finalized,
      ]) {
        final ordersRepo = _FakeOrdersRepo(<Order>[
          _order(id: 1, status: status),
        ]);
        await _pumpApp(
          tester,
          user: _adminUser,
          ordersRepo: ordersRepo,
          initialLocation: '/admin/pesanan/1',
        );
        expect(find.text('Hapus Draft'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    });
  });
}
