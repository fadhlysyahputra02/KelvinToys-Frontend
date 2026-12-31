import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kelvin_toys/app/routes.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/inventory/domain/inventory_product.dart';
import 'package:kelvin_toys/features/products/presentation/unified_products_page.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_locations_repository.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';
import 'package:kelvin_toys/features/stock_locations/presentation/stock_location_widgets.dart';
import 'package:kelvin_toys/features/warehouse/domain/warehouse_models.dart';
import 'package:kelvin_toys/features/warehouse/presentation/warehouse_products_page.dart';

/// Revisi screenshot web admin Barang & Stok + semantik stok gudang
/// luar sebagai koreksi gudang saja.
void main() {
  group('kolom Lokasi Stok tabel admin', () {
    InventoryProduct product(int id, String code) => InventoryProduct(
      id: id,
      itemCode: code,
      name: 'Barang $code',
      piecesPerBox: 12,
      sellingPricePiece: '10000',
      sellingPriceBox: '120000',
      sellableStock: 315,
      availableStock: 315,
      isActive: true,
      latestCostPiece: '8000',
      stockLocations: const <ProductStockLocation>[
        ProductStockLocation(
          id: 1,
          name: 'Store',
          type: StockLocationType.store,
          quantityPieces: 300,
          availablePieces: 300,
        ),
        ProductStockLocation(
          id: 2,
          name: 'A',
          type: StockLocationType.external,
          quantityPieces: 10,
          availablePieces: 10,
        ),
        ProductStockLocation(
          id: 3,
          name: 'B',
          type: StockLocationType.external,
          quantityPieces: 5,
          availablePieces: 5,
        ),
      ],
    );

    testWidgets('baris Store/Gudang Luar/Total tampil penuh, tidak overlap '
        'antar baris, tanpa label oranye per item, tabel full-width', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UnifiedProductsTable(
              items: [product(1, 'KT-001'), product(2, 'KT-002')],
              isAdmin: true,
              onOpenDetail: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Header kolom tetap ada, label oranye per item hilang.
      expect(find.text('Lokasi Stok'), findsOneWidget);
      expect(find.text('Lokasi stok'), findsNothing);
      expect(find.byIcon(Icons.warehouse_outlined), findsNothing);

      // Semua baris rincian kedua item tampil.
      expect(find.text('Store: 300 pcs'), findsNWidgets(2));
      expect(find.text('A: 10 pcs'), findsNWidgets(2));
      expect(find.textContaining('Gudang Luar'), findsNothing);
      expect(find.text('B: 5 pcs'), findsNWidgets(2));
      expect(find.text('Total: 315 pcs'), findsNWidgets(2));

      // Tidak overlap: urutan vertikal baris pertama utuh di atas
      // baris kedua, dan tiap baris rincian tidak saling menimpa.
      final storeFirst = tester.getRect(find.text('Store: 300 pcs').first);
      final luarAFirst = tester.getRect(find.text('A: 10 pcs').first);
      final luarBFirst = tester.getRect(find.text('B: 5 pcs').first);
      final totalFirst = tester.getRect(find.text('Total: 315 pcs').first);
      final storeSecond = tester.getRect(find.text('Store: 300 pcs').last);
      expect(storeFirst.bottom, lessThanOrEqualTo(luarAFirst.top));
      expect(luarAFirst.bottom, lessThanOrEqualTo(luarBFirst.top));
      expect(luarBFirst.bottom, lessThanOrEqualTo(totalFirst.top));
      expect(totalFirst.bottom, lessThanOrEqualTo(storeSecond.top));

      // Tinggi baris tabel cukup untuk 4 baris rincian + napas.
      final table = tester.widget<DataTable>(find.byType(DataTable));
      expect(table.dataRowMinHeight, greaterThanOrEqualTo(4 * 20 + 24));
      expect(table.dataRowMaxHeight, table.dataRowMinHeight);

      // Tabel direntangkan selebar area konten web.
      final cardRect = tester.getRect(find.byType(Card).first);
      expect(cardRect.width, greaterThan(1400));
    });

    testWidgets('rincian lokasi di card mobile tanpa label oranye', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: EdgeInsets.all(14),
              child: StockLocationBreakdown(
                locations: <ProductStockLocation>[
                  ProductStockLocation(
                    id: 1,
                    name: 'Store',
                    type: StockLocationType.store,
                    quantityPieces: 300,
                    availablePieces: 300,
                  ),
                  ProductStockLocation(
                    id: 2,
                    name: 'CC-02',
                    type: StockLocationType.external,
                    quantityPieces: 5,
                    availablePieces: 5,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.text('Lokasi stok'), findsNothing);
      expect(find.text('Store: 300 pcs'), findsOneWidget);
      expect(find.text('CC-02: 5 pcs'), findsOneWidget);
      expect(find.textContaining('Gudang Luar'), findsNothing);
      expect(find.text('Total: 305 pcs'), findsOneWidget);
      final store = tester.getRect(find.text('Store: 300 pcs'));
      final luar = tester.getRect(find.text('CC-02: 5 pcs'));
      final total = tester.getRect(find.text('Total: 305 pcs'));
      expect(store.bottom, lessThanOrEqualTo(luar.top));
      expect(luar.bottom, lessThanOrEqualTo(total.top));
      expect(tester.takeException(), isNull);
    });
  });

  group('parsing stok Store tersedia admin_gudang', () {
    Map<String, dynamic> baseJson() => <String, dynamic>{
      'id': 7,
      'item_code': 'KT-007',
      'name': 'Boneka',
      'pieces_per_box': 1,
      'sellable_stock': 10,
      'available_stock': 10,
      'is_active': true,
      'version': 1,
      'in_stock_location': true,
      'stock_location': <String, dynamic>{
        'id': 2,
        'name': 'A',
        'type': 'external',
      },
      'stock_locations': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 2,
          'name': 'A',
          'type': 'external',
          'quantity_pieces': 10,
          'available_pieces': 10,
        },
      ],
    };

    test('field kontrak store_available_pieces', () {
      final product = WarehouseProduct.fromJson(
        baseJson()..['store_available_pieces'] = 300,
      );
      expect(product.storeAvailablePieces, 300);
    });

    test('objek bersarang store_stock', () {
      final product = WarehouseProduct.fromJson(
        baseJson()
          ..['store_stock'] = <String, dynamic>{
            'available_pieces': 295,
            'physical_pieces': 300,
          },
      );
      expect(product.storeAvailablePieces, 295);
      expect(product.storePhysicalPieces, 300);
    });

    test('entri Store di stock_locations', () {
      final json = baseJson();
      (json['stock_locations'] as List).insert(0, <String, dynamic>{
        'id': 1,
        'name': 'Store',
        'type': 'store',
        'quantity_pieces': 300,
        'available_pieces': 280,
      });
      final product = WarehouseProduct.fromJson(json);
      expect(product.storeAvailablePieces, 280);
      expect(product.storePhysicalPieces, 300);
    });

    test('payload lama tanpa stok Store: null, bukan angka karangan', () {
      final product = WarehouseProduct.fromJson(baseJson());
      expect(product.storeAvailablePieces, isNull);
      expect(product.storePhysicalPieces, isNull);
    });
  });

  group('dialog koreksi qty gudang luar', () {
    Future<_FakeStockLocationsRepository> pumpPage(
      WidgetTester tester, {
      bool emptyRow = false,
    }) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = _FakeStockLocationsRepository()
        ..emptyInLocation = emptyRow;
      final router = GoRouter(
        initialLocation: AppRoutes.warehouseProducts,
        routes: [
          GoRoute(
            path: AppRoutes.warehouseProducts,
            builder: (context, state) =>
                const Scaffold(body: WarehouseProductsPage()),
          ),
          GoRoute(
            path: AppRoutes.warehouseStockTransfer,
            builder: (context, state) =>
                const Scaffold(body: Text('Transfer Stok')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            stockLocationsRepositoryProvider.overrideWithValue(repository),
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_adminGudangUser),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      return repository;
    }

    test('route lama dialihkan ke Transfer Stok', () {
      expect(
        AppRoutes.mapLegacyPath(
          '/gudang/pengajuan-perpindahan',
          role: UserRole.warehouseAdmin,
        ),
        AppRoutes.warehouseStockTransfer,
      );
      expect(AppRoutes.warehouseStockTransfer, '/gudang/transfer-stok');
      expect(
        AppRoutes.mapLegacyPath(
          '/riwayat-transfer/7',
          role: UserRole.administrator,
        ),
        AppRoutes.adminStockTransfer,
      );
    });

    testWidgets(
      'admin gudang tidak bisa tambah barang, pengajuan koreksi qty jalan',
      (tester) async {
        final repository = await pumpPage(tester);
        // Item baru masuk gudang luar lewat Kirim ke Gudang Luar dari Store Admin Utama:
        // tidak ada tombol/dialog tambah barang, dan barang katalog yang
        // belum ada di gudang ini tidak ditampilkan untuk ditambahkan.
        expect(find.text('Tambah Barang'), findsNothing);
        expect(find.text('Tambah Barang ke Gudang Luar'), findsNothing);
        expect(find.text('Mobil'), findsNothing);
        // Koreksi qty item yang sudah ada di gudang ini tetap bisa,
        // tanpa paragraf penjelasan panjang di dialog.
        expect(find.text('Hapus Baris (Koreksi ke 0)'), findsNothing);
        await tester.tap(find.text('Edit Qty'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('tidak menarik/mengembalikan Store'),
          findsNothing,
        );
        final piecesField = find.widgetWithText(TextField, 'Pcs (sisa)');
        await tester.enterText(piecesField, '4');
        await tester.pump();
        expect(find.textContaining('Total qty baru: 4 pcs'), findsOneWidget);
        expect(
          find.textContaining('Stok belum berubah sampai Admin Utama'),
          findsOneWidget,
        );
        // Tanpa alasan tombol pengajuan nonaktif.
        final submitButton = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Ajukan Persetujuan'),
        );
        expect(submitButton.onPressed, isNull);
        await tester.enterText(
          find.byKey(const ValueKey('edit-qty-reason')),
          'Hasil opname',
        );
        await tester.pump();
        await tester.tap(find.text('Ajukan Persetujuan'));
        await tester.pumpAndSettle();
        expect(repository.setQtyCalls, 1);
        expect(repository.lastSetQty, 4);
      },
    );

    testWidgets('edit qty turun: pengajuan persetujuan terkirim', (
      tester,
    ) async {
      final repository = await pumpPage(tester);
      await tester.tap(find.text('Edit Qty'));
      await tester.pumpAndSettle();
      final piecesField = find.widgetWithText(TextField, 'Pcs (sisa)');
      await tester.enterText(piecesField, '4');
      await tester.pump();
      expect(find.textContaining('Total qty baru: 4 pcs'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('edit-qty-reason')),
        'Koreksi rusak',
      );
      await tester.pump();
      await tester.tap(find.text('Ajukan Persetujuan'));
      await tester.pumpAndSettle();
      expect(repository.setQtyCalls, 1);
      expect(repository.lastSetQty, 4);
    });

    testWidgets('tanpa hapus baris dan edit qty ke 0 ditolak', (tester) async {
      final repository = await pumpPage(tester);
      // Tombol Hapus Baris (Koreksi ke 0) sudah tidak ada.
      expect(find.text('Hapus Baris (Koreksi ke 0)'), findsNothing);
      expect(find.textContaining('Hapus Baris'), findsNothing);
      await tester.tap(find.text('Edit Qty'));
      await tester.pumpAndSettle();
      final piecesField = find.widgetWithText(TextField, 'Pcs (sisa)');
      await tester.enterText(piecesField, '0');
      await tester.pump();
      expect(find.textContaining('Qty tidak boleh 0'), findsOneWidget);
      expect(find.textContaining('minimal disisakan 1 pcs'), findsOneWidget);
      final saveButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Ajukan Persetujuan'),
      );
      expect(saveButton.onPressed, isNull);
      await tester.tap(find.text('Ajukan Persetujuan'));
      await tester.pumpAndSettle();
      expect(repository.setQtyCalls, 0);
      // Qty 1 tetap bisa diajukan dengan alasan.
      await tester.enterText(piecesField, '1');
      await tester.enterText(
        find.byKey(const ValueKey('edit-qty-reason')),
        'Sisa 1 pcs',
      );
      await tester.pump();
      await tester.tap(find.text('Ajukan Persetujuan'));
      await tester.pumpAndSettle();
      expect(repository.setQtyCalls, 1);
      expect(repository.lastSetQty, 1);
    });
  });
}

