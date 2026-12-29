import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/routes.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_client.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/inventory/domain/inventory_product.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';
import 'package:kelvin_toys/features/orders/domain/order.dart';
import 'package:kelvin_toys/features/products/data/products_repository.dart';
import 'package:kelvin_toys/features/products/domain/product.dart';
import 'package:kelvin_toys/features/sales/domain/invoice.dart';
import 'package:kelvin_toys/features/sales/domain/sale.dart';
import 'package:kelvin_toys/features/sales/domain/warehouse_checklist.dart'
    hide WarehouseChecklistItem;
import 'package:kelvin_toys/features/sales/presentation/invoice_pdf_renderer.dart';
import 'package:kelvin_toys/features/sales/presentation/sales_print_bundle_renderer.dart';
import 'package:kelvin_toys/features/sales/presentation/warehouse_checklist_pdf_renderer.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_locations_repository.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_transfer.dart';
import 'package:kelvin_toys/features/stock_locations/presentation/admin_stock_locations_page.dart';
import 'package:kelvin_toys/features/stock_locations/presentation/stock_location_widgets.dart';
import 'package:kelvin_toys/features/warehouse/data/warehouse_repository.dart';
import 'package:kelvin_toys/features/warehouse/domain/warehouse_models.dart';
import 'package:kelvin_toys/features/warehouse/presentation/warehouse_checklist_detail_page.dart';
import 'package:kelvin_toys/features/warehouse/presentation/warehouse_products_page.dart';

InvoiceData _invoice({required bool withAllocations}) {
  return InvoiceData(
    store: const InvoiceStore(name: 'Kelvin Toys'),
    transactionId: 12,
    transactionReference: 'SL-TEST-1',
    orderId: 45,
    transactionAt: '2026-12-28T10:00:00.000Z',
    displayTimezone: 'Asia/Jakarta',
    customerName: 'Toko Bintang',
    salesName: 'Budi Sales',
    salesNameIsSnapshot: true,
    items: <InvoiceItem>[
      InvoiceItem(
        lineNumber: 1,
        itemCode: 'KT-001',
        name: 'Boneka',
        quantity: 15,
        unit: StockInputUnit.pcs,
        piecesPerBox: 12,
        totalPieces: 15,
        unitPrice: '10000.00',
        grossLineAmount: '150000.00',
        discountAmount: '0.00',
        netLineAmount: '150000.00',
        allocations: withAllocations
            ? const <StockAllocation>[
                StockAllocation(
                  stockLocationId: 1,
                  locationName: 'Store',
                  locationType: StockLocationType.store,
                  quantityPieces: 10,
                ),
                StockAllocation(
                  stockLocationId: 2,
                  locationName: 'A',
                  locationType: StockLocationType.external,
                  quantityPieces: 5,
                ),
              ]
            : const <StockAllocation>[],
      ),
      const InvoiceItem(
        lineNumber: 2,
        itemCode: 'KT-002',
        name: 'Mobil',
        quantity: 3,
        unit: StockInputUnit.pcs,
        piecesPerBox: 6,
        totalPieces: 3,
        unitPrice: '20000.00',
        grossLineAmount: '60000.00',
        discountAmount: '0.00',
        netLineAmount: '60000.00',
        allocations: <StockAllocation>[
          StockAllocation(
            stockLocationId: 2,
            locationName: 'A',
            locationType: StockLocationType.external,
            quantityPieces: 3,
          ),
        ],
      ),
    ],
    itemCount: 2,
    totals: const InvoiceTotals(
      subtotalBeforeDiscount: '210000.00',
      discountTotal: '0.00',
      netTotal: '210000.00',
      paymentMethod: PaymentMethod.cash,
      cashApplied: '210000.00',
      transferAmount: '0.00',
      cashTendered: '210000.00',
      changeAmount: '0.00',
    ),
  );
}

String _pdfText(List<int> bytes) {
  final raw = latin1.decode(bytes);
  final buffer = StringBuffer();
  for (final match in RegExp(r'\((?:\\.|[^()\\])*\)').allMatches(raw)) {
    buffer.write(
      match
          .group(0)!
          .substring(1, match.group(0)!.length - 1)
          .replaceAll(r'\(', '(')
          .replaceAll(r'\)', ')'),
    );
    buffer.write(' ');
  }
  return buffer.toString();
}

