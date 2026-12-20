import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/features/products/data/product_import_repository.dart';
import 'package:kelvin_toys/features/products/domain/product_import.dart';
import 'package:kelvin_toys/features/products/presentation/product_import_page.dart';

class _FakeImportRepository implements ProductImportRepository {
  int templateCalls = 0;
  int previewCalls = 0;
  int importCalls = 0;
  ProductImportMode? lastPreviewMode;
  String? lastIdempotencyKey;

  ProductImportReport _report({required bool executed}) {
    return ProductImportReport(
      mode: ProductImportMode.skipDuplicates,
      fileName: 'barang.xlsx',
      importId: executed ? 7 : null,
      summary: const ProductImportSummary(
        totalRows: 3,
        create: 1,
        update: 0,
        skipped: 1,
        failed: 1,
        initialStockRows: 1,
        initialStockPieces: 24,
      ),
      rows: [
        ProductImportRow(
          rowNumber: 2,
          itemCode: 'BNK-001',
          name: 'Boneka Beruang',
          status: executed
              ? ProductImportRowStatus.created
              : ProductImportRowStatus.readyCreate,
          messages: executed ? const ['Barang berhasil dibuat.'] : const [],
          warnings: const [],
          data: const ProductImportRowData(
            piecesPerBox: 12,
            sellingPricePiece: '25000.00',
            sellingPriceBox: null,
            latestCostPiece: '15000.00',
            initialStockPieces: 24,
            isActive: true,
          ),
        ),
        const ProductImportRow(
          rowNumber: 3,
          itemCode: 'BNK-002',
          name: 'Sudah Ada',
          status: ProductImportRowStatus.skipped,
          messages: ['Kode barang sudah ada di toko ini; baris dilewati.'],
          warnings: [],
          data: null,
        ),
        const ProductImportRow(
          rowNumber: 4,
          itemCode: null,
          name: 'Tanpa Kode',
          status: ProductImportRowStatus.failed,
          messages: ['Kode Barang wajib diisi.'],
          warnings: [],
          data: null,
        ),
      ],
    );
  }

  @override
  Future<Uint8List> downloadTemplate() async {
    templateCalls++;
    return Uint8List.fromList(<int>[1, 2, 3]);
  }

  @override
  Future<ProductImportReport> preview({
    required String fileName,
    required Uint8List fileBytes,
    required ProductImportMode mode,
  }) async {
    previewCalls++;
    lastPreviewMode = mode;
    return _report(executed: false);
  }

  @override
  Future<ProductImportReport> importProducts({
    required String fileName,
    required Uint8List fileBytes,
    required ProductImportMode mode,
    required String idempotencyKey,
  }) async {
    importCalls++;
    lastIdempotencyKey = idempotencyKey;
    return _report(executed: true);
  }
}

class _FakeFileDelegate implements ProductImportFileDelegate {
  PickedImportFile? nextFile = PickedImportFile(
    name: 'barang.xlsx',
    bytes: Uint8List.fromList(<int>[9, 9, 9]),
  );
  Uint8List? savedTemplate;

  @override
  Future<PickedImportFile?> pickSpreadsheet() async => nextFile;

  @override
  Future<bool> saveTemplate(Uint8List bytes) async {
    savedTemplate = bytes;
    return true;
  }
}

Widget _app(_FakeImportRepository repo, _FakeFileDelegate delegate) {
  return ProviderScope(
    overrides: [
      productImportRepositoryProvider.overrideWithValue(repo),
      productImportFileDelegateProvider.overrideWithValue(delegate),
    ],
    child: const MaterialApp(home: ProductImportPage()),
  );
}

