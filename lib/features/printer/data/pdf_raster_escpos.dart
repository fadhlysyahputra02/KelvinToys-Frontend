import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

/// Direct Bluetooth printing that matches the on-screen preview
/// exactly: the same PDF bytes shown by the preview are rasterized
/// page by page and sent to the thermal printer as ESC/POS raster
/// images (GS v 0) instead of monospace text lines. Layout, fonts,
/// aligned colons, bold totals, and the warehouse checklist box all
/// survive; only colour becomes black-on-white, as thermal paper
/// cannot print colour.

/// Printable dot width of the 80 mm printer head (72 mm printable).
const int rasterDots80mm = 576;

/// Printable dot width used for 58 mm paper (48 mm printable).
const int rasterDots58mm = 384;

/// Rows per GS v 0 command. Chunking keeps each command small enough
/// for the printer's Bluetooth receive buffer.
const int rasterMaxRowsPerChunk = 256;

/// Grayscale cut-off for a black dot. Tuned just above mid-gray so
/// anti-aliased glyph strokes and thin rules stay dark and solid
/// without bloating closed counters like e, a, or 8.
const int rasterThreshold = 155;

class RasterPrintException implements Exception {
  const RasterPrintException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'RasterPrintException($code): $message';
}

/// One rasterized PDF page: RGBA8888 pixels, row-major.
class PdfRasterPage {
  const PdfRasterPage({
    required this.width,
    required this.height,
    required this.pixels,
  });

  final int width;
  final int height;
  final Uint8List pixels;
}

/// Seam over the platform PDF rasterizer so widget tests can fake it
/// (the platform channel is unavailable headless).
abstract interface class PdfPageRasterizer {
  Future<List<PdfRasterPage>> rasterize(
    Uint8List pdfBytes, {
    required double dpi,
  });
}

class PrintingPdfPageRasterizer implements PdfPageRasterizer {
  const PrintingPdfPageRasterizer();

  @override
  Future<List<PdfRasterPage>> rasterize(
    Uint8List pdfBytes, {
    required double dpi,
  }) async {
    final pages = <PdfRasterPage>[];
    await for (final page in Printing.raster(pdfBytes, dpi: dpi)) {
      pages.add(
        PdfRasterPage(
          width: page.width,
          height: page.height,
          pixels: page.pixels,
        ),
      );
    }
    return pages;
  }
}

final pdfPageRasterizerProvider = Provider<PdfPageRasterizer>(
  (ref) => const PrintingPdfPageRasterizer(),
);

/// Printable dots for a paper width: 80 mm -> 576, 58 mm -> 384,
/// custom widths proportional to the 80 mm head, rounded to a whole
/// byte (multiple of 8) and capped at the physical head width so a
/// wider document is scaled down whole instead of clipped.
int rasterDotsForPaperWidthMm(double widthMm) {
  if (widthMm >= 79 && widthMm <= 81) return rasterDots80mm;
  if (widthMm >= 57 && widthMm <= 59) return rasterDots58mm;
  final proportional = (widthMm / 80 * rasterDots80mm / 8).round() * 8;
  return proportional.clamp(192, rasterDots80mm);
}

/// Native 1:1 render DPI for a page [widthMm] wide that maps directly
/// to [dots] thermal dots across the printhead. Rendering at the
/// exact target pixel width lets the PDF rasterizer snap glyph stems
/// to integer dot rows/columns without fractional box-filter blur.
double rasterRenderDpi({required double widthMm, required int dots}) {
  return dots * 25.4 / widthMm;
}

/// Builds the full ESC/POS byte stream for [pdfBytes]: initialize,
/// then per page the raster chunks, feed, and cut, in page order.
/// Combined documents therefore print invoice pages first and the
/// checklist after, exactly as previewed.
///
/// Throws [RasterPrintException] with a coded message when the
/// document cannot be rasterized; callers must surface it instead of
/// silently falling back to a different-looking text format.
Future<Uint8List> buildPdfRasterEscPosBytes({
  required Uint8List pdfBytes,
  required double paperWidthMm,
  required PdfPageRasterizer rasterizer,
}) async {
  final dots = rasterDotsForPaperWidthMm(paperWidthMm);
  final List<PdfRasterPage> pages;
  try {
    pages = await rasterizer.rasterize(
      pdfBytes,
      dpi: rasterRenderDpi(widthMm: paperWidthMm, dots: dots),
    );
  } catch (_) {
    throw const RasterPrintException(
      'raster_gagal',
      'Gagal menyiapkan gambar cetak dari pratinjau. '
          'Coba lagi; bila tetap gagal, periksa koneksi printer.\n'
          'Detail teknis: dokumen tidak dapat dirender menjadi gambar '
          '(kode: raster_gagal).',
    );
  }
  if (pages.isEmpty || pages.any((p) => p.width <= 0 || p.height <= 0)) {
    throw const RasterPrintException(
      'raster_kosong',
      'Gagal menyiapkan gambar cetak dari pratinjau karena dokumen '
          'kosong. Muat ulang halaman lalu coba lagi.\n'
          'Detail teknis: hasil render gambar kosong (kode: raster_kosong).',
    );
  }
  final bytes = BytesBuilder(copy: false);
  // ESC @ initialize, ESC a 0 left alignment for the raster.
  bytes.add(const <int>[0x1B, 0x40, 0x1B, 0x61, 0x00]);
  for (final page in pages) {
    bytes.add(packRasterPage(page, targetDots: dots));
    // Feed clear of the cutter, then full cut (GS V 0), the same
    // separation the old text renderer used between documents.
    bytes.add(const <int>[0x1B, 0x64, 0x04, 0x1D, 0x56, 0x00]);
  }
  return bytes.toBytes();
}

