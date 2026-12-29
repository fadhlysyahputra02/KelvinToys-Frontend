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
import 'package:kelvin_toys/features/printer/data/pdf_raster_escpos.dart';
import 'package:kelvin_toys/features/printer/data/printer_repository.dart';
import 'package:kelvin_toys/features/printer/data/printer_settings_store.dart';
import 'package:kelvin_toys/features/printer/domain/printer_device.dart';
import 'package:kelvin_toys/features/sales/data/sales_repository.dart';
import 'package:kelvin_toys/features/sales/domain/invoice.dart';
import 'package:kelvin_toys/features/sales/domain/sale.dart';
import 'package:kelvin_toys/features/sales/domain/warehouse_checklist.dart';
import 'package:kelvin_toys/features/sales/presentation/invoice_pdf_renderer.dart';
import 'package:kelvin_toys/features/sales/presentation/invoice_preview_page.dart';
import 'package:kelvin_toys/features/sales/presentation/sales_print_bundle_renderer.dart';
import 'package:kelvin_toys/features/sales/presentation/warehouse_checklist_pdf_renderer.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

import '../../printer/printer_test_fakes.dart';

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
  Future<void> deleteDraftOrder({
    required int orderId,
    required bool asAdmin,
  }) => throw UnimplementedError();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePrintDelegate implements InvoicePrintDelegate {
  int layoutCalls = 0;
  int shareCalls = 0;
  String? lastFilename;
  Uint8List? lastBytes;
  bool nextLayoutResult = true;
  bool throwOnLayout = false;

  @override
  Future<bool> layoutPdf({
    required Uint8List bytes,
    required String filename,
  }) async {
    layoutCalls++;
    lastFilename = filename;
    lastBytes = bytes;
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
    lastBytes = bytes;
    return true;
  }
}

class _FakeSalesRepo implements SalesRepository {
  _FakeSalesRepo({this.invoiceItemCount = 16, this.hasReturns = false});

  final int invoiceItemCount;
  final bool hasReturns;
  final List<String> recordedActions = <String>[];
  int fetchInvoiceCalls = 0;
  int finalizeCalls = 0;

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
  Future<InvoiceData> fetchSaleInvoice(int saleId) async {
    fetchInvoiceCalls++;
    return _buildInvoice(itemCount: invoiceItemCount, hasReturns: hasReturns);
  }

  @override
  Future<InvoiceData> fetchOrderInvoice(int orderId) async =>
      _buildInvoice(itemCount: invoiceItemCount, hasReturns: hasReturns);

  @override
  Future<void> recordInvoiceEvent({
    required int saleId,
    required String action,
    String? channel,
  }) async {
    recordedActions.add('$action:${channel ?? '-'}');
  }

