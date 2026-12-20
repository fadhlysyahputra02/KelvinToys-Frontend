import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';

/// Columns available on 80 mm paper with the standard ESC/POS font A.
///
/// This is the value the physical test print is meant to verify: if the
/// separator line wraps or the right edge is cut off on the POS80-01, this
/// constant is the one to adjust.
const int escPos80mmColumns = 48;

const List<String> _monthAbbreviations = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

String _twoDigits(int value) => value.toString().padLeft(2, '0');

/// Formats [value] the way receipts in this app show it, e.g. `18 Des 2026 17:45`.
String formatReceiptDateTime(DateTime value) {
  final month = _monthAbbreviations[value.month - 1];
  return '${value.day} $month ${value.year} '
      '${_twoDigits(value.hour)}:${_twoDigits(value.minute)}';
}

String _leftRight(String left, String right) {
  final gap = escPos80mmColumns - left.length - right.length;
  if (gap < 1) return '$left $right';
  return '$left${' ' * gap}$right';
}

/// Plain-text lines of the test receipt, before ESC/POS styling is applied.
///
/// Kept separate from byte generation so line width and content can be
/// unit-tested without a printer. ASCII only, to stay safe on printer
/// codepages that have not been verified yet.
List<String> testReceiptLines({
  required String printerName,
  required DateTime printedAt,
}) {
  final separator = '-' * escPos80mmColumns;
  final ruler = '1234567890' * 4 + '12345678';
  return <String>[
    'KELVIN TOYS',
    'TEST PRINT PRINTER',
    separator,
    'Printer   : $printerName',
    'Tanggal   : ${formatReceiptDateTime(printedAt)}',
    'Kertas    : 80 mm',
    separator,
    ruler,
    'Teks normal 0123456789',
    'TEKS TEBAL',
    'Rata tengah',
    _leftRight('Kiri', 'Kanan'),
    separator,
    _leftRight('Contoh item', '2 x 25.000'),
    _leftRight('', '---------'),
    _leftRight('TOTAL', '50.000'),
    separator,
    'Jika struk ini terbaca jelas',
    'dan tidak terpotong di tepi,',
    'printer siap digunakan.',
  ];
}

/// Builds the ESC/POS bytes for the 80 mm test receipt.
Future<List<int>> buildTestReceiptBytes({
  required String printerName,
  required DateTime printedAt,
}) async {
  final profile = await CapabilityProfile.load();
  final generator = Generator(PaperSize.mm80, profile);
  final lines = testReceiptLines(
    printerName: printerName,
    printedAt: printedAt,
  );

  var bytes = <int>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final styles = switch (i) {
      0 => const PosStyles(
        align: PosAlign.center,
        bold: true,
        height: PosTextSize.size2,
        width: PosTextSize.size2,
      ),
      1 => const PosStyles(align: PosAlign.center, bold: true),
      9 => const PosStyles(bold: true),
      10 => const PosStyles(align: PosAlign.center),
      15 => const PosStyles(bold: true),
      _ => const PosStyles(),
    };
    bytes += generator.text(line, styles: styles);
  }
  bytes += generator.feed(2);
  bytes += generator.cut();
  return bytes;
}
