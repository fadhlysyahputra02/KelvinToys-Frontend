import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/app/router.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/inventory/data/inventory_repository.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';
import 'package:kelvin_toys/features/orders/data/orders_repository.dart';
import 'package:kelvin_toys/features/orders/domain/order.dart';
import 'package:kelvin_toys/features/orders/presentation/orders_controller.dart';
import 'package:kelvin_toys/features/sales/data/sales_repository.dart';
import 'package:kelvin_toys/features/sales/domain/invoice.dart';
import 'package:kelvin_toys/features/sales/domain/sale.dart';
import 'package:kelvin_toys/features/sales/presentation/invoice_pdf_renderer.dart';
import 'package:kelvin_toys/features/sales/presentation/invoice_preview_page.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

class _FakeAuthRepo implements AuthRepository {
  _FakeAuthRepo(this.user);

  UserAccount? user;

  @override
  Future<UserAccount?> restoreSession() async => user;

  @override
  Future<UserAccount> fetchMe() async => user!;

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> logout() async {
    user = null;
  }
}

class _FakeInventoryRepo implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrdersRepo implements OrdersRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePrintDelegate implements InvoicePrintDelegate {
  int layoutCalls = 0;
  int shareCalls = 0;
  String? lastFilename;
  bool nextLayoutResult = true;
  bool throwOnLayout = false;

  @override
  Future<bool> layoutPdf({
    required Uint8List bytes,
    required String filename,
  }) async {
    layoutCalls++;
    lastFilename = filename;
    if (throwOnLayout) throw Exception('OS print error');
    return nextLayoutResult;
  }

  @override
  Future<bool> sharePdf({
    required Uint8List bytes,
    required String filename,
  }) async {
    shareCalls++;
    lastFilename = filename;
    return true;
  }
}

class _FakeSalesRepo implements SalesRepository {
  final List<String> recordedActions = <String>[];

  Sale _sampleSale() => Sale(
    id: 12,
    saleNumber: 'SL-20261215101530-AB12CD',
    orderId: 45,
    salesOwner: const OrderUserSummary(
      id: 2,
      name: 'Budi Sales',
      username: 'sales1',
    ),
    finalizedBy: const OrderUserSummary(
      id: 1,
      name: 'Admin Utama',
      username: 'admin',
    ),
    customerId: 1,
    customerType: OrderCustomerType.master,
    customerNameSnapshot: 'Toko Bintang',
    grossTotal: '168000.00',
    discountTotal: '8000.00',
    netTotal: '160000.00',
    payment: SalePayment(
      paymentMethod: PaymentMethod.cash,
      transferAmount: '0.00',
      cashTendered: '200000.00',
      cashApplied: '160000.00',
      changeAmount: '40000.00',
      paidAt: DateTime(2026, 12, 15, 10, 15, 30),
    ),
    items: const <SaleItem>[
      SaleItem(
        id: 1,
        productId: 10,
        itemCodeSnapshot: 'KT-A01',
        productNameSnapshot: 'Mobil Remote',
        inputQuantity: 2,
        inputUnit: StockInputUnit.box,
        snapshotPiecesPerBox: 6,
        totalPieces: 12,
        unitPriceSnapshot: '84000.00',
        grossLineAmount: '168000.00',
        discountAmount: '8000.00',
        netLineAmount: '160000.00',
      ),
    ],
  );

