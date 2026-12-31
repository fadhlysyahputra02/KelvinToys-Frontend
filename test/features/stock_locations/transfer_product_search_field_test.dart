import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/features/products/data/products_repository.dart';
import 'package:kelvin_toys/features/products/domain/product.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_locations_repository.dart';
import 'package:kelvin_toys/features/stock_locations/presentation/widgets/transfer_product_search_field.dart';
import 'package:kelvin_toys/features/stock_locations/presentation/widgets/warehouse_transfer_product_search_field.dart';
import 'package:kelvin_toys/features/warehouse/domain/warehouse_models.dart';

void main() {
  testWidgets(
    'search debounce, 10 item per halaman, scroll muat halaman berikutnya',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _FakeProductsRepository();
      Product? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: TransferProductSearchField(
                repository: repo,
                warehouseId: 2,
                warehouseLabel: 'Gudang CC-02',
                supplier: false,
                onChanged: (p) => selected = p,
              ),
            ),
          ),
        ),
      );

      // Fokus membuka hasil halaman pertama: tepat 10 diminta ke server.
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(repo.calls, hasLength(1));
      expect(repo.calls.single.perPage, 10);
      expect(repo.calls.single.page, 1);
      expect(find.textContaining('Menampilkan 10 dari 25'), findsOneWidget);
      expect(find.textContaining('Tersedia Gudang CC-02: 7 pcs'), findsWidgets);

      // Scroll daftar hasil ke bawah memuat halaman 2 (10 berikutnya).
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(repo.calls, hasLength(2));
      expect(repo.calls.last.page, 2);
      expect(repo.calls.last.perPage, 10);
      expect(find.textContaining('Menampilkan 20 dari 25'), findsOneWidget);

      // Ketik kata kunci: debounce, lalu search reset ke halaman 1.
      await tester.enterText(find.byType(TextField), 'KT-02');
      await tester.pump(const Duration(milliseconds: 100));
      expect(repo.calls, hasLength(2), reason: 'belum debounce');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(repo.calls, hasLength(3));
      expect(repo.calls.last.search, 'KT-02');
      expect(repo.calls.last.page, 1);
      expect(find.textContaining('KT-020 — Barang 20'), findsOneWidget);

      // Pilih hasil: callback terisi dan stok lokasi tampil di bawah field.
      await tester.tap(find.textContaining('KT-020 — Barang 20'));
      await tester.pumpAndSettle();
      expect(selected?.id, 20);
      expect(find.text('Tersedia Gudang CC-02: 7 pcs'), findsOneWidget);
    },
  );

  testWidgets('hasil kosong menampilkan pesan tidak ditemukan', (tester) async {
    final repo = _FakeProductsRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TransferProductSearchField(
            repository: repo,
            warehouseId: 2,
            warehouseLabel: 'Gudang CC-02',
            supplier: true,
            onChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'tidak-ada');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Barang tidak ditemukan.'), findsOneWidget);
  });
  testWidgets('picker admin gudang: search server gudang tugasnya, 10 item per '
      'halaman, scroll muat berikutnya, stok tersedia tampil', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FakeWarehouseProductsRepository();
    WarehouseProduct? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: WarehouseTransferProductSearchField(
              repository: repo,
              warehouseLabel: 'Gudang CC-02',
              onChanged: (p) => selected = p,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(repo.calls, hasLength(1));
    expect(repo.calls.single.perPage, 10);
    expect(repo.calls.single.page, 1);
    expect(repo.calls.single.hasStock, isTrue);
    expect(find.textContaining('Menampilkan 10 dari 25'), findsOneWidget);
    expect(find.textContaining('Tersedia Gudang CC-02: 7 pcs'), findsWidgets);

    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(repo.calls, hasLength(2));
    expect(repo.calls.last.page, 2);
    expect(repo.calls.last.perPage, 10);
    expect(find.textContaining('Menampilkan 20 dari 25'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'KT-02');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(repo.calls.last.search, 'KT-02');
    expect(repo.calls.last.page, 1);
    await tester.tap(find.textContaining('KT-020 — Barang 20'));
    await tester.pumpAndSettle();
    expect(selected?.id, 20);
    expect(find.text('Tersedia Gudang CC-02: 7 pcs'), findsOneWidget);
  });
  testWidgets('klik lambat di dropdown tetap memilih barang (regresi web)',
      (tester) async {
    final repo = _FakeProductsRepository();
    Product? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TransferProductSearchField(
            repository: repo,
            warehouseId: 2,
            warehouseLabel: 'Gudang CC-02',
            supplier: true,
            onChanged: (p) => selected = p,
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'KT-020');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    // Pointer turun, tahan lebih lama dari jeda tutup panel lama
    // (150ms), baru naik: barang tetap harus terpilih.
    final gesture = await tester.startGesture(
      tester.getCenter(find.textContaining('KT-020 — Barang 20')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(selected?.id, 20);
  });

  testWidgets('klik lambat picker admin gudang tetap memilih barang',
      (tester) async {
    final repo = _FakeWarehouseProductsRepository();
    WarehouseProduct? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WarehouseTransferProductSearchField(
            repository: repo,
            warehouseLabel: 'Gudang CC-02',
            onChanged: (p) => selected = p,
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'KT-020');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getCenter(find.textContaining('KT-020 — Barang 20')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(selected?.id, 20);
  });
}

class _WarehouseCall {
  const _WarehouseCall({
    required this.page,
    required this.perPage,
    this.search,
    this.hasStock,
  });
  final int page;
  final int perPage;
  final String? search;
  final bool? hasStock;
}

class _FakeWarehouseProductsRepository implements StockLocationsRepository {
  final calls = <_WarehouseCall>[];

  static final _all = [
    for (var i = 1; i <= 25; i++)
      WarehouseProduct(
        id: i,
        itemCode: 'KT-${i.toString().padLeft(3, '0')}',
        name: 'Barang $i',
        piecesPerBox: 12,
        sellableStock: 9,
        physicalStock: 9,
        reservedStock: 2,
        tempReservedStock: 0,
        availableStock: 7,
        unsellableStock: 0,
        isActive: true,
        version: 1,
        stockLocationId: 2,
        inStockLocation: true,
      ),
  ];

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
    calls.add(
      _WarehouseCall(
        page: page,
        perPage: perPage,
        search: search,
        hasStock: hasStock,
      ),
    );
    final filtered = search == null
        ? _all
        : _all
              .where(
                (p) => p.itemCode.contains(search) || p.name.contains(search),
              )
              .toList();
    final start = (page - 1) * perPage;
    final items = filtered.skip(start).take(perPage).toList();
    return (
      items: items,
      pagination: PaginationMeta(
        currentPage: page,
        perPage: perPage,
        total: filtered.length,
        lastPage: filtered.isEmpty
            ? 1
            : (filtered.length + perPage - 1) ~/ perPage,
      ),
      stockLocation: const StockLocation(
        id: 2,
        name: 'CC-02',
        type: StockLocationType.external,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Call {
  const _Call({required this.page, required this.perPage, this.search});
  final int page;
  final int perPage;
  final String? search;
}

class _FakeProductsRepository implements ProductsRepository {
  final calls = <_Call>[];

  static final _all = [
    for (var i = 1; i <= 25; i++)
      Product(
        id: i,
        itemCode: 'KT-${i.toString().padLeft(3, '0')}',
        name: 'Barang $i',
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
    calls.add(_Call(page: page, perPage: perPage, search: search));
    expect(isActive, isTrue);
    final filtered = search == null
        ? _all
        : _all
              .where(
                (p) => p.itemCode.contains(search) || p.name.contains(search),
              )
              .toList();
    final start = (page - 1) * perPage;
    final items = filtered.skip(start).take(perPage).toList();
    return ProductPageResult(
      items: items,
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