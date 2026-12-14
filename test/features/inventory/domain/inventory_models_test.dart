import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/utils/decimal_price.dart';
import 'package:kelvin_toys/features/inventory/domain/cost_history.dart';
import 'package:kelvin_toys/features/inventory/domain/inventory_product.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_movement.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';

void main() {
  group('Inventory models & precision math', () {
    test('parses sales InventoryProduct without modal fields', () {
      final product = InventoryProduct.fromJson(<String, dynamic>{
        'id': 1,
        'item_code': 'KT-001',
        'name': 'Mobil Remote Control',
        'pieces_per_box': 12,
        'selling_price_piece': '45000.50',
        'selling_price_box': '510000.00',
        'sellable_stock': 24,
        'is_active': true,
      });

      expect(product.sellableStock, 24);
      expect(product.latestCostPiece, isNull);
      expect(product.formattedLatestCost, 'Belum ditetapkan');
    });

    test('distinguishes null latest_cost_piece from 0.00', () {
      final nullCost = InventoryProduct.fromJson(<String, dynamic>{
        'id': 1,
        'item_code': 'KT-001',
        'name': 'Puzzle',
        'pieces_per_box': 12,
        'selling_price_piece': '15000.00',
        'selling_price_box': '170000.00',
        'sellable_stock': 0,
        'latest_cost_piece': null,
        'has_stock_history': false,
        'is_active': true,
        'version': 1,
      });

      final zeroCost = InventoryProduct.fromJson(<String, dynamic>{
        'id': 1,
        'item_code': 'KT-001',
        'name': 'Puzzle',
        'pieces_per_box': 12,
        'selling_price_piece': '15000.00',
        'selling_price_box': '170000.00',
        'sellable_stock': 10,
        'latest_cost_piece': '0.00',
        'has_stock_history': true,
        'is_active': true,
        'version': 1,
      });

      expect(nullCost.latestCostPiece, isNull);
      expect(nullCost.formattedLatestCost, 'Belum ditetapkan');
      expect(zeroCost.latestCostPiece, '0.00');
      expect(zeroCost.formattedLatestCost, 'Rp 0');
    });

    test('computes BigInt line total without double rounding errors', () {
      expect(DecimalPrice.multiplyByInt('10500.00', 24), '252000.00');
      expect(DecimalPrice.multiplyByInt('10000.33', 3), '30000.99');
    });

    test('parses StockReceiptSubmitResult with box input and total_pieces', () {
      final result = StockReceiptSubmitResult.fromJson(<String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'receipt': <String, dynamic>{
            'id': 15,
            'receipt_number': 'RCV-20261214093000-AB12CD',
            'type': 'restock',
            'notes': null,
            'created_by': <String, dynamic>{
              'id': 1,
              'name': 'Admin Utama',
              'username': 'admin_kelvin',
            },
            'posted_at': '2026-12-14T09:30:00+00:00',
            'created_at': '2026-12-14T09:30:00+00:00',
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 22,
                'product_id': 10,
                'product': <String, dynamic>{
                  'id': 10,
                  'item_code': 'KT-EDU-01',
                  'name': 'Puzzle Kayu Angka',
                },
                'input_quantity': 2,
                'input_unit': 'box',
                'snapshot_pieces_per_box': 12,
                'total_pieces': 24,
                'unit_cost_piece': '10500.00',
                'line_total_cost': '252000.00',
                'set_as_latest_cost': true,
              },
            ],
          },
          'idempotent_replay': true,
        },
      });

      expect(result.idempotentReplay, isTrue);
      expect(result.receipt.items.first.inputQuantity, 2);
      expect(result.receipt.items.first.inputUnit, StockInputUnit.box);
      expect(result.receipt.items.first.totalPieces, 24);
      expect(result.receipt.items.first.lineTotalCost, '252000.00');
    });

    test('parses StockMovementPageResult and CostHistoryPageResult', () {
      final movements = StockMovementPageResult.fromJson(<String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 1,
              'product_id': 10,
              'product': null,
              'movement_type': 'restock',
              'quantity_delta': 24,
              'balance_before': 0,
              'balance_after': 24,
              'reference_type': 'stock_receipt',
              'reference_id': 15,
              'actor': <String, dynamic>{
                'id': 1,
                'name': 'Admin',
                'username': 'admin',
              },
              'notes': null,
              'created_at': '2026-12-14T09:30:00+00:00',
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
      expect(movements.items.first.quantityDelta, 24);

      final history = CostHistoryPageResult.fromJson(<String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'product': <String, dynamic>{
            'id': 10,
            'item_code': 'KT-EDU-01',
            'name': 'Puzzle Kayu Angka',
            'latest_cost_piece': '14000.00',
          },
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 1,
              'product_id': 10,
              'cost_before': null,
              'cost_after': '14000.00',
              'change_source': 'initial_stock',
              'reference_type': 'stock_receipt',
              'reference_id': 15,
              'reason': null,
              'actor': <String, dynamic>{
                'id': 1,
                'name': 'Admin',
                'username': 'admin',
              },
              'created_at': '2026-12-14T09:30:00+00:00',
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
      expect(history.items.first.costBefore, isNull);
      expect(history.items.first.costAfter, '14000.00');
    });
  });
}
