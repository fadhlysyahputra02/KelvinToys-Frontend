import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/routes.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/stock_locations/data/qty_approvals_repository.dart';
import 'package:kelvin_toys/features/stock_locations/domain/qty_approval.dart';
import 'package:kelvin_toys/features/stock_locations/presentation/qty_approvals_page.dart';

void main() {
  test('parsing pengajuan persetujuan qty + selisih', () {
    final approval = QtyApproval.tryFromJson({
      'id': 5,
      'type': 'supplier_receipt',
      'type_label': 'Penerimaan Gudang Luar dari Store',
      'status': 'pending',
      'status_label': 'Menunggu persetujuan Admin Utama',
      'stock_location_label': 'Stock Gudang Luar CC-02',
      'stock_transfer_order_id': 9,
      'reason': '2 pcs rusak',
      'requested_by': {'id': 9, 'name': 'Handoyo'},
      'created_at': '2026-12-30T01:00:00Z',
      'items': [
        {
          'product_id': 10,
          'product_code': 'KT-001',
          'product_name': 'Boneka',
          'quantity_before': 50,
          'quantity_requested': 48,
          'delta_pieces': -2,
        },
      ],
    })!;
    expect(approval.isPending, isTrue);
    expect(approval.transferOrderId, 9);
    expect(approval.requestedByName, 'Handoyo');
    expect(approval.items.single.delta, -2);
    expect(approval.items.single.signedDelta, '-2');
    expect(approval.beforeLabel, 'Qty rencana');
  });

  test('route Persetujuan Qty terpisah admin dan gudang', () {
    expect(AppRoutes.adminQtyApprovals, '/admin/persetujuan-qty');
    expect(AppRoutes.warehouseQtyApprovals, '/gudang/persetujuan-qty');
  });

  testWidgets('admin utama melihat kartu pengajuan dan bisa menyetujui', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FakeQtyApprovalsRepository([_pendingApproval]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeAuthController(_adminUser),
          ),
          qtyApprovalsRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(home: Scaffold(body: QtyApprovalsPage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Persetujuan Qty'), findsOneWidget);
    expect(find.textContaining('Koreksi Qty Gudang'), findsOneWidget);
    expect(find.text('Menunggu persetujuan'), findsWidgets);
    expect(
      find.textContaining('qty sekarang 5 pcs → diajukan 9 pcs (selisih +4)'),
      findsOneWidget,
    );
    expect(find.textContaining('Alasan: Hasil opname'), findsOneWidget);
    expect(
      find.textContaining('Stok belum berubah, menunggu persetujuan'),
      findsWidgets,
    );
    expect(find.text('Setujui'), findsOneWidget);
    expect(find.text('Tolak'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('qty-approval-approve-5')));
    await tester.pumpAndSettle();
    expect(repo.approvedId, 5);
  });

  testWidgets('admin gudang melihat status tanpa tombol keputusan', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FakeQtyApprovalsRepository([_pendingApproval]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeAuthController(_warehouseUser),
          ),
          qtyApprovalsRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(home: Scaffold(body: QtyApprovalsPage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Persetujuan Qty'), findsOneWidget);
    expect(find.text('Menunggu persetujuan'), findsWidgets);
    expect(
      find.textContaining('Stok belum berubah sampai Admin Utama'),
      findsWidgets,
    );
    expect(find.text('Setujui'), findsNothing);
    expect(find.text('Tolak'), findsNothing);
  });
}

const _adminUser = UserAccount(
  id: 13,
  name: 'Fadhly',
  username: 'fadhly',
  role: UserRole.administrator,
  isActive: true,
  storeId: 3,
);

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

final _pendingApproval = QtyApproval(
  id: 5,
  type: 'stock_correction',
  typeLabel: 'Koreksi Qty Gudang',
  status: 'pending',
  statusLabel: 'Menunggu persetujuan Admin Utama',
  reason: 'Hasil opname',
  stockLocationLabel: 'Stock Gudang Luar CC-02',
  requestedByName: 'Handoyo',
  createdAt: DateTime.utc(2026, 12, 30, 1),
  items: const [
    QtyApprovalItem(
      productId: 10,
      productCode: 'KT-001',
      productName: 'Boneka',
      quantityBefore: 5,
      quantityRequested: 9,
    ),
  ],
);

class _FakeAuthController extends AuthController {
  _FakeAuthController(this.user);
  final UserAccount user;
  @override
  AuthState build() => AuthAuthenticated(user);
}

class _FakeQtyApprovalsRepository implements QtyApprovalsRepository {
  _FakeQtyApprovalsRepository(this.approvals);
  final List<QtyApproval> approvals;
  int? approvedId;
  int? rejectedId;

  @override
  Future<List<QtyApproval>> fetchApprovals({
    String? status,
    int perPage = 50,
  }) async =>
      approvals.where((a) => status == null || a.status == status).toList();

  @override
  Future<QtyApproval> approve({required int id, String? note}) async {
    approvedId = id;
    return approvals.first;
  }

  @override
  Future<QtyApproval> reject({required int id, String? note}) async {
    rejectedId = id;
    return approvals.first;
  }
}
