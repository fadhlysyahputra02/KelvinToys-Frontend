import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/invoice.dart';
import '../domain/warehouse_checklist.dart';
import 'invoice_pdf_renderer.dart';
import 'warehouse_checklist_pdf_renderer.dart';

/// Orchestrates a single combined PDF job containing all customer invoice pages
/// followed by the warehouse checklist page(s), sharing the same paper width.
class SalesPrintBundleRenderer {
  const SalesPrintBundleRenderer({this.config = const InvoiceLayoutConfig()});

  final InvoiceLayoutConfig config;

  Future<PdfRenderOutput> renderCombinedDetailed(
    InvoiceData invoice, {
    bool allowChecklistSplit = false,
    bool compressPdf = true,
    List<WarehouseChecklistData>? checklists,
  }) async {
    final baseFont = pw.Font.helvetica();
    final boldFont = pw.Font.helveticaBold();
    final theme = pw.ThemeData.withFont(base: baseFont, bold: boldFont);

    final invoicePages = await InvoicePdfRenderer(
      config: config,
    ).buildPages(invoice, theme: theme);

    // Struk konsumen tetap satu agregat; checklist gudang terpisah
    // per lokasi (1 lokasi 1 struk, 2 lokasi 2 struk).
    final effectiveChecklists =
        checklists ?? WarehouseChecklistData.listFromInvoice(invoice);
    final checklistPages = await WarehouseChecklistPdfRenderer(config: config)
        .buildPagesForMany(
          effectiveChecklists,
          theme: theme,
          allowSplit: allowChecklistSplit,
        );

    final allPages = <RenderedPdfPage>[...invoicePages, ...checklistPages];
    final pageFormats = <PdfPageFormat>[];
    final itemCounts = <int>[];
    final pageKinds = <SalesPdfPageKind>[];
    final doc = pw.Document(compress: compressPdf, theme: theme);

    for (final page in allPages) {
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
}
