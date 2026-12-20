import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';

import '../../../core/utils/decimal_price.dart';
import '../../sales/presentation/invoice_escpos_renderer.dart'
    show escPos80mmColumnsDirect;
import '../domain/sales_return.dart';

/// ESC/POS rendering of the return receipt for direct Bluetooth thermal
/// printing (Android). Content mirrors the return receipt document:
/// store, return number, original sale, date, customer, reason, items
/// with qty and refund amounts, total refund, and statuses. Lines are
/// plain ASCII and fit [columns] (48 for 80 mm, 32 for 58 mm).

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

String _formatReturnedAt(DateTime value) {
  final local = value.toLocal();
  final d = local.day.toString().padLeft(2, '0');
  final m = local.month.toString().padLeft(2, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$d/$m/${local.year} $hh:$mm';
}

List<String> returnReceiptEscPosLines(ReturnReceiptData receipt, int columns) {
  final separator = '-' * columns;
  final refundStatusLabel = switch (receipt.refundStatus) {
    ReturnRefundStatus.notRequired => 'Tidak diperlukan pengembalian uang',
    ReturnRefundStatus.pending =>
      'Uang belum dikembalikan (BELUM LUNAS / PENDING)',
    ReturnRefundStatus.settled =>
      'Pengembalian uang sudah dicatat admin '
          '(${receipt.refundMethod?.displayLabel ?? '-'})',
  };
  return <String>[
    ..._wrap(receipt.store.name.toUpperCase(), columns),
    if (receipt.store.address != null)
      ..._wrap(receipt.store.address!, columns),
    if (receipt.store.phone != null)
      ..._wrap('Telp: ${receipt.store.phone!}', columns),
    receipt.documentTitle.toUpperCase(),
    separator,
    ..._labelValue('No. Retur', receipt.returnNumber, columns),
    ..._labelValue('Ref. Jual', receipt.saleNumber, columns),
    ..._labelValue('Tanggal', _formatReturnedAt(receipt.returnedAt), columns),
    ..._labelValue('Pelanggan', receipt.customerName, columns),
    if (receipt.salesOwnerName != null)
      ..._labelValue('Sales', receipt.salesOwnerName!, columns),
    if (receipt.processedByName != null)
      ..._labelValue('Admin', receipt.processedByName!, columns),
    ..._labelValue('Alasan', receipt.reason, columns),
    separator,
    for (final item in receipt.items) ...<String>[
      ..._wrap('${item.lineNumber}. ${item.productName}', columns),
      if (item.itemCode.isNotEmpty)
        ..._wrap('Kode: ${item.itemCode}', columns, indent: '   '),
      ..._leftRight(
        '   ${item.returnPieces} pcs - Gross '
        '${DecimalPrice.formatIdr(item.grossReturnAmount)}'
        '${DecimalPrice.isZero(item.discountAllocated) ? '' : ' - Pot. ${DecimalPrice.formatIdr(item.discountAllocated)}'}',
        DecimalPrice.formatIdr(item.netRefundAmount),
        columns,
      ),
    ],
    separator,
    ..._leftRight(
      'Gross Retur',
      DecimalPrice.formatIdr(receipt.grossReturnTotal),
      columns,
    ),
    ..._leftRight(
      'Alokasi Potongan',
      '-${DecimalPrice.formatIdr(receipt.discountAllocatedTotal)}',
      columns,
    ),
    ..._leftRight(
      'Total Nilai Retur',
      DecimalPrice.formatIdr(receipt.refundDue),
      columns,
    ),
    separator,
    ..._wrap(
      'Status Pemeriksaan: ${receipt.inspectionStatus.displayLabel}',
      columns,
    ),
    ..._wrap('Status Pengembalian Uang: $refundStatusLabel', columns),
    if (receipt.refundStatus == ReturnRefundStatus.settled) ...<String>[
      if (receipt.refundCashAmount != null &&
          !DecimalPrice.isZero(receipt.refundCashAmount!))
        ..._leftRight(
          'Tunai',
          DecimalPrice.formatIdr(receipt.refundCashAmount!),
          columns,
        ),
      if (receipt.refundTransferAmount != null &&
          !DecimalPrice.isZero(receipt.refundTransferAmount!))
        ..._leftRight(
          'Transfer',
          DecimalPrice.formatIdr(receipt.refundTransferAmount!),
          columns,
        ),
      if (receipt.refundTransferReference != null)
        ..._labelValue(
          'Ref. Transfer',
          receipt.refundTransferReference!,
          columns,
        ),
    ],
    separator,
    ..._wrap('Dokumen Bukti Retur - ${receipt.returnNumber}', columns),
  ];
}

/// Builds ESC/POS bytes for the return receipt, ending with feed + cut.
Future<List<int>> buildReturnReceiptEscPosBytes({
  required ReturnReceiptData receipt,
  required int columns,
}) async {
  final profile = await CapabilityProfile.load();
  final generator = Generator(
    columns >= escPos80mmColumnsDirect ? PaperSize.mm80 : PaperSize.mm58,
    profile,
  );
  final title = receipt.documentTitle.toUpperCase();
  var bytes = <int>[];
  for (final line in returnReceiptEscPosLines(receipt, columns)) {
    final isTitle = line == title;
    final isTotal = line.startsWith('Total Nilai Retur');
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
  return bytes;
}
