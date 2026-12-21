import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/printer/data/pdf_raster_escpos.dart';
import 'package:kelvin_toys/features/printer/data/printer_repository.dart';
import 'package:kelvin_toys/features/printer/data/printer_settings_store.dart';
import 'package:kelvin_toys/features/printer/domain/printer_device.dart';
import 'package:kelvin_toys/features/printer/presentation/pdf_format_preview.dart';
import 'package:kelvin_toys/features/returns/data/returns_repository.dart';
import 'package:kelvin_toys/features/returns/domain/sales_return.dart';
import 'package:kelvin_toys/features/returns/presentation/return_receipt_preview_page.dart';
import 'package:kelvin_toys/features/sales/domain/invoice.dart';
import 'package:kelvin_toys/features/sales/presentation/invoice_preview_page.dart';

import '../printer/printer_test_fakes.dart';

ReturnReceiptData _receipt() {
  return ReturnReceiptData(
    documentTitle: 'Bukti Retur',
    store: const InvoiceStore(name: 'Kelvin Toys', phone: '08123456789'),
    returnId: 9,
    returnNumber: 'RTN-20261220-0009',
    saleNumber: 'SL-20261215-0012',
    returnedAt: DateTime(2026, 12, 20, 21, 30),
    customerName: 'Toko Maju',
    salesOwnerName: 'Budi Sales',
    processedByName: 'Admin Utama',
    reason: 'Barang cacat',
    inspectionStatus: ReturnInspectionStatus.completed,
    refundStatus: ReturnRefundStatus.settled,
    overallStatus: ReturnOverallStatus.completed,
    items: const <ReturnReceiptItem>[
      ReturnReceiptItem(
        lineNumber: 1,
        itemCode: 'KT-1',
        productName: 'Mainan Edukasi Anak',
        returnPieces: 3,
        grossReturnAmount: '150000.00',
        discountAllocated: '10000.00',
        netRefundAmount: '140000.00',
        sellablePieces: 2,
        unsellablePieces: 1,
        pendingInspectionPieces: 0,
      ),
    ],
    grossReturnTotal: '150000.00',
    discountAllocatedTotal: '10000.00',
    refundDue: '140000.00',
    refundPaid: '140000.00',
    refundMethod: RefundMethod.cash,
    refundCashAmount: '140000.00',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('return receipt direct raster print', () {
    Future<ProviderContainer> pumpPage(
      WidgetTester tester, {
      required FakePrinterRepository printerRepo,
      required FakePrinterSettingsStore store,
      required _FakePdfDelegate pdfDelegate,
      FakePdfPageRasterizer? rasterizer,
    }) async {
      await tester.binding.setSurfaceSize(const Size(420, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            AppConfig.fromRaw('http://localhost:8000/api/v1'),
          ),
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
          returnsRepositoryProvider.overrideWithValue(_FakeReturnsRepo()),
          invoicePrintDelegateProvider.overrideWithValue(pdfDelegate),
          pdfPageRasterizerProvider.overrideWithValue(
            rasterizer ?? FakePdfPageRasterizer(),
          ),
          printerRepositoryProvider.overrideWithValue(printerRepo),
          printerSettingsStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: ReturnReceiptPreviewPage(
              returnId: 9,
              useNativePdfPreview: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('connected printer card shows and Cetak prints return receipt '
        'directly, never PDF', (tester) async {
      const rpp02n = PrinterDevice(
        name: 'RPP02N',
        macAddress: 'AA:BB:CC:DD:EE:FF',
      );
      // Native socket connected, nothing saved: selection must be
      // recovered from the connected address.
      final printerRepo = FakePrinterRepository(
        devices: const <PrinterDevice>[rpp02n],
      )..connected = true;
      final pdfDelegate = _FakePdfDelegate();
      final rasterizer = FakePdfPageRasterizer();
      final container = await pumpPage(
        tester,
        printerRepo: printerRepo,
        store: FakePrinterSettingsStore(),
        pdfDelegate: pdfDelegate,
        rasterizer: rasterizer,
      );

      expect(find.text('Printer terhubung: RPP02N'), findsOneWidget);
      expect(find.textContaining('PDF'), findsNothing);
      // Single preview in the legacy PDF document format.
      expect(find.byType(PdfFormatPreview), findsOneWidget);
      expect(find.text('Pratinjau Cetak'), findsOneWidget);
      final preview = tester.widget<PdfFormatPreview>(
        find.byType(PdfFormatPreview),
      );
      expect(String.fromCharCodes(preview.bytes.take(4)), '%PDF');
      expect(preview.pageCount, greaterThanOrEqualTo(1));
      expect(find.textContaining('Pratinjau isi cetakan'), findsNothing);

      await tester.runAsync(() async {
        await tester.tap(find.text('Cetak'));
        await Future<void>.delayed(const Duration(seconds: 2));
      });
      await tester.pumpAndSettle();

      expect(printerRepo.lastWrittenBytes, isNotNull);
      // Raster print of the preview document: GS v 0 image data,
      // never monospace text lines.
      final printed = String.fromCharCodes(printerRepo.lastWrittenBytes!);
      expect(printed, isNot(contains('BUKTI RETUR')));
      expect(
        _containsSequence(printerRepo.lastWrittenBytes!, const <int>[
          0x1D,
          0x76,
          0x30,
          0x00,
        ]),
        isTrue,
      );
      // The rasterizer received the exact preview PDF bytes.
      expect(rasterizer.calls, 1);
      expect(rasterizer.lastPdfBytes, preview.bytes);
      // GS V cut command at the end of the document.
      final bytes = printerRepo.lastWrittenBytes!;
      var cuts = 0;
      for (var i = 0; i + 1 < bytes.length; i++) {
        if (bytes[i] == 0x1D && bytes[i + 1] == 0x56) cuts++;
      }
      expect(cuts, greaterThanOrEqualTo(1));
      expect(pdfDelegate.layoutCalls, 0);
      expect(pdfDelegate.shareCalls, 0);
      expect(find.textContaining('PDF'), findsNothing);

      await container.read(authControllerProvider.notifier).logout();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'Chrome Web Serial: direct Cetak, PDF fallback button present',
      (tester) async {
        const webPrinter = PrinterDevice(
          name: 'Printer Bluetooth (Chrome)',
          macAddress: 'web-serial:0',
        );
        final printerRepo = FakePrinterRepository(
          usesChooser: true,
          devices: const <PrinterDevice>[webPrinter],
        )..connected = true;
        final pdfDelegate = _FakePdfDelegate();
        final container = await pumpPage(
          tester,
          printerRepo: printerRepo,
          store: FakePrinterSettingsStore(saved: webPrinter),
          pdfDelegate: pdfDelegate,
        );

        expect(
          find.text('Printer terhubung: Printer Bluetooth (Chrome)'),
          findsOneWidget,
        );
        expect(find.text('Cetak via PDF (Cadangan)'), findsOneWidget);

        await tester.runAsync(() async {
          await tester.tap(find.text('Cetak'));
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
          isNot(contains('BUKTI RETUR')),
        );
        expect(pdfDelegate.layoutCalls, 0);

        await tester.tap(find.text('Cetak via PDF (Cadangan)'));
        await tester.pumpAndSettle();
        expect(pdfDelegate.layoutCalls, 1);

        await container.read(authControllerProvider.notifier).logout();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'Android without printer shows card and settings dialog, never PDF',
      (tester) async {
        final printerRepo = FakePrinterRepository(
          devices: const <PrinterDevice>[],
        );
        final pdfDelegate = _FakePdfDelegate();
        final container = await pumpPage(
          tester,
          printerRepo: printerRepo,
          store: FakePrinterSettingsStore(),
          pdfDelegate: pdfDelegate,
        );

        expect(find.text('Belum ada printer dipilih'), findsOneWidget);
        expect(find.text('Buka Pengaturan Printer'), findsOneWidget);
        expect(find.textContaining('PDF'), findsNothing);

        await tester.tap(find.text('Cetak'));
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

class _FakeReturnsRepo implements ReturnsRepository {
  @override
  Future<ReturnReceiptData> fetchReturnReceipt(int returnId) async =>
      _receipt();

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