  @override
  Future<FinalizeSaleResult> submitFinalize({
    required int orderId,
    required String idempotencyKey,
    required int expectedVersion,
    required String previewFingerprint,
    List<FinalizeDiscountInput> discounts = const <FinalizeDiscountInput>[],
    bool acknowledgeBelowCost = false,
    required String transferAmount,
    required String cashTendered,
    String? transferReference,
    String? notes,
  }) async {
    finalizeCalls++;
    throw UnimplementedError();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

InvoiceData _buildInvoice({
  required int itemCount,
  bool longNames = false,
  PaymentMethod paymentMethod = PaymentMethod.cash,
  OrderCustomerType customerType = OrderCustomerType.master,
  bool hasReturns = false,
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
    hasReturns: hasReturns,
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

String _extractPdfText(Uint8List bytes) {
  final raw = latin1.decode(bytes);
  final matches = RegExp(r'\[\(((?:\\.|[^\\)])*)\)\]TJ').allMatches(raw);
  return matches
      .map((m) => m.group(1)!.replaceAll(r'\(', '(').replaceAll(r'\)', ')'))
      .join(' ');
}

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
          'has_returns': true,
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
      expect(
        invoice.safeCombinedPdfFilename,
        'invoice-checklist-SL-20261215101530-AB12CD.pdf',
      );
      expect(invoice.hasReturns, isTrue);
      expect(invoice.items.single.unitPrice, '84000.00');
    });

    test(
      'paginates 1, 15, 16, 20, 30, 31 items across 58mm, 80mm, and custom widths with content-fitted page heights',
      () async {
        final expectedPerCount = <int, List<int>>{
          1: <int>[1],
          15: <int>[15],
          16: <int>[15, 1],
          20: <int>[15, 5],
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
        final longOutput = await narrowRenderer.renderDetailed(
          longInv,
          compressPdf: false,
        );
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

  group('Warehouse Checklist Whitelist, Single-Page & Combined PDF', () {
    test(
      'whitelists snapshot fields without money and preserves exact item order & pcs total',
      () {
        final invoice = _buildInvoice(itemCount: 20);
        final checklist = WarehouseChecklistData.fromInvoice(invoice);

        expect(checklist.storeName, 'Kelvin Toys');
        expect(checklist.transactionReference, 'SL-20261215101530-AB12CD');
        expect(
          checklist.safePdfFilename,
          'checklist-SL-20261215101530-AB12CD.pdf',
        );
        expect(checklist.itemLineCount, 20);
        // 10 box items * 12 pcs + 10 pcs items * 5 pcs = 170 pcs
        expect(checklist.totalPieces, 170);
        for (var i = 0; i < 20; i++) {
          expect(checklist.items[i].lineNumber, invoice.items[i].lineNumber);
          expect(checklist.items[i].itemCode, invoice.items[i].itemCode);
          expect(checklist.items[i].name, invoice.items[i].name);
          expect(checklist.items[i].quantity, invoice.items[i].quantity);
          expect(checklist.items[i].unit, invoice.items[i].unit);
          expect(
            checklist.items[i].piecesPerBox,
            invoice.items[i].piecesPerBox,
          );
          expect(checklist.items[i].totalPieces, invoice.items[i].totalPieces);
        }
      },
    );

    test(
      'renders checklist on 1 elongated page and combined PDF with exact page counts for 1, 15, 16, 20, 30, 31 items',
      () async {
        final expectedInvoiceCounts = <int, List<int>>{
          1: <int>[1],
          15: <int>[15],
          16: <int>[15, 1],
          20: <int>[15, 5],
          30: <int>[15, 15],
          31: <int>[15, 15, 1],
        };

        for (final preset in ReceiptPaperPreset.values) {
          final config = InvoiceLayoutConfig(
            preset: preset,
            customWidthMm: 110,
          );
          final checklistRenderer = WarehouseChecklistPdfRenderer(
            config: config,
          );
          final bundleRenderer = SalesPrintBundleRenderer(config: config);

          for (final entry in expectedInvoiceCounts.entries) {
            final count = entry.key;
            final inv = _buildInvoice(itemCount: count);
            final checklist = WarehouseChecklistData.fromInvoice(inv);

            final checklistOut = await checklistRenderer.renderDetailed(
              checklist,
            );
            expect(checklistOut.pageFormats.length, 1);
            expect(checklistOut.itemCountsPerPage, <int>[count]);
            expect(checklistOut.pageKinds, const <SalesPdfPageKind>[
              SalesPdfPageKind.warehouseChecklist,
            ]);
            expect(
              checklistOut.pageFormats.single.width,
              closeTo(config.pageWidthPt, 0.01),
            );
            expect(
              checklistOut.pageFormats.single.height,
              lessThan(config.maxTechnicalPageHeightPt),
            );

            final combinedOut = await bundleRenderer.renderCombinedDetailed(
              inv,
            );
            final expectedCombinedCounts = <int>[...entry.value, count];
            expect(combinedOut.itemCountsPerPage, expectedCombinedCounts);
            expect(combinedOut.pageFormats.length, entry.value.length + 1);
            expect(combinedOut.pageKinds, <SalesPdfPageKind>[
              ...List<SalesPdfPageKind>.filled(
                entry.value.length,
                SalesPdfPageKind.invoice,
              ),
              SalesPdfPageKind.warehouseChecklist,
            ]);
            for (final fmt in combinedOut.pageFormats) {
              expect(fmt.width, closeTo(config.pageWidthPt, 0.01));
            }
          }
        }
      },
    );

    test(
      'checklist PDF contains required warehouse content, vector checkbox, zero monetary strings, and no invoice footer',
      () async {
        const config = InvoiceLayoutConfig(
          preset: ReceiptPaperPreset.mm58,
          checklistCheckboxSizeMm: 5.0,
        );
        final inv = _buildInvoice(itemCount: 20, longNames: true);
        final checklist = WarehouseChecklistData.fromInvoice(inv);

        final output = await const WarehouseChecklistPdfRenderer(
          config: config,
        ).renderDetailed(checklist, compressPdf: false);
        expect(output.pageFormats.length, 1);
        expect(output.itemCountsPerPage, <int>[20]);

        final raw = latin1.decode(output.bytes);
        final extractedText = _extractPdfText(output.bytes);
        expect(raw, contains('%PDF-'));
        expect(extractedText, contains('KELVIN TOYS'));
        expect(extractedText, contains('CHECKLIST BARANG'));
        expect(extractedText, isNot(contains('UNTUK BAGIAN GUDANG')));
        expect(extractedText, contains('SL-20261215101530-AB12CD'));
        expect(extractedText, contains('01. Mainan Edukasi'));
        expect(extractedText, contains('Kode: KT-001'));
        expect(extractedText, contains('Pesanan: 2 dus'));
        expect(extractedText, contains('Isi: 6 pcs/dus - Total: 12 pcs'));
        expect(extractedText, contains('Pesanan: 5 pcs'));
        expect(extractedText, contains('20 baris'));
        expect(extractedText, contains('170 pcs'));
        expect(extractedText, contains('Diambil oleh:'));
        expect(extractedText, contains('Diperiksa:'));
        expect(extractedText, contains('Catatan:'));
        expect(
          extractedText,
          contains('Dokumen internal gudang - bukan bukti pembayaran.'),
        );
        // Vector rectangle stroke primitives for the 5mm checkbox.
        expect(raw, contains(' re S '));

        // Strictly zero monetary / payment / invoice-footer data on checklist.
        expect(extractedText, isNot(contains('Rp ')));
        expect(extractedText, isNot(contains('84.000')));
        expect(extractedText, isNot(contains('160.000')));
        expect(extractedText, isNot(contains('Total Tagihan')));
        expect(extractedText, isNot(contains('INVOICE PENJUALAN')));
        expect(extractedText, isNot(contains('Terima kasih telah berbelanja')));
      },
    );

    test(
      'checklist rejects silent 15-item splitting when height exceeds limit and splits only on explicit approval',
      () async {
        const tightConfig = InvoiceLayoutConfig(
          preset: ReceiptPaperPreset.mm80,
          maxTechnicalPageHeightPt: 600.0,
        );
        final inv = _buildInvoice(itemCount: 20);
        final checklist = WarehouseChecklistData.fromInvoice(inv);
        const renderer = WarehouseChecklistPdfRenderer(config: tightConfig);

        await expectLater(
          () => renderer.renderDetailed(checklist),
          throwsA(isA<ChecklistPageLimitException>()),
        );

        final approvedSplit = await renderer.renderDetailed(
          checklist,
          allowSplit: true,
        );
        expect(approvedSplit.pageFormats.length, greaterThan(1));
        expect(
          approvedSplit.itemCountsPerPage.fold<int>(0, (a, b) => a + b),
          20,
        );
        // Does NOT silently split at 15 items per page.
        expect(approvedSplit.itemCountsPerPage.first, isNot(15));
      },
    );
  });

  group('Tahap 6A Role Access & Preview Actions', () {
    testWidgets(
      'Admin previews 20 items (2 invoice + 1 checklist = 3 pages) and Android prints combined/separate directly to the connected printer, never PDF',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final salesRepo = _FakeSalesRepo(invoiceItemCount: 20);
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
        expect(find.text('15 Desember 2026, 10.15'), findsOneWidget);
        expect(
          find.textContaining('No. Invoice: SL-20261215101530-AB12CD'),
          findsOneWidget,
        );
        await tester.tap(find.text('15 Desember 2026, 10.15'));
        await tester.pumpAndSettle();

        expect(find.text('Invoice'), findsOneWidget);

        // Open InvoicePreviewPage directly with useNativePdfPreview: false for headless test
        final printerRepo = FakePrinterRepository()..connected = true;
        final rasterizer = FakePdfPageRasterizer();
        final previewContainer = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_adminUser)),
            salesRepositoryProvider.overrideWithValue(salesRepo),
            invoicePrintDelegateProvider.overrideWithValue(printDelegate),
            pdfPageRasterizerProvider.overrideWithValue(rasterizer),
            printerRepositoryProvider.overrideWithValue(printerRepo),
            printerSettingsStoreProvider.overrideWithValue(
              FakePrinterSettingsStore(
                saved: const PrinterDevice(
                  name: 'RPP02N',
                  macAddress: 'AA:BB:CC:DD:EE:FF',
                ),
              ),
            ),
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

        expect(find.textContaining('Disarankan 80 mm'), findsOneWidget);
        expect(find.text('58 mm'), findsOneWidget);
        expect(find.text('80 mm'), findsOneWidget);
        expect(find.text('Ukuran Khusus'), findsOneWidget);
        expect(find.textContaining('20 item (3 halaman)'), findsOneWidget);
        expect(find.text('1. Struk Pelanggan'), findsOneWidget);
        expect(find.text('2. Checklist Gudang'), findsOneWidget);
        expect(find.text('Cetak Struk + Checklist Gudang'), findsOneWidget);
        expect(find.text('Cetak Struk Saja'), findsOneWidget);
        expect(find.text('Cetak Checklist Gudang Saja'), findsOneWidget);

        // Switching to 58 mm re-renders cleanly
        await tester.tap(find.text('58 mm'));
        await tester.pumpAndSettle();
        expect(find.textContaining('58 mm (58 mm)'), findsOneWidget);

        // Android: printer card always visible, no PDF text/button.
        expect(find.text('Printer terhubung: RPP02N'), findsOneWidget);
        expect(find.textContaining('PDF'), findsNothing);
        expect(find.byIcon(Icons.share_outlined), findsNothing);

        Future<void> tapPrint(String label) async {
          await tester.ensureVisible(find.text(label));
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            await tester.tap(find.text(label));
            await Future<void>.delayed(const Duration(seconds: 2));
          });
          await tester.pumpAndSettle();
        }

        // Print Combined directly to the Bluetooth printer: raster
        // image data (GS v 0) of the preview document, never
        // monospace text lines.
        bool isRaster(List<int> bytes) {
          for (var i = 0; i + 4 <= bytes.length; i++) {
            if (bytes[i] == 0x1D &&
                bytes[i + 1] == 0x76 &&
                bytes[i + 2] == 0x30 &&
                bytes[i + 3] == 0x00) {
              return true;
            }
          }
          return false;
        }

        await tapPrint('Cetak Struk + Checklist Gudang');
        expect(printerRepo.lastWrittenBytes, isNotNull);
        expect(isRaster(printerRepo.lastWrittenBytes!), isTrue);
        var printed = String.fromCharCodes(printerRepo.lastWrittenBytes!);
        expect(printed, isNot(contains('STRUK PELANGGAN')));
        expect(printed, isNot(contains('CHECKLIST BARANG')));
        expect(String.fromCharCodes(rasterizer.lastPdfBytes!.take(4)), '%PDF');
        final combinedPdfLength = rasterizer.lastPdfBytes!.length;
        expect(printDelegate.layoutCalls, 0);
        expect(printDelegate.shareCalls, 0);

        // Print Checklist Only directly; does not call finalize. The
        // rasterized document is the checklist-only preview, smaller
        // than the combined document.
        await tapPrint('Cetak Checklist Gudang Saja');
        expect(isRaster(printerRepo.lastWrittenBytes!), isTrue);
        expect(rasterizer.lastPdfBytes!.length, lessThan(combinedPdfLength));
        final checklistPdfLength = rasterizer.lastPdfBytes!.length;
        expect(printDelegate.layoutCalls, 0);
        expect(salesRepo.finalizeCalls, 0);

        // Print Struk Only directly: invoice-only preview document.
        await tapPrint('Cetak Struk Saja');
        expect(isRaster(printerRepo.lastWrittenBytes!), isTrue);
        expect(rasterizer.lastPdfBytes!.length, lessThan(combinedPdfLength));
        expect(rasterizer.lastPdfBytes!.length, isNot(checklistPdfLength));
        expect(rasterizer.calls, 3);
        expect(printDelegate.layoutCalls, 0);
        expect(printDelegate.shareCalls, 0);

        // Switch preview to Checklist Gudang; still no PDF action.
        await tester.ensureVisible(find.text('Checklist Gudang').first);
        await tester.tap(find.text('Checklist Gudang').first);
        await tester.pumpAndSettle();
        expect(find.textContaining('20 item (1 halaman)'), findsOneWidget);
        expect(find.textContaining('PDF'), findsNothing);
        expect(salesRepo.recordedActions.length, 3);
        expect(
          salesRepo.recordedActions,
          everyElement('print_requested:bluetooth'),
        );
        // The success snackbar timer runs in real time (print flow
        // completed inside runAsync); let it expire before unmounting.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 5)),
        );
        await tester.pumpAndSettle();

        await tester.pumpWidget(const SizedBox.shrink());
        previewContainer.dispose();
      },
    );

