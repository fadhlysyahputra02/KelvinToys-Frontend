import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

/// Print preview in the legacy PDF document format, identical on
/// mobile and web: the exact bytes produced by the PDF renderers.
///
/// All PDF actions are disabled (no print/share/page-format controls),
/// so on Android this is a view-only preview and printing stays
/// direct-to-Bluetooth; on web the separate fallback buttons remain
/// the only PDF actions.
class PdfFormatPreview extends StatelessWidget {
  const PdfFormatPreview({
    required this.bytes,
    required this.pageCount,
    this.useNativePdfPreview = true,
    super.key,
  });

  final Uint8List bytes;
  final int pageCount;

  /// Can be disabled in headless widget tests where the platform PDF
  /// rasterizer is not available.
  final bool useNativePdfPreview;

  @override
  Widget build(BuildContext context) {
    if (!useNativePdfPreview) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text('Pratinjau format cetak siap • $pageCount halaman'),
      );
    }
    final screenHeight = MediaQuery.sizeOf(context).height;
    // Tall enough to read a page and scroll through every page inside
    // the preview, short enough that the page itself stays scrollable
    // around it on a phone.
    final height = (screenHeight * 0.72).clamp(460.0, 720.0);
    return SizedBox(
      height: height,
      child: PdfPreview(
        build: (_) async => bytes,
        // HD preview: render well above screen density so text stays
        // sharp when zooming in on phone and web alike. The default
        // DPI is derived from the screen width and the A4 fallback
        // page format, which looks soft for these narrow receipts.
        dpi: 320,
        maxPageWidth: 840,
        useActions: false,
        allowPrinting: false,
        allowSharing: false,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
      ),
    );
  }
}
