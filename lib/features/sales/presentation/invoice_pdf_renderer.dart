import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/utils/decimal_price.dart';
import '../../inventory/domain/stock_receipt.dart';
import '../domain/invoice.dart';

enum ReceiptPaperPreset {
  mm58,
  mm80,
  custom;

  String get displayLabel => switch (this) {
    ReceiptPaperPreset.mm58 => '58 mm',
    ReceiptPaperPreset.mm80 => '80 mm',
    ReceiptPaperPreset.custom => 'Ukuran Khusus',
  };
}

enum SalesPdfPageKind { invoice, warehouseChecklist }

class ReceiptLayoutLimitException implements Exception {
  const ReceiptLayoutLimitException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ChecklistPageLimitException extends ReceiptLayoutLimitException {
  const ChecklistPageLimitException(
    super.message, {
    required this.requiredHeightPt,
    required this.maxHeightPt,
    required this.itemCount,
  });

  final double requiredHeightPt;
  final double maxHeightPt;
  final int itemCount;

  double get requiredHeightMm => requiredHeightPt / PdfPageFormat.mm;
  double get maxHeightMm => maxHeightPt / PdfPageFormat.mm;
}

class RenderedPdfPage {
  const RenderedPdfPage({
    required this.format,
    required this.itemCount,
    required this.content,
    required this.kind,
  });

  final PdfPageFormat format;
  final int itemCount;
  final pw.Widget content;
  final SalesPdfPageKind kind;
}

class PdfRenderOutput {
  const PdfRenderOutput({
    required this.bytes,
    required this.pageFormats,
    required this.itemCountsPerPage,
    this.pageKinds = const <SalesPdfPageKind>[],
  });

  final Uint8List bytes;
  final List<PdfPageFormat> pageFormats;
  final List<int> itemCountsPerPage;
  final List<SalesPdfPageKind> pageKinds;
}

/// Centralized layout configuration for invoice, warehouse checklist, and
/// return receipt PDFs.
///
/// Supports 58 mm, 80 mm, and custom receipt widths with content-fitted page
/// heights and a strict maximum of 15 logical item rows per customer invoice
/// page.
class InvoiceLayoutConfig {
  const InvoiceLayoutConfig({
    this.preset = ReceiptPaperPreset.mm80,
    this.customWidthMm = 100.0,
    this.maxItemsPerPage = 15,
    this.maxTechnicalPageHeightPt = 4000.0,
    this.checklistCheckboxSizeMm = 5.0,
  });

  final ReceiptPaperPreset preset;
  final double customWidthMm;
  final int maxItemsPerPage;
  final double maxTechnicalPageHeightPt;
  final double checklistCheckboxSizeMm;

  double get widthMm => switch (preset) {
    ReceiptPaperPreset.mm58 => 58.0,
    ReceiptPaperPreset.mm80 => 80.0,
    ReceiptPaperPreset.custom => customWidthMm.clamp(48.0, 220.0),
  };

  double get pageWidthPt => widthMm * PdfPageFormat.mm;

  double get margin => switch (preset) {
    ReceiptPaperPreset.mm58 => 3.5,
    ReceiptPaperPreset.mm80 => 5.5,
    ReceiptPaperPreset.custom => 8.0,
  };

  double get titleFontSize => switch (preset) {
    ReceiptPaperPreset.mm58 => 10.5,
    ReceiptPaperPreset.mm80 => 13.0,
    ReceiptPaperPreset.custom => 13.5,
  };

  double get bodyFontSize => switch (preset) {
    ReceiptPaperPreset.mm58 => 7.3,
    ReceiptPaperPreset.mm80 => 9.2,
    ReceiptPaperPreset.custom => 9.5,
  };

  double get tableFontSize => switch (preset) {
    ReceiptPaperPreset.mm58 => 7.0,
    ReceiptPaperPreset.mm80 => 8.6,
    ReceiptPaperPreset.custom => 9.0,
  };

  double get smallFontSize => switch (preset) {
    ReceiptPaperPreset.mm58 => 6.6,
    ReceiptPaperPreset.mm80 => 8.0,
    ReceiptPaperPreset.custom => 8.4,
  };

  double get usableWidth => pageWidthPt - (margin * 2);

  double get checklistCheckboxSizePt =>
      checklistCheckboxSizeMm.clamp(3.0, 10.0) * PdfPageFormat.mm;

