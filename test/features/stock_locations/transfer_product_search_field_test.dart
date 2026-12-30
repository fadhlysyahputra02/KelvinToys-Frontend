import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/features/products/data/products_repository.dart';
import 'package:kelvin_toys/features/products/domain/product.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';
import 'package:kelvin_toys/features/stock_locations/presentation/widgets/transfer_product_search_field.dart';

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

  testWidgets('hasil kosong menampilkan pesan tidak ditemukan', (
    tester,
  ) async {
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
                (p) =>
                    p.itemCode.contains(search) || p.name.contains(search),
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
