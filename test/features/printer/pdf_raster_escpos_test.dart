import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/features/printer/data/pdf_raster_escpos.dart';

PdfRasterPage _page({
  required int width,
  required int height,
  required bool Function(int x, int y) black,
  int gray = 0,
}) {
  final pixels = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final v = black(x, y) ? gray : 255;
      final offset = (y * width + x) * 4;
      pixels[offset] = v;
      pixels[offset + 1] = v;
      pixels[offset + 2] = v;
      pixels[offset + 3] = 255;
    }
  }
  return PdfRasterPage(width: width, height: height, pixels: pixels);
}

/// Parses GS v 0 chunks: returns (bytesPerRow, rows) per chunk and
/// asserts the stream is exactly the chunks, nothing else.
List<(int, int)> _chunks(Uint8List bytes) {
  final result = <(int, int)>[];
  var offset = 0;
  while (offset < bytes.length) {
    expect(bytes.sublist(offset, offset + 4), <int>[0x1D, 0x76, 0x30, 0x00]);
    final bytesPerRow = bytes[offset + 4] | (bytes[offset + 5] << 8);
    final rows = bytes[offset + 6] | (bytes[offset + 7] << 8);
    result.add((bytesPerRow, rows));
    offset += 8 + bytesPerRow * rows;
  }
  expect(offset, bytes.length);
  return result;
}

