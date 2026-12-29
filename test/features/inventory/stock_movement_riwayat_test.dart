import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/utils/indonesian_date.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/inventory/data/inventory_repository.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_movement.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_operation.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';
import 'package:kelvin_toys/features/inventory/presentation/stock_movements_page.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_locations_repository.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';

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

class _FakeStockLocationsRepository implements StockLocationsRepository {
  @override
  Future<List<StockLocation>> fetchStockLocations() async =>
      const <StockLocation>[
        StockLocation(id: 1, name: 'Store', type: StockLocationType.store),
        StockLocation(
          id: 2,
          name: 'Gudang Luar 1',
          type: StockLocationType.external,
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Payload kontrak backend baru: transfer satu event gabungan.
Map<String, dynamic> _combinedTransferJson() => <String, dynamic>{
  'id': 10,
  'product_id': 5,
  'product': <String, dynamic>{'item_code': 'DUMMY-005', 'name': 'Boneka'},
  'type': 'transfer',
  'label': 'Transfer stok',
  'quantity': 9,
  // Payload nyata backend PR #17 tanpa filter lokasi: total tetap
  // sehingga quantity_delta 0; qty pindahan ada di quantity.
  'quantity_delta': 0,
  'direction': null,
  'reason': 'Pindahan stok ke gudang luar',
  'movement_ids': <int>[20, 21],
  'from_location': <String, dynamic>{
    'id': 1,
    'type': 'store',
    'name': 'Store',
    'label': 'Stock Gudang Store',
  },
  'to_location': <String, dynamic>{
    'id': 2,
    'type': 'external',
    'name': 'Gudang Luar 1',
    'label': 'Stock Gudang 1',
  },
  'actor': <String, dynamic>{'name': 'Gudang Satu', 'username': 'gudang1'},
  'occurred_at': '2026-12-28T22:54:00+07:00',
  'from_balance_before': 69,
  'from_balance_after': 60,
  'to_balance_before': 0,
  'to_balance_after': 9,
  'total_before': 69,
  'total_after': 69,
  'reference': <String, dynamic>{
    'type': 'stock_transfer',
    'id': 7,
    'label': 'TRF-20261228-001',
    'number': 'TRF-20261228-001',
    'order_id': null,
    'order_number': null,
  },
};

/// Payload API lama: pasangan transfer_out/transfer_in referensi sama.
List<Map<String, dynamic>> _legacyPairJson() => <Map<String, dynamic>>[
  <String, dynamic>{
    'id': 21,
    'product_id': 5,
    'product': <String, dynamic>{'item_code': 'DUMMY-005', 'name': 'Boneka'},
    'movement_type': 'transfer_in',
    'quantity_delta': 9,
    'balance_before': 0,
    'balance_after': 9,
    'reference_type': 'stock_transfer',
    'reference_id': 7,
    'actor': <String, dynamic>{'name': 'Gudang Satu', 'username': 'gudang1'},
    'created_at': '2026-12-28T15:54:00.000Z',
    'stock_location': <String, dynamic>{
      'id': 2,
      'name': 'Gudang Luar 1',
      'type': 'external',
    },
  },
  <String, dynamic>{
    'id': 20,
    'product_id': 5,
    'product': <String, dynamic>{'item_code': 'DUMMY-005', 'name': 'Boneka'},
    'movement_type': 'transfer_out',
    'quantity_delta': -9,
    'balance_before': 69,
    'balance_after': 60,
    'reference_type': 'stock_transfer',
    'reference_id': 7,
    'actor': <String, dynamic>{'name': 'Gudang Satu', 'username': 'gudang1'},
    'created_at': '2026-12-28T15:54:00.000Z',
    'stock_location': <String, dynamic>{
      'id': 1,
      'name': 'Store',
      'type': 'store',
    },
  },
];

Map<String, dynamic> _returnJson() => <String, dynamic>{
  'id': 30,
  'product_id': 5,
  'product': <String, dynamic>{'item_code': 'DUMMY-005', 'name': 'Boneka'},
  'type': 'return_inspection_sellable',
  'label': 'Retur layak jual masuk stok',
  'quantity_delta': 2,
  'location_balance_before': 60,
  'location_balance_after': 62,
  'total_before': 69,
  'total_after': 71,
  'reference': <String, dynamic>{
    'type': 'sales_return',
    'id': 3,
    'label': 'RTN-003',
    'number': 'RTN-003',
    'order_id': 11,
    'order_number': 'ORD-011',
  },
  'actor': <String, dynamic>{'name': 'Admin Utama', 'username': 'admin'},
  'occurred_at': '2026-12-28T22:54:00+07:00',
  'location': <String, dynamic>{
    'id': 1,
    'type': 'store',
    'name': 'Store',
    'label': 'Stock Gudang Store',
  },
};

class _FakeInventoryRepository implements InventoryRepository {
  _FakeInventoryRepository(this.items);

  final List<StockMovement> items;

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
  Future<StockMovementPageResult> fetchAdminGudangMovements({
    int page = 1,
    int perPage = 25,
    int? productId,
    String? dateFrom,
    String? dateTo,
    String? movementTypeValue,
    int? stockLocationId,
    String? search,
  }) => fetchMovements(page: page, perPage: perPage);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pumpPage(WidgetTester tester, List<StockMovement> items) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(
          _FakeInventoryRepository(items),
        ),
        stockLocationsRepositoryProvider.overrideWithValue(
          _FakeStockLocationsRepository(),
        ),
        authControllerProvider.overrideWith(_FakeAuthController.new),
      ],
      child: const MaterialApp(home: StockMovementsPage()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('transfer gabungan kontrak baru', () {
    test('satu baris: judul, saldo per lokasi, aktor, referensi', () {
      final movement = StockMovement.fromJson(_combinedTransferJson());

      expect(movement.isCombinedTransfer, isTrue);
      expect(
        movement.headlineLabel,
        'Dipindahkan 9 pcs dari Store ke Gudang 1',
      );
      expect(
        movement.balanceSummaryLabel,
        'Store 69→60 pcs • Gudang 1 0→9 pcs • Total tetap 69 pcs',
      );
      expect(movement.locationLabel, 'Store → Gudang 1');
      expect(movement.actorLabel, 'Gudang Satu (gudang1)');
      expect(movement.referenceDisplay, 'TRF-20261228-001');
      expect(movement.referenceType, 'stock_transfer');
      expect(movement.referenceId, 7);
      expect(movement.direction, isNull);
      expect(movement.movementIds, <int>[20, 21]);
      expect(movement.quantityDelta, 9);
      expect(movement.eventQuantity, 9);
      expect(
        movement.narrativeLabel,
        'gudang1 memindahkan sebanyak 9 pcs dari Store ke '
        'Gudang 1, sisa Store 60 pcs, Gudang 1 jadi 9 pcs.',
      );
    });

    testWidgets('tampil satu kartu dengan tanggal jam WIB lengkap', (
      tester,
    ) async {
      await _pumpPage(tester, [
        StockMovement.fromJson(_combinedTransferJson()),
      ]);

      expect(
        find.text(
          'gudang1 memindahkan sebanyak 9 pcs dari Store ke '
          'Gudang 1, sisa Store 60 pcs, Gudang 1 jadi 9 pcs.',
        ),
        findsOneWidget,
      );
      expect(find.text('9 pcs dipindahkan'), findsOneWidget);
      expect(find.text('Transfer Stok'), findsOneWidget);
      expect(find.text('Store → Gudang 1'), findsWidgets);
      expect(
        find.text(
          'Store 69→60 pcs • Gudang 1 0→9 pcs • Total tetap 69 pcs',
        ),
        findsOneWidget,
      );
      expect(find.text('Gudang Satu (gudang1)'), findsOneWidget);
      expect(find.text('28 Desember 2026 • 22.54 WIB'), findsOneWidget);
      expect(find.text('TRF-20261228-001'), findsOneWidget);
      expect(find.text('Pindahan stok ke gudang luar'), findsOneWidget);
      expect(find.textContaining('+0'), findsNothing);
      expect(find.textContaining('Transfer Masuk'), findsNothing);
      expect(find.textContaining('Transfer Keluar'), findsNothing);
      expect(find.textContaining('+9'), findsNothing);
      expect(find.textContaining('-9'), findsNothing);
    });
    testWidgets('label Gudang CC-02 tanpa Luar dan chip sejajar', (
      tester,
    ) async {
      final json = _combinedTransferJson();
      (json['to_location'] as Map<String, dynamic>)['name'] =
          'Gudang Luar CC-02';
      (json['actor'] as Map<String, dynamic>)['username'] = 'cc02';
      json['stock_bucket'] = 'sellable';
      json['reason'] = 'Store Full';
      await _pumpPage(tester, [StockMovement.fromJson(json)]);

      expect(
        find.text(
          'cc02 memindahkan sebanyak 9 pcs dari Store ke Gudang CC-02, '
          'sisa Store 60 pcs, Gudang CC-02 jadi 9 pcs.',
        ),
        findsOneWidget,
      );
      expect(find.text('Store → Gudang CC-02'), findsWidgets);
      expect(find.textContaining('Gudang Luar'), findsNothing);

      final chips = find.byKey(
        const ValueKey('stock-movement-info-chip'),
      );
      expect(chips, findsWidgets);
      final heights = tester
          .widgetList(chips)
          .map((_) => 32.0)
          .toList();
      final sizes = <Size>[
        for (var i = 0; i < heights.length; i++)
          tester.getSize(chips.at(i)),
      ];
      expect(sizes.map((size) => size.height).toSet(), <double>{32});
      final tops = <double>[
        for (var i = 0; i < sizes.length; i++)
          tester.getTopLeft(chips.at(i)).dy,
      ];
      // Chip informasi sebaris punya tepi atas yang sama.
      // Chip delta di baris judul; chip informasi di bawahnya
      // sebaris atau wrap rapi maksimal dua baris.
      expect(tops.skip(1).toSet().length, lessThanOrEqualTo(2));
    });
  });

  group('pasangan transfer API lama', () {
    test('transfer_out + transfer_in referensi sama jadi satu baris', () {
      final items = StockMovement.mergeLegacyTransferPairs(
        _legacyPairJson().map(StockMovement.fromJson).toList(),
      );

      expect(items, hasLength(1));
      final movement = items.single;
      expect(movement.isCombinedTransfer, isTrue);
      expect(
        movement.headlineLabel,
        'Dipindahkan 9 pcs dari Store ke Gudang 1',
      );
      expect(
        movement.balanceSummaryLabel,
        'Store 69→60 pcs • Gudang 1 0→9 pcs • Total tetap 69 pcs',
      );
      expect(movement.actorLabel, 'Gudang Satu (gudang1)');
      // Referensi snake_case lama diterjemahkan, tidak tampil mentah.
      expect(movement.referenceDisplay, 'Transfer Stok #7');
    });

    test('StockMovementPageResult.fromJson ikut menggabungkan', () {
      final result = StockMovementPageResult.fromJson(<String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'items': _legacyPairJson(),
          'pagination': <String, dynamic>{
            'current_page': 1,
            'per_page': 25,
            'total': 2,
            'last_page': 1,
          },
        },
      });

      expect(result.items, hasLength(1));
      expect(result.items.single.movementType, 'transfer');
    });

    testWidgets('halaman menampilkan satu kartu, bukan dua baris', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        _legacyPairJson().map(StockMovement.fromJson).toList(),
      );

      expect(find.textContaining('DUMMY-005'), findsOneWidget);
      expect(
        find.text(
          'gudang1 memindahkan sebanyak 9 pcs dari Store ke '
          'Gudang 1, sisa Store 60 pcs, Gudang 1 jadi 9 pcs.',
        ),
        findsOneWidget,
      );
      expect(find.text('28 Desember 2026 • 22.54 WIB'), findsOneWidget);
    });
  });

  group('label Indonesia, tidak pernah snake_case mentah', () {
    test('label retur dan snake_case lama terpetakan', () {
      expect(
        StockMovement.labelForMovementType('return_inspection_sellable'),
        'Retur Layak Jual',
      );
      expect(
        StockMovement.labelForMovementType('return_inspection_unsellable'),
        'Retur Tidak Layak Jual',
      );
      expect(
        StockMovement.labelForMovementType('return_received'),
        'Retur Diterima',
      );
      expect(StockMovement.labelForMovementType('out'), 'Keluar');
      expect(StockMovement.labelForMovementType('received'), 'Diterima');
      // Nilai yang belum dikenal diterjemahkan per kata.
      final unknown = StockMovement.labelForMovementType(
        'return_inspection_damaged',
      );
      expect(unknown, 'Retur Pemeriksaan Rusak');
      expect(unknown.contains('_'), isFalse);
    });

    testWidgets('baris retur: label manusiawi + lokasi + aktor + WIB', (
      tester,
    ) async {
      await _pumpPage(tester, [StockMovement.fromJson(_returnJson())]);

      // Narasi event konsisten: label Indonesia + arah + sisa lokasi.
      expect(
        find.text(
          'Retur layak jual masuk stok: stok bertambah 2 pcs di Store, '
          'sisa Store 62 pcs.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('return_inspection'), findsNothing);
      expect(find.text('Store'), findsWidgets);
      expect(find.text('Admin Utama (admin)'), findsOneWidget);
      expect(find.text('28 Desember 2026 • 22.54 WIB'), findsOneWidget);
      expect(find.text('RTN-003'), findsOneWidget);
      expect(
        find.textContaining('Store: 60 → 62 pcs • Total 69→71 pcs'),
        findsOneWidget,
      );
    });
  });

  group('tanggal WIB', () {
    test('UTC dikonversi ke WIB apa pun zona perangkat', () {
      expect(
        formatIndonesianDateTimeWib(DateTime.utc(2026, 12, 28, 15, 54)),
        '28 Desember 2026 • 22.54 WIB',
      );
      // Lewat tengah malam WIB.
      expect(
        formatIndonesianDateTimeWib(DateTime.utc(2026, 12, 28, 17, 30)),
        '29 Desember 2026 • 00.30 WIB',
      );
    });
  });
}
