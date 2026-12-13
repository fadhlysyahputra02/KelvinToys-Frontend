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
