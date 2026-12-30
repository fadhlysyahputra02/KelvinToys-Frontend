import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/routes.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_client.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_locations_repository.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';
import 'package:kelvin_toys/features/warehouse/data/warehouse_repository.dart';
import 'package:kelvin_toys/features/warehouse/domain/warehouse_models.dart';
import 'package:kelvin_toys/features/warehouse/presentation/warehouse_checklist_detail_page.dart';
import 'package:kelvin_toys/features/warehouse/presentation/warehouse_home_page.dart';
import 'package:kelvin_toys/features/warehouse/presentation/warehouse_products_page.dart';

const _adminGudangUser = UserAccount(
  id: 3,
  name: 'Admin Gudang A',
  username: 'gudang_a',
  role: UserRole.warehouseAdmin,
  isActive: true,
  stockLocationId: 2,
  stockLocationName: 'A',
);

class _FakeAuthController extends AuthController {
  _FakeAuthController(this.user);

  final UserAccount user;

  @override
  AuthState build() => AuthAuthenticated(user);
}

void main() {
  group('role admin gudang', () {
    test('role warehouse lama dipetakan ke admin_gudang belum terikat', () {
      expect(UserRole.fromApiValue('warehouse'), UserRole.warehouseAdmin);
      expect(UserRole.warehouseAdmin.apiValue, 'admin_gudang');
      expect(UserRole.warehouseAdmin.displayLabel, 'Admin Gudang');
      expect(AppRoutes.homeFor(UserRole.warehouseAdmin), '/gudang/home');
      expect(
        AppRoutes.notificationsFor(UserRole.warehouseAdmin),
        '/gudang/notifikasi',
      );
      expect(UserRole.values, hasLength(3));
      expect(UserAccess.values, hasLength(2));
    });

    test('redirect internal dibatasi prefix role masing-masing', () {
      expect(
        AppRoutes.sanitizeInternalRedirect(
          '/gudang/checklist/7',
          role: UserRole.warehouseAdmin,
        ),
        '/gudang/checklist/7',
      );
      expect(
        AppRoutes.sanitizeInternalRedirect(
          '/admin/checklist-gudang/7',
          role: UserRole.administrator,
        ),
        '/admin/checklist-gudang/7',
      );
      // Path lama pengguna gudang dialihkan ke Akun Karyawan.
      expect(
        AppRoutes.sanitizeInternalRedirect(
          '/admin/pengguna-gudang',
          role: UserRole.administrator,
        ),
        '/admin/akun-karyawan',
      );
      // Admin Gudang tidak boleh diarahkan ke area admin/sales.
      expect(
        AppRoutes.sanitizeInternalRedirect(
          '/admin/barang',
          role: UserRole.warehouseAdmin,
        ),
        isNull,
      );
      expect(
        AppRoutes.sanitizeInternalRedirect(
          '/sales/pesanan',
          role: UserRole.warehouseAdmin,
        ),
        isNull,
      );
      expect(
        AppRoutes.sanitizeInternalRedirect(
          '/gudang/checklist/7',
          role: UserRole.sales,
        ),
        isNull,
      );
    });
  });

  group('model gudang', () {
    test('format qty dus/pcs', () {
      const product = WarehouseProduct(
        id: 1,
        itemCode: 'WH-001',
        name: 'Boneka',
        piecesPerBox: 12,
        sellableStock: 30,
        reservedStock: 0,
        tempReservedStock: 0,
        availableStock: 30,
        unsellableStock: 0,
        isActive: true,
        version: 1,
      );
      expect(product.formatQty(30), '2 dus 6 pcs');
      expect(product.formatQty(24), '2 dus');
      expect(product.formatQty(5), '5 pcs');
    });

    test('detail checklist terparse tanpa harga', () {
      final detail = WarehouseChecklistDetail.fromJson(<String, dynamic>{
        'order_id': 7,
        'order_number': 'ORD-7',
        'order_status': 'finalized',
        'customer_name_snapshot': 'Toko Pelanggan',
        'sales_owner': <String, dynamic>{'id': 3, 'name': 'Sales A'},
        'sale_number': 'INV-7',
        'finalized_at': '2026-12-20T10:00:00.000Z',
        'checklist': <String, dynamic>{
          'id': 1,
          'status': 'in_progress',
          'total_items': 1,
          'checked_items': 0,
          'completed_by': null,
          'completed_at': null,
        },
        'items': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 11,
            'product_id': 5,
            'item_code_snapshot': 'WH-001',
            'product_name_snapshot': 'Boneka',
            'input_quantity': 2,
            'input_unit': 'box',
            'snapshot_pieces_per_box': 12,
            'total_pieces': 24,
            'is_checked': false,
            'checked_by': null,
            'checked_at': null,
          },
        ],
      });
      expect(detail.summary.isFinalized, isTrue);
      expect(detail.summary.orderStatusLabel, 'Final / Lunas');
      expect(detail.items.single.qtyLabel, '2 dus (24 pcs • 12 pcs/dus)');
      expect(detail.allChecked, isFalse);
    });
  });

  group('repository checklist', () {
    test('centang item mengirim lokasi kelompoknya', () async {
      final client = _CapturingApiClient();
      final repository = ApiWarehouseRepository(apiClient: client);

      await repository.setItemChecked(
        orderId: 7,
        itemId: 11,
        isChecked: true,
        stockLocationId: 2,
      );

      expect(client.calls, ['PATCH /checklists/7/items/11']);
      expect(client.lastData, <String, dynamic>{
        'is_checked': true,
        'stock_location_id': 2,
      });
    });
  });

  group('halaman checklist gudang', () {
    testWidgets('centang item lalu tombol selesai aktif', (tester) async {
      // Layar tinggi supaya seluruh detail + tombol selesai terlihat.
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = _FakeWarehouseRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            warehouseRepositoryProvider.overrideWithValue(repository),
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_adminGudangUser),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: WarehouseChecklistDetailPage(orderId: 7)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('ORD-7'), findsOneWidget);
      expect(find.textContaining('0/2 item'), findsOneWidget);

      final completeButton = find.widgetWithText(
        FilledButton,
        'Centang semua item Stock Gudang Store untuk menyelesaikan (0/2)',
      );
      expect(completeButton, findsOneWidget);
      expect(tester.widget<FilledButton>(completeButton).onPressed, isNull);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(repository.checkedItemIds, [11]);
      expect(find.textContaining('1/2 item'), findsOneWidget);

      await tester.tap(find.byType(Checkbox).last);
      await tester.pumpAndSettle();
      final readyButton = find.widgetWithText(
        FilledButton,
        'Tandai Checklist Stock Gudang Store Selesai',
      );
      expect(readyButton, findsOneWidget);
      expect(tester.widget<FilledButton>(readyButton).onPressed, isNotNull);
    });

    testWidgets('admin utama bisa checklist semua lokasi', (tester) async {
      final repository = _FakeWarehouseRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            warehouseRepositoryProvider.overrideWithValue(repository),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: WarehouseChecklistDetailPage(orderId: 7, adminMode: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Admin Utama bisa checklist semua lokasi'),
        findsOneWidget,
      );
      for (final checkbox in tester.widgetList<Checkbox>(
        find.byType(Checkbox),
      )) {
        expect(checkbox.onChanged, isNotNull);
      }
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(repository.checkedItemIds, [11]);
    });
  });

  group('beranda gudang', () {
    testWidgets('kartu menu full width sejajar tepi halaman', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = _FakeWarehouseRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            warehouseRepositoryProvider.overrideWithValue(repository),
          ],
          child: const MaterialApp(home: Scaffold(body: WarehouseHomePage())),
        ),
      );
      await tester.pumpAndSettle();

      for (final title in [
        'Checklist Pengambilan',
        'Barang Gudang Luar',
        'Transfer Stok',
        'Notifikasi',
      ]) {
        final card = find.ancestor(
          of: find.text(title),
          matching: find.byType(Card),
        );
        expect(card, findsOneWidget);
        // Padding halaman mobile 12 kiri-kanan: kartu harus selebar
        // sisa layar dan mulai tepat di tepi kiri konten.
        expect(tester.getSize(card).width, closeTo(390 - 24, 0.1));
        expect(tester.getTopLeft(card).dx, closeTo(12, 0.1));
      }
      expect(find.byIcon(Icons.chevron_right_rounded), findsNWidgets(4));
      expect(find.textContaining('kelola qty stok'), findsNothing);
      expect(find.textContaining('Admin Utama ternotifikasi'), findsNothing);
    });

    testWidgets('titik dua kartu ringkasan checklist sejajar', (tester) async {
      final repository = _FakeWarehouseRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            warehouseRepositoryProvider.overrideWithValue(repository),
          ],
          child: const MaterialApp(
            home: Scaffold(body: WarehouseChecklistDetailPage(orderId: 7)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final colons = find.text(':');
      expect(colons, findsNWidgets(4));
      final positions = [
        for (var i = 0; i < 4; i++) tester.getTopLeft(colons.at(i)).dx,
      ];
      for (final x in positions) {
        expect(x, closeTo(positions.first, 0.1));
      }
      expect(find.text('Pelanggan'), findsOneWidget);
      // Label baris + chip status sama-sama bertuliskan Terkonfirmasi.
      expect(find.text('Terkonfirmasi'), findsNWidgets(2));
    });
  });

  group('halaman barang gudang luar', () {
    testWidgets('tampil qty tanpa harga dan naikkan qty dus+pcs langsung '
        'tersimpan', (tester) async {
      final repository = _FakeStockLocationsRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            stockLocationsRepositoryProvider.overrideWithValue(repository),
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_adminGudangUser),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: WarehouseProductsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('WH-001 — Boneka'), findsOneWidget);
      expect(find.textContaining('Rp'), findsNothing);
      expect(find.text('Edit Qty'), findsOneWidget);

      await tester.tap(find.text('Edit Qty'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Qty Gudang Luar'), findsOneWidget);

      // Stok awal 30 pcs = 2 dus 6 pcs; naikkan jadi 2 dus 10 pcs
      // = 34 pcs. Naik qty tetap langsung tersimpan; turun qty
      // menjadi pengajuan persetujuan (diuji di
      // lokasi_stok_transfer_gudang_test).
      final piecesField = find.widgetWithText(TextField, 'Pcs (sisa)');
      await tester.enterText(piecesField, '10');
      await tester.pump();
      expect(find.textContaining('Total qty baru: 34 pcs'), findsOneWidget);
      expect(find.text('Simpan Koreksi Qty'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Alasan (opsional)'),
        'Hitung fisik gudang luar',
      );
      await tester.tap(find.text('Simpan Koreksi Qty'));
      await tester.pumpAndSettle();

      expect(repository.lastSetQty, 34);
      expect(repository.lastSetQtyReason, 'Hitung fisik gudang luar');
    });

    testWidgets(
      'pagination simetris tidak terpotong dan tile stok sejajar di mobile',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final repository = _FakeStockLocationsRepository()
          ..productsPage = 2
          ..productsLastPage = 3
          ..productsTotal = 56;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              stockLocationsRepositoryProvider.overrideWithValue(repository),
              authControllerProvider.overrideWith(
                () => _FakeAuthController(_adminGudangUser),
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(body: WarehouseProductsPage()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Info halaman di tengah, kedua tombol sama lebar dan utuh
        // di dalam layar 360px (tidak terpotong kanan seperti dulu).
        expect(find.text('Halaman 2 dari 3'), findsOneWidget);
        expect(find.text('56 barang'), findsOneWidget);
        final previous = tester.getRect(
          find.byKey(const ValueKey('warehouse-pagination-previous')),
        );
        final next = tester.getRect(
          find.byKey(const ValueKey('warehouse-pagination-next')),
        );
        final info = tester.getRect(
          find.byKey(const ValueKey('warehouse-pagination-info')),
        );
        expect(previous.width, closeTo(next.width, 0.1));
        expect(previous.left, greaterThanOrEqualTo(0));
        expect(next.right, lessThanOrEqualTo(360));
        expect(info.center.dx, closeTo((previous.left + next.right) / 2, 1));
        expect(find.text('Sebelumnya'), findsOneWidget);
        expect(find.text('Berikutnya'), findsOneWidget);

        // Empat tile stok sama lebar (grid 2 kolom sejajar).
        for (final label in [
          'Stok fisik',
          'Tersedia',
          'Reservasi',
          'Tidak layak jual',
        ]) {
          expect(find.text(label), findsOneWidget);
        }
        final editQty = tester.getRect(
          find.widgetWithText(FilledButton, 'Edit Qty'),
        );
        expect(editQty.width, greaterThan(200));
      },
    );
  });
}

class _CapturingApiClient extends ApiClient {
  _CapturingApiClient()
    : super(config: AppConfig.fromRaw('http://localhost:8000/api/v1'));

  final List<String> calls = <String>[];
  Map<String, dynamic>? lastData;

  Map<String, dynamic> get _checklistEnvelope => <String, dynamic>{
    'success': true,
    'data': <String, dynamic>{
      'checklist_detail': <String, dynamic>{
        'order_id': 7,
        'order_number': 'ORD-7',
        'order_status': 'confirmed',
        'customer_name_snapshot': 'Toko Pelanggan',
        'checklist': <String, dynamic>{
          'id': 1,
          'status': 'in_progress',
          'total_items': 1,
          'checked_items': 1,
        },
        'items': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 11,
            'product_id': 5,
            'item_code_snapshot': 'WH-001',
            'product_name_snapshot': 'Boneka',
            'input_quantity': 1,
            'input_unit': 'pcs',
            'snapshot_pieces_per_box': 12,
            'total_pieces': 1,
            'is_checked': true,
          },
        ],
      },
    },
  };

  @override
  Future<dynamic> patch(
    String endpoint, {
    Object? data,
    bool notifyAuthFailure = true,
  }) async {
    calls.add('PATCH $endpoint');
    lastData = data as Map<String, dynamic>?;
    return _checklistEnvelope;
  }
}

