import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kelvin_toys/app/routes.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/products/data/products_repository.dart';
import 'package:kelvin_toys/features/products/domain/product.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_locations_repository.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_transfer_orders_repository.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_transfer_order.dart';
import 'package:kelvin_toys/features/stock_locations/presentation/stock_transfer_orders_page.dart';

void main() {
  test('parsing transfer supplier multi-item + selisih', () {
    final order = StockTransferOrder.tryFromJson({
      'id': 7,
      'type': 'supplier_inbound',
      'status': 'completed',
      'status_label': 'Selesai',
      'from_location_label': 'Supplier',
      'to_location_label': 'Gudang CC-02',
      'created_by': {'name': 'Admin Utama'},
      'received_by': {'name': 'Handoyo'},
      'created_at': '2026-12-30T01:00:00Z',
      'received_at': '2026-12-30T02:00:00Z',
      'narrative': 'Handoyo menerima kiriman supplier.',
      'items': [
        {
          'id': 1,
          'product_id': 10,
          'product_code': 'KT-001',
          'product_name': 'Boneka',
          'planned_pieces': 24,
          'received_pieces': 22,
          'discrepancy_note': 'Kurang 2 pcs',
        },
        {
          'id': 2,
          'product_id': 11,
          'product_code': 'KT-002',
          'product_name': 'Mobil',
          'planned_pieces': 12,
          'received_pieces': 12,
        },
      ],
    })!;
    expect(order.isSupplierInbound, isTrue);
    expect(order.items, hasLength(2));
    expect(order.items.first.receiptDifference, -2);
    expect(order.receivedByName, 'Handoyo');
  });

  test('route riwayat transfer terpisah admin dan gudang', () {
    expect(AppRoutes.adminStockTransfer, '/admin/riwayat-transfer');
    expect(AppRoutes.warehouseTransferRequests, '/gudang/riwayat-transfer');
    expect(
      AppRoutes.mapLegacyPath('/admin/persetujuan-perpindahan'),
      AppRoutes.adminStockTransfer,
    );
    expect(
      AppRoutes.adminStockTransferCreateSupplier,
      '/admin/riwayat-transfer/kirim-ke-gudang-luar',
    );
    expect(
      AppRoutes.adminStockTransferCreateMutation,
      '/admin/riwayat-transfer/mutasi-ke-store',
    );
    expect(
      AppRoutes.adminStockTransferHistory,
      '/admin/riwayat-transfer/semua-riwayat',
    );
    expect(
      AppRoutes.warehouseStockTransferHistory,
      '/gudang/riwayat-transfer/semua-riwayat',
    );
  });

  testWidgets('admin gudang melihat checklist penerimaan supplier', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeAuthController(_warehouseUser),
          ),
          stockTransferOrdersRepositoryProvider.overrideWithValue(
            _FakeRepo(_supplierAwaitingReceipt),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: StockTransferOrdersPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Transfer Stok'), findsOneWidget);
    expect(find.text('Lihat Semua Riwayat'), findsOneWidget);
    expect(find.textContaining('Penerimaan Supplier #7'), findsOneWidget);
    expect(find.text('Checklist Penerimaan'), findsOneWidget);
    expect(find.text('Kiriman Supplier'), findsNothing);
    expect(find.text('Kirim ke Gudang Luar'), findsNothing);
  });
  testWidgets('kartu mutasi selesai ringkas tanpa narasi berulang', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeAuthController(_adminUser),
          ),
          stockTransferOrdersRepositoryProvider.overrideWithValue(
            _FakeRepo(_completedMutation),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: StockTransferOrdersPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mutasi ke Store #2'), findsOneWidget);
    expect(find.text('Selesai'), findsOneWidget);
    expect(find.text('30 Des 2026 • 09.21 WIB'), findsOneWidget);
    expect(find.text('Gudang CC-02 → Store'), findsOneWidget);
    expect(find.text('4 item • 308 pcs diterima'), findsOneWidget);
    expect(find.text('• Boneka Beruang ×13'), findsOneWidget);
    expect(find.text('• Balok Susun Warna ×20'), findsOneWidget);
    expect(find.text('• Bola Karet Warna ×250'), findsOneWidget);
    expect(find.text('• Dinosaurus Karet ×25'), findsOneWidget);
    expect(
      find.text('Dibuat Fadhly • Diserahkan Handoyo • Diterima Fadhly'),
      findsOneWidget,
    );
    expect(find.textContaining('direncanakan'), findsNothing);
    expect(find.textContaining('Stock Gudang'), findsNothing);
    expect(find.textContaining('Gudang Luar CC'), findsNothing);
  });

  testWidgets('kartu supplier hanya menampilkan selisih bila qty beda', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeAuthController(_warehouseUser),
          ),
          stockTransferOrdersRepositoryProvider.overrideWithValue(
            _FakeRepo(_completedSupplierWithDifference),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: StockTransferOrdersPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Supplier → Gudang CC-02'), findsOneWidget);
    expect(find.text('2 item • 34 pcs diterima'), findsOneWidget);
    expect(
      find.text('• Boneka ×22 — rencana 24, diterima 22 (selisih -2)'),
      findsOneWidget,
    );
    expect(find.text('• Mobil ×12'), findsOneWidget);
  });

  testWidgets('halaman utama hanya 5 riwayat terbaru + tombol halaman form', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FakeRepo(_manyOrders(7));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeAuthController(_adminUser),
          ),
          stockTransferOrdersRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(
          home: Scaffold(body: StockTransferOrdersPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Transfer Stok'), findsOneWidget);
    expect(find.text('Kirim ke Gudang Luar'), findsOneWidget);
    expect(find.text('Mutasi ke Store'), findsWidgets);
    expect(find.text('Lihat Semua Riwayat'), findsOneWidget);
    expect(repo.pageCalls.single.perPage, 5);
    // 7 riwayat di server, hanya 5 terbaru yang tampil.
    for (var id = 7; id >= 3; id--) {
      expect(find.textContaining('#$id'), findsOneWidget);
    }
    expect(find.textContaining('#2'), findsNothing);
    expect(find.textContaining('#1'), findsNothing);
  });

  testWidgets(
    'Kirim ke Gudang Luar membuka halaman form, validasi, multi-item, submit',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _FakeRepo(const []);
      final router = GoRouter(
        initialLocation: AppRoutes.adminStockTransfer,
        routes: [
          GoRoute(
            path: AppRoutes.adminStockTransfer,
            builder: (context, state) =>
                const Scaffold(body: StockTransferOrdersPage()),
          ),
          GoRoute(
            path: AppRoutes.adminStockTransferCreateSupplier,
            builder: (context, state) =>
                const Scaffold(body: StockTransferCreatePage(supplier: true)),
          ),
          GoRoute(
            path: AppRoutes.adminStockTransferCreateMutation,
            builder: (context, state) =>
                const Scaffold(body: StockTransferCreatePage(supplier: false)),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_adminUser),
            ),
            stockTransferOrdersRepositoryProvider.overrideWithValue(repo),
            stockLocationsRepositoryProvider.overrideWithValue(
              _FakeStockLocationsRepository(),
            ),
            productsRepositoryProvider.overrideWithValue(
              _FakeProductsRepository(),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Kirim ke Gudang Luar'));
      await tester.pumpAndSettle();
      // Halaman baru, bukan dialog/modal.
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Kirim ke Gudang Luar'), findsOneWidget);
      expect(find.text('Gudang Tujuan'), findsOneWidget);
      expect(find.text('Item 1'), findsOneWidget);

      // Submit kosong tertahan validasi.
      await tester.ensureVisible(find.text('Buat Transfer'));
      await tester.tap(find.text('Buat Transfer'));
      await tester.pumpAndSettle();
      expect(find.text('Setiap baris wajib memilih barang.'), findsWidgets);
      expect(repo.createdSupplierItems, isNull);

      // Pilih barang item 1 lewat picker search.
      await tester.ensureVisible(find.byType(TextField).first);
      await tester.tap(find.byType(TextField).first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('KT-001 — Boneka'));
      await tester.pumpAndSettle();

      // Tambah item 2, pilih barang lain.
      await tester.ensureVisible(find.text('Tambah Item'));
      await tester.tap(find.text('Tambah Item'));
      await tester.pumpAndSettle();
      expect(find.text('Item 2'), findsOneWidget);
      final searchFields = find.widgetWithText(TextField, 'Barang');
      await tester.ensureVisible(searchFields.last);
      await tester.tap(searchFields.last);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('KT-002 — Mobil'));
      await tester.pumpAndSettle();

      // Isi qty kedua item + catatan, lalu submit.
      final qtyFields = find.widgetWithText(TextField, 'Qty pcs');
      await tester.enterText(qtyFields.first, '10');
      await tester.enterText(qtyFields.last, '5');
      await tester.enterText(
        find.widgetWithText(TextField, 'Catatan (opsional)'),
        'Kurir Budi',
      );
      await tester.ensureVisible(find.text('Buat Transfer'));
      await tester.tap(find.text('Buat Transfer'));
      await tester.pumpAndSettle();

      expect(repo.createdSupplierWarehouseId, 2);
      expect(repo.createdSupplierNote, 'Kurir Budi');
      expect(repo.createdSupplierItems, hasLength(2));
      expect(repo.createdSupplierItems!.first.productId, 1);
      expect(repo.createdSupplierItems!.first.quantityPieces, 10);
      expect(repo.createdSupplierItems!.last.productId, 2);
      expect(repo.createdSupplierItems!.last.quantityPieces, 5);
      // Kembali ke halaman Transfer Stok.
      expect(find.text('Riwayat Terbaru'), findsOneWidget);
    },
  );

  testWidgets('Mutasi ke Store membuka halaman form gudang asal', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeAuthController(_adminUser),
          ),
          stockTransferOrdersRepositoryProvider.overrideWithValue(
            _FakeRepo(const []),
          ),
          stockLocationsRepositoryProvider.overrideWithValue(
            _FakeStockLocationsRepository(),
          ),
          productsRepositoryProvider.overrideWithValue(
            _FakeProductsRepository(),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: StockTransferCreatePage(supplier: false)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Mutasi ke Store'), findsOneWidget);
    expect(find.text('Gudang Asal'), findsOneWidget);
    expect(find.text('Tambah Item'), findsOneWidget);
    expect(find.text('Buat Transfer'), findsOneWidget);
  });

  testWidgets('semua riwayat: pagination 10 per halaman + filter jenis', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FakeRepo(_manyOrders(12));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeAuthController(_adminUser),
          ),
          stockTransferOrdersRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(
          home: Scaffold(body: StockTransferHistoryPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Semua Riwayat'), findsOneWidget);
    expect(repo.pageCalls.last.perPage, 10);
    expect(find.textContaining('#12'), findsOneWidget);
    expect(find.textContaining('#3'), findsOneWidget);
    expect(find.textContaining('#2'), findsNothing);
    expect(find.text('Halaman 1 dari 2 • 12 riwayat'), findsOneWidget);

    await tester.ensureVisible(find.text('Berikutnya'));
    await tester.tap(find.text('Berikutnya'));
    await tester.pumpAndSettle();
    expect(find.textContaining('#2'), findsOneWidget);
    expect(find.textContaining('#1'), findsOneWidget);
    expect(find.text('Halaman 2 dari 2 • 12 riwayat'), findsOneWidget);

    // Filter jenis: hanya mutasi (id genap pada data uji).
    await tester.ensureVisible(
      find.widgetWithText(DropdownButtonFormField<String?>, 'Jenis'),
    );
    await tester.tap(
      find.widgetWithText(DropdownButtonFormField<String?>, 'Jenis'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mutasi ke Store').last);
    await tester.pumpAndSettle();
    expect(repo.pageCalls.last.type, 'warehouse_to_store');
    expect(repo.pageCalls.last.page, 1);
    expect(find.textContaining('Penerimaan Supplier #'), findsNothing);
    expect(find.textContaining('Mutasi ke Store #'), findsWidgets);
  });

  testWidgets(
    'tata letak mobile: refresh kanan judul, tombol aksi bertumpuk '
    'full-width sama rata, riwayat simetris',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_adminUser),
            ),
            stockTransferOrdersRepositoryProvider.overrideWithValue(
              _FakeRepo(const []),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: StockTransferOrdersPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Refresh sejajar kanan judul, bukan sendirian di kiri.
      final titleRect = tester.getRect(find.text('Transfer Stok'));
      final refreshRect = tester.getRect(find.byIcon(Icons.refresh));
      expect(refreshRect.right, closeTo(390 - 12, 1));
      expect(refreshRect.center.dy, greaterThan(titleRect.top));
      expect(refreshRect.top, lessThan(titleRect.bottom + 40));

      // Dua tombol aksi sama lebar/tinggi, bertumpuk full-width.
      final supplier = find.byKey(
        const ValueKey('transfer-action-supplier'),
      );
      final mutation = find.byKey(
        const ValueKey('transfer-action-mutation'),
      );
      final supplierRect = tester.getRect(supplier);
      final mutationRect = tester.getRect(mutation);
      expect(supplierRect.width, mutationRect.width);
      expect(supplierRect.height, mutationRect.height);
      expect(supplierRect.left, mutationRect.left);
      expect(supplierRect.right, mutationRect.right);
      expect(supplierRect.width, closeTo(390 - 24, 1));
      expect(mutationRect.top, greaterThan(supplierRect.bottom));

      // Riwayat Terbaru di atas tombol Lihat Semua Riwayat full-width
      // dengan tepi kiri/kanan yang sama seperti tombol aksi.
      final historyTitleRect = tester.getRect(find.text('Riwayat Terbaru'));
      final historyButtonRect = tester.getRect(
        find.widgetWithText(OutlinedButton, 'Lihat Semua Riwayat'),
      );
      expect(historyButtonRect.top, greaterThan(historyTitleRect.bottom));
      expect(historyButtonRect.left, supplierRect.left);
      expect(historyButtonRect.right, supplierRect.right);
      expect(historyButtonRect.height, 48);
    },
  );

  testWidgets(
    'tata letak web lebar: tombol aksi berdampingan sama lebar/tinggi '
    'full kanan-kiri, header riwayat satu baris',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_adminUser),
            ),
            stockTransferOrdersRepositoryProvider.overrideWithValue(
              _FakeRepo(const []),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: StockTransferOrdersPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final supplierRect = tester.getRect(
        find.byKey(const ValueKey('transfer-action-supplier')),
      );
      final mutationRect = tester.getRect(
        find.byKey(const ValueKey('transfer-action-mutation')),
      );
      expect(supplierRect.width, mutationRect.width);
      expect(supplierRect.height, mutationRect.height);
      expect(supplierRect.top, mutationRect.top);
      expect(mutationRect.left, greaterThan(supplierRect.right));
      // Konten maks 1200 di tengah layar 1280: tepi 40..1240.
      expect(supplierRect.left, closeTo(40, 1));
      expect(mutationRect.right, closeTo(1240, 1));

      final refreshRect = tester.getRect(find.byIcon(Icons.refresh));
      expect(refreshRect.right, closeTo(1240, 1));

      final historyTitleRect = tester.getRect(find.text('Riwayat Terbaru'));
      final historyButtonRect = tester.getRect(
        find.widgetWithText(OutlinedButton, 'Lihat Semua Riwayat'),
      );
      expect(
        historyButtonRect.center.dy,
        closeTo(historyTitleRect.center.dy, 1),
      );
      expect(historyButtonRect.right, closeTo(1240, 1));
      expect(historyTitleRect.left, closeTo(40, 1));
    },
  );

  testWidgets(
    'form mobile: Tambah Item full-width, Batal + Buat Transfer '
    'sama lebar/tinggi sejajar',
    (tester) async {
      tester.view.physicalSize = const Size(390, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_adminUser),
            ),
            stockTransferOrdersRepositoryProvider.overrideWithValue(
              _FakeRepo(const []),
            ),
            stockLocationsRepositoryProvider.overrideWithValue(
              _FakeStockLocationsRepository(),
            ),
            productsRepositoryProvider.overrideWithValue(
              _FakeProductsRepository(),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: StockTransferCreatePage(supplier: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final addRect = tester.getRect(
        find.widgetWithText(OutlinedButton, 'Tambah Item'),
      );
      // Di dalam kartu Barang (padding halaman 12 + padding kartu 18).
      expect(addRect.left, closeTo(30, 1));
      expect(addRect.right, closeTo(390 - 30, 1));
      expect(addRect.height, 48);

      await tester.ensureVisible(find.text('Buat Transfer'));
      await tester.pumpAndSettle();
      final cancelRect = tester.getRect(
        find.widgetWithText(OutlinedButton, 'Batal'),
      );
      final submitRect = tester.getRect(
        find.widgetWithText(FilledButton, 'Buat Transfer'),
      );
      expect(cancelRect.width, submitRect.width);
      expect(cancelRect.height, submitRect.height);
      expect(cancelRect.top, submitRect.top);
      expect(cancelRect.left, closeTo(12, 1));
      expect(submitRect.right, closeTo(390 - 12, 1));
    },
  );

  testWidgets(
    'semua riwayat mobile: filter sama lebar bertumpuk, pagination '
    'sama lebar/tinggi sejajar',
    (tester) async {
      tester.view.physicalSize = const Size(390, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_adminUser),
            ),
            stockTransferOrdersRepositoryProvider.overrideWithValue(
              _FakeRepo(_manyOrders(12)),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: StockTransferHistoryPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final refreshRect = tester.getRect(find.byIcon(Icons.refresh));
      expect(refreshRect.right, closeTo(390 - 12, 1));

      final typeRect = tester.getRect(
        find.widgetWithText(DropdownButtonFormField<String?>, 'Jenis'),
      );
      final statusRect = tester.getRect(
        find.widgetWithText(DropdownButtonFormField<String?>, 'Status'),
      );
      expect(typeRect.width, statusRect.width);
      expect(typeRect.left, statusRect.left);
      expect(typeRect.right, statusRect.right);
      expect(statusRect.top, greaterThan(typeRect.bottom));

      await tester.ensureVisible(find.text('Berikutnya'));
      await tester.pumpAndSettle();
      final previousRect = tester.getRect(
        find.widgetWithText(OutlinedButton, 'Sebelumnya'),
      );
      final nextRect = tester.getRect(
        find.widgetWithText(OutlinedButton, 'Berikutnya'),
      );
      expect(previousRect.width, nextRect.width);
      expect(previousRect.height, nextRect.height);
      expect(previousRect.top, nextRect.top);
      expect(previousRect.left, closeTo(12, 1));
      expect(nextRect.right, closeTo(390 - 12, 1));
      final labelRect = tester.getRect(
        find.text('Halaman 1 dari 2 • 12 riwayat'),
      );
      expect(labelRect.bottom, lessThan(previousRect.top));
      expect(labelRect.center.dx, closeTo(195, 1));
    },
  );
}

