import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/features/printer/data/pdf_preview_zoom_store.dart';
import 'package:kelvin_toys/features/printer/presentation/pdf_format_preview.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';

class _FakeZoomStore implements PdfPreviewZoomStore {
  _FakeZoomStore(this.saved);

  double? saved;
  int saveCalls = 0;

  @override
  Future<double?> readZoom() async => saved;

  @override
  Future<void> saveZoom(double zoom) async {
    saveCalls++;
    saved = zoom;
  }
}

Widget _preview(_FakeZoomStore store) {
  return ProviderScope(
    overrides: [pdfPreviewZoomStoreProvider.overrideWithValue(store)],
    child: MaterialApp(
      home: Scaffold(
        body: PdfFormatPreview(
          bytes: Uint8List.fromList(<int>[37, 80, 68, 70]),
          pageCount: 1,
          useNativePdfPreview: false,
          showZoomSlider: true,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('zoom slide tersimpan dipulihkan saat pratinjau dibuka lagi', (
    tester,
  ) async {
    // Nilai dari sesi/browser sebelumnya (reload/hard reload).
    final store = _FakeZoomStore(1.5);
    await tester.pumpWidget(_preview(store));
    await tester.pumpAndSettle();

    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('150%'), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 1.5);

    // Geser memperkecil: nilai baru langsung tersimpan persisten.
    await tester.drag(find.byType(Slider), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(store.saveCalls, greaterThan(0));
    expect(store.saved, lessThan(1.5));
    final percent = '${(store.saved! * 100).round()}%';
    expect(find.text(percent), findsOneWidget);

    // Tutup lalu buka lagi (simulasi reload): zoom terakhir kembali.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_preview(store));
    await tester.pumpAndSettle();
    expect(find.text(percent), findsOneWidget);
    expect(
      tester.widget<Slider>(find.byType(Slider)).value,
      closeTo(store.saved!, 0.001),
    );
  });

  test('label checklist gudang luar cukup Stock Gudang nama gudang', () {
    expect(
      stockLocationReceiptLabel(
        type: StockLocationType.external,
        name: 'CC-02',
        backendLabel: 'Stock Gudang Luar CC-02',
      ),
      'Stock Gudang CC-02',
    );
    expect(
      stockLocationReceiptLabel(
        type: StockLocationType.external,
        name: 'Gudang Luar CC-02',
      ),
      'Stock Gudang CC-02',
    );
    expect(
      stockLocationReceiptLabel(
        type: StockLocationType.external,
        backendLabel: 'Stock Gudang Luar CC-02',
      ),
      'Stock Gudang CC-02',
    );
    expect(
      stockLocationReceiptLabel(type: StockLocationType.store, name: 'Store'),
      'Stock Gudang Store',
    );
  });
}
