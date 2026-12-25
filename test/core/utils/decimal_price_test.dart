import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/utils/decimal_price.dart';

void main() {
  group('DecimalPrice', () {
    test(
      'normalizes Indonesian and canonical decimal inputs without double',
      () {
        expect(DecimalPrice.normalizeInput('45000'), '45000.00');
        expect(DecimalPrice.normalizeInput('45.000'), '45000.00');
        expect(DecimalPrice.normalizeInput('45.000,50'), '45000.50');
        expect(DecimalPrice.normalizeInput('45000,5'), '45000.50');
        expect(DecimalPrice.normalizeInput('45000.50'), '45000.50');
        expect(DecimalPrice.normalizeInput('Rp 1.250.000,25'), '1250000.25');
        expect(DecimalPrice.normalizeInput('0'), '0.00');
      },
    );

    test('rejects invalid or negative inputs', () {
      expect(DecimalPrice.normalizeInput(''), isNull);
      expect(DecimalPrice.normalizeInput('-100'), isNull);
      expect(DecimalPrice.normalizeInput('45000,123'), isNull);
      expect(DecimalPrice.normalizeInput('45.000.12'), isNull);
      expect(DecimalPrice.normalizeInput('abc'), isNull);
    });

    test('formats canonical decimals into Indonesian Rupiah display', () {
      // Display has no decimals, rounded half-up to the nearest rupiah.
      expect(DecimalPrice.formatIdr('45000.50'), 'Rp 45.001');
      expect(DecimalPrice.formatIdr('45000.49'), 'Rp 45.000');
      expect(DecimalPrice.formatIdr('510000.00'), 'Rp 510.000');
      expect(DecimalPrice.formatIdr('1250000.05'), 'Rp 1.250.000');
      expect(DecimalPrice.formatIdr('5210666.67'), 'Rp 5.210.667');
      expect(DecimalPrice.formatIdr('619066.67'), 'Rp 619.067');
      expect(DecimalPrice.formatIdr('0.00'), 'Rp 0');
      expect(DecimalPrice.formatIdr('0.49'), 'Rp 0');
      expect(DecimalPrice.formatIdr('0.50'), 'Rp 1');
      expect(DecimalPrice.formatIdr('999999.99'), 'Rp 1.000.000');
    });

    test('formats signed decimals without decimals, zero has no minus', () {
      expect(DecimalPrice.formatSignedIdr('-15000.50'), '-Rp 15.001');
      expect(DecimalPrice.formatSignedIdr('-619066.67'), '-Rp 619.067');
      expect(DecimalPrice.formatSignedIdr('63000.00'), 'Rp 63.000');
      expect(DecimalPrice.formatSignedIdr('-0.49'), 'Rp 0');
      expect(DecimalPrice.formatSignedIdr('0.00'), 'Rp 0');
    });

    test('formats canonical decimals for editing input', () {
      expect(DecimalPrice.formatForInput('45000.50'), '45.000,50');
      expect(DecimalPrice.formatForInput('510000.00'), '510.000');
    });
  });
}