const _warehouseUser = UserAccount(
  id: 9,
  name: 'Handoyo',
  username: 'cc02',
  role: UserRole.warehouseAdmin,
  isActive: true,
  storeId: 3,
  stockLocationId: 2,
  stockLocationName: 'CC-02',
  stockLocationType: 'external',
);

class _FakeAuthController extends AuthController {
  _FakeAuthController(this.user);
  final UserAccount user;
  @override
  AuthState build() => AuthAuthenticated(user);
}

class _PageCall {
  const _PageCall({
    this.type,
    this.status,
    required this.page,
    required this.perPage,
  });
  final String? type;
  final String? status;
  final int page;
  final int perPage;
}

class _FakeRepo implements StockTransferOrdersRepository {
  _FakeRepo(this.orders);
  final List<StockTransferOrder> orders;
  final pageCalls = <_PageCall>[];
  int? createdSupplierWarehouseId;
  String? createdSupplierNote;
  List<({int productId, int quantityPieces})>? createdSupplierItems;

  @override
  Future<List<StockTransferOrder>> fetchOrders({
    String? type,
    String? status,
  }) async => orders;

  @override
  Future<StockTransferOrderPage> fetchOrderPage({
    String? type,
    String? status,
    int page = 1,
    int perPage = 10,
  }) async {
    pageCalls.add(
      _PageCall(type: type, status: status, page: page, perPage: perPage),
    );
    final filtered = orders
        .where((o) => type == null || o.type == type)
        .where((o) => status == null || o.status == status)
        .toList();
    final start = (page - 1) * perPage;
    return StockTransferOrderPage(
      items: filtered.skip(start).take(perPage).toList(),
      currentPage: page,
      perPage: perPage,
      lastPage: filtered.isEmpty
          ? 1
          : (filtered.length + perPage - 1) ~/ perPage,
      total: filtered.length,
    );
  }

