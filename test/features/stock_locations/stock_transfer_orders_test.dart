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
          stockTransferOrdersRepositoryProvider.overrideWithValue(_FakeRepo()),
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
  @override
  Future<List<StockTransferOrder>> fetchOrders({
    String? type,
    String? status,
  }) async => [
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
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
