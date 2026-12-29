import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../data/pdf_preview_zoom_store.dart';

/// Print preview in the legacy PDF document format, identical on
/// mobile and web: the exact bytes produced by the PDF renderers.
///
/// All PDF actions are disabled (no print/share/page-format controls),
/// so on Android this is a view-only preview and printing stays
/// direct-to-Bluetooth; on web the separate fallback buttons remain
/// the only PDF actions.
///
/// With [showZoomSlider] a slide control enlarges/shrinks the preview
/// on screen only. The last zoom value is persisted on this
/// device/browser and restored when the preview is opened again,
/// including after a page reload or hard reload. Zoom never changes
/// the printed/PDF/raster output.
class PdfFormatPreview extends ConsumerStatefulWidget {
  const PdfFormatPreview({
    required this.bytes,
    required this.pageCount,
    this.useNativePdfPreview = true,
    this.showZoomSlider = false,
    super.key,
  });

  final Uint8List bytes;
  final int pageCount;

  /// Can be disabled in headless widget tests where the platform PDF
  /// rasterizer is not available.
  final bool useNativePdfPreview;

  /// Shows the persistent preview zoom slide control (invoice page).
  final bool showZoomSlider;

  static const double minZoom = 0.5;
  static const double maxZoom = 2.0;
  static const double defaultZoom = 1.0;

  @override
  ConsumerState<PdfFormatPreview> createState() => _PdfFormatPreviewState();
}

class _PdfFormatPreviewState extends ConsumerState<PdfFormatPreview> {
  /// Last zoom used in this app session, so switching document mode
  /// (which recreates this widget) does not flash back to 100% while
  /// the persisted value is being read.
  static double? _sessionZoom;

  double _zoom = _sessionZoom ?? PdfFormatPreview.defaultZoom;

  @override
  void initState() {
    super.initState();
    if (widget.showZoomSlider) {
      unawaited(_restoreZoom());
    }
  }

  Future<void> _restoreZoom() async {
    double? saved;
    try {
      saved = await ref.read(pdfPreviewZoomStoreProvider).readZoom();
    } catch (_) {
      // Storage unavailable: keep the session/default zoom.
      return;
    }
    if (!mounted || saved == null) return;
    final restored = saved.clamp(
      PdfFormatPreview.minZoom,
      PdfFormatPreview.maxZoom,
    );
    _sessionZoom = restored;
    if (restored != _zoom) {
      setState(() => _zoom = restored);
    }
  }

  void _onZoomChanged(double value) {
    final zoom = value.clamp(
      PdfFormatPreview.minZoom,
      PdfFormatPreview.maxZoom,
    );
    _sessionZoom = zoom;
    setState(() => _zoom = zoom);
    // Persist immediately so a reload/hard reload right after sliding
    // still restores this exact value.
    unawaited(
      ref
          .read(pdfPreviewZoomStoreProvider)
          .saveZoom(zoom)
          .catchError((Object _) {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    // Tall enough to read a page and scroll through every page inside
    // the preview, short enough that the page itself stays scrollable
    // around it on a phone.
    final height = (screenHeight * 0.72).clamp(460.0, 720.0);

    Widget preview(double maxPageWidth) {
      if (!widget.useNativePdfPreview) {
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            'Pratinjau format cetak siap • ${widget.pageCount} halaman',
          ),
        );
      }
      return PdfPreview(
        build: (_) async => widget.bytes,
        // HD preview: render well above screen density so text stays
        // sharp when zooming in on phone and web alike. The default
        // DPI is derived from the screen width and the A4 fallback
        // page format, which looks soft for these narrow receipts.
        dpi: 320,
        maxPageWidth: maxPageWidth,
        useActions: false,
        allowPrinting: false,
        allowSharing: false,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
      );
    }

    if (!widget.showZoomSlider) {
      if (!widget.useNativePdfPreview) return preview(840);
      return SizedBox(height: height, child: preview(840));
    }

    final percent = (_zoom * 100).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.zoom_out, size: 20),
            Expanded(
              child: Slider(
                value: _zoom,
                min: PdfFormatPreview.minZoom,
                max: PdfFormatPreview.maxZoom,
                divisions: 30,
                label: '$percent%',
                semanticFormatterCallback: (_) =>
                    'Ukuran pratinjau struk $percent persen',
                onChanged: _onZoomChanged,
              ),
            ),
            const Icon(Icons.zoom_in, size: 20),
            const SizedBox(width: 8),
            SizedBox(
              width: 52,
              child: Text(
                '$percent%',
                textAlign: TextAlign.right,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final baseWidth = math.min(constraints.maxWidth, 840.0);
            final previewWidth = baseWidth * _zoom;
            return SizedBox(
              height: height,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: constraints.maxWidth),
                  child: Center(
                    child: SizedBox(
                      width: previewWidth,
                      height: height,
                      child: preview(previewWidth),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