  @override
  Future<SalePageResult> fetchSales({
    int page = 1,
    int perPage = 25,
    String? search,
  }) async => SalePageResult(
    items: <Sale>[_sampleSale()],
    pagination: const PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 1,
      lastPage: 1,
    ),
  );

  @override
  Future<Sale> fetchSaleDetail(int saleId) async => _sampleSale();

  @override
  Future<InvoiceData> fetchSaleInvoice(int saleId) async =>
      _buildInvoice(itemCount: 16);

  @override
  Future<InvoiceData> fetchOrderInvoice(int orderId) async =>
      _buildInvoice(itemCount: 16);

  @override
  Future<void> recordInvoiceEvent({
    required int saleId,
    required String action,
    String? channel,
  }) async {
    recordedActions.add('$action:${channel ?? '-'}');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

InvoiceData _buildInvoice({
  required int itemCount,
  bool longNames = false,
  PaymentMethod paymentMethod = PaymentMethod.cash,
  OrderCustomerType customerType = OrderCustomerType.master,
}) {
  final items = List<InvoiceItem>.generate(itemCount, (i) {
    final isBox = i.isEven;
    return InvoiceItem(
      lineNumber: i + 1,
      itemCode: 'KT-${(i + 1).toString().padLeft(3, '0')}',
      name: longNames
          ? 'Mainan Edukasi Anak Super Panjang Edisi Kolektor Seri ${i + 1} dengan Aksesoris Lengkap'
          : 'Mainan Anak ${i + 1}',
      quantity: isBox ? 2 : 5,
      unit: isBox ? StockInputUnit.box : StockInputUnit.pcs,
      piecesPerBox: 6,
      totalPieces: isBox ? 12 : 5,
      unitPrice: isBox ? '84000.00' : '15000.00',
      grossLineAmount: isBox ? '168000.00' : '75000.00',
      discountAmount: '5000.00',
      netLineAmount: isBox ? '163000.00' : '70000.00',
    );
  });

  return InvoiceData(
    store: const InvoiceStore(
      name: 'Kelvin Toys',
      address: 'Jl. Pasar Pagi No. 12',
      phone: '08123456789',
    ),
    transactionId: 12,
    transactionReference: 'SL-20261215101530-AB12CD',
    orderId: 45,
    transactionAt: '2026-12-15T10:15:30+07:00',
    displayTimezone: 'Asia/Jakarta',
    customerName: longNames
        ? 'Toko Mainan Sejahtera Abadi Sentosa Jaya Makmur Cabang Utama'
        : 'Toko Bintang',
    customerType: customerType,
    salesName: 'Budi Sales',
    salesNameIsSnapshot: true,
    items: items,
    itemCount: itemCount,
    totals: InvoiceTotals(
      subtotalBeforeDiscount: '168000.00',
      discountTotal: '8000.00',
      netTotal: '160000.00',
      paymentMethod: paymentMethod,
      cashApplied: paymentMethod == PaymentMethod.transfer
          ? '0.00'
          : '100000.00',
      transferAmount: paymentMethod == PaymentMethod.cash ? '0.00' : '60000.00',
      cashTendered: paymentMethod == PaymentMethod.transfer
          ? '0.00'
          : '120000.00',
      changeAmount: paymentMethod == PaymentMethod.transfer
          ? '0.00'
          : '20000.00',
      transferReference: paymentMethod == PaymentMethod.cash
          ? null
          : 'BCA-REF-001',
      paidAt: '2026-12-15T10:15:30+07:00',
    ),
  );
}

const _adminUser = UserAccount(
  id: 1,
  name: 'Admin Utama',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
);

const _salesUser = UserAccount(
  id: 2,
  name: 'Budi Sales',
  username: 'sales1',
  role: UserRole.sales,
  isActive: true,
);

void main() {
  group('Tahap 6A Invoice Mapping & PDF Renderer', () {
    test('maps backend invoice envelope without cost/profit/SI', () {
      final invoice = InvoiceData.fromEnvelope(<String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'store': <String, dynamic>{
            'name': 'Kelvin Toys',
            'address': null,
            'phone': null,
          },
          'transaction_id': 12,
          'transaction_reference': 'SL-20261215101530-AB12CD',
          'order_id': 45,
          'transaction_at': '2026-12-15T10:15:30+07:00',
          'display_timezone': 'Asia/Jakarta',
          'customer_name': 'Toko Bintang',
          'customer_type': 'master',
          'sales_name': 'Budi Sales',
          'sales_name_is_snapshot': true,
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'line_number': 1,
              'item_code': 'KT-A01',
              'name': 'Mobil Remote',
              'quantity': 2,
              'unit': 'box',
              'pieces_per_box': 6,
              'total_pieces': 12,
              'unit_price': '84000.00',
              'gross_line_amount': '168000.00',
              'discount_amount': '8000.00',
              'net_line_amount': '160000.00',
            },
          ],
          'item_count': 1,
          'totals': <String, dynamic>{
            'subtotal_before_discount': '168000.00',
            'discount_total': '8000.00',
            'net_total': '160000.00',
            'payment_method': 'cash',
            'cash_applied': '160000.00',
            'transfer_amount': '0.00',
            'cash_tendered': '200000.00',
            'change_amount': '40000.00',
            'transfer_reference': null,
            'paid_at': '2026-12-15T10:15:30+07:00',
          },
        },
      });
      expect(invoice.store.name, 'Kelvin Toys');
      expect(invoice.safePdfFilename, 'invoice-SL-20261215101530-AB12CD.pdf');
      expect(invoice.items.single.unitPrice, '84000.00');
    });

    test(
      'paginates 1, 10, 15, 16, 30, 31 items across 58mm, 80mm, and custom widths with content-fitted page heights',
      () async {
        final expectedPerCount = <int, List<int>>{
          1: <int>[1],
          10: <int>[10],
          15: <int>[15],
          16: <int>[15, 1],
          30: <int>[15, 15],
          31: <int>[15, 15, 1],
        };

        for (final preset in ReceiptPaperPreset.values) {
          final renderer = InvoicePdfRenderer(
            config: InvoiceLayoutConfig(preset: preset, customWidthMm: 110),
          );

          for (final entry in expectedPerCount.entries) {
            final count = entry.key;
            final inv = _buildInvoice(itemCount: count);
            final slices = renderer.paginate(inv);
            final output = await renderer.renderDetailed(inv);

            expect(output.itemCountsPerPage, entry.value);
            expect(output.pageFormats.length, entry.value.length);
            expect(slices.first.showMainHeader, isTrue);
            expect(slices.last.showTotalsFooter, isTrue);
            for (var i = 0; i < slices.length - 1; i++) {
              expect(slices[i].showTotalsFooter, isFalse);
            }
            for (final format in output.pageFormats) {
              expect(format.width, closeTo(renderer.config.pageWidthPt, 0.01));
              expect(format.height, lessThan(4000.0));
              expect(format.height, greaterThan(40.0));
            }
            if (count == 16 || count == 31) {
              expect(
                output.pageFormats.last.height,
                lessThan(output.pageFormats.first.height),
              );
            }
            final flattened = slices.expand((s) => s.items).toList();
            expect(flattened.length, count);
            for (var i = 0; i < count; i++) {
              expect(flattened[i].lineNumber, i + 1);
            }
            expect(utf8.decode(output.bytes.sublist(0, 5)), '%PDF-');
          }
        }

        // Long names + mixed/transfer/manual customer render cleanly on 58mm
        const narrowRenderer = InvoicePdfRenderer(
          config: InvoiceLayoutConfig(preset: ReceiptPaperPreset.mm58),
        );
        final longInv = _buildInvoice(
          itemCount: 16,
          longNames: true,
          paymentMethod: PaymentMethod.mixed,
          customerType: OrderCustomerType.manual,
        );
        final longOutput = await narrowRenderer.renderDetailed(longInv);
        expect(longOutput.itemCountsPerPage, <int>[15, 1]);
        final longRaw = latin1.decode(longOutput.bytes);
        expect(longRaw, contains('%PDF-'));
        expect(longRaw, isNot(contains('(Asia/Jakarta)')));
        expect(longRaw, isNot(contains('[KT-')));
        expect(longRaw, isNot(contains('No: SL-')));

        // Technical height limit splits earlier (< 15) and throws on single oversized item
        const tightRenderer = InvoicePdfRenderer(
          config: InvoiceLayoutConfig(
            preset: ReceiptPaperPreset.mm80,
            maxTechnicalPageHeightPt: 350.0,
          ),
        );
        final tightOutput = await tightRenderer.renderDetailed(
          _buildInvoice(itemCount: 15),
        );
        expect(tightOutput.pageFormats.length, greaterThan(1));
        for (final cnt in tightOutput.itemCountsPerPage) {
          expect(cnt, lessThanOrEqualTo(15));
        }

        const impossibleRenderer = InvoicePdfRenderer(
          config: InvoiceLayoutConfig(
            preset: ReceiptPaperPreset.mm58,
            maxTechnicalPageHeightPt: 50.0,
          ),
        );
        expect(
          () => impossibleRenderer.renderDetailed(_buildInvoice(itemCount: 1)),
          throwsA(isA<ReceiptLayoutLimitException>()),
        );
      },
    );
  });

  group('Tahap 6A Role Access & Preview Actions', () {
    testWidgets(
      'Admin sees Invoice button, previews 16 items (2 pages), prints with cancel/error safety, and downloads PDF',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final salesRepo = _FakeSalesRepo();
        final printDelegate = _FakePrintDelegate()..nextLayoutResult = false;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(
                AppConfig.fromRaw('http://localhost:8000/api/v1'),
              ),
              authRepositoryProvider.overrideWithValue(
                _FakeAuthRepo(_adminUser),
              ),
              salesRepositoryProvider.overrideWithValue(salesRepo),
              ordersRepositoryProvider.overrideWithValue(_FakeOrdersRepo()),
              inventoryRepositoryProvider.overrideWithValue(
                _FakeInventoryRepo(),
              ),
              invoicePrintDelegateProvider.overrideWithValue(printDelegate),
              orderPollingIntervalProvider.overrideWithValue(Duration.zero),
            ],
            child: const KelvinToysApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Riwayat Penjualan'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('SL-20261215101530-AB12CD'));
        await tester.pumpAndSettle();

        expect(find.text('Invoice'), findsOneWidget);

        // Open InvoicePreviewPage directly with useNativePdfPreview: false for headless test
        final previewContainer = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_adminUser)),
            salesRepositoryProvider.overrideWithValue(salesRepo),
            invoicePrintDelegateProvider.overrideWithValue(printDelegate),
          ],
        );
        await previewContainer
            .read(authControllerProvider.notifier)
            .restoreSession();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: previewContainer,
            child: const MaterialApp(
              home: InvoicePreviewPage(saleId: 12, useNativePdfPreview: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'Maksimal 15 item per halaman. Panjang halaman mengikuti isi.',
          ),
          findsOneWidget,
        );
        expect(find.text('58 mm'), findsOneWidget);
        expect(find.text('80 mm'), findsOneWidget);
        expect(find.text('Ukuran Khusus'), findsOneWidget);
        expect(find.textContaining('16 item (2 halaman)'), findsOneWidget);

        // Switching to 58 mm re-renders cleanly
        await tester.tap(find.text('58 mm'));
        await tester.pumpAndSettle();
        expect(find.textContaining('58 mm (58 mm)'), findsOneWidget);

        // Print (user cancels dialog -> transaction remains safe)
        await tester.tap(find.text('Cetak'));
        await tester.pumpAndSettle();
        expect(printDelegate.layoutCalls, 1);
        expect(
          find.text('Dialog cetak ditutup atau dibatalkan.'),
          findsOneWidget,
        );

        // Download/Share PDF
        await tester.tap(find.byIcon(Icons.share_outlined));
        await tester.pumpAndSettle();
        expect(printDelegate.shareCalls, 1);
        expect(
          printDelegate.lastFilename,
          'invoice-SL-20261215101530-AB12CD.pdf',
        );
        expect(salesRepo.recordedActions.length, 2);

        await tester.pumpWidget(const SizedBox.shrink());
        previewContainer.dispose();
      },
    );

    testWidgets(
      'Sales role does not see Invoice button and cannot deep-link /admin/sales/12/invoice',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final salesRepo = _FakeSalesRepo();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(
                AppConfig.fromRaw('http://localhost:8000/api/v1'),
              ),
              authRepositoryProvider.overrideWithValue(
                _FakeAuthRepo(_salesUser),
              ),
              salesRepositoryProvider.overrideWithValue(salesRepo),
              ordersRepositoryProvider.overrideWithValue(_FakeOrdersRepo()),
              inventoryRepositoryProvider.overrideWithValue(
                _FakeInventoryRepo(),
              ),
              orderPollingIntervalProvider.overrideWithValue(Duration.zero),
            ],
            child: const KelvinToysApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Penjualan Saya'));
        await tester.tap(find.text('Penjualan Saya'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('SL-20261215101530-AB12CD'));
        await tester.pumpAndSettle();

        expect(find.text('Invoice'), findsNothing);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        );
        container.read(appRouterProvider).go('/admin/sales/12/invoice');
        await tester.pumpAndSettle();
        expect(find.text('Kelvin Toys — Sales'), findsOneWidget);
      },
    );
  });
}