const _adminGudangUser = UserAccount(
  id: 9,
  name: 'Admin Luar A',
  username: 'luar_a',
  role: UserRole.warehouseAdmin,
  isActive: true,
  storeId: 1,
  stockLocationId: 2,
  stockLocationName: 'A',
  stockLocationType: 'external',
);

class _FakeAuthController extends AuthController {
  _FakeAuthController(this.user);

  final UserAccount user;

  @override
  AuthState build() => AuthAuthenticated(user);
}

class _FakeStockLocationsRepository implements StockLocationsRepository {
  int setQtyCalls = 0;
  int? lastSetQty;

  /// `true` = baris gudang luar qty 0 existing (hanya boleh dinaikkan).
  bool emptyInLocation = false;

  static const _inLocation = WarehouseProduct(
    id: 1,
    itemCode: 'KT-001',
    name: 'Boneka',
    piecesPerBox: 1,
    sellableStock: 10,
    physicalStock: 10,
    reservedStock: 0,
    tempReservedStock: 0,
    availableStock: 10,
    unsellableStock: 0,
    isActive: true,
    version: 1,
    stockLocationId: 2,
    stockLocationName: 'A',
    inStockLocation: true,
    storeAvailablePieces: 300,
    storePhysicalPieces: 300,
  );

  static const _emptyInLocation = WarehouseProduct(
    id: 1,
    itemCode: 'KT-001',
    name: 'Boneka',
    piecesPerBox: 1,
    sellableStock: 0,
    physicalStock: 0,
    reservedStock: 0,
    tempReservedStock: 0,
    availableStock: 0,
    unsellableStock: 0,
    isActive: true,
    version: 1,
    stockLocationId: 2,
    stockLocationName: 'A',
    inStockLocation: true,
    storeAvailablePieces: 300,
    storePhysicalPieces: 300,
  );

