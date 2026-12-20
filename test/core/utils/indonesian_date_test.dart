import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/utils/indonesian_date.dart';
import 'package:kelvin_toys/features/sales/domain/sale.dart';

void main() {
  group('Indonesian date formatting', () {
    test('formats date with Indonesian month name', () {
      expect(
        formatIndonesianDate(DateTime(2026, 12, 20, 14, 32)),
        '20 Desember 2026',
      );
      expect(formatIndonesianDate(DateTime(2026, 1, 5)), '5 Januari 2026');
    });

    test('formats date and time with dot separator', () {
      expect(
        formatIndonesianDateTime(DateTime(2026, 12, 20, 14, 32)),
        '20 Desember 2026, 14.32',
      );
      expect(
        formatIndonesianDateTime(DateTime(2026, 6, 3, 9, 5)),
        '3 Juni 2026, 09.05',
      );
    });
  });

  group('Sale date parsing', () {
    Map<String, dynamic> saleJson({
      String? finalizedAt,
      String? paidAt,
      String? createdAt,
    }) => <String, dynamic>{
      'id': 1,
      'sale_number': 'SL-20261220-0001',
      'order_id': 5,
      'customer_name_snapshot': 'Toko Ceria',
      'gross_total': '60000.00',
      'discount_total': '0.00',
      'net_total': '60000.00',
      'payment': <String, dynamic>{
        'payment_method': 'cash',
        'transfer_amount': '0.00',
        'cash_tendered': '60000.00',
        'cash_applied': '60000.00',
        'change_amount': '0.00',
        'paid_at': paidAt,
      },
      'items': const <dynamic>[],
      'finalized_at': finalizedAt,
      'created_at': createdAt,
    };

    test('parses finalized_at from list/detail payload', () {
      final sale = Sale.fromJson(
        saleJson(
          finalizedAt: '2026-12-20T14:32:00+07:00',
          paidAt: '2026-12-20T14:32:00+07:00',
          createdAt: '2026-12-20T14:32:00+07:00',
        ),
      );
      expect(sale.finalizedAt, isNotNull);
      expect(sale.saleDate, sale.finalizedAt);
    });

    test('falls back to paid_at then created_at', () {
      final paidOnly = Sale.fromJson(
        saleJson(paidAt: '2026-12-19T10:00:00+07:00'),
      );
      expect(paidOnly.saleDate, paidOnly.payment.paidAt);

      final createdOnly = Sale.fromJson(
        saleJson(createdAt: '2026-12-18T10:00:00+07:00'),
      );
      expect(createdOnly.saleDate, createdOnly.createdAt);

      final noDate = Sale.fromJson(saleJson());
      expect(noDate.saleDate, isNull);
    });
  });
}