void main() {
  group('role admin_gudang', () {
    test('dikenali dari API, terikat stock_location_id, area /gudang', () {
      final user = UserAccount.fromJson(<String, dynamic>{
        'id': 9,
        'name': 'Admin Luar A',
        'username': 'luar_a',
        'role': 'admin_gudang',
        'is_active': true,
        'store_id': 1,
        'stock_location_id': 2,
        'stock_location': <String, dynamic>{
          'id': 2,
          'name': 'A',
          'type': 'external',
        },
      });
      expect(user.role, UserRole.warehouseAdmin);
      expect(user.role.apiValue, 'admin_gudang');
      expect(user.stockLocationId, 2);
      expect(user.stockLocationName, 'A');
      expect(AppRoutes.homeFor(user.role), '/gudang/home');
      expect(AppRoutes.productsFor(user.role), '/gudang/barang');
      expect(
        AppRoutes.sanitizeInternalRedirect(
          '/gudang/checklist/7',
          role: user.role,
        ),
        '/gudang/checklist/7',
      );
      // Tanpa menu lain: area admin/sales ditolak.
      expect(
        AppRoutes.sanitizeInternalRedirect('/admin/barang', role: user.role),
        isNull,
      );
      expect(
        AppRoutes.sanitizeInternalRedirect('/sales/pesanan', role: user.role),
        isNull,
      );
      expect(
        AppRoutes.sanitizeInternalRedirect(
          '/admin/gudang-luar',
          role: UserRole.administrator,
        ),
        '/admin/gudang-luar',
      );
    });
  });

  group('parsing lokasi stok toleran', () {
    test('produk dengan stock_locations + total, store dulu', () {
      final product = InventoryProduct.fromJson(<String, dynamic>{
        'id': 1,
        'item_code': 'KT-001',
        'name': 'Boneka',
        'pieces_per_box': 12,
        'selling_price_piece': '10000.00',
        'selling_price_box': '110000.00',
        'sellable_stock': 15,
        'available_stock': 13,
        'is_active': true,
        'version': 1,
        'total_available_pieces': 13,
        'stock_locations': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 2,
            'name': 'A',
            'type': 'external',
            'quantity_pieces': 5,
            'available_pieces': 4,
          },
          <String, dynamic>{
            'id': 1,
            'name': 'Store',
            'type': 'store',
            'quantity_pieces': 10,
            'available_pieces': 9,
          },
        ],
      });
      expect(product.stockLocations.map((l) => l.displayLabel), <String>[
        'Store',
        'Gudang Luar A',
      ]);
      expect(product.stockLocations.first.breakdownLabel, contains('10 pcs'));
      expect(product.totalQuantityPieces, 15);
      expect(product.effectiveAvailableStock, 13);
    });

    test('data lama tanpa field lokasi tetap jalan', () {
      final product = Product.fromJson(<String, dynamic>{
        'id': 1,
        'item_code': 'KT-001',
        'name': 'Boneka',
        'pieces_per_box': 12,
        'selling_price_piece': '10000.00',
        'selling_price_box': '110000.00',
        'is_active': true,
        'version': 1,
      });
      expect(product.stockLocations, isEmpty);
      expect(product.totalAvailablePieces, isNull);
    });

    test('payload admin_gudang tanpa harga tetap terparse', () {
      final product = Product.fromJson(<String, dynamic>{
        'id': 1,
        'item_code': 'KT-001',
        'name': 'Boneka',
        'pieces_per_box': 12,
        'stock_locations': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 2,
            'name': 'A',
            'type': 'external',
            'quantity_pieces': 5,
            'available_pieces': 5,
          },
        ],
      });
      expect(product.sellingPricePiece, '0');
      expect(product.effectiveTotalAvailablePieces, 5);
    });

    test('alokasi order item terparse store dulu lalu gudang luar', () {
      final item = OrderItem.fromJson(<String, dynamic>{
        'id': 1,
        'product_id': 1,
        'item_code_snapshot': 'KT-001',
        'product_name_snapshot': 'Boneka',
        'input_quantity': 15,
        'input_unit': 'pcs',
        'snapshot_pieces_per_box': 12,
        'total_pieces': 15,
        'unit_price_snapshot': '10000.00',
        'line_total': '150000.00',
        'allocations': <Map<String, dynamic>>[
          <String, dynamic>{
            'stock_location_id': 2,
            'location_name': 'A',
            'location_type': 'external',
            'quantity_pieces': 5,
          },
          <String, dynamic>{
            'stock_location_id': 1,
            'location_name': 'Store',
            'location_type': 'store',
            'quantity_pieces': 10,
          },
        ],
      });
      expect(
        StockAllocation.summaryLabel(item.allocations),
        'Alokasi: Store 10 pcs • Gudang Luar A 5 pcs',
      );
    });

    test('checklist berkelompok lokasi dari backend', () {
      final detail = WarehouseChecklistDetail.fromJson(<String, dynamic>{
        'order_id': 7,
        'order_number': 'ORD-7',
        'order_status': 'confirmed',
        'customer_name_snapshot': 'Toko Pelanggan',
        'checklist': <String, dynamic>{
          'status': 'pending',
          'total_items': 2,
          'checked_items': 0,
        },
        'location_groups': <Map<String, dynamic>>[
          <String, dynamic>{
            'location': <String, dynamic>{
              'id': 2,
              'name': 'A',
              'type': 'external',
              'label': 'Stock Gudang Luar A',
            },
            'checklist': <String, dynamic>{
              'id': 21,
              'status': 'in_progress',
              'total_items': 1,
              'checked_items': 0,
            },
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 11,
                'product_id': 1,
                'item_code_snapshot': 'KT-001',
                'product_name_snapshot': 'Boneka',
                'quantity_pieces': 5,
                'is_checked': false,
              },
            ],
          },
          <String, dynamic>{
            'location': <String, dynamic>{
              'id': 1,
              'name': 'Store',
              'type': 'store',
              'label': 'Stock Gudang Store',
            },
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 11,
                'product_id': 1,
                'item_code_snapshot': 'KT-001',
                'product_name_snapshot': 'Boneka',
                'quantity_pieces': 10,
                'is_checked': false,
              },
            ],
          },
        ],
      });
      expect(detail.displayGroups.map((g) => g.label), <String>[
        'Stock Gudang Store',
        'Stock Gudang A',
      ]);
      expect(detail.displayGroups.first.items.single.totalPieces, 10);
      expect(detail.displayGroups.last.items.single.totalPieces, 5);
    });
  });

  group('struk konsumen satu agregat, checklist per lokasi', () {
    test('dua lokasi menjadi dua dokumen checklist berlabel', () {
      final checklists = WarehouseChecklistData.listFromInvoice(
        _invoice(withAllocations: true),
      );
      expect(checklists, hasLength(2));
      expect(checklists.first.receiptLocationLabel, 'Stock Gudang Store');
      expect(checklists.first.items.single.totalPieces, 10);
      expect(checklists.last.receiptLocationLabel, 'Stock Gudang A');
      expect(checklists.last.items.map((i) => i.totalPieces), <int>[5, 3]);
      expect(checklists.last.totalPieces, 8);
    });

    test('tanpa alokasi satu checklist Stock Gudang Store (data lama)', () {
      final invoice = _invoice(withAllocations: false);
      // Item kedua tetap punya alokasi luar di fixture; buat versi bersih.
      final legacy = InvoiceData(
        store: invoice.store,
        transactionId: invoice.transactionId,
        transactionReference: invoice.transactionReference,
        orderId: invoice.orderId,
        displayTimezone: invoice.displayTimezone,
        customerName: invoice.customerName,
        salesNameIsSnapshot: true,
        items: <InvoiceItem>[invoice.items.first],
        itemCount: 1,
        totals: invoice.totals,
      );
      final checklists = WarehouseChecklistData.listFromInvoice(legacy);
      expect(checklists, hasLength(1));
      expect(checklists.single.receiptLocationLabel, 'Stock Gudang Store');
      expect(checklists.single.items.single.totalPieces, 15);
    });

    test(
      'PDF gabungan: 1 struk konsumen + 2 struk checklist berlabel',
      () async {
        final invoice = _invoice(withAllocations: true);
        final combined = await const SalesPrintBundleRenderer()
            .renderCombinedDetailed(invoice, compressPdf: false);
        expect(combined.pageKinds, const <SalesPdfPageKind>[
          SalesPdfPageKind.invoice,
          SalesPdfPageKind.warehouseChecklist,
          SalesPdfPageKind.warehouseChecklist,
        ]);
        final text = _pdfText(combined.bytes);
        expect(text, contains('Stock Gudang Store'));
        expect(text, contains('Stock Gudang A'));
        // Struk konsumen agregat: item tampil sekali dengan qty utuh,
        // tanpa rincian lokasi di bagian konsumen (label lokasi hanya
        // muncul di checklist).
        expect('Stock Gudang'.allMatches(text).length, 2);

        final checklistOnly = await const WarehouseChecklistPdfRenderer()
            .renderManyDetailed(
              WarehouseChecklistData.listFromInvoice(invoice),
              compressPdf: false,
            );
        expect(checklistOnly.pageFormats, hasLength(2));
        expect(checklistOnly.itemCountsPerPage, <int>[1, 2]);
      },
    );
  });

  group('repository gudang luar', () {
    test(
      'CRUD lokasi + transfer + barang admin_gudang kontrak yang benar',
      () async {
        final client = _CapturingApiClient();
        final repo = ApiStockLocationsRepository(apiClient: client);

        final locations = await repo.fetchStockLocations();
        expect(locations.map((l) => l.displayLabel), <String>[
          'Store',
          'Gudang Luar A',
          'Gudang Luar B',
        ]);

        await repo.createStockLocation(name: 'C');
        expect(client.calls.last, 'POST /admin/stock-locations');
        expect(client.lastData, <String, dynamic>{
          'name': 'C',
          'type': 'external',
        });

        await repo.updateStockLocation(id: 2, name: 'A Baru');
        expect(client.calls.last, 'PATCH /admin/stock-locations/2');

        final transfer = await repo.transferStockToExternalWarehouse(
          productId: 100,
          destinationStockLocationId: 2,
          quantityPieces: 12,
          reason: 'Stok gudang luar menipis',
        );
        expect(client.calls.last, 'POST /admin/inventory/transfers');
        expect(client.lastData?['product_id'], 100);
        expect(client.lastData?['to_stock_location_id'], 2);
        expect(client.lastData?['quantity_pieces'], 12);
        expect(client.lastData?['reason'], 'Stok gudang luar menipis');
        expect(client.lastData?['direction'], 'store_to_warehouse');
        expect(client.lastData?['idempotency_key'], isA<String>());
        expect(transfer.message, isNotEmpty);

        // Tarik dari gudang ke Store: field gudang lama tetap
        // to_stock_location_id, arah dinyatakan direction.
        final pull = await repo.transferStock(
          productId: 100,
          warehouseStockLocationId: 2,
          quantityPieces: 3,
          reason: 'Stok Store menipis',
          direction: StockTransferDirection.warehouseToStore,
        );
        expect(client.calls.last, 'POST /admin/inventory/transfers');
        expect(client.lastData?['product_id'], 100);
        expect(client.lastData?['to_stock_location_id'], 2);
        expect(client.lastData?['quantity_pieces'], 3);
        expect(client.lastData?['reason'], 'Stok Store menipis');
        expect(client.lastData?['direction'], 'warehouse_to_store');
        expect(client.lastData?['idempotency_key'], isA<String>());
        expect(pull.message, isNotEmpty);

        await repo.addExternalWarehouseProduct(
          productId: 100,
          quantityPieces: 24,
        );
        expect(client.calls.last, 'POST /admin-gudang/products');
        expect(client.lastData, <String, dynamic>{
          'product_id': 100,
          'quantity_pieces': 24,
        });

        await repo.setExternalWarehouseProductQty(
          productId: 100,
          quantityPieces: 30,
          reason: 'Hitung fisik',
        );
        expect(client.calls.last, 'PATCH /admin-gudang/products/100');
        expect(client.lastData?['quantity_pieces'], 30);

        await repo.deleteExternalWarehouseProduct(id: 100);
        expect(client.calls.last, 'DELETE /admin-gudang/products/100');
      },
    );

    test('hard delete hasil hanya pesan tetap sukses', () {
      final result = ProductDeleteResult.fromJson(<String, dynamic>{
        'success': true,
        'data': <String, dynamic>{'message': 'Barang dihapus permanen.'},
      });
      expect(result.deleted, isTrue);
    });
  });

  group('widget gudang luar', () {
    testWidgets('rincian lokasi item tampil dengan total', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: StockLocationBreakdown(
              locations: <ProductStockLocation>[
                ProductStockLocation(
                  id: 1,
                  name: 'Store',
                  type: StockLocationType.store,
                  quantityPieces: 10,
                  availablePieces: 10,
                ),
                ProductStockLocation(
                  id: 2,
                  name: 'A',
                  type: StockLocationType.external,
                  quantityPieces: 5,
                  availablePieces: 5,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Store: 10 pcs'), findsOneWidget);
      expect(find.text('A: 5 pcs'), findsOneWidget);
      expect(find.textContaining('Gudang Luar'), findsNothing);
      expect(find.text('Total: 15 pcs'), findsOneWidget);
    });

    testWidgets('admin_gudang: barang qty-only tanpa harga, bisa tambah dan '
        'ajukan pindah semua (bukan hapus langsung)', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_warehouseAdminUser),
            ),
            warehouseRepositoryProvider.overrideWithValue(
              _FakeWarehouseRepository(),
            ),
            stockLocationsRepositoryProvider.overrideWithValue(
              _FakeStockLocationsRepository(),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: WarehouseProductsPage()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.textContaining('Gudang Luar A'), findsWidgets);
      expect(find.text('Tambah Barang'), findsOneWidget);
      expect(find.text('Edit Qty'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Ajukan Pindah Semua ke Store'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Ajukan Pindah Semua ke Store'), findsOneWidget);
      // Baris ber-qty tidak menawarkan hapus langsung.
      expect(find.text('Hapus Barang'), findsNothing);
      // Tanpa harga/modal di mana pun.
      expect(find.textContaining('Harga Pcs'), findsNothing);
      expect(find.textContaining('Harga Dus'), findsNothing);
      expect(find.textContaining('Modal'), findsNothing);
      expect(find.textContaining('Rp'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Tambah Barang'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Tambah Barang'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Tambah Barang ke Gudang Luar'), findsOneWidget);
      expect(find.textContaining('Harga Pcs'), findsNothing);
      expect(find.textContaining('Harga Dus'), findsNothing);
    });

    testWidgets('checklist detail berkelompok per lokasi', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            warehouseRepositoryProvider.overrideWithValue(
              _FakeWarehouseRepository(),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: WarehouseChecklistDetailPage(orderId: 7)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Stock Gudang Store'), findsOneWidget);
      expect(find.text('Stock Gudang A'), findsOneWidget);
      expect(find.textContaining('10 pcs'), findsWidgets);
      expect(find.textContaining('5 pcs'), findsWidgets);
    });

    testWidgets('admin utama mengelola gudang luar, akun via Akun Karyawan', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            stockLocationsRepositoryProvider.overrideWithValue(
              _FakeStockLocationsRepository(),
            ),
          ],
          child: const MaterialApp(home: AdminStockLocationsPage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Gudang Luar'), findsWidgets);
      expect(find.text('Store'), findsOneWidget);
      expect(find.text('Gudang Luar A'), findsWidgets);
      expect(find.text('Gudang Luar B'), findsOneWidget);
      expect(find.text('Tambah Gudang Luar'), findsOneWidget);
      // Akun Admin Gudang tidak lagi dibuat di halaman ini.
      expect(find.text('Tambah Admin Gudang'), findsNothing);
      expect(find.text('Akun Admin Gudang'), findsOneWidget);
      expect(find.textContaining('halaman Akun Karyawan'), findsOneWidget);
    });
  });
}