/// Packs one RGBA page into GS v 0 raster commands [targetDots]
/// wide: grayscale, area-average downscale to the head width,
/// threshold, trim blank top/bottom rows (keeping a small pad),
/// then chunk into at most [maxRowsPerChunk] rows per command.
Uint8List packRasterPage(
  PdfRasterPage page, {
  required int targetDots,
  int maxRowsPerChunk = rasterMaxRowsPerChunk,
  int threshold = rasterThreshold,
}) {
  assert(targetDots % 8 == 0);
  final gray = _downscaleToGray(page, targetDots);
  final width = targetDots;
  final height = gray.length ~/ width;

  bool rowBlank(int y) {
    final start = y * width;
    for (var x = 0; x < width; x++) {
      if (gray[start + x] < threshold) return false;
    }
    return true;
  }

  var first = 0;
  while (first < height && rowBlank(first)) {
    first++;
  }
  var last = height - 1;
  while (last > first && rowBlank(last)) {
    last--;
  }
  // Keep a small white pad so content never starts/ends flush with
  // the tear edge, without wasting paper on the PDF page margins.
  const pad = 12;
  first = math.max(0, first - pad);
  last = math.min(height - 1, last + pad);
  final bytesPerRow = width ~/ 8;

  final out = BytesBuilder(copy: false);
  var y = first;
  while (y <= last) {
    final chunkRows = math.min(maxRowsPerChunk, last - y + 1);
    // GS v 0: 1D 76 30 m xL xH yL yH, m=0 normal density.
    out.add(<int>[
      0x1D,
      0x76,
      0x30,
      0x00,
      bytesPerRow & 0xFF,
      (bytesPerRow >> 8) & 0xFF,
      chunkRows & 0xFF,
      (chunkRows >> 8) & 0xFF,
    ]);
    final chunk = Uint8List(bytesPerRow * chunkRows);
    for (var row = 0; row < chunkRows; row++) {
      final srcStart = (y + row) * width;
      final dstStart = row * bytesPerRow;
      for (var x = 0; x < width; x++) {
        if (gray[srcStart + x] < threshold) {
          chunk[dstStart + (x >> 3)] |= 0x80 >> (x & 7);
        }
      }
    }
    out.add(chunk);
    y += chunkRows;
  }
  return out.toBytes();
}

/// RGBA -> grayscale (alpha composited over white), either copied 1:1
/// when already at [targetWidth] (zero resampling blur) or area-averaged
/// down when the source is wider/narrower by more than rounding slack.
Uint8List _downscaleToGray(PdfRasterPage page, int targetWidth) {
  final srcW = page.width;
  final srcH = page.height;
  final pixels = page.pixels;
  // Exact or +/- 2 px rounding match from PDFium/PdfRenderer/pdf.js:
  // preserve crisp 1:1 hinted pixels (center crop or white pad) instead
  // of smearing the whole page through fractional resampling.
  if ((srcW - targetWidth).abs() <= 2) {
    final gray = Uint8List(targetWidth * srcH)
      ..fillRange(0, targetWidth * srcH, 255);
    final copyW = math.min(srcW, targetWidth);
    final srcXOffset = srcW > targetWidth ? (srcW - targetWidth) ~/ 2 : 0;
    final dstXOffset = targetWidth > srcW ? (targetWidth - srcW) ~/ 2 : 0;
    for (var y = 0; y < srcH; y++) {
      var srcOffset = (y * srcW + srcXOffset) * 4;
      var dstOffset = y * targetWidth + dstXOffset;
      for (var x = 0; x < copyW; x++, srcOffset += 4, dstOffset++) {
        final alpha = pixels[srcOffset + 3];
        final luminance =
            (pixels[srcOffset] * 299 +
                pixels[srcOffset + 1] * 587 +
                pixels[srcOffset + 2] * 114) ~/
            1000;
        gray[dstOffset] = (luminance * alpha + 255 * (255 - alpha)) ~/ 255;
      }
    }
    return gray;
  }

  final targetHeight = math.max(1, (srcH * targetWidth / srcW).round());
  final gray = Uint8List(targetWidth * targetHeight);
  final xScale = srcW / targetWidth;
  final yScale = srcH / targetHeight;
  for (var ty = 0; ty < targetHeight; ty++) {
    final sy0 = (ty * yScale).floor();
    final sy1 = math.min(srcH, ((ty + 1) * yScale).ceil());
    for (var tx = 0; tx < targetWidth; tx++) {
      final sx0 = (tx * xScale).floor();
      final sx1 = math.min(srcW, ((tx + 1) * xScale).ceil());
      var sum = 0;
      var count = 0;
      for (var sy = sy0; sy < sy1; sy++) {
        var offset = (sy * srcW + sx0) * 4;
        for (var sx = sx0; sx < sx1; sx++, offset += 4) {
          final alpha = pixels[offset + 3];
          final luminance =
              (pixels[offset] * 299 +
                  pixels[offset + 1] * 587 +
                  pixels[offset + 2] * 114) ~/
              1000;
          sum += (luminance * alpha + 255 * (255 - alpha)) ~/ 255;
          count++;
        }
      }
      gray[ty * targetWidth + tx] = count == 0 ? 255 : sum ~/ count;
    }
  }
  return gray;
}