void main() {
  group('rasterDotsForPaperWidthMm', () {
    test('80 mm is 576 dots and 58 mm is 384 dots', () {
      expect(rasterDotsForPaperWidthMm(80), 576);
      expect(rasterDotsForPaperWidthMm(58), 384);
    });

    test('custom widths are proportional, multiple of 8, capped', () {
      expect(rasterDotsForPaperWidthMm(72), 520);
      expect(rasterDotsForPaperWidthMm(60) % 8, 0);
      expect(rasterDotsForPaperWidthMm(100), 576);
      expect(rasterDotsForPaperWidthMm(220), 576);
      expect(rasterDotsForPaperWidthMm(48), greaterThanOrEqualTo(192));
    });

    test('render dpi maps page width 1:1 to head dot width', () {
      final dpi80 = rasterRenderDpi(widthMm: 80, dots: 576);
      // Rendered page matches the 576-dot head width 1:1 (no fractional blur).
      expect(80 / 25.4 * dpi80, closeTo(576, 1));
      final dpi58 = rasterRenderDpi(widthMm: 58, dots: 384);
      expect(58 / 25.4 * dpi58, closeTo(384, 1));
    });

    test(
      'packRasterPage preserves crisp 1px alternating lines at 1:1 width',
      () {
        final page = _page(width: 576, height: 4, black: (x, y) => x.isEven);
        final bytes = packRasterPage(page, targetDots: 576);
        final chunks = _chunks(bytes);
        expect(chunks, hasLength(1));
        // Alternating black/white pixels (10101010 = 0xAA) stay sharp.
        final firstRow = bytes.sublist(8, 8 + 72);
        expect(firstRow.every((b) => b == 0xAA), isTrue);
      },
    );

    test('packRasterPage center-crops +/-1px width rounding without blur', () {
      // 578 px source (1px white margin each side + sharp 576px pattern).
      final page = _page(
        width: 578,
        height: 4,
        black: (x, y) => x >= 1 && x < 577 && (x - 1).isEven,
      );
      final bytes = packRasterPage(page, targetDots: 576);
      final chunks = _chunks(bytes);
      expect(chunks, hasLength(1));
      final firstRow = bytes.sublist(8, 8 + 72);
      expect(firstRow.every((b) => b == 0xAA), isTrue);
    });
  });

  group('packRasterPage', () {
    test('header, row bytes, and MSB-first black bits', () {
      // Source already at target width: black left half.
      final page = _page(width: 576, height: 40, black: (x, y) => x < 288);
      final bytes = packRasterPage(page, targetDots: 576);
      final chunks = _chunks(bytes);
      expect(chunks, hasLength(1));
      expect(chunks.single.$1, 72); // 576 / 8 bytes per row
      // First data row: 36 black bytes then 36 white bytes.
      final row = bytes.sublist(8, 8 + 72);
      expect(row.take(36), everyElement(0xFF));
      expect(row.skip(36), everyElement(0x00));
    });

    test('58 mm packs 48 bytes per row', () {
      final page = _page(width: 384, height: 20, black: (x, y) => true);
      final bytes = packRasterPage(page, targetDots: 384);
      expect(_chunks(bytes).single.$1, 48);
    });

    test('downscale averages: thin black line survives threshold', () {
      // 2x source with a 2px black horizontal line.
      final page = _page(
        width: 1152,
        height: 200,
        black: (x, y) => y >= 100 && y < 102,
      );
      final bytes = packRasterPage(page, targetDots: 576);
      final chunks = _chunks(bytes);
      final totalRows = chunks.fold<int>(0, (sum, c) => sum + c.$2);
      expect(totalRows, lessThan(100)); // blank rows trimmed
      // Some row is fully black.
      var foundBlackRow = false;
      for (var i = 8; i + 72 <= bytes.length; i++) {
        if (bytes.sublist(i, i + 72).every((b) => b == 0xFF)) {
          foundBlackRow = true;
          break;
        }
      }
      expect(foundBlackRow, isTrue);
    });

    test('light gray footer text prints black, near-white does not', () {
      final grayText = _page(
        width: 576,
        height: 30,
        black: (x, y) => y >= 10 && y < 20,
        gray: 140,
      );
      final grayBytes = packRasterPage(grayText, targetDots: 576);
      expect(grayBytes.skip(8).any((b) => b != 0), isTrue);

      final nearWhite = _page(
        width: 576,
        height: 30,
        black: (x, y) => y >= 10 && y < 20,
        gray: 240,
      );
      final whiteBytes = packRasterPage(nearWhite, targetDots: 576);
      expect(whiteBytes.skip(8).every((b) => b == 0), isTrue);
    });

    test('tall checklist chunks at 256 rows, nothing dropped', () {
      // Content over the full height so trimming cannot hide rows.
      final page = _page(width: 576, height: 700, black: (x, y) => x == 0);
      final bytes = packRasterPage(page, targetDots: 576);
      final chunks = _chunks(bytes);
      expect(chunks.map((c) => c.$2), <int>[256, 256, 188]);
      expect(chunks.every((c) => c.$1 == 72), isTrue);
    });
  });

  group('buildPdfRasterEscPosBytes', () {
    test('init, page raster, feed and cut per page in order', () async {
      final rasterizer = _StubRasterizer(
        pages: <PdfRasterPage>[
          _page(width: 576, height: 30, black: (x, y) => y < 10),
          _page(width: 576, height: 30, black: (x, y) => y < 10),
        ],
      );
      final bytes = await buildPdfRasterEscPosBytes(
        pdfBytes: Uint8List.fromList('%PDF-fake'.codeUnits),
        paperWidthMm: 80,
        rasterizer: rasterizer,
      );
      expect(bytes.take(5), <int>[0x1B, 0x40, 0x1B, 0x61, 0x00]);
      var cuts = 0;
      var rasterHeaders = 0;
      for (var i = 0; i + 3 <= bytes.length; i++) {
        if (bytes[i] == 0x1D && bytes[i + 1] == 0x56 && bytes[i + 2] == 0x00) {
          cuts++;
        }
        if (bytes[i] == 0x1D &&
            bytes[i + 1] == 0x76 &&
            bytes[i + 2] == 0x30 &&
            bytes[i + 3] == 0x00) {
          rasterHeaders++;
        }
      }
      expect(cuts, 2);
      expect(rasterHeaders, 2);
      expect(rasterizer.lastDpi, rasterRenderDpi(widthMm: 80, dots: 576));
    });

    test('raster failure is a coded exception, no text fallback', () async {
      await expectLater(
        buildPdfRasterEscPosBytes(
          pdfBytes: Uint8List(0),
          paperWidthMm: 80,
          rasterizer: _StubRasterizer(error: StateError('no raster')),
        ),
        throwsA(
          isA<RasterPrintException>().having(
            (e) => e.code,
            'code',
            'raster_gagal',
          ),
        ),
      );
    });

    test('empty raster is a coded exception', () async {
      await expectLater(
        buildPdfRasterEscPosBytes(
          pdfBytes: Uint8List(0),
          paperWidthMm: 58,
          rasterizer: _StubRasterizer(pages: const <PdfRasterPage>[]),
        ),
        throwsA(
          isA<RasterPrintException>().having(
            (e) => e.code,
            'code',
            'raster_kosong',
          ),
        ),
      );
    });
  });
}

class _StubRasterizer implements PdfPageRasterizer {
  _StubRasterizer({this.pages = const <PdfRasterPage>[], this.error});

  final List<PdfRasterPage> pages;
  final Object? error;
  double? lastDpi;

  @override
  Future<List<PdfRasterPage>> rasterize(
    Uint8List pdfBytes, {
    required double dpi,
  }) async {
    lastDpi = dpi;
    final e = error;
    if (e != null) throw e;
    return pages;
  }
}