  String get profileDescription =>
      '${preset.displayLabel} (${widthMm.toStringAsFixed(0)} mm)';

  InvoiceLayoutConfig copyWith({
    ReceiptPaperPreset? preset,
    double? customWidthMm,
    double? maxTechnicalPageHeightPt,
    double? checklistCheckboxSizeMm,
  }) {
    return InvoiceLayoutConfig(
      preset: preset ?? this.preset,
      customWidthMm: customWidthMm ?? this.customWidthMm,
      maxItemsPerPage: maxItemsPerPage,
      maxTechnicalPageHeightPt:
          maxTechnicalPageHeightPt ?? this.maxTechnicalPageHeightPt,
      checklistCheckboxSizeMm:
          checklistCheckboxSizeMm ?? this.checklistCheckboxSizeMm,
    );
  }
}

/// Formats an ISO-8601 receipt timestamp into local `dd/MM/yyyy HH:mm`.
String formatReceiptDateTime(String? rawIso, String tz) {
  if (rawIso == null || rawIso.trim().isEmpty) return '-';
  final parsed = DateTime.tryParse(rawIso.trim());
  if (parsed == null) return rawIso;
  final local = parsed.toLocal();
  final d = local.day.toString().padLeft(2, '0');
  final m = local.month.toString().padLeft(2, '0');
  final y = local.year.toString();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$d/$m/$y $hh:$mm';
}

/// Shared key-value row builder for thermal/narrow receipt headers.
pw.Widget buildReceiptInfoRow({
  required InvoiceLayoutConfig config,
  required String label,
  required String value,
}) {
  final labelWidth = switch (config.preset) {
    ReceiptPaperPreset.mm58 => 44.0,
    ReceiptPaperPreset.mm80 => 50.0,
    ReceiptPaperPreset.custom => 56.0,
  };
  final style = pw.TextStyle(fontSize: config.bodyFontSize);
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 1),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(
          width: labelWidth,
          child: pw.Text(label, style: style),
        ),
        pw.Text(': ', style: style),
        pw.Expanded(child: pw.Text(value, style: style)),
      ],
    ),
  );
}

/// Measures the exact rendered height in PDF points of [child] constrained to
/// [usableWidth] using `package:pdf`'s layout engine.
double measurePdfWidgetHeight(
  pw.Widget child, {
  required double usableWidth,
  required pw.ThemeData theme,
}) {
  final tempDoc = pw.Document();
  final wrapped = pw.Theme(data: theme, child: child);
  final context = pw.Context(document: tempDoc.document);
  wrapped.layout(
    context,
    pw.BoxConstraints(
      minWidth: usableWidth,
      maxWidth: usableWidth,
      minHeight: 0,
      maxHeight: double.infinity,
    ),
  );
  return wrapped.box?.height ?? 0.0;
}

class InvoicePageSlice {
  const InvoicePageSlice({
    required this.pageNumber,
    required this.totalPages,
    required this.items,
    required this.startIndex,
    required this.showMainHeader,
    required this.showTotalsFooter,
  });

  final int pageNumber;
  final int totalPages;
  final List<InvoiceItem> items;
  final int startIndex;
  final bool showMainHeader;
  final bool showTotalsFooter;
}

class InvoicePdfRenderer {
  const InvoicePdfRenderer({this.config = const InvoiceLayoutConfig()});

  final InvoiceLayoutConfig config;

  /// Deterministically chunks [invoice.items] into slices of at most
  /// [InvoiceLayoutConfig.maxItemsPerPage] (15) logical item rows.
  List<InvoicePageSlice> paginate(InvoiceData invoice) {
    final items = invoice.items;
    if (items.isEmpty) {
      return const <InvoicePageSlice>[
        InvoicePageSlice(
          pageNumber: 1,
          totalPages: 1,
          items: <InvoiceItem>[],
          startIndex: 0,
          showMainHeader: true,
          showTotalsFooter: true,
        ),
      ];
    }

    final chunks = <List<InvoiceItem>>[];
    for (var i = 0; i < items.length; i += config.maxItemsPerPage) {
      final end = (i + config.maxItemsPerPage < items.length)
          ? i + config.maxItemsPerPage
          : items.length;
      chunks.add(items.sublist(i, end));
    }

    return _buildSlicesFromChunks(chunks);
  }