const _warehouseAdminUser = UserAccount(
  id: 9,
  name: 'Admin Luar A',
  username: 'luar_a',
  role: UserRole.warehouseAdmin,
  isActive: true,
  storeId: 1,
  stockLocationId: 2,
  stockLocationName: 'A',
  stockLocationType: 'external',
);

class _FakeAuthController extends AuthController {
  _FakeAuthController(this.user);

  final UserAccount user;

  @override
  AuthState build() => AuthAuthenticated(user);
}

class _CapturingApiClient extends ApiClient {
  _CapturingApiClient()
    : super(config: AppConfig.fromRaw('http://localhost:8000/api/v1'));

  final List<String> calls = <String>[];
  Map<String, dynamic>? lastData;

  Map<String, dynamic> _envelope(String method, String path) {
    calls.add('$method $path');
    if (path == '/admin/stock-locations' && method == 'GET') {
      return <String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{'id': 2, 'name': 'A', 'type': 'external'},
            <String, dynamic>{'id': 1, 'name': 'Store', 'type': 'store'},
            <String, dynamic>{'id': 3, 'name': 'B', 'type': 'external'},
          ],
        },
      };
    }
    if (path.startsWith('/admin/stock-locations')) {
      return <String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'stock_location': <String, dynamic>{
            'id': 4,
            'name': 'C',
            'type': 'external',
          },
        },
      };
    }
    if (path == '/admin/warehouse-users') {
      return <String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'user': <String, dynamic>{
            'id': 9,
            'name': 'Admin Luar A',
            'username': 'luar_a',
            'role': 'admin_gudang',
            'is_active': true,
            'stock_location_id': 2,
          },
        },
      };
    }
    if (path.startsWith('/admin-gudang/products')) {
      return <String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'product': <String, dynamic>{
            'id': 100,
            'item_code': 'KT-100',
            'name': 'Barang Luar',
            'pieces_per_box': 12,
            'sellable_stock': 24,
            'available_stock': 24,
            'is_active': true,
            'version': 1,
          },
        },
      };
    }
    return <String, dynamic>{'success': true, 'data': <String, dynamic>{}};
  }

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    bool notifyAuthFailure = true,
  }) async => _envelope('GET', path);

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    bool notifyAuthFailure = true,
  }) async {
    lastData = data is Map<String, dynamic> ? data : null;
    return _envelope('POST', path);
  }

  @override
  Future<dynamic> patch(
    String path, {
    Object? data,
    bool notifyAuthFailure = true,
  }) async {
    lastData = data is Map<String, dynamic> ? data : null;
    return _envelope('PATCH', path);
  }

  @override
  Future<dynamic> delete(
    String path, {
    Object? data,
    bool notifyAuthFailure = true,
  }) async => _envelope('DELETE', path);
}