class _FakeWarehouseRepository implements WarehouseRepository {
  final Set<int> _checked = <int>{};
  final List<int> checkedItemIds = <int>[];

  WarehouseChecklistDetail _detail() {
    WarehouseChecklistItem item(int id, String code) {
      return WarehouseChecklistItem(
        id: id,
        productId: id,
        itemCode: code,
        productName: 'Barang $code',
        inputQuantity: 1,
        inputUnit: 'box',
        snapshotPiecesPerBox: 12,
        totalPieces: 12,
        isChecked: _checked.contains(id),
        checkedBy: _checked.contains(id)
            ? const WarehouseActorRef(id: 3, name: 'Admin Gudang A')
            : null,
      );
    }

    final items = [item(11, 'WH-001'), item(12, 'WH-002')];
    return WarehouseChecklistDetail(
      summary: WarehouseChecklistSummary(
        orderId: 7,
        orderNumber: 'ORD-7',
        orderStatus: 'confirmed',
        customerName: 'Toko Pelanggan',
        status: _checked.isEmpty
            ? WarehouseChecklistStatus.pending
            : WarehouseChecklistStatus.inProgress,
        totalItems: items.length,
        checkedItems: _checked.length,
        salesOwner: const WarehouseActorRef(id: 3, name: 'Sales A'),
        saleNumber: 'INV-7',
        confirmedAt: DateTime(2026, 12, 20, 10),
      ),
      items: items,
    );
  }