    testWidgets(
      'displays return warning when sale has returns and supports user-approved checklist split on height limit',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final salesRepo = _FakeSalesRepo(
          invoiceItemCount: 20,
          hasReturns: true,
        );
        final printDelegate = _FakePrintDelegate();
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
              home: InvoicePreviewPage(
                saleId: 12,
                useNativePdfPreview: false,
                initialMaxTechnicalPageHeightPt: 600.0,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Penjualan ini sudah memiliki catatan retur.'),
          findsOneWidget,
        );
        expect(
          find.text('Checklist Satu Halaman Melebihi Batas Teknis'),
          findsOneWidget,
        );

        // Android prints directly, so the checklist page-height limit
        // does not block any print button.
        final strukBtn = tester.widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text('Cetak Struk Saja'),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        );
        expect(strukBtn.onPressed, isNotNull);
        final combinedBtn = tester.widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text('Cetak Struk + Checklist Gudang'),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        );
        expect(combinedBtn.onPressed, isNotNull);
        expect(find.textContaining('PDF'), findsNothing);

        // User explicitly approves splitting checklist pages
        await tester.tap(find.text('Pisahkan Halaman Checklist (Setuju)'));
        await tester.pumpAndSettle();

        expect(
          find.text('Checklist Satu Halaman Melebihi Batas Teknis'),
          findsNothing,
        );
        expect(
          find.textContaining('dipisah sesuai persetujuan'),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        previewContainer.dispose();
      },
    );

    testWidgets(
      'Sales role does not see Invoice button, cannot deep-link, and logout clears cached print payloads',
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
        expect(find.text('15 Desember 2026, 10.15'), findsOneWidget);
        expect(
          find.textContaining('No. Invoice: SL-20261215101530-AB12CD'),
          findsOneWidget,
        );
        await tester.tap(find.text('15 Desember 2026, 10.15'));
        await tester.pumpAndSettle();

        expect(find.text('Invoice'), findsNothing);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        );
        container.read(appRouterProvider).go('/admin/sales/12/invoice');
        await tester.pumpAndSettle();
        expect(find.text('Kelvin Toys — Sales'), findsOneWidget);

        // Direct mount of InvoicePreviewPage with sales role is also blocked.
        final salesContainer = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_salesUser)),
            salesRepositoryProvider.overrideWithValue(salesRepo),
          ],
        );
        await salesContainer
            .read(authControllerProvider.notifier)
            .restoreSession();
        final callsBefore = salesRepo.fetchInvoiceCalls;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: salesContainer,
            child: const MaterialApp(
              home: InvoicePreviewPage(saleId: 12, useNativePdfPreview: false),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(salesRepo.fetchInvoiceCalls, callsBefore);
        expect(
          find.textContaining('Hanya administrator yang dapat mengakses'),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        salesContainer.dispose();

        // Logout clears cached payload on InvoicePreviewPage.
        final authRepo = _FakeAuthRepo(_adminUser);
        final printDelegate = _FakePrintDelegate();
        final adminContainer = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(authRepo),
            salesRepositoryProvider.overrideWithValue(salesRepo),
            invoicePrintDelegateProvider.overrideWithValue(printDelegate),
          ],
        );
        await adminContainer
            .read(authControllerProvider.notifier)
            .restoreSession();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: adminContainer,
            child: const MaterialApp(
              home: InvoicePreviewPage(saleId: 12, useNativePdfPreview: false),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Cetak Struk + Checklist Gudang'), findsOneWidget);

        await adminContainer.read(authControllerProvider.notifier).logout();
        await tester.pumpAndSettle();

        // Print actions and cached preview are cleared immediately after logout.
        expect(find.text('Cetak Struk + Checklist Gudang'), findsNothing);
        expect(
          find.textContaining('Hanya administrator yang dapat mengakses'),
          findsOneWidget,
        );
        expect(printDelegate.layoutCalls, 0);

        await tester.pumpWidget(const SizedBox.shrink());
        adminContainer.dispose();
      },
    );
  });
}