  List<InvoicePageSlice> _buildSlicesFromChunks(
    List<List<InvoiceItem>> chunks,
  ) {
    final totalPages = chunks.length;
    final slices = <InvoicePageSlice>[];
    var runningIndex = 0;
    for (var i = 0; i < totalPages; i++) {
      final chunk = chunks[i];
      slices.add(
        InvoicePageSlice(
          pageNumber: i + 1,
          totalPages: totalPages,
          items: chunk,
          startIndex: runningIndex,
          showMainHeader: i == 0,
          showTotalsFooter: i == totalPages - 1,
        ),
      );
      runningIndex += chunk.length;
    }
    return slices;
  }

  Future<Uint8List> render(InvoiceData invoice) async {
    final result = await renderDetailed(invoice);
    return result.bytes;
  }

  Future<PdfRenderOutput> renderDetailed(
    InvoiceData invoice, {
    bool compressPdf = true,
  }) async {
    final baseFont = pw.Font.helvetica();
    final boldFont = pw.Font.helveticaBold();
    final theme = pw.ThemeData.withFont(base: baseFont, bold: boldFont);

    final pages = await buildPages(invoice, theme: theme);
    final pageFormats = <PdfPageFormat>[];
    final itemCounts = <int>[];
    final pageKinds = <SalesPdfPageKind>[];
    final doc = pw.Document(compress: compressPdf, theme: theme);

    for (final page in pages) {
      pageFormats.add(page.format);
      itemCounts.add(page.itemCount);
      pageKinds.add(page.kind);

      doc.addPage(
        pw.Page(
          pageFormat: page.format,
          margin: pw.EdgeInsets.all(config.margin),
          build: (_) => page.content,
        ),
      );
    }

    final bytes = await doc.save();
    return PdfRenderOutput(
      bytes: bytes,
      pageFormats: pageFormats,
      itemCountsPerPage: itemCounts,
      pageKinds: pageKinds,
    );
  }

  Future<List<RenderedPdfPage>> buildPages(
    InvoiceData invoice, {
    required pw.ThemeData theme,
  }) async {
    var chunks = paginate(
      invoice,
    ).map((s) => List<InvoiceItem>.from(s.items)).toList();

    var i = 0;
    while (i < chunks.length) {
      final slices = _buildSlicesFromChunks(chunks);
      final slice = slices[i];
      final widget = _buildPageContent(invoice, slice);
      final contentHeight = measurePdfWidgetHeight(
        widget,
        usableWidth: config.usableWidth,
        theme: theme,
      );
      final pageHeight = contentHeight + (config.margin * 2) + 2.0;

      if (pageHeight > config.maxTechnicalPageHeightPt) {
        if (chunks[i].length > 1) {
          final moved = chunks[i].removeLast();
          if (i + 1 < chunks.length &&
              chunks[i + 1].length < config.maxItemsPerPage) {
            chunks[i + 1].insert(0, moved);
          } else {
            chunks.insert(i + 1, <InvoiceItem>[moved]);
          }
          continue;
        }
        throw const ReceiptLayoutLimitException(
          'Satu blok item terlalu panjang untuk dimuat dalam batas teknis halaman cetak.',
        );
      }
      i++;
    }

    final finalSlices = _buildSlicesFromChunks(chunks);
    final pages = <RenderedPdfPage>[];

    for (final slice in finalSlices) {
      final content = _buildPageContent(invoice, slice);
      final contentHeight = measurePdfWidgetHeight(
        content,
        usableWidth: config.usableWidth,
        theme: theme,
      );
      final pageHeight = contentHeight + (config.margin * 2) + 2.0;
      pages.add(
        RenderedPdfPage(
          format: PdfPageFormat(config.pageWidthPt, pageHeight),
          itemCount: slice.items.length,
          content: content,
          kind: SalesPdfPageKind.invoice,
        ),
      );
    }
    return pages;
  }