class _FakeWarehouseRepository implements WarehouseRepository {
  @override
  Future<WarehouseChecklistDetail> fetchChecklistDetail(int orderId) async {
    WarehouseChecklistItem item(int qty) => WarehouseChecklistItem(
      id: 11,
      productId: 1,
      itemCode: 'KT-001',
      productName: 'Boneka',
      inputQuantity: qty,
      inputUnit: 'pcs',
      snapshotPiecesPerBox: 12,
      totalPieces: qty,
      isChecked: false,
    );
    return WarehouseChecklistDetail(
      summary: WarehouseChecklistSummary(
        orderId: 7,
        orderNumber: 'ORD-7',
        orderStatus: 'confirmed',
        customerName: 'Toko Pelanggan',
        status: WarehouseChecklistStatus.pending,
        totalItems: 2,
        checkedItems: 0,
        confirmedAt: DateTime(2026, 12, 28, 10),
        locations: const <StockLocation>[
          StockLocation(id: 1, name: 'Store', type: StockLocationType.store),
          StockLocation(id: 2, name: 'A', type: StockLocationType.external),
        ],
      ),
      items: <WarehouseChecklistItem>[item(10), item(5)],
      groups: <WarehouseChecklistLocationGroup>[
        WarehouseChecklistLocationGroup(
          location: const StockLocation(
            id: 1,
            name: 'Store',
            type: StockLocationType.store,
          ),
          items: <WarehouseChecklistItem>[item(10)],
        ),
        WarehouseChecklistLocationGroup(
          location: const StockLocation(
            id: 2,
            name: 'A',
            type: StockLocationType.external,
          ),
          items: <WarehouseChecklistItem>[item(5)],
        ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStockLocationsRepository implements StockLocationsRepository {
  @override
  Future<List<StockLocation>> fetchStockLocations() async =>
      const <StockLocation>[
        StockLocation(id: 1, name: 'Store', type: StockLocationType.store),
        StockLocation(id: 2, name: 'A', type: StockLocationType.external),
        StockLocation(id: 3, name: 'B', type: StockLocationType.external),
      ];

  @override
  Future<
    ({
      List<WarehouseProduct> items,
      PaginationMeta pagination,
      StockLocation? stockLocation,
    })
  >
  fetchExternalWarehouseProducts({
    String? search,
    bool? hasStock,
    int page = 1,
    int perPage = 25,
  }) async {
    return (
      items: const <WarehouseProduct>[
        WarehouseProduct(
          id: 1,
          itemCode: 'KT-001',
          name: 'Boneka',
          piecesPerBox: 12,
          sellableStock: 5,
          reservedStock: 0,
          tempReservedStock: 0,
          availableStock: 5,
          unsellableStock: 0,
          isActive: true,
          version: 1,
          stockLocationId: 2,
          stockLocationName: 'A',
          inStockLocation: true,
        ),
        WarehouseProduct(
          id: 2,
          itemCode: 'KT-002',
          name: 'Mobil',
          piecesPerBox: 6,
          sellableStock: 0,
          reservedStock: 0,
          tempReservedStock: 0,
          availableStock: 0,
          unsellableStock: 0,
          isActive: true,
          version: 1,
          inStockLocation: false,
        ),
      ],
      pagination: const PaginationMeta(
        currentPage: 1,
        perPage: 25,
        total: 2,
        lastPage: 1,
      ),
      stockLocation: const StockLocation(
        id: 2,
        name: 'A',
        type: StockLocationType.external,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