  @override
  Future<WarehouseChecklistDetail> fetchChecklistDetail(int orderId) async =>
      _detail();

  @override
  Future<WarehouseChecklistDetail> setItemChecked({
    required int orderId,
    required int itemId,
    required bool isChecked,
    int? stockLocationId,
  }) async {
    if (isChecked) {
      _checked.add(itemId);
      checkedItemIds.add(itemId);
    } else {
      _checked.remove(itemId);
    }
    return _detail();
  }

  @override
  Future<WarehouseChecklistDetail> completeChecklist(
    int orderId, {
    int? stockLocationId,
  }) async => _detail();

  @override
  Future<WarehouseChecklistDetail> reopenChecklist(
    int orderId, {
    int? stockLocationId,
  }) async => _detail();

  @override
  Future<WarehousePageResult<WarehouseChecklistSummary>> fetchChecklists({
    String status = 'pending',
    String? search,
    int page = 1,
    int perPage = 25,
  }) async {
    return WarehousePageResult(
      items: [_detail().summary],
      pagination: const PaginationMeta(
        currentPage: 1,
        perPage: 25,
        total: 1,
        lastPage: 1,
      ),
    );
  }
}

class _FakeStockLocationsRepository implements StockLocationsRepository {
  int? lastSetQty;
  String? lastSetQtyReason;
  int productsPage = 1;
  int productsLastPage = 1;
  int productsTotal = 1;