  static const _catalog = WarehouseProduct(
    id: 2,
    itemCode: 'KT-002',
    name: 'Mobil',
    piecesPerBox: 1,
    sellableStock: 0,
    reservedStock: 0,
    tempReservedStock: 0,
    availableStock: 0,
    unsellableStock: 0,
    isActive: true,
    version: 1,
    inStockLocation: false,
    storeAvailablePieces: 300,
    storePhysicalPieces: 300,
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
      items: <WarehouseProduct>[
        if (emptyInLocation) _emptyInLocation else _inLocation,
        _catalog,
      ],
      pagination: const PaginationMeta(
        currentPage: 1,
        perPage: 25,
        total: 2,
        lastPage: 1,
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
    setQtyCalls++;
    lastSetQty = quantityPieces;
    return WarehouseProduct(
      id: _inLocation.id,
      itemCode: _inLocation.itemCode,
      name: _inLocation.name,
      piecesPerBox: 1,
      sellableStock: quantityPieces,
      physicalStock: quantityPieces,
      reservedStock: 0,
      tempReservedStock: 0,
      availableStock: quantityPieces,
      unsellableStock: 0,
      isActive: true,
      version: 2,
      stockLocationId: 2,
      stockLocationName: 'A',
      inStockLocation: true,
      storeAvailablePieces: 306,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
