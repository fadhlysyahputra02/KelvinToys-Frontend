import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../inventory/domain/stock_receipt.dart';
import '../domain/warehouse_checklist.dart';
import 'invoice_pdf_renderer.dart';

class _ChecklistPageSlice {
  const _ChecklistPageSlice({
    required this.pageNumber,
    required this.totalPages,
    required this.items,
    required this.startIndex,
    required this.showMainHeader,
    required this.showFooter,
  });

  final int pageNumber;
  final int totalPages;
  final List<WarehouseChecklistItem> items;
  final int startIndex;
  final bool showMainHeader;
  final bool showFooter;
}

/// Renders the non-monetary warehouse picking checklist PDF from a strictly
/// whitelisted [WarehouseChecklistData] snapshot.
class WarehouseChecklistPdfRenderer {
  const WarehouseChecklistPdfRenderer({
    this.config = const InvoiceLayoutConfig(),
  });

  final InvoiceLayoutConfig config;

  Future<Uint8List> render(
    WarehouseChecklistData checklist, {
    bool allowSplit = false,
    bool compressPdf = true,
  }) async {
    final result = await renderDetailed(
      checklist,
      allowSplit: allowSplit,
      compressPdf: compressPdf,
    );
    return result.bytes;
  }

  Future<PdfRenderOutput> renderDetailed(
    WarehouseChecklistData checklist, {
    bool allowSplit = false,
    bool compressPdf = true,
  }) async {
    final baseFont = pw.Font.helvetica();
    final boldFont = pw.Font.helveticaBold();
    final theme = pw.ThemeData.withFont(base: baseFont, bold: boldFont);

    final pages = await buildPages(
      checklist,
      theme: theme,
      allowSplit: allowSplit,
    );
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

  /// Render beberapa checklist lokasi menjadi satu berkas cetak dengan
  /// tiap lokasi sebagai struk terpisah (halaman sendiri-sendiri),
  /// urutan store dulu lalu gudang luar.
  Future<PdfRenderOutput> renderManyDetailed(
    List<WarehouseChecklistData> checklists, {
    bool allowSplit = false,
    bool compressPdf = true,
  }) async {
    final baseFont = pw.Font.helvetica();
    final boldFont = pw.Font.helveticaBold();
    final theme = pw.ThemeData.withFont(base: baseFont, bold: boldFont);
    final pages = await buildPagesForMany(
      checklists,
      theme: theme,
      allowSplit: allowSplit,
    );
    final doc = pw.Document(compress: compressPdf, theme: theme);
    for (final page in pages) {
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
      pageFormats: pages.map((p) => p.format).toList(),
      itemCountsPerPage: pages.map((p) => p.itemCount).toList(),
      pageKinds: pages.map((p) => p.kind).toList(),
    );
  }

  Future<List<RenderedPdfPage>> buildPagesForMany(
    List<WarehouseChecklistData> checklists, {
    required pw.ThemeData theme,
    bool allowSplit = false,
  }) async {
    final pages = <RenderedPdfPage>[];
    for (final checklist in checklists) {
      pages.addAll(
        await buildPages(checklist, theme: theme, allowSplit: allowSplit),
      );
    }
    return pages;
  }

  Future<List<RenderedPdfPage>> buildPages(
    WarehouseChecklistData checklist, {
    required pw.ThemeData theme,
    bool allowSplit = false,
  }) async {
    if (!allowSplit) {
      final slice = _ChecklistPageSlice(
        pageNumber: 1,
        totalPages: 1,
        items: checklist.items,
        startIndex: 0,
        showMainHeader: true,
        showFooter: true,
      );
      final content = _buildPageContent(checklist, slice);
      final contentHeight = measurePdfWidgetHeight(
        content,
        usableWidth: config.usableWidth,
        theme: theme,
      );
      final pageHeight = contentHeight + (config.margin * 2) + 2.0;

      if (pageHeight > config.maxTechnicalPageHeightPt) {
        throw ChecklistPageLimitException(
          'Checklist gudang (${checklist.itemLineCount} item) membutuhkan tinggi '
          '${(pageHeight / PdfPageFormat.mm).toStringAsFixed(0)} mm, melebihi batas '
          'teknis ${(config.maxTechnicalPageHeightPt / PdfPageFormat.mm).toStringAsFixed(0)} mm '
          'untuk satu halaman memanjang.',
          requiredHeightPt: pageHeight,
          maxHeightPt: config.maxTechnicalPageHeightPt,
          itemCount: checklist.itemLineCount,
        );
      }

      return <RenderedPdfPage>[
        RenderedPdfPage(
          format: PdfPageFormat(config.pageWidthPt, pageHeight),
          itemCount: checklist.items.length,
          content: content,
          kind: SalesPdfPageKind.warehouseChecklist,
        ),
      ];
    }

    final chunks = _splitByTechnicalHeight(checklist, theme: theme);
    final totalPages = chunks.length;
    final pages = <RenderedPdfPage>[];
    var runningIndex = 0;

    for (var i = 0; i < totalPages; i++) {
      final chunk = chunks[i];
      final slice = _ChecklistPageSlice(
        pageNumber: i + 1,
        totalPages: totalPages,
        items: chunk,
        startIndex: runningIndex,
        showMainHeader: i == 0,
        showFooter: i == totalPages - 1,
      );
      final content = _buildPageContent(checklist, slice);
      final contentHeight = measurePdfWidgetHeight(
        content,
        usableWidth: config.usableWidth,
        theme: theme,
      );
      final pageHeight = contentHeight + (config.margin * 2) + 2.0;
      pages.add(
        RenderedPdfPage(
          format: PdfPageFormat(config.pageWidthPt, pageHeight),
          itemCount: chunk.length,
          content: content,
          kind: SalesPdfPageKind.warehouseChecklist,
        ),
      );
      runningIndex += chunk.length;
    }

    return pages;
  }

  /// Splits items only when explicitly approved by the user, strictly by
  /// [InvoiceLayoutConfig.maxTechnicalPageHeightPt] (never silently per 15).
  List<List<WarehouseChecklistItem>> _splitByTechnicalHeight(
    WarehouseChecklistData checklist, {
    required pw.ThemeData theme,
  }) {
    if (checklist.items.isEmpty) {
      return const <List<WarehouseChecklistItem>>[<WarehouseChecklistItem>[]];
    }

    final chunks = <List<WarehouseChecklistItem>>[];
    var cursor = 0;

    while (cursor < checklist.items.length) {
      final current = <WarehouseChecklistItem>[];
      final isFirstSlice = chunks.isEmpty;

      while (cursor < checklist.items.length) {
        final candidate = checklist.items[cursor];
        final trial = <WarehouseChecklistItem>[...current, candidate];
        final isLastOverall = cursor == checklist.items.length - 1;
        final trialSlice = _ChecklistPageSlice(
          pageNumber: chunks.length + 1,
          totalPages: chunks.length + (isLastOverall ? 1 : 2),
          items: trial,
          startIndex: cursor - current.length,
          showMainHeader: isFirstSlice,
          showFooter: isLastOverall,
        );
        final height =
            measurePdfWidgetHeight(
              _buildPageContent(checklist, trialSlice),
              usableWidth: config.usableWidth,
              theme: theme,
            ) +
            (config.margin * 2) +
            2.0;

        if (height <= config.maxTechnicalPageHeightPt) {
          current.add(candidate);
          cursor++;
        } else {
          if (current.isEmpty) {
            throw const ReceiptLayoutLimitException(
              'Satu item checklist terlalu panjang untuk dimuat dalam batas teknis halaman cetak.',
            );
          }
          break;
        }
      }

      // If this chunk reached the end without footer fitting on the same page,
      // ensure the footer alone fits on its final page or spill last item.
      if (cursor == checklist.items.length && current.length > 1) {
        final finalSlice = _ChecklistPageSlice(
          pageNumber: chunks.length + 1,
          totalPages: chunks.length + 1,
          items: current,
          startIndex: cursor - current.length,
          showMainHeader: isFirstSlice,
          showFooter: true,
        );
        final withFooterHeight =
            measurePdfWidgetHeight(
              _buildPageContent(checklist, finalSlice),
              usableWidth: config.usableWidth,
              theme: theme,
            ) +
            (config.margin * 2) +
            2.0;
        if (withFooterHeight > config.maxTechnicalPageHeightPt) {
          current.removeLast();
          cursor--;
        }
      }

      chunks.add(current);
    }

    return chunks;
  }

  pw.Widget _buildPageContent(
    WarehouseChecklistData checklist,
    _ChecklistPageSlice slice,
  ) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        if (slice.showMainHeader) ...[
          _buildMainHeader(checklist),
          pw.SizedBox(height: 6),
        ] else ...[
          pw.Text(
            'Lanjutan Checklist - Hal ${slice.pageNumber}/${slice.totalPages} (${checklist.transactionReference})',
            style: pw.TextStyle(
              fontSize: config.smallFontSize,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 4),
        ],
        pw.Divider(thickness: 0.8, height: 8, color: PdfColors.black),
        if (slice.items.isEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 8),
            child: pw.Text(
              'Tidak ada item pada checklist.',
              style: pw.TextStyle(fontSize: config.bodyFontSize),
            ),
          )
        else
          ...List<pw.Widget>.generate(slice.items.length, (idx) {
            final item = slice.items[idx];
            final displayNumber = item.lineNumber > 0
                ? item.lineNumber
                : slice.startIndex + idx + 1;
            return _buildItemBlock(item, displayNumber);
          }),
        if (slice.showFooter) ...[
          pw.SizedBox(height: 4),
          _buildFooter(checklist),
        ],
      ],
    );
  }

  pw.Widget _buildMainHeader(WarehouseChecklistData checklist) {
    final dateText = formatReceiptDateTime(
      checklist.transactionAt,
      checklist.displayTimezone,
    );

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Text(
          checklist.storeName.toUpperCase(),
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: config.titleFontSize,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.SizedBox(height: 3),
        pw.Text(
          'CHECKLIST BARANG',
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: config.bodyFontSize + 1.0,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.SizedBox(height: 3),
        pw.Text(
          checklist.receiptLocationLabel,
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: config.bodyFontSize + 1.0,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.SizedBox(height: 3),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.black, width: 0.9),
          ),
          child: pw.Text(
            'UNTUK BAGIAN GUDANG',
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
              fontSize: config.bodyFontSize,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ),
        pw.SizedBox(height: 6),
        buildReceiptInfoRow(
          config: config,
          label: 'Referensi',
          value: checklist.transactionReference,
        ),
        buildReceiptInfoRow(config: config, label: 'Tanggal', value: dateText),
        buildReceiptInfoRow(
          config: config,
          label: 'Pelanggan',
          value: checklist.customerName,
        ),
        buildReceiptInfoRow(
          config: config,
          label: 'Sales',
          value: checklist.salesName ?? '-',
        ),
      ],
    );
  }

  pw.Widget _buildItemBlock(WarehouseChecklistItem item, int itemNumber) {
    final checkboxSize = config.checklistCheckboxSizePt;
    final numberLabel = itemNumber.toString().padLeft(2, '0');
    final unitLabel = item.unit == StockInputUnit.box ? 'dus' : 'pcs';

    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 5),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: PdfColors.grey400, width: 0.5),
        ),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 1.5),
            child: pw.CustomPaint(
              size: PdfPoint(checkboxSize, checkboxSize),
              painter: (PdfGraphics canvas, PdfPoint size) {
                const strokeWidth = 1.1;
                canvas
                  ..setStrokeColor(PdfColors.black)
                  ..setLineWidth(strokeWidth)
                  ..drawRect(
                    strokeWidth / 2,
                    strokeWidth / 2,
                    size.x - strokeWidth,
                    size.y - strokeWidth,
                  )
                  ..strokePath();
              },
            ),
          ),
          pw.SizedBox(width: 6),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Text(
                  '$numberLabel. ${item.name}',
                  style: pw.TextStyle(
                    fontSize: config.bodyFontSize,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 1.5),
                pw.Text(
                  'Kode: ${item.itemCode}',
                  style: pw.TextStyle(fontSize: config.smallFontSize),
                ),
                pw.SizedBox(height: 1.5),
                pw.Text(
                  'Pesanan: ${item.quantity} $unitLabel',
                  style: pw.TextStyle(
                    fontSize: config.bodyFontSize,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                if (item.unit == StockInputUnit.box) ...[
                  pw.SizedBox(height: 1),
                  pw.Text(
                    'Isi: ${item.piecesPerBox} pcs/dus - Total: ${item.totalPieces} pcs',
                    style: pw.TextStyle(fontSize: config.smallFontSize),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildFooter(WarehouseChecklistData checklist) {
    final textStyle = pw.TextStyle(fontSize: config.bodyFontSize);
    final boldStyle = pw.TextStyle(
      fontSize: config.bodyFontSize,
      fontWeight: pw.FontWeight.bold,
    );

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Divider(thickness: 0.8, height: 8, color: PdfColors.black),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('Jumlah baris barang', style: textStyle),
            pw.Text('${checklist.itemLineCount} baris', style: boldStyle),
          ],
        ),
        pw.SizedBox(height: 2),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('Total barang (pcs)', style: boldStyle),
            pw.Text('${checklist.totalPieces} pcs', style: boldStyle),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Divider(thickness: 0.5, height: 6, color: PdfColors.grey500),
        pw.SizedBox(height: 6),
        pw.Text('Diambil oleh: ______________________', style: textStyle),
        pw.SizedBox(height: 10),
        pw.Text('Diperiksa: _________________________', style: textStyle),
        pw.SizedBox(height: 10),
        pw.Text('Catatan: ___________________________', style: textStyle),
        pw.SizedBox(height: 12),
        pw.Container(
          height: 14,
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(color: PdfColors.grey600, width: 0.6),
            ),
          ),
        ),
        pw.SizedBox(height: 8),
        pw.Text(
          'Dokumen internal gudang - bukan bukti pembayaran.',
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: config.smallFontSize,
            color: PdfColors.grey700,
          ),
        ),
      ],
    );
  }
}
