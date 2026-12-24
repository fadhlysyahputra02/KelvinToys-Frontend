import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/utils/decimal_price.dart';
import '../../sales/presentation/invoice_pdf_renderer.dart';
import '../domain/sales_return.dart';

class ReturnReceiptPageSlice {
  const ReturnReceiptPageSlice({
    required this.pageNumber,
    required this.totalPages,
    required this.items,
    required this.startIndex,
    required this.isFirstPage,
    required this.isLastPage,
  });

  final int pageNumber;
  final int totalPages;
  final List<ReturnReceiptItem> items;
  final int startIndex;
  final bool isFirstPage;
  final bool isLastPage;
}

class ReturnReceiptPdfRenderer {
  const ReturnReceiptPdfRenderer({this.config = const InvoiceLayoutConfig()});

  final InvoiceLayoutConfig config;

  /// Deterministically chunks [receipt.items] into slices of at most
  /// [InvoiceLayoutConfig.maxItemsPerPage] (15) logical item rows.
  List<ReturnReceiptPageSlice> paginate(ReturnReceiptData receipt) {
    final items = receipt.items;
    if (items.isEmpty) {
      return const <ReturnReceiptPageSlice>[
        ReturnReceiptPageSlice(
          pageNumber: 1,
          totalPages: 1,
          items: <ReturnReceiptItem>[],
          startIndex: 0,
          isFirstPage: true,
          isLastPage: true,
        ),
      ];
    }

    final chunks = <List<ReturnReceiptItem>>[];
    for (var i = 0; i < items.length; i += config.maxItemsPerPage) {
      final end = (i + config.maxItemsPerPage < items.length)
          ? i + config.maxItemsPerPage
          : items.length;
      chunks.add(items.sublist(i, end));
    }

    return _buildSlicesFromChunks(chunks);
  }

  List<ReturnReceiptPageSlice> _buildSlicesFromChunks(
    List<List<ReturnReceiptItem>> chunks,
  ) {
    final totalPages = chunks.length;
    final slices = <ReturnReceiptPageSlice>[];
    var runningIndex = 0;
    for (var i = 0; i < totalPages; i++) {
      final chunk = chunks[i];
      slices.add(
        ReturnReceiptPageSlice(
          pageNumber: i + 1,
          totalPages: totalPages,
          items: chunk,
          startIndex: runningIndex,
          isFirstPage: i == 0,
          isLastPage: i == totalPages - 1,
        ),
      );
      runningIndex += chunk.length;
    }
    return slices;
  }

  Future<Uint8List> render(ReturnReceiptData receipt) async {
    final result = await renderDetailed(receipt);
    return result.bytes;
  }

  Future<PdfRenderOutput> renderDetailed(ReturnReceiptData receipt) async {
    final baseFont = pw.Font.helvetica();
    final boldFont = pw.Font.helveticaBold();
    final theme = pw.ThemeData.withFont(base: baseFont, bold: boldFont);

    var chunks = paginate(
      receipt,
    ).map((s) => List<ReturnReceiptItem>.from(s.items)).toList();

    var i = 0;
    while (i < chunks.length) {
      final slices = _buildSlicesFromChunks(chunks);
      final slice = slices[i];
      final widget = _buildPageContent(receipt, slice);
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
            chunks.insert(i + 1, <ReturnReceiptItem>[moved]);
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
    final pageFormats = <PdfPageFormat>[];
    final itemCounts = <int>[];
    final doc = pw.Document(
      title: '${receipt.documentTitle} ${receipt.returnNumber}',
      author: receipt.store.name,
      theme: theme,
    );

    for (final slice in finalSlices) {
      final content = _buildPageContent(receipt, slice);
      final contentHeight = measurePdfWidgetHeight(
        content,
        usableWidth: config.usableWidth,
        theme: theme,
      );
      final pageHeight = contentHeight + (config.margin * 2) + 2.0;
      final pageFormat = PdfPageFormat(config.pageWidthPt, pageHeight);
      pageFormats.add(pageFormat);
      itemCounts.add(slice.items.length);

      doc.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.all(config.margin),
          build: (_) => content,
        ),
      );
    }

