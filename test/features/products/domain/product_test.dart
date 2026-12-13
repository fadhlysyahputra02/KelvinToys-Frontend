import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/features/products/domain/product.dart';

void main() {
  group('Product & ProductPageResult parsing', () {
    test('parses decimal strings and version accurately', () {
      final product = Product.fromJson(<String, dynamic>{
        'id': 1,
        'item_code': 'KT-001',
        'name': 'Mobil Remote Control',
        'pieces_per_box': 12,
        'selling_price_piece': '47500.25',
        'selling_price_box': '510000.00',
        'is_active': true,
        'version': 3,
      });

      expect(product.id, 1);
      expect(product.itemCode, 'KT-001');
      expect(product.piecesPerBox, 12);
      expect(product.sellingPricePiece, '47500.25');
      expect(product.sellingPriceBox, '510000.00');
      expect(product.version, 3);
      expect(product.formattedPricePiece, 'Rp 47.500,25');
      expect(product.formattedPriceBox, 'Rp 510.000');
    });

    test(
      'throws InvalidResponseFormatFailure when version or price is invalid',
      () {
        expect(
          () => Product.fromJson(<String, dynamic>{
            'id': 1,
            'item_code': 'KT-001',
            'name': 'Mobil',
            'pieces_per_box': 12,
            'selling_price_piece': '-10.00',
            'selling_price_box': '510000.00',
            'is_active': true,
            'version': 1,
          }),
          throwsA(isA<InvalidResponseFormatFailure>()),
        );

        expect(
          () => Product.fromJson(<String, dynamic>{
            'id': 1,
            'item_code': 'KT-001',
            'name': 'Mobil',
            'pieces_per_box': 12,
            'selling_price_piece': '10000.00',
            'selling_price_box': '100000.00',
            'is_active': true,
            'version': 0,
          }),
          throwsA(isA<InvalidResponseFormatFailure>()),
        );
      },
    );

    test('parses paginated product response', () {
      final page = ProductPageResult.fromJson(<String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 1,
              'item_code': 'KT-001',
              'name': 'Puzzle Kayu',
              'pieces_per_box': 6,
              'selling_price_piece': '25000.00',
              'selling_price_box': '140000.00',
              'is_active': true,
              'version': 1,
            },
          ],
          'pagination': <String, dynamic>{
            'current_page': 2,
            'per_page': 25,
            'total': 30,
            'last_page': 2,
          },
        },
      });

      expect(page.items, hasLength(1));
      expect(page.pagination.currentPage, 2);
      expect(page.pagination.lastPage, 2);
      expect(page.pagination.hasPreviousPage, isTrue);
      expect(page.pagination.hasNextPage, isFalse);
    });
  });
}
