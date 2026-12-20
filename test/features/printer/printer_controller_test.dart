import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/features/printer/data/printer_repository.dart';
import 'package:kelvin_toys/features/printer/data/printer_settings_store.dart';
import 'package:kelvin_toys/features/printer/domain/printer_connection_state.dart';
import 'package:kelvin_toys/features/printer/domain/printer_device.dart';
import 'package:kelvin_toys/features/printer/presentation/printer_controller.dart';

import 'printer_test_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer buildContainer({
    required FakePrinterRepository repository,
    required FakePrinterSettingsStore store,
  }) {
    final container = ProviderContainer(
      overrides: [
        printerRepositoryProvider.overrideWithValue(repository),
        printerSettingsStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('PrinterController', () {
    test('load reports unsupported platform (Web)', () async {
      final container = buildContainer(
        repository: FakePrinterRepository(supported: false),
        store: FakePrinterSettingsStore(),
      );

      await container.read(printerControllerProvider.notifier).load();

      expect(
        container.read(printerControllerProvider).status,
        PrinterConnectionStatus.unsupported,
      );
    });

    test('load reads saved selection and paired devices', () async {
      final container = buildContainer(
        repository: FakePrinterRepository(),
        store: FakePrinterSettingsStore(saved: testPrinter),
      );

      await container.read(printerControllerProvider.notifier).load();
      final state = container.read(printerControllerProvider);

      expect(state.status, PrinterConnectionStatus.disconnected);
      expect(state.selectedDevice, testPrinter);
      expect(state.pairedDevices, contains(testPrinter));
    });

    test('load without permission asks for permission first', () async {
      final container = buildContainer(
        repository: FakePrinterRepository(permissionGranted: false),
        store: FakePrinterSettingsStore(),
      );

      await container.read(printerControllerProvider.notifier).load();

      expect(
        container.read(printerControllerProvider).status,
        PrinterConnectionStatus.permissionDenied,
      );
    });

    test('requesting permission loads devices when granted', () async {
      final repository = FakePrinterRepository(permissionGranted: false);
      final container = buildContainer(
        repository: repository,
        store: FakePrinterSettingsStore(),
      );
      final controller = container.read(printerControllerProvider.notifier);

      await controller.load();
      await controller.requestPermission();
      final state = container.read(printerControllerProvider);

      expect(state.status, PrinterConnectionStatus.disconnected);
      expect(state.pairedDevices, contains(testPrinter));
    });

    test('permanent permission denial is surfaced', () async {
      final container = buildContainer(
        repository: FakePrinterRepository(
          permissionGranted: false,
          permissionResult: PrinterPermissionResult.permanentlyDenied,
        ),
        store: FakePrinterSettingsStore(),
      );
      final controller = container.read(printerControllerProvider.notifier);

      await controller.load();
      await controller.requestPermission();
      final state = container.read(printerControllerProvider);

      expect(state.status, PrinterConnectionStatus.permissionDenied);
      expect(state.permissionPermanentlyDenied, isTrue);
      expect(state.message, contains('pengaturan aplikasi'));
    });

    test('bluetooth off is reported with guidance', () async {
      final container = buildContainer(
        repository: FakePrinterRepository(
          radioStatus: BluetoothRadioStatus.disabled,
        ),
        store: FakePrinterSettingsStore(),
      );

      await container.read(printerControllerProvider.notifier).load();
      final state = container.read(printerControllerProvider);

      expect(state.status, PrinterConnectionStatus.bluetoothOff);
      expect(state.message, contains('Bluetooth belum menyala'));
    });

    test('unknown radio status still lists devices and connects', () async {
      final repository = FakePrinterRepository(
        radioStatus: BluetoothRadioStatus.unknown,
      );
      final container = buildContainer(
        repository: repository,
        store: FakePrinterSettingsStore(saved: testPrinter),
      );
      final controller = container.read(printerControllerProvider.notifier);

      await controller.load();
      var state = container.read(printerControllerProvider);
      expect(state.status, PrinterConnectionStatus.disconnected);
      expect(state.pairedDevices, contains(testPrinter));
      expect(state.message, contains('status_tidak_diketahui'));

      await controller.connectSelected();
      state = container.read(printerControllerProvider);
      expect(state.status, PrinterConnectionStatus.connected);
      expect(repository.connectCalls, 1);
    });

    test('permission denied radio status shows permission state', () async {
      final container = buildContainer(
        repository: FakePrinterRepository(
          radioStatus: BluetoothRadioStatus.permissionDenied,
        ),
        store: FakePrinterSettingsStore(saved: testPrinter),
      );

      await container.read(printerControllerProvider.notifier).load();
      final state = container.read(printerControllerProvider);

      expect(state.status, PrinterConnectionStatus.permissionDenied);
      expect(state.message, contains('kode: izin_ditolak'));
    });

    test(
      'paired list permission error is not reported as bluetooth off',
      () async {
        final container = buildContainer(
          repository: FakePrinterRepository(pairedErrorCode: 'izin_ditolak'),
          store: FakePrinterSettingsStore(saved: testPrinter),
        );

        await container.read(printerControllerProvider.notifier).load();
        final state = container.read(printerControllerProvider);

        expect(state.status, PrinterConnectionStatus.permissionDenied);
        expect(state.selectedDevice, testPrinter);
      },
    );

    test('connect permission failure shows permission state', () async {
      final repository = FakePrinterRepository(
        radioStatus: BluetoothRadioStatus.unknown,
        connectResult: const PrinterConnectResult(
          connected: false,
          failureCode: 'izin_ditolak',
          attempts: 1,
          operation: 'socket_connect',
        ),
      );
      final container = buildContainer(
        repository: repository,
        store: FakePrinterSettingsStore(saved: testPrinter),
      );
      final controller = container.read(printerControllerProvider.notifier);

      await controller.load();
      await controller.connectSelected();
      final state = container.read(printerControllerProvider);

      expect(repository.connectCalls, 1);
      expect(state.status, PrinterConnectionStatus.permissionDenied);
      expect(state.message, contains('kode: izin_ditolak'));
      // The refused Android operation is named, so a permission failure
      // cannot be blamed on the wrong permission again (cancelDiscovery
      // needs BLUETOOTH_SCAN, which the app deliberately does not declare).
      expect(state.message, contains('operasi: socket_connect'));
    });

    test('truly disabled bluetooth blocks connect attempt', () async {
      final repository = FakePrinterRepository(
        radioStatus: BluetoothRadioStatus.disabled,
      );
      final container = buildContainer(
        repository: repository,
        store: FakePrinterSettingsStore(saved: testPrinter),
      );
      final controller = container.read(printerControllerProvider.notifier);

      await controller.load();
      await controller.connectSelected();
      final state = container.read(printerControllerProvider);

      expect(state.status, PrinterConnectionStatus.bluetoothOff);
      expect(repository.connectCalls, 0);
    });

    test('selecting a printer saves it and connects', () async {
      final repository = FakePrinterRepository();
      final store = FakePrinterSettingsStore();
      final container = buildContainer(repository: repository, store: store);
      final controller = container.read(printerControllerProvider.notifier);

      await controller.load();
      await controller.selectAndConnect(testPrinter);
      final state = container.read(printerControllerProvider);

      expect(state.status, PrinterConnectionStatus.connected);
      expect(state.selectedDevice, testPrinter);
      expect(store.saved, testPrinter);
      expect(repository.connectCalls, 1);
    });

    test('failed connection keeps the saved selection for retry', () async {
      final repository = FakePrinterRepository(
        connectResult: const PrinterConnectResult(
          connected: false,
          failureCode: 'socket_ditolak',
          attempts: 3,
          method: 'insecure',
        ),
      );
      final store = FakePrinterSettingsStore();
      final container = buildContainer(repository: repository, store: store);
      final controller = container.read(printerControllerProvider.notifier);

      await controller.load();
      await controller.selectAndConnect(testPrinter);
      final state = container.read(printerControllerProvider);

      expect(state.status, PrinterConnectionStatus.failed);
      expect(state.selectedDevice, testPrinter);
      expect(store.saved, testPrinter);
      expect(state.message, contains('mode struk'));
      expect(state.message, contains('socket Bluetooth ditolak printer'));
      expect(state.message, contains('kode: socket_ditolak'));
      expect(state.message, contains('3 percobaan'));
    });

    test('disconnect keeps selection, change printer clears it', () async {
      final repository = FakePrinterRepository();
      final store = FakePrinterSettingsStore();
      final container = buildContainer(repository: repository, store: store);
      final controller = container.read(printerControllerProvider.notifier);

      await controller.load();
      await controller.selectAndConnect(testPrinter);
      await controller.disconnect();
      var state = container.read(printerControllerProvider);
      expect(state.status, PrinterConnectionStatus.disconnected);
      expect(state.selectedDevice, testPrinter);
      expect(store.saved, testPrinter);

      await controller.changePrinter();
      state = container.read(printerControllerProvider);
      expect(state.selectedDevice, isNull);
      expect(store.saved, isNull);
    });

    test('test print sends ESC/POS bytes when connected', () async {
      final repository = FakePrinterRepository();
      final container = buildContainer(
        repository: repository,
        store: FakePrinterSettingsStore(),
      );
      final controller = container.read(printerControllerProvider.notifier);

      await controller.load();
      await controller.selectAndConnect(testPrinter);
      await controller.testPrint(printedAt: DateTime(2026, 12, 18, 17, 45));
      final state = container.read(printerControllerProvider);

      expect(state.status, PrinterConnectionStatus.connected);
      expect(state.isPrinting, isFalse);
      expect(repository.lastWrittenBytes, isNotNull);
      expect(repository.lastWrittenBytes, isNotEmpty);
      expect(state.message, contains('Struk uji terkirim'));
    });

    test('failed test print disconnects without automatic retry', () async {
      final repository = FakePrinterRepository(writeResult: false);
      final container = buildContainer(
        repository: repository,
        store: FakePrinterSettingsStore(),
      );
      final controller = container.read(printerControllerProvider.notifier);

      await controller.load();
      await controller.selectAndConnect(testPrinter);
      await controller.testPrint();
      final state = container.read(printerControllerProvider);

      expect(state.status, PrinterConnectionStatus.disconnected);
      expect(state.message, contains('gagal dicetak'));
      expect(repository.connectCalls, 1);
    });

    test('load recovers connected printer from native socket without saved '
        'selection', () async {
      final repository = FakePrinterRepository()..connected = true;
      final store = FakePrinterSettingsStore();
      final container = buildContainer(repository: repository, store: store);
      final controller = container.read(printerControllerProvider.notifier);

      await controller.load();
      final state = container.read(printerControllerProvider);

      expect(state.status, PrinterConnectionStatus.connected);
      expect(state.selectedDevice, testPrinter);
      // Recovered selection is saved for next time.
      expect(store.saved, testPrinter);
    });

    test(
      'ensureLoaded refreshes connection even when already loaded',
      () async {
        final repository = FakePrinterRepository();
        final store = FakePrinterSettingsStore();
        final container = buildContainer(repository: repository, store: store);
        final controller = container.read(printerControllerProvider.notifier);

        await controller.load();
        var state = container.read(printerControllerProvider);
        expect(state.hasLoaded, isTrue);
        expect(state.selectedDevice, isNull);

        // Socket connects behind Dart state's back (settings test print
        // or hot restart); ensureLoaded must not stop at hasLoaded.
        repository.connected = true;
        await controller.ensureLoaded();
        state = container.read(printerControllerProvider);
        expect(state.status, PrinterConnectionStatus.connected);
        expect(state.selectedDevice, testPrinter);

        // And a dropped socket downgrades a stale connected status.
        repository.connected = false;
        await controller.ensureLoaded();
        state = container.read(printerControllerProvider);
        expect(state.status, PrinterConnectionStatus.disconnected);
        expect(state.selectedDevice, testPrinter);
      },
    );

    test('printBytes recovers selection from connected socket', () async {
      final repository = FakePrinterRepository()..connected = true;
      final container = buildContainer(
        repository: repository,
        store: FakePrinterSettingsStore(),
      );
      final controller = container.read(printerControllerProvider.notifier);

      final sent = await controller.printBytes(const <int>[
        0x1B,
        0x40,
      ], label: 'Struk');

      expect(sent, isTrue);
      expect(repository.lastWrittenBytes, isNotNull);
      expect(
        container.read(printerControllerProvider).selectedDevice,
        testPrinter,
      );
    });

    group('Chrome Web Serial (chooser)', () {
      const webPrinter = PrinterDevice(
        name: 'Printer Bluetooth (Chrome)',
        macAddress: 'web-serial:0',
      );

      test('load restores granted port as selected, disconnected', () async {
        final container = buildContainer(
          repository: FakePrinterRepository(
            usesChooser: true,
            devices: const <PrinterDevice>[webPrinter],
          ),
          store: FakePrinterSettingsStore(saved: webPrinter),
        );

        await container.read(printerControllerProvider.notifier).load();
        final state = container.read(printerControllerProvider);

        expect(state.status, PrinterConnectionStatus.disconnected);
        expect(state.selectedDevice, webPrinter);
      });

      test('load drops saved port Chrome no longer grants', () async {
        final container = buildContainer(
          repository: FakePrinterRepository(
            usesChooser: true,
            devices: const <PrinterDevice>[],
          ),
          store: FakePrinterSettingsStore(saved: webPrinter),
        );

        await container.read(printerControllerProvider.notifier).load();

        expect(
          container.read(printerControllerProvider).selectedDevice,
          isNull,
        );
      });

      test('requestAndConnect connects the granted printer', () async {
        final repository = FakePrinterRepository(
          usesChooser: true,
          devices: const <PrinterDevice>[webPrinter],
          requestDeviceResult: webPrinter,
        );
        final store = FakePrinterSettingsStore();
        final container = buildContainer(repository: repository, store: store);
        final controller = container.read(printerControllerProvider.notifier);

        await controller.requestAndConnect();
        final state = container.read(printerControllerProvider);

        expect(repository.requestDeviceCalls, 1);
        expect(state.status, PrinterConnectionStatus.connected);
        expect(state.selectedDevice, webPrinter);
        expect(store.saved, webPrinter);
      });

      test('cancelling the chooser is calm and coded', () async {
        final repository = FakePrinterRepository(
          usesChooser: true,
          devices: const <PrinterDevice>[],
        );
        final container = buildContainer(
          repository: repository,
          store: FakePrinterSettingsStore(),
        );
        final controller = container.read(printerControllerProvider.notifier);

        await controller.requestAndConnect();
        final state = container.read(printerControllerProvider);

        expect(state.status, PrinterConnectionStatus.disconnected);
        expect(state.message, contains('kode: pilihan_dibatalkan'));
        expect(state.message, contains('pairing dulu printer'));
      });

      test('busy port failure carries port_sibuk detail', () async {
        final repository = FakePrinterRepository(
          usesChooser: true,
          devices: const <PrinterDevice>[webPrinter],
          connectResult: const PrinterConnectResult(
            connected: false,
            failureCode: 'port_sibuk',
            attempts: 1,
            method: 'web-serial',
          ),
        );
        final container = buildContainer(
          repository: repository,
          store: FakePrinterSettingsStore(saved: webPrinter),
        );
        final controller = container.read(printerControllerProvider.notifier);

        await controller.load();
        await controller.connectSelected();
        final state = container.read(printerControllerProvider);

        expect(state.status, PrinterConnectionStatus.failed);
        expect(state.message, contains('kode: port_sibuk'));
        expect(state.message, contains('tab/aplikasi lain'));
      });

      test('printBytes reopens granted port without chooser', () async {
        final repository = FakePrinterRepository(
          usesChooser: true,
          devices: const <PrinterDevice>[webPrinter],
        );
        final container = buildContainer(
          repository: repository,
          store: FakePrinterSettingsStore(saved: webPrinter),
        );
        final controller = container.read(printerControllerProvider.notifier);

        await controller.load();
        final sent = await controller.printBytes(const <int>[
          0x1B,
          0x40,
        ], label: 'Struk');

        expect(sent, isTrue);
        expect(repository.requestDeviceCalls, 0);
        expect(repository.connectCalls, 1);
        expect(repository.lastWrittenBytes, isNotNull);
      });
    });

    test('test print does nothing while disconnected', () async {
      final repository = FakePrinterRepository();
      final container = buildContainer(
        repository: repository,
        store: FakePrinterSettingsStore(saved: testPrinter),
      );
      final controller = container.read(printerControllerProvider.notifier);

      await controller.load();
      await controller.testPrint();

      expect(repository.lastWrittenBytes, isNull);
    });
  });
}
