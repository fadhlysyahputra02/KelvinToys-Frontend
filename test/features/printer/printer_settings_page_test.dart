import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/theme/app_theme.dart';
import 'package:kelvin_toys/features/printer/data/printer_repository.dart';
import 'package:kelvin_toys/features/printer/data/printer_settings_store.dart';
import 'package:kelvin_toys/features/printer/domain/printer_connection_state.dart';
import 'package:kelvin_toys/features/printer/domain/printer_device.dart';
import 'package:kelvin_toys/features/printer/presentation/printer_settings_page.dart';

import 'printer_test_fakes.dart';

Widget _buildTestApp({
  required FakePrinterRepository repository,
  required FakePrinterSettingsStore store,
}) {
  return ProviderScope(
    overrides: [
      printerRepositoryProvider.overrideWithValue(repository),
      printerSettingsStoreProvider.overrideWithValue(store),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      home: const PrinterSettingsPage(),
    ),
  );
}

void main() {
  group('PrinterSettingsPage', () {
    testWidgets('shows unsupported explanation on Web', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          repository: FakePrinterRepository(supported: false),
          store: FakePrinterSettingsStore(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pengaturan Printer'), findsOneWidget);
      expect(
        find.text('Cetak Bluetooth Langsung Butuh Chrome atau Android'),
        findsOneWidget,
      );
      expect(find.textContaining('Google Chrome'), findsOneWidget);
      expect(find.textContaining('memakai PDF'), findsOneWidget);
      expect(find.text('Test Print'), findsNothing);
    });

    testWidgets('Chrome shows chooser card and connects via chooser', (
      tester,
    ) async {
      const webPrinter = PrinterDevice(
        name: 'Printer Bluetooth (Chrome)',
        macAddress: 'web-serial:0',
      );
      final repository = FakePrinterRepository(
        usesChooser: true,
        devices: const <PrinterDevice>[],
        requestDeviceResult: webPrinter,
      );
      await tester.pumpWidget(
        _buildTestApp(
          repository: repository,
          store: FakePrinterSettingsStore(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hubungkan dari Chrome'), findsOneWidget);
      expect(
        find.textContaining('Pengaturan Sistem > Bluetooth'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Hubungkan Printer Bluetooth'));
      await tester.tap(find.text('Hubungkan Printer Bluetooth'));
      await tester.pumpAndSettle();

      expect(repository.requestDeviceCalls, 1);
      expect(find.text('Terhubung'), findsOneWidget);
      expect(find.text('Test Print'), findsOneWidget);
      // Synthetic port id is never shown as a MAC address.
      expect(find.textContaining('web-serial'), findsNothing);
    });

    testWidgets('shows pairing guidance when no paired devices', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          repository: FakePrinterRepository(devices: const <PrinterDevice>[]),
          store: FakePrinterSettingsStore(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Perangkat Ter-pairing'), findsOneWidget);
      expect(
        find.textContaining('Pairing printer terlebih dahulu'),
        findsOneWidget,
      );
    });

    testWidgets('lists paired devices and connects on tap', (tester) async {
      final repository = FakePrinterRepository();
      final store = FakePrinterSettingsStore();
      await tester.pumpWidget(
        _buildTestApp(repository: repository, store: store),
      );
      await tester.pumpAndSettle();

      expect(find.text('POS80-01'), findsWidgets);
      expect(find.text('Terputus'), findsOneWidget);

      await tester.tap(find.text('POS80-01').last);
      await tester.pumpAndSettle();

      expect(find.text('Terhubung'), findsOneWidget);
      expect(store.saved, testPrinter);
      final testPrintButton = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Test Print'),
          matching: find.bySubtype<FilledButton>(),
        ),
      );
      expect(testPrintButton.onPressed, isNotNull);
    });

    testWidgets(
      'test print stays enabled while disconnected to reopen printer',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(
            repository: FakePrinterRepository(),
            store: FakePrinterSettingsStore(saved: testPrinter),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Hubungkan'), findsOneWidget);
        final testPrintButton = tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('Test Print'),
            matching: find.bySubtype<FilledButton>(),
          ),
        );
        expect(testPrintButton.onPressed, isNotNull);
        expect(
          find.textContaining('langsung Test Print untuk'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'unknown radio status still offers connect, not bluetooth off',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(
            repository: FakePrinterRepository(
              radioStatus: BluetoothRadioStatus.unknown,
            ),
            store: FakePrinterSettingsStore(saved: testPrinter),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Bluetooth Mati'), findsNothing);
        expect(find.text('Hubungkan'), findsOneWidget);
        expect(find.textContaining('STATE_TURNING_ON'), findsOneWidget);
      },
    );

    testWidgets('permission explanation and request button are shown', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          repository: FakePrinterRepository(permissionGranted: false),
          store: FakePrinterSettingsStore(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Izin Bluetooth Diperlukan'), findsOneWidget);
      expect(find.text('Minta Izin Bluetooth'), findsOneWidget);
      expect(find.textContaining('tidak dipakai untuk'), findsOneWidget);
      expect(find.text('Buka Pengaturan Aplikasi'), findsOneWidget);
    });
  });
}
