import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/printer/data/pdf_raster_escpos.dart';
import 'package:kelvin_toys/features/printer/data/pdf_preview_zoom_store.dart';
import 'package:kelvin_toys/features/printer/data/printer_repository.dart';
import 'package:kelvin_toys/features/printer/data/printer_settings_store.dart';
import 'package:kelvin_toys/features/printer/domain/printer_device.dart';
import 'package:kelvin_toys/features/printer/presentation/printer_controller.dart';
import 'package:kelvin_toys/features/printer/presentation/pdf_format_preview.dart';
import 'package:kelvin_toys/features/sales/data/sales_repository.dart';
import 'package:kelvin_toys/features/sales/presentation/invoice_preview_page.dart';

import '../../printer/printer_test_fakes.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';
import 'package:kelvin_toys/features/orders/domain/order.dart';
import 'package:kelvin_toys/features/sales/domain/invoice.dart';
import 'package:kelvin_toys/features/sales/domain/sale.dart';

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
  group('invoice direct raster print', () {
    testWidgets(
      'connected printer is named and Cetak prints directly, not PDF',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final printerRepo = FakePrinterRepository()..connected = true;
        final pdfDelegate = _FakePdfDelegate();
        final rasterizer = FakePdfPageRasterizer();
        final container = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
            salesRepositoryProvider.overrideWithValue(_FakeSalesRepo()),
            invoicePrintDelegateProvider.overrideWithValue(pdfDelegate),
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
        final previewBytes = tester
            .widget<PdfFormatPreview>(find.byType(PdfFormatPreview))
            .bytes;
        await tester.ensureVisible(find.text('Cetak Struk + Checklist Gudang'));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.text('Cetak Struk + Checklist Gudang'));
          await Future<void>.delayed(const Duration(seconds: 2));
        });
        await tester.pumpAndSettle();

        expect(printerRepo.lastWrittenBytes, isNotNull);
        // Raster print of the preview document: GS v 0 image data,
        // never monospace text lines.
        final written = printerRepo.lastWrittenBytes!;
        expect(written.take(2), <int>[0x1B, 0x40]);
        expect(
          _containsSequence(written, const <int>[0x1D, 0x76, 0x30, 0x00]),
          isTrue,
        );
        expect(
          String.fromCharCodes(written),
          isNot(contains('STRUK PELANGGAN')),
        );
        // The rasterizer received the exact preview PDF bytes.
        expect(rasterizer.calls, 1);
        expect(String.fromCharCodes(rasterizer.lastPdfBytes!.take(4)), '%PDF');
        expect(rasterizer.lastPdfBytes, previewBytes);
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
      final rasterizer = FakePdfPageRasterizer();
      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            AppConfig.fromRaw('http://localhost:8000/api/v1'),
          ),
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
          salesRepositoryProvider.overrideWithValue(_FakeSalesRepo()),
          invoicePrintDelegateProvider.overrideWithValue(pdfDelegate),
          pdfPageRasterizerProvider.overrideWithValue(rasterizer),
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
        _containsSequence(printerRepo.lastWrittenBytes!, const <int>[
          0x1D,
          0x76,
          0x30,
          0x00,
        ]),
        isTrue,
      );
      expect(
        String.fromCharCodes(printerRepo.lastWrittenBytes!),
        isNot(contains('STRUK PELANGGAN')),
      );
      expect(rasterizer.calls, 1);
      expect(pdfDelegate.layoutCalls, 0);
      expect(pdfDelegate.shareCalls, 0);
      await container.read(authControllerProvider.notifier).logout();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'raster failure shows coded error and never falls back to text',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final printerRepo = FakePrinterRepository()..connected = true;
        final pdfDelegate = _FakePdfDelegate();
        final rasterizer = FakePdfPageRasterizer(fail: true);
        final container = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
            salesRepositoryProvider.overrideWithValue(_FakeSalesRepo()),
            invoicePrintDelegateProvider.overrideWithValue(pdfDelegate),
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

        await tester.ensureVisible(find.text('Cetak Struk Saja'));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.text('Cetak Struk Saja'));
          await Future<void>.delayed(const Duration(seconds: 2));
        });
        await tester.pumpAndSettle();

        expect(find.text('Cetak Langsung Gagal'), findsOneWidget);
        expect(find.textContaining('raster_gagal'), findsOneWidget);
        expect(find.textContaining('PDF'), findsNothing);
        expect(printerRepo.lastWrittenBytes, isNull);
        expect(pdfDelegate.layoutCalls, 0);

        await tester.tap(find.text('Tutup'));
        await tester.pumpAndSettle();
        await container.read(authControllerProvider.notifier).logout();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'Android without printer shows card and settings dialog, never PDF',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final printerRepo = FakePrinterRepository(
          devices: const <PrinterDevice>[],
        );
        final pdfDelegate = _FakePdfDelegate();
        final rasterizer = FakePdfPageRasterizer();
        final container = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
            salesRepositoryProvider.overrideWithValue(_FakeSalesRepo()),
            invoicePrintDelegateProvider.overrideWithValue(pdfDelegate),
            pdfPageRasterizerProvider.overrideWithValue(rasterizer),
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
        final rasterizer = FakePdfPageRasterizer();
        final container = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
            salesRepositoryProvider.overrideWithValue(_FakeSalesRepo()),
            invoicePrintDelegateProvider.overrideWithValue(pdfDelegate),
            pdfPageRasterizerProvider.overrideWithValue(rasterizer),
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
        // Raster print of the preview document: GS v 0 image data,
        // never monospace text lines.
        final written = printerRepo.lastWrittenBytes!;
        expect(written.take(2), <int>[0x1B, 0x40]);
        expect(
          _containsSequence(written, const <int>[0x1D, 0x76, 0x30, 0x00]),
          isTrue,
        );
        expect(
          String.fromCharCodes(written),
          isNot(contains('STRUK PELANGGAN')),
        );
        // The rasterizer received the exact preview PDF bytes.
        expect(rasterizer.calls, 1);
        expect(String.fromCharCodes(rasterizer.lastPdfBytes!.take(4)), '%PDF');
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

    testWidgets('mode checklist tanpa tombol Cetak via PDF dan Unduh PDF, '
        'cetak Bluetooth dan slide zoom tetap ada', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const webPrinter = PrinterDevice(
        name: 'Printer Bluetooth (Chrome)',
        macAddress: 'web-serial:0',
      );
      final printerRepo = FakePrinterRepository(
        usesChooser: true,
        devices: const <PrinterDevice>[webPrinter],
      )..connected = true;
      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            AppConfig.fromRaw('http://localhost:8000/api/v1'),
          ),
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
          salesRepositoryProvider.overrideWithValue(_FakeSalesRepo()),
          invoicePrintDelegateProvider.overrideWithValue(_FakePdfDelegate()),
          pdfPageRasterizerProvider.overrideWithValue(FakePdfPageRasterizer()),
          printerRepositoryProvider.overrideWithValue(printerRepo),
          printerSettingsStoreProvider.overrideWithValue(
            FakePrinterSettingsStore(saved: webPrinter),
          ),
          pdfPreviewZoomStoreProvider.overrideWithValue(_FakeZoomStore()),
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
      await _pumpFrames(tester);

      // Mode gabungan: tombol PDF cadangan tetap ada.
      expect(find.text('Cetak via PDF (Gabungan, Cadangan)'), findsOneWidget);
      expect(find.text('Unduh PDF (Gabungan)'), findsOneWidget);
      // Slide zoom pratinjau invoice tampil.
      expect(find.byType(Slider), findsOneWidget);

      // Beralih ke mode Checklist Gudang.
      await tester.ensureVisible(find.text('Checklist Gudang').last);
      await tester.tap(find.text('Checklist Gudang').last);
      await _pumpFrames(tester);

      expect(
        find.textContaining('Cetak via PDF (Checklist Gudang'),
        findsNothing,
      );
      expect(find.textContaining('Unduh PDF (Checklist Gudang'), findsNothing);
      // Cetak checklist langsung (Bluetooth) dan pratinjau tetap ada.
      expect(find.text('Cetak Checklist Gudang Saja'), findsOneWidget);
      expect(find.byType(PdfFormatPreview), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);

      await container.read(authControllerProvider.notifier).logout();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('print preview uses legacy PDF format document, follows '
        'mode and paper width, no PDF text on Android', (tester) async {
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
          pdfPageRasterizerProvider.overrideWithValue(FakePdfPageRasterizer()),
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

      PdfFormatPreview preview() =>
          tester.widget<PdfFormatPreview>(find.byType(PdfFormatPreview));

      // Combined mode: one preview document in the legacy PDF format
      // (invoice + checklist), not a thermal monospace paper.
      expect(find.byType(PdfFormatPreview), findsOneWidget);
      expect(find.text('Pratinjau Cetak'), findsOneWidget);
      final combined = preview();
      expect(combined.pageCount, greaterThanOrEqualTo(2));
      expect(String.fromCharCodes(combined.bytes.take(4)), '%PDF');
      expect(find.textContaining('PDF'), findsNothing);
      expect(find.textContaining('STRUK PELANGGAN'), findsNothing);
      expect(find.textContaining('Pratinjau isi cetakan'), findsNothing);

      // Invoice-only mode swaps the preview document.
      await tester.ensureVisible(find.text('Struk Pelanggan').first);
      await tester.tap(find.text('Struk Pelanggan').first);
      await tester.pumpAndSettle();
      final invoiceOnly = preview();
      expect(invoiceOnly.bytes.length, isNot(combined.bytes.length));
      expect(invoiceOnly.pageCount, lessThan(combined.pageCount));

      // 58 mm paper re-renders the preview document.
      await tester.ensureVisible(find.text('58 mm'));
      await tester.tap(find.text('58 mm'));
      await tester.pumpAndSettle();
      expect(preview().bytes.length, isNot(invoiceOnly.bytes.length));
      expect(find.textContaining('PDF'), findsNothing);

      await container.read(authControllerProvider.notifier).logout();
      await tester.pumpWidget(const SizedBox.shrink());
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

bool _containsSequence(List<int> bytes, List<int> sequence) {
  for (var i = 0; i + sequence.length <= bytes.length; i++) {
    var match = true;
    for (var j = 0; j < sequence.length; j++) {
      if (bytes[i + j] != sequence[j]) {
        match = false;
        break;
      }
    }
    if (match) return true;
  }
  return false;
}

Future<void> _pumpFrames(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(seconds: 1)),
  );
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _FakeZoomStore implements PdfPreviewZoomStore {
  double? saved;

  @override
  Future<double?> readZoom() async => saved;

  @override
  Future<void> saveZoom(double zoom) async => saved = zoom;
}
