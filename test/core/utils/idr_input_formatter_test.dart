import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/utils/decimal_price.dart';
import 'package:kelvin_toys/core/utils/idr_input_formatter.dart';

TextEditingValue _edit(String text, {int? cursor}) {
  return TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: cursor ?? text.length),
  );
}

void main() {
  const formatter = IdrInputFormatter();

  group('IdrInputFormatter', () {
    test('typing plain digits groups thousands automatically', () {
      var value = const TextEditingValue();
      for (final ch in '5000000'.split('')) {
        final next = _edit(value.text + ch);
        value = formatter.formatEditUpdate(value, next);
      }
      expect(value.text, '5.000.000');
      expect(value.selection.end, value.text.length);
      expect(DecimalPrice.normalizeInput(value.text), '5000000.00');
    });

    test('deleting digits regroups and keeps cursor sensible', () {
      // Backspace at end of 5.000.000 removes the last digit.
      final afterDelete = formatter.formatEditUpdate(
        _edit('5.000.000'),
        _edit('5.000.00'),
      );
      expect(afterDelete.text, '500.000');
      expect(afterDelete.selection.end, afterDelete.text.length);

      // Backspace over a separator only moves the cursor left of it;
      // the value itself is unchanged.
      final overSeparator = formatter.formatEditUpdate(
        _edit('5.000.000', cursor: 2),
        _edit('5000.000', cursor: 1),
      );
      expect(overSeparator.text, '5.000.000');
      expect(overSeparator.selection.end, 1);
    });

    test('editing in the middle keeps cursor after the same digit', () {
      // Insert 9 after "5" in 5.000 -> 59.000, cursor after the 9.
      final result = formatter.formatEditUpdate(
        _edit('5.000', cursor: 1),
        _edit('59.000', cursor: 2),
      );
      expect(result.text, '59.000');
      expect(result.selection.end, 2);
    });

    test('paste plain, grouped, and Rp-prefixed values all group', () {
      for (final pasted in ['5000000', '5.000.000', 'Rp 5.000.000']) {
        final result = formatter.formatEditUpdate(
          const TextEditingValue(),
          _edit(pasted),
        );
        expect(result.text, '5.000.000', reason: pasted);
        expect(DecimalPrice.normalizeInput(result.text), '5000000.00');
      }
    });

    test('manual dot does not break the format', () {
      final result = formatter.formatEditUpdate(_edit('5000'), _edit('5000.'));
      expect(result.text, '5.000');
    });

    test('decimal comma keeps up to two digits', () {
      final result = formatter.formatEditUpdate(
        const TextEditingValue(),
        _edit('45000,5'),
      );
      expect(result.text, '45.000,5');
      expect(DecimalPrice.normalizeInput(result.text), '45000.50');

      final trimmed = formatter.formatEditUpdate(
        _edit('45.000,50'),
        _edit('45.000,509'),
      );
      expect(trimmed.text, '45.000,50');
    });

    test('empty and leading zeros normalize', () {
      expect(formatter.formatEditUpdate(_edit('5'), _edit('')).text, '');
      expect(
        formatter
            .formatEditUpdate(const TextEditingValue(), _edit('007500'))
            .text,
        '7.500',
      );
      expect(
        formatter.formatEditUpdate(const TextEditingValue(), _edit(',5')).text,
        '0,5',
      );
    });
  });

  group('initial and draft values', () {
    test('backend decimal shows grouped and parses back identically', () {
      expect(DecimalPrice.formatForInput('5000000.00'), '5.000.000');
      expect(
        DecimalPrice.normalizeInput(DecimalPrice.formatForInput('45000.50')),
        '45000.50',
      );
    });

    test('draft values in any stored shape display grouped', () {
      expect(formatMoneyDraftForInput('5000000'), '5.000.000');
      expect(formatMoneyDraftForInput('5.000.000'), '5.000.000');
      expect(formatMoneyDraftForInput('45000.50'), '45.000,50');
      expect(formatMoneyDraftForInput(''), '');
      expect(formatMoneyDraftForInput('abc'), 'abc');
    });
  });

  testWidgets('price field formats while typing and parses clean', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextFormField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [IdrInputFormatter()],
            decoration: const InputDecoration(
              labelText: 'Harga Jual per Pcs',
              prefixText: 'Rp ',
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), '5000000');
    await tester.pump();
    expect(controller.text, '5.000.000');
    expect(DecimalPrice.normalizeInput(controller.text), '5000000.00');

    await tester.enterText(find.byType(TextFormField), '1250000,50');
    await tester.pump();
    expect(controller.text, '1.250.000,50');
    expect(DecimalPrice.normalizeInput(controller.text), '1250000.50');
  });
}