    final bytes = await doc.save();
    return PdfRenderOutput(
      bytes: bytes,
      pageFormats: pageFormats,
      itemCountsPerPage: itemCounts,
    );
  }

  pw.Widget _buildPageContent(
    ReturnReceiptData receipt,
    ReturnReceiptPageSlice slice,
  ) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        if (slice.isFirstPage) ...[
          _buildMainHeader(receipt),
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
        if (slice.isLastPage) ...[
          pw.SizedBox(height: 4),
          _buildTotalsAndStatus(receipt),
          pw.SizedBox(height: 6),
          pw.Text(
            'Dokumen Bukti Retur - ${receipt.returnNumber}',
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

  pw.Widget _buildMainHeader(ReturnReceiptData receipt) {
    final local = receipt.returnedAt.toLocal();
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final y = local.year.toString();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final returnedStr = '$d/$m/$y $hh:$mm';
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Text(
          receipt.store.name,
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: config.titleFontSize,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        if (receipt.store.address != null)
          pw.Text(
            receipt.store.address!,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(fontSize: config.bodyFontSize),
          ),
        if (receipt.store.phone != null)
          pw.Text(
            'Telp: ${receipt.store.phone!}',
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(fontSize: config.bodyFontSize),
          ),
        pw.SizedBox(height: 4),
        pw.Text(
          receipt.documentTitle.toUpperCase(),
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: config.bodyFontSize,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.SizedBox(height: 6),
        _infoRow('No. Retur', receipt.returnNumber),
        _infoRow('Ref. Jual', receipt.saleNumber),
        _infoRow('Tanggal', returnedStr),
        _infoRow('Pelanggan', receipt.customerName),
        if (receipt.salesOwnerName != null)
          _infoRow('Sales', receipt.salesOwnerName!),
        if (receipt.processedByName != null)
          _infoRow('Admin', receipt.processedByName!),
        _infoRow('Alasan', receipt.reason),
      ],
    );
  }

  pw.Widget _infoRow(String label, String value) {
    final labelWidth = switch (config.preset) {
      ReceiptPaperPreset.mm58 => 46.0,
      ReceiptPaperPreset.mm80 => 52.0,
      ReceiptPaperPreset.custom => 58.0,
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

  pw.Widget _buildItemBlock(ReturnReceiptItem item, int itemNumber) {
    final hasDiscount = !DecimalPrice.isZero(item.discountAllocated);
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
                  item.productName,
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
                        '${item.returnPieces} pcs - Gross ${DecimalPrice.formatIdr(item.grossReturnAmount)}'
                        '${hasDiscount ? ' - Pot. ${DecimalPrice.formatIdr(item.discountAllocated)}' : ''}',
                        style: pw.TextStyle(fontSize: config.bodyFontSize),
                      ),
                    ),
                    pw.SizedBox(width: 4),
                    pw.Text(
                      DecimalPrice.formatIdr(item.netRefundAmount),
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

  pw.Widget _buildTotalsAndStatus(ReturnReceiptData receipt) {
    final refundStatusLabel = switch (receipt.refundStatus) {
      ReturnRefundStatus.notRequired => 'Tidak diperlukan pengembalian uang',
      ReturnRefundStatus.pending =>
        'Uang belum dikembalikan (BELUM LUNAS / PENDING)',
      ReturnRefundStatus.settled =>
        'Pengembalian uang sudah dicatat admin (${receipt.refundMethod?.displayLabel ?? '-'})',
    };

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        _summaryRow(
          'Gross Retur',
          DecimalPrice.formatIdr(receipt.grossReturnTotal),
        ),
        _summaryRow(
          'Alokasi Potongan',
          '-${DecimalPrice.formatIdr(receipt.discountAllocatedTotal)}',
        ),
        pw.Divider(thickness: 0.6, height: 6),
        _summaryRow(
          'Total Nilai Retur',
          DecimalPrice.formatIdr(receipt.refundDue),
          bold: true,
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          'Status Pemeriksaan: ${receipt.inspectionStatus.displayLabel}',
          style: pw.TextStyle(
            fontSize: config.bodyFontSize,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.Text(
          'Status Pengembalian Uang: $refundStatusLabel',
          style: pw.TextStyle(
            fontSize: config.bodyFontSize,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        if (receipt.refundStatus == ReturnRefundStatus.settled) ...[
          if (receipt.refundCashAmount != null &&
              !DecimalPrice.isZero(receipt.refundCashAmount!))
            _summaryRow(
              'Tunai',
              DecimalPrice.formatIdr(receipt.refundCashAmount!),
            ),
          if (receipt.refundTransferAmount != null &&
              !DecimalPrice.isZero(receipt.refundTransferAmount!))
            _summaryRow(
              'Transfer',
              DecimalPrice.formatIdr(receipt.refundTransferAmount!),
            ),
          if (receipt.refundTransferReference != null)
            pw.Text(
              'Ref. Transfer: ${receipt.refundTransferReference!}',
              style: pw.TextStyle(fontSize: config.smallFontSize),
            ),
        ],
      ],
    );
  }

  pw.Widget _summaryRow(String label, String value, {bool bold = false}) {
    final style = pw.TextStyle(
      fontSize: config.bodyFontSize,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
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
