import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/theme/app_theme.dart';
import 'package:kelvin_toys/features/orders/presentation/widgets/order_confirm_dialog.dart';
import 'package:kelvin_toys/features/sales/presentation/widgets/finalize_sale_confirmation_dialog.dart';

void main() {
  Future<bool?> openFinalizeDialog(
    WidgetTester tester, {
    required Size size,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  result = await showFinalizeSaleConfirmationDialog(
                    context,
                    customerName: 'Adi Pragata Logistik',
                    salesName: 'Velora Sales 2',
                    totalAmountFormatted: 'Rp 3.300.000',
                    transferAmountFormatted: 'Rp 0',
                    cashAppliedFormatted: 'Rp 3.300.000',
                    changeAmountFormatted: 'Rp 0',
                  );
                },
                child: const Text('Buka'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    return result;
  }

  void expectAlignedRows(WidgetTester tester) {
    final colonXs = find
        .text(':')
        .evaluate()
        .map((element) => tester.getTopLeft(find.byWidget(element.widget)).dx)
        .toSet();
    expect(colonXs, hasLength(1));

    final valueXs = [
      'Adi Pragata Logistik',
      'Velora Sales 2',
      'Rp 3.300.000',
      'Rp 0',
    ].map((text) => tester.getTopLeft(find.text(text).first).dx).toSet();
    expect(valueXs, hasLength(1));
  }

  void expectBalancedButtons(WidgetTester tester, String confirmLabel) {
    final cancelSize = tester.getSize(
      find.widgetWithText(OutlinedButton, 'Batal'),
    );
    final confirmSize = tester.getSize(
      find.widgetWithText(FilledButton, confirmLabel),
    );
    expect(cancelSize.width, closeTo(confirmSize.width, 0.1));
    expect(cancelSize.height, closeTo(confirmSize.height, 0.1));
    expect(cancelSize.height, greaterThanOrEqualTo(50));
    expect(
      tester.getTopLeft(find.widgetWithText(OutlinedButton, 'Batal')).dy,
      closeTo(
        tester.getTopLeft(find.widgetWithText(FilledButton, confirmLabel)).dy,
        0.1,
      ),
    );
  }

  for (final size in const [Size(360, 800), Size(1280, 800)]) {
    testWidgets(
      'dialog finalisasi simetris tanpa overflow di ${size.width.toInt()}px',
      (tester) async {
        await openFinalizeDialog(tester, size: size);

        expect(find.text('Selesaikan Penjualan?'), findsOneWidget);
        expect(find.text('Total Tagihan'), findsOneWidget);
        expect(find.text('Cash Digunakan'), findsOneWidget);
        expect(
          find.textContaining('Setelah difinalisasi, stok berkurang'),
          findsOneWidget,
        );
        expectAlignedRows(tester);
        expectBalancedButtons(tester, 'Selesaikan Penjualan');

        final totalStyle = tester
            .widget<Text>(find.text('Rp 3.300.000').first)
            .style;
        final transferStyle = tester
            .widget<Text>(find.text('Rp 0').first)
            .style;
        expect(totalStyle?.fontSize, greaterThan(transferStyle?.fontSize ?? 0));
        expect(totalStyle?.fontWeight, FontWeight.w800);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('dialog finalisasi batal dan konfirmasi mengembalikan pilihan', (
    tester,
  ) async {
    bool? result;
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                result = await showFinalizeSaleConfirmationDialog(
                  context,
                  customerName: 'Pelanggan',
                  salesName: 'Sales',
                  totalAmountFormatted: 'Rp 10.000',
                  transferAmountFormatted: 'Rp 0',
                  cashAppliedFormatted: 'Rp 10.000',
                  changeAmountFormatted: 'Rp 0',
                );
              },
              child: const Text('Buka'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Batal'));
    await tester.pumpAndSettle();
    expect(result, isFalse);

    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Selesaikan Penjualan'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  for (final size in const [Size(360, 800), Size(1280, 800)]) {
    testWidgets(
      'dialog konfirmasi pesanan simetris tanpa overflow di ${size.width.toInt()}px',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  onPressed: () => showOrderConfirmDialog(
                    context,
                    orderNumber: 'ORD-20261229-0001',
                    customerName: 'Adi Pragata Logistik',
                    items: const [
                      OrderConfirmLinePreview(
                        itemCode: 'VEL-DUMMY-008',
                        productName: 'Bola Karet Warna',
                        pricePerPieceFormatted: 'Rp 10.000',
                        qtyLabel: '100 Pcs',
                        lineTotalFormatted: 'Rp 1.000.000',
                      ),
                      OrderConfirmLinePreview(
                        itemCode: 'VEL-DUMMY-002',
                        productName: 'Boneka Beruang',
                        pricePerPieceFormatted: 'Rp 30.000',
                        qtyLabel: '20 Pcs',
                        lineTotalFormatted: 'Rp 600.000',
                      ),
                    ],
                    totalPieces: 120,
                    totalAmountFormatted: 'Rp 1.600.000',
                    warningText:
                        'Setelah dikonfirmasi, stok akan dibooking dan pesanan tidak dapat diedit atau dibatalkan oleh sales.',
                  ),
                  child: const Text('Buka'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Buka'));
        await tester.pumpAndSettle();

        expect(find.text('Konfirmasi Pesanan?'), findsOneWidget);
        expect(find.text('Rincian Item'), findsOneWidget);
        expect(find.text('2 baris, 120 pcs'), findsOneWidget);
        expectBalancedButtons(tester, 'Konfirmasi Pesanan');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
