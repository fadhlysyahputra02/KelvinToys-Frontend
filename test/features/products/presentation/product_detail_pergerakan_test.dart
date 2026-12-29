import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/inventory/data/inventory_repository.dart';
import 'package:kelvin_toys/features/inventory/domain/inventory_product.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_movement.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_operation.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';
import 'package:kelvin_toys/features/orders/data/orders_repository.dart';
import 'package:kelvin_toys/features/orders/domain/order.dart';
import 'package:kelvin_toys/features/orders/presentation/orders_controller.dart';
import 'package:kelvin_toys/features/products/presentation/unified_product_detail_page.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

const _adminUser = UserAccount(
  id: 1,
  name: 'Admin Utama',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
);

class _FakeAuthController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(_adminUser);
}

/// Payload event transfer backend PR #17 tanpa filter lokasi:
/// `quantity_delta: 0` (total tetap), qty pindahan di `quantity`.
Map<String, dynamic> _transferJson() => <String, dynamic>{
  'id': 10,
  'product_id': 42,
  'product': <String, dynamic>{'item_code': 'DUMMY-005', 'name': 'Boneka'},
  'type': 'transfer',
  'movement_type': 'transfer',
  'label': 'Transfer stok',
  'quantity': 10,
  'quantity_delta': 0,
  'direction': null,
  'movement_ids': <int>[20, 21],
  'transfer_id': 7,
  'from_location': <String, dynamic>{'id': 1, 'type': 'store', 'name': 'Store'},
  'to_location': <String, dynamic>{
    'id': 2,
    'type': 'external',
    'name': 'Gudang Luar 1',
  },
  'actor': <String, dynamic>{
    'id': 3,
    'name': 'Gudang Satu',
    'username': 'gudang1',
  },
  'occurred_at': '2026-12-28T23:05:00+07:00',
  'from_balance_before': 20,
  'from_balance_after': 10,
  'to_balance_before': 0,
  'to_balance_after': 10,
  'total_before': 20,
  'total_after': 20,
  'reason': 'Pindahan stok ke gudang luar',
  'reference': <String, dynamic>{
    'type': 'stock_transfer',
    'id': 7,
    'label': 'Transfer stok #7',
    'number': null,
    'order_id': null,
    'order_number': null,
  },
};

/// Payload event checklist backend PR #17.
Map<String, dynamic> _checklistJson() => <String, dynamic>{
  'id': 11,
  'product_id': 42,
  'product': <String, dynamic>{'item_code': 'DUMMY-005', 'name': 'Boneka'},
  'type': 'checklist_deduction',
  'movement_type': 'checklist_deduction',
  'label': 'Checklist pesanan',
  'quantity_delta': -5,
  'checklist_id': 9,
  'order_id': 15,
  'location': <String, dynamic>{
    'id': 2,
    'type': 'external',
    'name': 'Gudang Luar 1',
  },
  'from_location': <String, dynamic>{
    'id': 2,
    'type': 'external',
    'name': 'Gudang Luar 1',
  },
  'to_location': null,
  'actor': <String, dynamic>{
    'id': 3,
    'name': 'Gudang Satu',
    'username': 'gudang1',
  },
  'occurred_at': '2026-12-28T23:20:00+07:00',
  'location_balance_before': 9,
  'location_balance_after': 4,
  'from_balance_before': 9,
  'from_balance_after': 4,
  'total_before': 19,
  'total_after': 14,
  'reference': <String, dynamic>{
    'type': 'warehouse_checklist',
    'id': 9,
    'label': 'Checklist pesanan ORD-20261228-001',
    'number': 'ORD-20261228-001',
    'order_id': 15,
    'order_number': 'ORD-20261228-001',
  },
};

