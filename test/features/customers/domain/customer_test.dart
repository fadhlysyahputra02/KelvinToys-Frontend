import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/features/customers/domain/customer.dart';

void main() {
  group('Customer & CustomerPageResult parsing', () {
    test('parses valid customer and version', () {
      final customer = Customer.fromJson(<String, dynamic>{
        'id': 1,
        'name': 'Bintang Mainan',
        'is_active': true,
        'version': 2,
      });

      expect(customer.id, 1);
      expect(customer.name, 'Bintang Mainan');
      expect(customer.isActive, isTrue);
      expect(customer.version, 2);
    });

    test(
      'throws InvalidResponseFormatFailure when name or version is invalid',
      () {
        expect(
          () => Customer.fromJson(<String, dynamic>{
            'id': 1,
            'name': '',
            'is_active': true,
            'version': 1,
          }),
          throwsA(isA<InvalidResponseFormatFailure>()),
        );

        expect(
          () => Customer.fromJson(<String, dynamic>{
            'id': 1,
            'name': 'Bintang',
            'is_active': true,
            'version': 0,
          }),
          throwsA(isA<InvalidResponseFormatFailure>()),
        );
      },
    );

    test('parses last_order_at and days_since_last_order from backend', () {
      final customer = Customer.fromJson(<String, dynamic>{
        'id': 1,
        'name': 'Bintang Mainan',
        'is_active': true,
        'version': 2,
        'last_order_at': '2026-12-24T10:30:00+07:00',
        'days_since_last_order': 5,
      });

      expect(customer.hasOrdered, isTrue);
      expect(customer.lastOrderAt, DateTime.utc(2026, 12, 24, 3, 30));
      expect(customer.daysSinceLastOrder, 5);
      // Nilai backend dipakai apa adanya.
      expect(
        customer.effectiveDaysSinceLastOrder(now: DateTime.utc(2027, 1, 10)),
        5,
      );
    });

    test('belum pernah order: field null/absen menghasilkan jarak null', () {
      final explicitNull = Customer.fromJson(<String, dynamic>{
        'id': 1,
        'name': 'Baru',
        'is_active': true,
        'version': 1,
        'last_order_at': null,
        'days_since_last_order': null,
      });
      final absent = Customer.fromJson(<String, dynamic>{
        'id': 2,
        'name': 'Lama',
        'is_active': true,
        'version': 1,
      });

      for (final customer in [explicitNull, absent]) {
        expect(customer.hasOrdered, isFalse);
        expect(customer.lastOrderAt, isNull);
        expect(customer.effectiveDaysSinceLastOrder(), isNull);
      }
    });

    test(
      'fallback: jarak dihitung dari last_order_at per kalender Jakarta',
      () {
        // Order 24 Des 23.30 WIB, "sekarang" 29 Des 00.30 WIB: beda
        // tanggal kalender Jakarta = 5 hari, bukan 4 hari 1 jam.
        final customer = Customer.fromJson(<String, dynamic>{
          'id': 1,
          'name': 'Bintang Mainan',
          'is_active': true,
          'version': 1,
          'last_order_at': '2026-12-24T23:30:00+07:00',
        });

        expect(
          customer.effectiveDaysSinceLastOrder(
            now: DateTime.parse('2026-12-29T00:30:00+07:00'),
          ),
          5,
        );
        // Order hari ini (Jakarta) = 0 hari.
        expect(
          customer.effectiveDaysSinceLastOrder(
            now: DateTime.parse('2026-12-24T23:59:00+07:00'),
          ),
          0,
        );
        // Zona perangkat lain tidak menggeser: 24 Des 18.00 UTC sudah
        // 25 Des 01.00 WIB, jadi jaraknya 1 hari dari order 24 Des WIB.
        expect(
          customer.effectiveDaysSinceLastOrder(
            now: DateTime.utc(2026, 12, 24, 18),
          ),
          1,
        );
      },
    );

    test('last_order_at tanpa zona dianggap jam Asia/Jakarta', () {
      final withTime = Customer.fromJson(<String, dynamic>{
        'id': 1,
        'name': 'Bintang Mainan',
        'is_active': true,
        'version': 1,
        'last_order_at': '2026-12-29 00:15:00',
      });
      final dateOnly = Customer.fromJson(<String, dynamic>{
        'id': 2,
        'name': 'Toko Ceria',
        'is_active': true,
        'version': 1,
        'last_order_at': '2026-12-29',
      });

      // 29 Des 00.15 WIB = 28 Des 17.15 UTC.
      expect(withTime.lastOrderAt, DateTime.utc(2026, 12, 28, 17, 15));
      expect(
        withTime.effectiveDaysSinceLastOrder(
          now: DateTime.parse('2026-12-29T09:00:00+07:00'),
        ),
        0,
      );
      expect(dateOnly.lastOrderAt, DateTime.utc(2026, 12, 28, 17));
    });

    test('days_since_last_order toleran angka string dan negatif', () {
      final customer = Customer.fromJson(<String, dynamic>{
        'id': 1,
        'name': 'Bintang Mainan',
        'is_active': true,
        'version': 1,
        'last_order_at': '2026-12-29T08:00:00+07:00',
        'days_since_last_order': '0',
      });
      expect(customer.effectiveDaysSinceLastOrder(), 0);

      const skewed = Customer(
        id: 2,
        name: 'Toko Ceria',
        isActive: true,
        version: 1,
        daysSinceLastOrder: -1,
      );
      expect(skewed.effectiveDaysSinceLastOrder(), 0);
    });

    test('parses paginated customer response', () {
      final result = CustomerPageResult.fromJson(<String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 10,
              'name': 'Toko Ceria',
              'is_active': true,
              'version': 1,
            },
          ],
          'pagination': <String, dynamic>{
            'current_page': 1,
            'per_page': 25,
            'total': 1,
            'last_page': 1,
          },
        },
      });

      expect(result.items, hasLength(1));
      expect(result.items.first.id, 10);
      expect(result.pagination.total, 1);
    });
  });
}
