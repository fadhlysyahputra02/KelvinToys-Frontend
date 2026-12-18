import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/features/printer/data/escpos_test_receipt.dart';

void main() {
  group('testReceiptLines', () {
    final printedAt = DateTime(2026, 12, 18, 17, 45);

    test('contains the planned test receipt content', () {
      final lines = testReceiptLines(
        printerName: 'POS80-01',
        printedAt: printedAt,
      );

      expect(lines.first, 'KELVIN TOYS');
      expect(lines, contains('TEST PRINT PRINTER'));
      expect(lines, contains('Printer   : POS80-01'));
      expect(lines, contains('Tanggal   : 18 Des 2026 17:45'));
      expect(lines, contains('Kertas    : 80 mm'));
      expect(lines.any((line) => line.contains('2 x 25.000')), isTrue);
      expect(lines.any((line) => line.startsWith('TOTAL')), isTrue);
      expect(lines.any((line) => line.trimRight().endsWith('50.000')), isTrue);
    });

    test('no line exceeds the 80 mm column width', () {
      final lines = testReceiptLines(
        printerName: 'POS80-01',
        printedAt: printedAt,
      );

      for (final line in lines) {
        expect(
          line.length,
          lessThanOrEqualTo(escPos80mmColumns),
          reason: 'Line too wide: "$line"',
        );
      }
      // The separator and ruler intentionally span the full width so the
      // physical test print reveals the printer's effective print width.
      expect(lines.any((line) => line.length == escPos80mmColumns), isTrue);
    });

    test('uses ASCII only for unverified printer codepages', () {
      final lines = testReceiptLines(
        printerName: 'POS80-01',
        printedAt: printedAt,
      );

      for (final line in lines) {
        expect(line.codeUnits.every((unit) => unit < 128), isTrue);
      }
    });
  });

  group('buildTestReceiptBytes', () {
    test('produces ESC/POS bytes containing the receipt text', () async {
      TestWidgetsFlutterBinding.ensureInitialized();

      final bytes = await buildTestReceiptBytes(
        printerName: 'POS80-01',
        printedAt: DateTime(2026, 12, 18, 17, 45),
      );

      expect(bytes, isNotEmpty);
      final decoded = String.fromCharCodes(bytes);
      expect(decoded, contains('KELVIN TOYS'));
      expect(decoded, contains('TEST PRINT PRINTER'));
      expect(decoded, contains('50.000'));
      // ESC/POS initialize / style commands start with ESC (0x1B).
      expect(bytes, contains(0x1B));
    });
  });
}
