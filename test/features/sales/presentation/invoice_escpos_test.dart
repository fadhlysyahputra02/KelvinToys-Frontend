import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/printer/data/printer_repository.dart';
import 'package:kelvin_toys/features/printer/data/printer_settings_store.dart';
import 'package:kelvin_toys/features/printer/domain/printer_device.dart';
import 'package:kelvin_toys/features/printer/presentation/printer_controller.dart';
import 'package:kelvin_toys/features/printer/presentation/thermal_paper_preview.dart';
import 'package:kelvin_toys/features/sales/data/sales_repository.dart';
import 'package:kelvin_toys/features/sales/presentation/invoice_preview_page.dart';

import '../../printer/printer_test_fakes.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';
import 'package:kelvin_toys/features/orders/domain/order.dart';
import 'package:kelvin_toys/features/sales/domain/invoice.dart';
import 'package:kelvin_toys/features/sales/domain/sale.dart';
import 'package:kelvin_toys/features/sales/domain/warehouse_checklist.dart';
import 'package:kelvin_toys/features/sales/presentation/invoice_escpos_renderer.dart';

InvoiceData _invoice(int itemCount) {
  final items = List<InvoiceItem>.generate(
    itemCount,
    (i) => InvoiceItem(
      lineNumber: i + 1,
      itemCode: 'KT-${i + 1}',
      name: 'Mainan Edukasi Anak Super Panjang Seri ${i + 1}',
      quantity: i.isEven ? 2 : 5,
      unit: i.isEven ? StockInputUnit.box : StockInputUnit.pcs,
      piecesPerBox: 6,
      totalPieces: i.isEven ? 12 : 5,
      unitPrice: '84000.00',
      grossLineAmount: '168000.00',
      discountAmount: '5000.00',
      netLineAmount: '163000.00',
    ),
  );
  return InvoiceData(
    store: const InvoiceStore(name: 'Kelvin Toys', phone: '08123456789'),
    transactionId: 12,
    transactionReference: 'SL-20261215101530-AB12CD',
    orderId: 45,
    transactionAt: '2026-12-15T10:15:30+07:00',
    displayTimezone: 'Asia/Jakarta',
    customerName: 'Li yin PIK',
    customerType: OrderCustomerType.master,
    salesName: 'Budi Sales',
    salesNameIsSnapshot: true,
    items: items,
    itemCount: itemCount,
    hasReturns: false,
    totals: const InvoiceTotals(
      subtotalBeforeDiscount: '168000.00',
      discountTotal: '8000.00',
      netTotal: '160000.00',
      paymentMethod: PaymentMethod.cash,
      cashApplied: '160000.00',
      transferAmount: '0.00',
      cashTendered: '200000.00',
      changeAmount: '40000.00',
      paidAt: '2026-12-15T10:15:30+07:00',
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('invoice ESC/POS', () {
    test('80mm lines fit 48 columns and carry totals/payment', () {
      final pages = invoiceEscPosPages(_invoice(3), escPos80mmColumnsDirect);
      expect(pages, hasLength(1));
      for (final line in pages.single) {
        expect(line.length, lessThanOrEqualTo(48), reason: line);
      }
      final text = pages.single.join('\n');
      expect(text, contains('STRUK PELANGGAN'));
      expect(text, contains('Li yin PIK'));
      expect(text, contains('2 dus (12 pcs)'));
      expect(text, contains('TOTAL'));
      expect(text, contains('160.000'));
      expect(text, contains('Kembalian'));
      expect(text, isNot(contains('SL-20261215101530')));
    });

    test('58mm lines fit 32 columns', () {
      final pages = invoiceEscPosPages(_invoice(3), escPos58mmColumns);
      for (final line in pages.single) {
        expect(line.length, lessThanOrEqualTo(32), reason: line);
      }
    });

    test('more than 15 items split into pages, totals on last only', () {
      final pages = invoiceEscPosPages(_invoice(20), escPos80mmColumnsDirect);
      expect(pages, hasLength(2));
      expect(pages.first.join('\n'), contains('Halaman 1 dari 2'));
      expect(pages.first.join('\n'), isNot(contains('TOTAL')));
      expect(pages.last.join('\n'), contains('TOTAL'));
    });

    test('checklist has checkboxes and no money', () {
      final checklist = WarehouseChecklistData.fromInvoice(_invoice(2));
      final lines = checklistEscPosLines(checklist, escPos80mmColumnsDirect);
      for (final line in lines) {
        expect(line.length, lessThanOrEqualTo(48), reason: line);
      }
      final text = lines.join('\n');
      expect(text, contains('[ ] 1.'));
      expect(text, contains('Pesanan: 2 dus'));
      expect(text, contains('Total barang (pcs)'));
      expect(text, isNot(contains('160.000')));
      expect(text, isNot(contains('TOTAL')));
    });

    testWidgets(
      'connected printer is named and Cetak prints directly, not PDF',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final printerRepo = FakePrinterRepository()..connected = true;
        final pdfDelegate = _FakePdfDelegate();
        final container = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
            salesRepositoryProvider.overrideWithValue(_FakeSalesRepo()),
            invoicePrintDelegateProvider.overrideWithValue(pdfDelegate),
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
        addTearDown(container.dispose);
        await container.read(authControllerProvider.notifier).restoreSession();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: InvoicePreviewPage(saleId: 12, useNativePdfPreview: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Printer terhubung: RPP02N'), findsOneWidget);
        await tester.ensureVisible(find.text('Cetak Struk + Checklist Gudang'));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.text('Cetak Struk + Checklist Gudang'));
          await Future<void>.delayed(const Duration(seconds: 2));
        });
        await tester.pumpAndSettle();

        expect(printerRepo.lastWrittenBytes, isNotNull);
        expect(
          String.fromCharCodes(printerRepo.lastWrittenBytes!),
          contains('STRUK PELANGGAN'),
        );
        expect(pdfDelegate.layoutCalls, 0);
        expect(pdfDelegate.shareCalls, 0);
        // Android print page has no PDF button/option/text at all.
        expect(find.textContaining('PDF'), findsNothing);
        await container.read(authControllerProvider.notifier).logout();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('stale state with native socket connected recovers printer and '
        'Cetak prints directly', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const rpp02n = PrinterDevice(
        name: 'RPP02N',
        macAddress: 'AA:BB:CC:DD:EE:FF',
      );
      final printerRepo = FakePrinterRepository(
        devices: const <PrinterDevice>[rpp02n],
      );
      final pdfDelegate = _FakePdfDelegate();
      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            AppConfig.fromRaw('http://localhost:8000/api/v1'),
          ),
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
          salesRepositoryProvider.overrideWithValue(_FakeSalesRepo()),
          invoicePrintDelegateProvider.overrideWithValue(pdfDelegate),
          printerRepositoryProvider.overrideWithValue(printerRepo),
          printerSettingsStoreProvider.overrideWithValue(
            FakePrinterSettingsStore(),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();
      // Stale state: loaded earlier with nothing selected/saved, then
      // the native socket connected (e.g. test print in settings, or
      // a hot restart reset Dart state while the socket stayed up).
      final printerController = container.read(
        printerControllerProvider.notifier,
      );
      await printerController.load();
      expect(container.read(printerControllerProvider).selectedDevice, isNull);
      expect(container.read(printerControllerProvider).hasLoaded, isTrue);
      printerRepo.connected = true;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: InvoicePreviewPage(saleId: 12, useNativePdfPreview: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Printer terhubung: RPP02N'), findsOneWidget);
      expect(find.textContaining('PDF'), findsNothing);
      await tester.ensureVisible(find.text('Cetak Struk + Checklist Gudang'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Cetak Struk + Checklist Gudang'));
        await Future<void>.delayed(const Duration(seconds: 2));
      });
      await tester.pumpAndSettle();

      expect(printerRepo.lastWrittenBytes, isNotNull);
      expect(
        String.fromCharCodes(printerRepo.lastWrittenBytes!),
        contains('STRUK PELANGGAN'),
      );
      expect(pdfDelegate.layoutCalls, 0);
      expect(pdfDelegate.shareCalls, 0);
      await container.read(authControllerProvider.notifier).logout();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'Android without printer shows card and settings dialog, never PDF',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final printerRepo = FakePrinterRepository(
          devices: const <PrinterDevice>[],
        );
        final pdfDelegate = _FakePdfDelegate();
        final container = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
            salesRepositoryProvider.overrideWithValue(_FakeSalesRepo()),
            invoicePrintDelegateProvider.overrideWithValue(pdfDelegate),
            printerRepositoryProvider.overrideWithValue(printerRepo),
            printerSettingsStoreProvider.overrideWithValue(
              FakePrinterSettingsStore(),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authControllerProvider.notifier).restoreSession();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: InvoicePreviewPage(saleId: 12, useNativePdfPreview: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Printer card is always visible on Android, even with no
        // printer selected, and there is no PDF text/button anywhere.
        expect(find.text('Belum ada printer dipilih'), findsOneWidget);
        expect(find.text('Buka Pengaturan Printer'), findsOneWidget);
        expect(find.textContaining('PDF'), findsNothing);

        await tester.ensureVisible(find.text('Cetak Struk Saja'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cetak Struk Saja'));
        await tester.pumpAndSettle();

        expect(find.text('Printer Belum Terhubung'), findsOneWidget);
        expect(find.text('Buka Pengaturan Printer'), findsWidgets);
        expect(find.textContaining('PDF'), findsNothing);
        expect(pdfDelegate.layoutCalls, 0);
        expect(pdfDelegate.shareCalls, 0);
        expect(printerRepo.lastWrittenBytes, isNull);

        await tester.tap(find.text('Tutup'));
        await tester.pumpAndSettle();
        await container.read(authControllerProvider.notifier).logout();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'Chrome Web Serial: card, direct Cetak, PDF only as fallback button',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 1600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const webPrinter = PrinterDevice(
          name: 'Printer Bluetooth (Chrome)',
          macAddress: 'web-serial:0',
        );
        final printerRepo = FakePrinterRepository(
          usesChooser: true,
          devices: const <PrinterDevice>[webPrinter],
        )..connected = true;
        final pdfDelegate = _FakePdfDelegate();
        final container = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
            salesRepositoryProvider.overrideWithValue(_FakeSalesRepo()),
            invoicePrintDelegateProvider.overrideWithValue(pdfDelegate),
            printerRepositoryProvider.overrideWithValue(printerRepo),
            printerSettingsStoreProvider.overrideWithValue(
              FakePrinterSettingsStore(saved: webPrinter),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authControllerProvider.notifier).restoreSession();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: InvoicePreviewPage(saleId: 12, useNativePdfPreview: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Printer terhubung: Printer Bluetooth (Chrome)'),
          findsOneWidget,
        );
        expect(find.textContaining('Cetak via PDF'), findsOneWidget);
        await tester.ensureVisible(find.text('Cetak Struk Saja'));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.text('Cetak Struk Saja'));
          await Future<void>.delayed(const Duration(seconds: 2));
        });
        await tester.pumpAndSettle();

        expect(printerRepo.lastWrittenBytes, isNotNull);
        expect(
          String.fromCharCodes(printerRepo.lastWrittenBytes!),
          contains('STRUK PELANGGAN'),
        );
        expect(pdfDelegate.layoutCalls, 0);

        // PDF remains available on web as the explicit fallback.
        await tester.ensureVisible(find.textContaining('Cetak via PDF'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Cetak via PDF'));
        await tester.pumpAndSettle();
        expect(pdfDelegate.layoutCalls, 1);

        await container.read(authControllerProvider.notifier).logout();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('thermal paper preview shows receipt + checklist, follows mode '
        'and paper width, no PDF text on Android', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final printerRepo = FakePrinterRepository()..connected = true;
      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            AppConfig.fromRaw('http://localhost:8000/api/v1'),
          ),
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
          salesRepositoryProvider.overrideWithValue(_FakeSalesRepo()),
          invoicePrintDelegateProvider.overrideWithValue(_FakePdfDelegate()),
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
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: InvoicePreviewPage(saleId: 12, useNativePdfPreview: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Combined mode: two separate labeled papers with the exact
      // printed lines, not a text summary.
      expect(find.byType(ThermalPaperPreview), findsNWidgets(2));
      expect(find.text('STRUK PELANGGAN'), findsOneWidget);
      expect(find.text('CHECKLIST BARANG'), findsOneWidget);
      expect(find.textContaining('Pelanggan: Li yin PIK'), findsWidgets);
      expect(find.textContaining('TOTAL'), findsWidgets);
      expect(find.textContaining('Terima kasih'), findsOneWidget);
      expect(find.textContaining('[ ] 1.'), findsOneWidget);
      expect(find.textContaining('Diambil oleh:'), findsOneWidget);
      expect(find.text('48 kolom'), findsNWidgets(2));
      expect(find.textContaining('PDF'), findsNothing);
      expect(find.textContaining('Pratinjau isi cetakan'), findsNothing);

      // Invoice-only mode drops the checklist paper.
      await tester.ensureVisible(find.text('Struk Pelanggan').first);
      await tester.tap(find.text('Struk Pelanggan').first);
      await tester.pumpAndSettle();
      expect(find.byType(ThermalPaperPreview), findsOneWidget);
      expect(find.text('CHECKLIST BARANG'), findsNothing);

      // 58 mm paper re-renders the preview at 32 columns.
      await tester.ensureVisible(find.text('58 mm'));
      await tester.tap(find.text('58 mm'));
      await tester.pumpAndSettle();
      expect(find.text('32 kolom'), findsOneWidget);
      expect(find.text('-' * 32), findsWidgets);
      expect(find.text('-' * 48), findsNothing);

      await container.read(authControllerProvider.notifier).logout();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('combined bytes contain both documents and cut commands', () async {
      final invoice = _invoice(2);
      final bytes = await buildInvoiceEscPosBytes(
        invoice: invoice,
        checklist: WarehouseChecklistData.fromInvoice(invoice),
        includeInvoice: true,
        includeChecklist: true,
        columns: escPos80mmColumnsDirect,
      );
      final text = String.fromCharCodes(bytes);
      expect(text, contains('STRUK PELANGGAN'));
      expect(text, contains('CHECKLIST BARANG'));
      // GS V cut command appears once per document.
      var cuts = 0;
      for (var i = 0; i + 1 < bytes.length; i++) {
        if (bytes[i] == 0x1D && bytes[i + 1] == 0x56) cuts++;
      }
      expect(cuts, greaterThanOrEqualTo(2));
    });
  });
}

class _FakeAuthRepo implements AuthRepository {
  @override
  Future<UserAccount?> restoreSession() async => const UserAccount(
    id: 1,
    name: 'Admin Utama',
    username: 'admin',
    role: UserRole.administrator,
    isActive: true,
  );

  @override
  Future<UserAccount> fetchMe() => restoreSession().then((u) => u!);

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> logout() async {}
}

class _FakeSalesRepo implements SalesRepository {
  @override
  Future<InvoiceData> fetchSaleInvoice(int saleId) async => _invoice(2);

  @override
  Future<void> recordInvoiceEvent({
    required int saleId,
    required String action,
    String? channel,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePdfDelegate implements InvoicePrintDelegate {
  int layoutCalls = 0;
  int shareCalls = 0;

  @override
  Future<bool> layoutPdf({
    required Uint8List bytes,
    required String filename,
  }) async {
    layoutCalls++;
    return true;
  }

  @override
  Future<bool> sharePdf({
    required Uint8List bytes,
    required String filename,
  }) async {
    shareCalls++;
    return true;
  }
}