  @override
  Future<StockTransferOrder> createSupplierInbound({
    required int warehouseId,
    required List<({int productId, int quantityPieces})> items,
    String? note,
  }) async {
    createdSupplierWarehouseId = warehouseId;
    createdSupplierNote = note;
    createdSupplierItems = items;
    return _manyOrders(1).single;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStockLocationsRepository implements StockLocationsRepository {
  @override
  Future<List<StockLocation>> fetchStockLocations() async => const [
    StockLocation(id: 1, name: 'Store', type: StockLocationType.store),
    StockLocation(id: 2, name: 'CC-02', type: StockLocationType.external),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeProductsRepository implements ProductsRepository {
  static final _all = [
    for (final (id, code, name) in [
      (1, 'KT-001', 'Boneka'),
      (2, 'KT-002', 'Mobil'),
    ])
      Product(
        id: id,
        itemCode: code,
        name: name,
        piecesPerBox: 12,
        sellingPricePiece: '1000',
        sellingPriceBox: '12000',
        isActive: true,
        version: 1,
        stockLocations: const [
          ProductStockLocation(
            id: 2,
            name: 'CC-02',
            type: StockLocationType.external,
            quantityPieces: 9,
            availablePieces: 7,
          ),
        ],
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
    final filtered = search == null
        ? _all
        : _all
              .where(
                (p) => p.itemCode.contains(search) || p.name.contains(search),
              )
              .toList();
    final start = (page - 1) * perPage;
    return ProductPageResult(
      items: filtered.skip(start).take(perPage).toList(),
      pagination: PaginationMeta(
        currentPage: page,
        perPage: perPage,
        total: filtered.length,
        lastPage: filtered.isEmpty
            ? 1
            : (filtered.length + perPage - 1) ~/ perPage,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// [count] riwayat terbaru-di-atas: id terbesar dulu, id genap mutasi,
/// id ganjil penerimaan supplier, semua selesai.
List<StockTransferOrder> _manyOrders(int count) => [
  for (var id = count; id >= 1; id--)
    StockTransferOrder(
      id: id,
      type: id.isEven ? 'warehouse_to_store' : 'supplier_inbound',
      status: 'completed',
      statusLabel: 'Selesai',
      fromLocationName: id.isEven ? 'Gudang CC-02' : 'Supplier',
      toLocationName: id.isEven ? 'Store' : 'Gudang CC-02',
      items: [
        StockTransferOrderItem(
          id: id,
          productId: id,
          productCode: 'KT-$id',
          productName: 'Barang $id',
          plannedPieces: 1,
          receivedPieces: 1,
        ),
      ],
    ),
];

const _adminUser = UserAccount(
  id: 13,
  name: 'Fadhly',
  username: 'fadhly',
  role: UserRole.administrator,
  isActive: true,
  storeId: 3,
);

final _supplierAwaitingReceipt = [
  const StockTransferOrder(
    id: 7,
    type: 'supplier_inbound',
    status: 'awaiting_receipt',
    statusLabel: 'Menunggu penerimaan',
    fromLocationName: 'Supplier',
    toLocationName: 'Gudang CC-02',
    items: [
      StockTransferOrderItem(
        id: 1,
        productId: 10,
        productCode: 'KT-001',
        productName: 'Boneka',
        plannedPieces: 24,
      ),
    ],
  ),
];

final _completedMutation = [
  StockTransferOrder(
    id: 2,
    type: 'warehouse_to_store',
    status: 'completed',
    statusLabel: 'Selesai',
    fromLocationName: 'Stock Gudang Luar CC-02',
    toLocationName: 'Stock Gudang Store',
    createdByName: 'Fadhly',
    handedOverByName: 'Handoyo',
    receivedByName: 'Fadhly',
    createdAt: DateTime.utc(2026, 12, 30, 2, 21),
    narrative: 'Narasi panjang yang tidak boleh tampil di kartu.',
    items: const [
      StockTransferOrderItem(
        id: 1,
        productId: 2,
        productCode: 'VEL-DUMMY-002',
        productName: 'Boneka Beruang',
        plannedPieces: 13,
        handedOverPieces: 13,
        receivedPieces: 13,
      ),
      StockTransferOrderItem(
        id: 2,
        productId: 4,
        productCode: 'VEL-DUMMY-004',
        productName: 'Balok Susun Warna',
        plannedPieces: 20,
        handedOverPieces: 20,
        receivedPieces: 20,
      ),
      StockTransferOrderItem(
        id: 3,
        productId: 8,
        productCode: 'VEL-DUMMY-008',
        productName: 'Bola Karet Warna',
        plannedPieces: 250,
        handedOverPieces: 250,
        receivedPieces: 250,
      ),
      StockTransferOrderItem(
        id: 4,
        productId: 15,
        productCode: 'VEL-DUMMY-015',
        productName: 'Dinosaurus Karet',
        plannedPieces: 25,
        handedOverPieces: 25,
        receivedPieces: 25,
      ),
    ],
  ),
];

final _completedSupplierWithDifference = [
  const StockTransferOrder(
    id: 8,
    type: 'supplier_inbound',
    status: 'completed',
    statusLabel: 'Selesai',
    fromLocationName: 'Supplier',
    toLocationName: 'Stock Gudang Luar CC-02',
    createdByName: 'Fadhly',
    receivedByName: 'Handoyo',
    items: [
      StockTransferOrderItem(
        id: 1,
        productId: 10,
        productCode: 'KT-001',
        productName: 'Boneka',
        plannedPieces: 24,
        receivedPieces: 22,
      ),
      StockTransferOrderItem(
        id: 2,
        productId: 11,
        productCode: 'KT-002',
        productName: 'Mobil',
        plannedPieces: 12,
        receivedPieces: 12,
      ),
    ],
  ),
];
