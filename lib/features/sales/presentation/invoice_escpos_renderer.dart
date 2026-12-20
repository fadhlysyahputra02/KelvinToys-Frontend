import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';

import '../../../core/utils/decimal_price.dart';
import '../../inventory/domain/stock_receipt.dart';
import '../domain/invoice.dart';
import '../domain/warehouse_checklist.dart';
import 'invoice_pdf_renderer.dart' show formatReceiptDateTime;

/// ESC/POS rendering of the customer receipt and warehouse checklist for
/// direct Bluetooth thermal printing (Android). Content mirrors the PDF
/// documents; lines are plain ASCII so unverified printer codepages stay
/// safe, and every line fits [columns] (48 for 80 mm, 32 for 58 mm).

const int escPos58mmColumns = 32;
const int escPos80mmColumnsDirect = 48;
const int escPosInvoiceItemsPerPage = 15;

String _ascii(String value) {
  const replacements = <String, String>{
    '•': '-',
    '–': '-',
    '—': '-',
    '‘': "'",
    '’': "'",
    '“': '"',
    '”': '"',
    '×': 'x',
    '☐': '[ ]',
  };
  var result = value;
  replacements.forEach((from, to) => result = result.replaceAll(from, to));
  return result.replaceAll(RegExp(r'[^\x20-\x7E]'), '?');
}

List<String> _wrap(String text, int columns, {String indent = ''}) {
  final clean = _ascii(text).trim();
  if (clean.isEmpty) return const <String>[];
  final width = columns - indent.length;
  final lines = <String>[];
  var current = '';
  for (final word in clean.split(RegExp(r'\s+'))) {
    var remaining = word;
    while (remaining.length > width) {
      if (current.isNotEmpty) {
        lines.add('$indent$current');
        current = '';
      }
      lines.add('$indent${remaining.substring(0, width)}');
      remaining = remaining.substring(width);
    }
    if (current.isEmpty) {
      current = remaining;
    } else if (current.length + 1 + remaining.length <= width) {
      current = '$current $remaining';
    } else {
      lines.add('$indent$current');
      current = remaining;
    }
  }
  if (current.isNotEmpty) lines.add('$indent$current');
  return lines;
}

List<String> _leftRight(String left, String right, int columns) {
  final cleanLeft = _ascii(left);
  final cleanRight = _ascii(right);
  final gap = columns - cleanLeft.length - cleanRight.length;
  if (gap < 1) {
    // Label wraps above; the amount keeps the right edge.
    return <String>[..._wrap(cleanLeft, columns), cleanRight.padLeft(columns)];
  }
  return <String>['$cleanLeft${' ' * gap}$cleanRight'];
}

List<String> _labelValue(String label, String value, int columns) {
  final prefix = '$label: ';
  final wrapped = _wrap(value, columns, indent: ' ' * prefix.length);
  if (wrapped.isEmpty) return <String>[_ascii(prefix.trimRight())];
  return <String>['$prefix${wrapped.first.trimLeft()}', ...wrapped.skip(1)];
}

/// Customer receipt split into pages of at most 15 items, like the PDF.
/// Totals and payment only appear on the last page.
List<List<String>> invoiceEscPosPages(InvoiceData invoice, int columns) {
  final separator = '-' * columns;
  final dateText = formatReceiptDateTime(
    invoice.transactionAt ?? invoice.totals.paidAt,
    invoice.displayTimezone,
  );
  final chunks = <List<InvoiceItem>>[];
  for (var i = 0; i < invoice.items.length; i += escPosInvoiceItemsPerPage) {
    final end = i + escPosInvoiceItemsPerPage > invoice.items.length
        ? invoice.items.length
        : i + escPosInvoiceItemsPerPage;
    chunks.add(invoice.items.sublist(i, end));
  }
  if (chunks.isEmpty) chunks.add(const <InvoiceItem>[]);

  return <List<String>>[
    for (var page = 0; page < chunks.length; page++)
      <String>[
        ..._wrap(invoice.store.name.toUpperCase(), columns),
        if (invoice.store.address != null)
          ..._wrap(invoice.store.address!, columns),
        if (invoice.store.phone != null)
          ..._wrap('Telp: ${invoice.store.phone!}', columns),
        'STRUK PELANGGAN',
        if (chunks.length > 1)
          'Halaman ${page + 1} dari ${chunks.length}'
              '${page > 0 ? ' (lanjutan)' : ''}',
        separator,
        ..._labelValue('Tanggal', dateText, columns),
        ..._labelValue('Pelanggan', invoice.customerName, columns),
        if (invoice.salesName != null)
          ..._labelValue('Sales', invoice.salesName!, columns),
        separator,
        for (final item in chunks[page]) ...<String>[
          ..._wrap('${item.lineNumber}. ${item.name}', columns),
          ..._wrap('Kode: ${item.itemCode}', columns, indent: '   '),
          ..._leftRight(
            '   ${item.quantity} '
            '${item.unit == StockInputUnit.box ? 'dus' : 'pcs'}'
            '${item.unit == StockInputUnit.box ? ' (${item.totalPieces} pcs)' : ''}'
            ' @ ${DecimalPrice.formatIdr(item.unitPrice)}'
            '${DecimalPrice.isZero(item.discountAmount) ? '' : ' - Pot. ${DecimalPrice.formatIdr(item.discountAmount)}'}',
            DecimalPrice.formatIdr(item.netLineAmount),
            columns,
          ),
        ],
        separator,
        if (page == chunks.length - 1) ...<String>[
          ..._leftRight(
            'Subtotal',
            DecimalPrice.formatIdr(invoice.totals.subtotalBeforeDiscount),
            columns,
          ),
          if (!DecimalPrice.isZero(invoice.totals.discountTotal))
            ..._leftRight(
              'Potongan',
              DecimalPrice.formatIdr(invoice.totals.discountTotal),
              columns,
            ),
          ..._leftRight(
            'TOTAL',
            DecimalPrice.formatIdr(invoice.totals.netTotal),
            columns,
          ),
          ..._leftRight(
            'Metode',
            invoice.totals.paymentMethod.displayLabel,
            columns,
          ),
          if (!DecimalPrice.isZero(invoice.totals.cashApplied))
            ..._leftRight(
              'Tunai digunakan',
              DecimalPrice.formatIdr(invoice.totals.cashApplied),
              columns,
            ),
          if (!DecimalPrice.isZero(invoice.totals.transferAmount))
            ..._leftRight(
              'Transfer',
              DecimalPrice.formatIdr(invoice.totals.transferAmount),
              columns,
            ),
          if (!DecimalPrice.isZero(invoice.totals.cashTendered))
            ..._leftRight(
              'Tunai diterima',
              DecimalPrice.formatIdr(invoice.totals.cashTendered),
              columns,
            ),
          if (!DecimalPrice.isZero(invoice.totals.changeAmount))
            ..._leftRight(
              'Kembalian',
              DecimalPrice.formatIdr(invoice.totals.changeAmount),
              columns,
            ),
          separator,
          ..._wrap(
            'Terima kasih telah berbelanja di ${invoice.store.name}.',
            columns,
          ),
        ] else
          'Bersambung ke halaman berikutnya...',
      ],
  ];
}