  pw.Widget _buildPageContent(InvoiceData invoice, InvoicePageSlice slice) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        if (slice.showMainHeader) ...[
          _buildMainHeader(invoice),
          pw.SizedBox(height: 6),
        ] else ...[
          pw.Text(
            'Lanjutan - Halaman ${slice.pageNumber} dari ${slice.totalPages}',
            style: pw.TextStyle(
              fontSize: config.smallFontSize,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 4),
        ],
        pw.Divider(thickness: 0.7, height: 6),
        ...List<pw.Widget>.generate(slice.items.length, (idx) {
          final itemNumber = slice.startIndex + idx + 1;
          return _buildItemBlock(slice.items[idx], itemNumber);
        }),
        if (slice.showTotalsFooter) ...[
          pw.SizedBox(height: 4),
          _buildTotalsAndPayment(invoice),
          pw.SizedBox(height: 6),
          pw.Text(
            'Terima kasih telah berbelanja di ${invoice.store.name}.',
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
              fontSize: config.smallFontSize,
              color: PdfColors.grey700,
            ),
          ),
        ],
      ],
    );
  }

  pw.Widget _buildMainHeader(InvoiceData invoice) {
    final dateText = formatReceiptDateTime(
      invoice.transactionAt ?? invoice.totals.paidAt,
      invoice.displayTimezone,
    );

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Text(
          invoice.store.name,
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: config.titleFontSize,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        if (invoice.store.address != null)
          pw.Text(
            invoice.store.address!,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(fontSize: config.smallFontSize),
          ),
        if (invoice.store.phone != null)
          pw.Text(
            'Telp: ${invoice.store.phone!}',
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(fontSize: config.smallFontSize),
          ),
        pw.SizedBox(height: 4),
        pw.Text(
          'INVOICE PENJUALAN',
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: config.bodyFontSize,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.SizedBox(height: 6),
        _infoRow('Tanggal', dateText),
        _infoRow('Pelanggan', invoice.customerName),
        if (invoice.salesName != null) _infoRow('Sales', invoice.salesName!),
      ],
    );
  }

  pw.Widget _infoRow(String label, String value) {
    return buildReceiptInfoRow(config: config, label: label, value: value);
  }

  pw.Widget _buildItemBlock(InvoiceItem item, int itemNumber) {
    final unitLabel = item.unit == StockInputUnit.box ? 'dus' : 'pcs';
    final hasDiscount = !DecimalPrice.isZero(item.discountAmount);
    final numberColumnWidth = itemNumber >= 100
        ? config.bodyFontSize * 2.5
        : config.bodyFontSize * 1.9;
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 3.5),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: PdfColors.grey600, width: 0.55),
        ),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: numberColumnWidth,
            child: pw.Text(
              '$itemNumber.',
              style: pw.TextStyle(
                fontSize: config.bodyFontSize,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Text(
                  item.name,
                  style: pw.TextStyle(
                    fontSize: config.bodyFontSize,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Expanded(
                      child: pw.Text(
                        '${item.quantity} $unitLabel @ ${DecimalPrice.formatIdr(item.unitPrice)}'
                        '${hasDiscount ? ' - Pot. ${DecimalPrice.formatIdr(item.discountAmount)}' : ''}',
                        style: pw.TextStyle(fontSize: config.bodyFontSize),
                      ),
                    ),
                    pw.SizedBox(width: 4),
                    pw.Text(
                      DecimalPrice.formatIdr(item.netLineAmount),
                      style: pw.TextStyle(
                        fontSize: config.bodyFontSize,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildTotalsAndPayment(InvoiceData invoice) {
    final t = invoice.totals;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        _summaryRow(
          'Subtotal',
          DecimalPrice.formatIdr(t.subtotalBeforeDiscount),
        ),
        _summaryRow('Potongan', DecimalPrice.formatIdr(t.discountTotal)),
        pw.Divider(thickness: 0.6, height: 6),
        _summaryRow(
          'Total Tagihan',
          DecimalPrice.formatIdr(t.netTotal),
          bold: true,
        ),
        pw.SizedBox(height: 3),
        _summaryRow('Metode', t.paymentMethod.displayLabel),
        if (!DecimalPrice.isZero(t.cashApplied))
          _summaryRow('Tunai digunakan', DecimalPrice.formatIdr(t.cashApplied)),
        if (!DecimalPrice.isZero(t.transferAmount))
          _summaryRow('Transfer', DecimalPrice.formatIdr(t.transferAmount)),
        if (!DecimalPrice.isZero(t.cashTendered))
          _summaryRow('Tunai diterima', DecimalPrice.formatIdr(t.cashTendered)),
        if (!DecimalPrice.isZero(t.changeAmount))
          _summaryRow('Kembalian', DecimalPrice.formatIdr(t.changeAmount)),
      ],
    );
  }

  pw.Widget _summaryRow(String label, String value, {bool bold = false}) {
    final style = pw.TextStyle(
      fontSize: config.bodyFontSize,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: style),
          pw.Text(value, style: style),
        ],
      ),
    );
  }
}