/// Admin gudang menurunkan qty gudang luar: selisih kembali ke Store
/// sebagai event transfer Gudang Luar 1 -> Store.
Map<String, dynamic> _turunQtyJson() => <String, dynamic>{
  'id': 12,
  'product_id': 42,
  'product': <String, dynamic>{'item_code': 'DUMMY-005', 'name': 'Boneka'},
  'type': 'transfer',
  'movement_type': 'transfer',
  'label': 'Transfer stok',
  'quantity': 4,
  'quantity_delta': 0,
  'direction': null,
  'movement_ids': <int>[22, 23],
  'transfer_id': 8,
  'from_location': <String, dynamic>{
    'id': 2,
    'type': 'external',
    'name': 'Gudang Luar 1',
  },
  'to_location': <String, dynamic>{'id': 1, 'type': 'store', 'name': 'Store'},
  'actor': <String, dynamic>{
    'id': 3,
    'name': 'Gudang Satu',
    'username': 'gudang1',
  },
  'occurred_at': '2026-12-29T08:15:00+07:00',
  'from_balance_before': 10,
  'from_balance_after': 6,
  'to_balance_before': 10,
  'to_balance_after': 14,
  'total_before': 20,
  'total_after': 20,
  'notes': 'Koreksi qty gudang luar',
  'reference': <String, dynamic>{
    'type': 'stock_transfer',
    'id': 8,
    'label': 'Transfer stok #8',
    'number': null,
    'order_id': null,
    'order_number': null,
  },
};

/// Hapus baris stok gudang luar: seluruh qty baris kembali ke Store.
Map<String, dynamic> _hapusBarisJson() => <String, dynamic>{
  'id': 13,
  'product_id': 42,
  'product': <String, dynamic>{'item_code': 'DUMMY-005', 'name': 'Boneka'},
  'type': 'transfer',
  'movement_type': 'transfer',
  'label': 'Transfer stok',
  'quantity': 6,
  'quantity_delta': 0,
  'direction': null,
  'movement_ids': <int>[24, 25],
  'transfer_id': 9,
  'from_location': <String, dynamic>{
    'id': 2,
    'type': 'external',
    'name': 'Gudang Luar 1',
  },
  'to_location': <String, dynamic>{'id': 1, 'type': 'store', 'name': 'Store'},
  'actor': <String, dynamic>{
    'id': 3,
    'name': 'Gudang Satu',
    'username': 'gudang1',
  },
  'occurred_at': '2026-12-29T09:30:00+07:00',
  'from_balance_before': 6,
  'from_balance_after': 0,
  'to_balance_before': 14,
  'to_balance_after': 20,
  'total_before': 20,
  'total_after': 20,
  'notes': 'Hapus baris stok gudang luar, qty dikembalikan ke Store',
  'reference': <String, dynamic>{
    'type': 'stock_transfer',
    'id': 9,
    'label': 'Transfer stok #9',
    'number': null,
    'order_id': null,
    'order_number': null,
  },
};