/// Warehouse checklist: quantities and pen checkboxes only, no money.
List<String> checklistEscPosLines(
  WarehouseChecklistData checklist,
  int columns,
) {
  final separator = '-' * columns;
  final dateText = formatReceiptDateTime(
    checklist.transactionAt,
    checklist.displayTimezone,
  );
  return <String>[
    ..._wrap(checklist.storeName.toUpperCase(), columns),
    'CHECKLIST BARANG',
    'UNTUK BAGIAN GUDANG',
    separator,
    ..._labelValue('Referensi', checklist.transactionReference, columns),
    ..._labelValue('Tanggal', dateText, columns),
    ..._labelValue('Pelanggan', checklist.customerName, columns),
    ..._labelValue('Sales', checklist.salesName ?? '-', columns),
    separator,
    for (final item in checklist.items) ...<String>[
      ..._wrap('[ ] ${item.lineNumber}. ${item.name}', columns, indent: '    '),
      ..._wrap('Kode: ${item.itemCode}', columns, indent: '    '),
      ..._wrap(
        'Pesanan: ${item.quantity} '
        '${item.unit == StockInputUnit.box ? 'dus' : 'pcs'}',
        columns,
        indent: '    ',
      ),
      if (item.unit == StockInputUnit.box)
        ..._wrap(
          'Isi: ${item.piecesPerBox} pcs/dus - Total: ${item.totalPieces} pcs',
          columns,
          indent: '    ',
        ),
      separator,
    ],
    ..._leftRight(
      'Jumlah baris barang',
      '${checklist.itemLineCount} baris',
      columns,
    ),
    ..._leftRight(
      'Total barang (pcs)',
      '${checklist.totalPieces} pcs',
      columns,
    ),
    '',
    ..._wrap('Diambil oleh: ______________________', columns),
    '',
    ..._wrap('Diperiksa: _________________________', columns),
    '',
    ..._wrap('Catatan: ___________________________', columns),
    '',
    'Dokumen internal gudang -',
    'bukan bukti pembayaran.',
  ];
}

/// Builds ESC/POS bytes for the selected documents. Each receipt page and
/// the checklist end with feed + cut so combined printing separates them.
Future<List<int>> buildInvoiceEscPosBytes({
  required InvoiceData invoice,
  required WarehouseChecklistData checklist,
  required bool includeInvoice,
  required bool includeChecklist,
  required int columns,
}) async {
  final profile = await CapabilityProfile.load();
  final generator = Generator(
    columns >= escPos80mmColumnsDirect ? PaperSize.mm80 : PaperSize.mm58,
    profile,
  );
  final documents = <List<String>>[
    if (includeInvoice) ...invoiceEscPosPages(invoice, columns),
    if (includeChecklist) checklistEscPosLines(checklist, columns),
  ];
  var bytes = <int>[];
  for (final lines in documents) {
    for (final line in lines) {
      final isTitle = line == 'STRUK PELANGGAN' || line == 'CHECKLIST BARANG';
      final isTotal = line.startsWith('TOTAL');
      bytes += generator.text(
        line,
        styles: PosStyles(
          align: isTitle ? PosAlign.center : PosAlign.left,
          bold: isTitle || isTotal,
        ),
      );
    }
    bytes += generator.feed(2);
    bytes += generator.cut();
  }
  return bytes;
}
