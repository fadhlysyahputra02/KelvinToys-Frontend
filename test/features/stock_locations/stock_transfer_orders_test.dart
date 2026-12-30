import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/routes.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_transfer_orders_repository.dart';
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
    expect(find.text('Riwayat Transfer Antar Gudang'), findsOneWidget);
    expect(find.textContaining('Penerimaan Supplier #7'), findsOneWidget);
    expect(find.text('Checklist Penerimaan'), findsOneWidget);
    expect(find.text('Kiriman Supplier'), findsNothing);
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
    expect(find.textContaining('Gudang Luar'), findsNothing);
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

class _FakeRepo implements StockTransferOrdersRepository {
  _FakeRepo(this.orders);
  final List<StockTransferOrder> orders;
  @override
  Future<List<StockTransferOrder>> fetchOrders({
    String? type,
    String? status,
  }) async => orders;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