class _FakeInventoryRepository implements InventoryRepository {
  @override
  Future<InventoryProduct> fetchInventoryProductDetail(int id) async =>
      const InventoryProduct(
        id: 42,
        itemCode: 'DUMMY-005',
        name: 'Boneka',
        piecesPerBox: 12,
        sellingPricePiece: '15000.00',
        sellingPriceBox: '170000.00',
        sellableStock: 14,
        reservedStock: 0,
        tempReservedStock: 0,
        availableStock: 14,
        inventoryRevision: 5,
        isActive: true,
        version: 1,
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
  }) async {
    // Lewat fromJson persis payload backend, bukan objek jadi.
    final items = <Map<String, dynamic>>[
      _transferJson(),
      _checklistJson(),
      _turunQtyJson(),
      _hapusBarisJson(),
    ].map(StockMovement.fromJson).toList();
    return StockMovementPageResult(
      items: items,
      pagination: PaginationMeta(
        currentPage: 1,
        perPage: perPage,
        total: items.length,
        lastPage: 1,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrdersRepository implements OrdersRepository {
  @override
  Future<void> deleteDraftOrder({
    required int orderId,
    required bool asAdmin,
  }) => throw UnimplementedError();

  @override
  Future<ProductBookingsSummary> fetchProductBookings(int productId) async =>
      const ProductBookingsSummary(
        productId: 42,
        itemCode: 'DUMMY-005',
        productName: 'Boneka',
        sellableStock: 14,
        reservedStock: 0,
        availableStock: 14,
        bookings: [],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('narasi transfer dan checklist dari payload PR #17', () {
    final transfer = StockMovement.fromJson(_transferJson());
    expect(transfer.quantityDelta, 10);
    expect(transfer.eventQuantity, 10);
    expect(
      transfer.narrativeLabel,
      'gudang1 memindahkan sebanyak 10 pcs dari Store ke Gudang 1, '
      'sisa Store 10 pcs, Gudang 1 jadi 10 pcs.',
    );
    expect(
      transfer.balanceSummaryLabel,
      'Store 20→10 pcs • Gudang 1 0→10 pcs • Total tetap 20 pcs',
    );
    expect(transfer.actorLabel, 'Gudang Satu (gudang1)');
    expect(transfer.referenceDisplay, 'Transfer stok #7');
    expect(transfer.reasonLabel, 'Pindahan stok ke gudang luar');

    final checklist = StockMovement.fromJson(_checklistJson());
    expect(checklist.isChecklistDeduction, isTrue);
    expect(checklist.orderNumber, 'ORD-20261228-001');
    expect(
      checklist.narrativeLabel,
      'gudang1 menyelesaikan checklist pesanan ORD-20261228-001 di '
      'Gudang 1: stok berkurang 5 pcs, sisa Gudang 1 4 pcs.',
    );
    expect(
      checklist.balanceSummaryLabel,
      'Gudang 1: 9 → 4 pcs • Total 19→14 pcs',
    );
    expect(checklist.locationLabel, 'Gudang 1');

    final turun = StockMovement.fromJson(_turunQtyJson());
    expect(turun.isReturnToStoreTransfer, isTrue);
    expect(turun.isExternalStockRowDeletion, isFalse);
    expect(
      turun.narrativeLabel,
      'gudang1 menurunkan qty Gudang 1 sebanyak 4 pcs dan '
      'memindahkan kembali ke Store, sisa Gudang 1 6 pcs, '
      'Store jadi 14 pcs.',
    );
    expect(
      turun.balanceSummaryLabel,
      'Gudang 1 10→6 pcs • Store 10→14 pcs • Total tetap 20 pcs',
    );

    final hapus = StockMovement.fromJson(_hapusBarisJson());
    expect(hapus.isReturnToStoreTransfer, isTrue);
    expect(hapus.isExternalStockRowDeletion, isTrue);
    expect(
      hapus.narrativeLabel,
      'gudang1 menghapus baris stok Gudang 1 dan memindahkan '
      'kembali sebanyak 6 pcs ke Store, sisa Gudang 1 0 pcs, '
      'Store jadi 20 pcs.',
    );
    expect(
      hapus.balanceSummaryLabel,
      'Gudang 1 6→0 pcs • Store 14→20 pcs • Total tetap 20 pcs',
    );
  });

  testWidgets(
    'tab Pergerakan detail Admin Utama: kartu narasi transfer + checklist, '
    'bukan format lama',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 6400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authControllerProvider.overrideWith(_FakeAuthController.new),
            inventoryRepositoryProvider.overrideWithValue(
              _FakeInventoryRepository(),
            ),
            ordersRepositoryProvider.overrideWithValue(_FakeOrdersRepository()),
            orderPollingIntervalProvider.overrideWithValue(Duration.zero),
          ],
          child: const MaterialApp(
            home: UnifiedProductDetailPage(
              productId: 42,
              initialTabParam: 'pergerakan',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      const transferNarrative =
          'gudang1 memindahkan sebanyak 10 pcs dari Store ke '
          'Gudang 1, sisa Store 10 pcs, Gudang 1 jadi 10 pcs.';

      // Transfer: narasi, chip qty, saldo asal/tujuan/total, pelaku
      // nama + username, waktu WIB lengkap, lokasi, referensi, alasan.
      expect(find.text(transferNarrative), findsOneWidget);
      expect(find.text('10 pcs dipindahkan'), findsOneWidget);
      expect(find.text('Transfer Stok'), findsOneWidget);
      expect(
        find.text(
          'Store 20→10 pcs • Gudang 1 0→10 pcs • Total tetap 20 pcs',
        ),
        findsOneWidget,
      );
      expect(find.text('Store → Gudang 1'), findsWidgets);
      expect(find.text('28 Desember 2026 • 23.05 WIB'), findsOneWidget);
      expect(find.text('Transfer stok #7'), findsOneWidget);
      expect(find.text('Pindahan stok ke gudang luar'), findsOneWidget);

      // Checklist: lokasi, pesanan, pelaku, waktu, saldo lokasi + total.
      expect(
        find.text(
          'gudang1 menyelesaikan checklist pesanan ORD-20261228-001 di '
          'Gudang 1: stok berkurang 5 pcs, sisa Gudang 1 4 pcs.',
        ),
        findsOneWidget,
      );
      expect(find.text('-5 pcs'), findsOneWidget);
      expect(find.text('Checklist Pesanan'), findsOneWidget);
      expect(
        find.text('Gudang 1: 9 → 4 pcs • Total 19→14 pcs'),
        findsOneWidget,
      );
      expect(find.text('28 Desember 2026 • 23.20 WIB'), findsOneWidget);
      expect(find.text('Checklist pesanan ORD-20261228-001'), findsOneWidget);

      // Turun qty gudang luar kembali ke Store.
      expect(
        find.text(
          'gudang1 menurunkan qty Gudang 1 sebanyak 4 pcs dan '
          'memindahkan kembali ke Store, sisa Gudang 1 6 pcs, '
          'Store jadi 14 pcs.',
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      expect(find.text('4 pcs kembali ke Store'), findsOneWidget);
      expect(find.text('Turun Qty ke Store'), findsOneWidget);
      expect(
        find.text(
          'Gudang 1 10→6 pcs • Store 10→14 pcs • Total tetap 20 pcs',
        ),
        findsOneWidget,
      );
      expect(find.text('29 Desember 2026 • 08.15 WIB'), findsOneWidget);
      expect(find.text('Transfer stok #8'), findsOneWidget);
      expect(find.text('Koreksi qty gudang luar'), findsOneWidget);

      // Hapus baris stok gudang luar, qty kembali ke Store.
      expect(
        find.text(
          'gudang1 menghapus baris stok Gudang 1 dan memindahkan '
          'kembali sebanyak 6 pcs ke Store, sisa Gudang 1 0 pcs, '
          'Store jadi 20 pcs.',
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      expect(find.text('6 pcs kembali ke Store'), findsOneWidget);
      expect(find.text('Hapus Baris Stok'), findsOneWidget);
      expect(
        find.text(
          'Gudang 1 6→0 pcs • Store 14→20 pcs • Total tetap 20 pcs',
        ),
        findsOneWidget,
      );
      expect(find.text('Gudang 1 → Store'), findsWidgets);
      expect(find.text('29 Desember 2026 • 09.30 WIB'), findsOneWidget);
      expect(find.text('Transfer stok #9'), findsOneWidget);
      expect(
        find.text('Hapus baris stok gudang luar, qty dikembalikan ke Store'),
        findsOneWidget,
      );

      // Pelaku nama + username tampil di semua kartu.
      expect(
        find.text('Gudang Satu (gudang1)', skipOffstage: false),
        findsNWidgets(4),
      );
      expect(find.text('Pelaku', skipOffstage: false), findsNWidgets(4));
      expect(find.text('Waktu', skipOffstage: false), findsNWidgets(4));
      expect(find.text('Referensi', skipOffstage: false), findsNWidgets(4));

      // Format lama tidak tampil lagi.
      expect(find.textContaining('Pengurangan Checklist'), findsNothing);
      expect(find.textContaining('+0 pcs'), findsNothing);
      expect(find.textContaining('Transfer Stok +'), findsNothing);
      expect(find.textContaining('Saldo:'), findsNothing);
      expect(find.textContaining('Oleh '), findsNothing);
    },
  );
}