void main() {
  group('ProductImportReport.fromJson', () {
    test('parses preview contract from backend', () {
      final report = ProductImportReport.fromJson(<String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'mode': 'update_existing',
          'file_name': 'barang.xlsx',
          'summary': <String, dynamic>{
            'total_rows': 2,
            'create': 1,
            'update': 1,
            'skipped': 0,
            'failed': 0,
            'initial_stock_rows': 1,
            'initial_stock_pieces': 12,
          },
          'rows': <dynamic>[
            <String, dynamic>{
              'row': 2,
              'item_code': 'BNK-001',
              'name': 'Boneka',
              'status': 'ready_create',
              'messages': <String>[],
              'warnings': <String>['Harga jual di bawah modal.'],
              'data': <String, dynamic>{
                'pieces_per_box': 12,
                'selling_price_piece': '25000.00',
                'selling_price_box': null,
                'latest_cost_piece': '15000.00',
                'initial_stock_box': 1,
                'initial_stock_pcs': 0,
                'initial_stock_pieces': 12,
                'is_active': true,
              },
            },
          ],
        },
      });

      expect(report.mode, ProductImportMode.updateExisting);
      expect(report.summary.readyCount, 2);
      expect(report.rows.single.rowNumber, 2);
      expect(report.rows.single.status, ProductImportRowStatus.readyCreate);
      expect(report.rows.single.data?.initialStockPieces, 12);
    });
  });

  group('ProductImportPage', () {
    testWidgets('download template, pick file, preview, import, report', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final repo = _FakeImportRepository();
      final delegate = _FakeFileDelegate();
      await tester.pumpWidget(_app(repo, delegate));
      await tester.pumpAndSettle();

      expect(find.text('Import Barang dari Excel'), findsOneWidget);
      expect(find.text('Tambah saja (duplikat dilewati)'), findsOneWidget);

      // Unduh template.
      await tester.tap(find.text('Unduh Template Excel'));
      await tester.pumpAndSettle();
      expect(repo.templateCalls, 1);
      expect(delegate.savedTemplate, isNotNull);

      // Pilih file.
      await tester.tap(find.text('Pilih File'));
      await tester.pumpAndSettle();
      expect(find.textContaining('barang.xlsx'), findsWidgets);

      // Import belum bisa sebelum pratinjau.
      final importButton = find.ancestor(
        of: find.text('Import Sekarang'),
        matching: find.bySubtype<FilledButton>(),
      );
      expect(tester.widget<FilledButton>(importButton).onPressed, isNull);

      // Pratinjau.
      await tester.tap(find.text('Pratinjau & Validasi'));
      await tester.pumpAndSettle();
      expect(repo.previewCalls, 1);
      expect(repo.lastPreviewMode, ProductImportMode.skipDuplicates);
      expect(find.text('Hasil pratinjau'), findsOneWidget);
      expect(find.text('1 siap dibuat'), findsOneWidget);
      expect(find.textContaining('Kode Barang wajib diisi.'), findsOneWidget);
      expect(find.textContaining('Baris 4'), findsOneWidget);

      // Import dengan konfirmasi.
      await tester.ensureVisible(importButton);
      await tester.tap(importButton);
      await tester.pumpAndSettle();
      expect(find.text('Import barang sekarang?'), findsOneWidget);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Import Sekarang').last,
      );
      await tester.pumpAndSettle();

      expect(repo.importCalls, 1);
      expect(repo.lastIdempotencyKey, isNotNull);
      expect(repo.lastIdempotencyKey!.length, greaterThanOrEqualTo(8));
      expect(find.text('Laporan hasil import'), findsOneWidget);
      expect(find.text('1 dibuat'), findsOneWidget);
      expect(find.textContaining('Barang berhasil dibuat.'), findsOneWidget);
      expect(find.text('Lihat Barang & Stok'), findsOneWidget);
    });

    testWidgets('oversized file is rejected before preview', (tester) async {
      tester.view.physicalSize = const Size(1400, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final repo = _FakeImportRepository();
      final delegate = _FakeFileDelegate()
        ..nextFile = PickedImportFile(
          name: 'besar.xlsx',
          bytes: Uint8List(ApiProductImportRepository.maxFileBytes + 1),
        );
      await tester.pumpWidget(_app(repo, delegate));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pilih File'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Ukuran file maksimal 5 MB'), findsOneWidget);
      expect(repo.previewCalls, 0);
    });
  });
}