  static const _product = WarehouseProduct(
    id: 1,
    itemCode: 'WH-001',
    name: 'Boneka',
    piecesPerBox: 12,
    sellableStock: 30,
    physicalStock: 30,
    reservedStock: 12,
    tempReservedStock: 0,
    availableStock: 18,
    unsellableStock: 2,
    isActive: true,
    version: 1,
    stockLocationId: 2,
    stockLocationName: 'A',
    inStockLocation: true,
  );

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
  }) async {
    return (
      items: const <WarehouseProduct>[_product],
      pagination: PaginationMeta(
        currentPage: productsPage,
        perPage: perPage,
        total: productsTotal,
        lastPage: productsLastPage,
      ),
      stockLocation: const StockLocation(
        id: 2,
        name: 'A',
        type: StockLocationType.external,
      ),
    );
  }

  @override
  Future<WarehouseProduct> setExternalWarehouseProductQty({
    required int productId,
    required int quantityPieces,
    String? reason,
  }) async {
    lastSetQty = quantityPieces;
    lastSetQtyReason = reason;
    return WarehouseProduct(
      id: _product.id,
      itemCode: _product.itemCode,
      name: _product.name,
      piecesPerBox: _product.piecesPerBox,
      sellableStock: quantityPieces,
      physicalStock: quantityPieces,
      reservedStock: _product.reservedStock,
      tempReservedStock: 0,
      availableStock: quantityPieces - _product.reservedStock,
      unsellableStock: _product.unsellableStock,
      isActive: true,
      version: _product.version + 1,
      stockLocationId: 2,
      stockLocationName: 'A',
      inStockLocation: true,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
