import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/escpos_test_receipt.dart';
import '../data/printer_repository.dart';
import '../data/printer_settings_store.dart';
import '../domain/printer_connection_state.dart';
import '../domain/printer_device.dart';

/// Immutable state for the printer settings page.
class PrinterSettingsState {
  const PrinterSettingsState({
    this.status = PrinterConnectionStatus.disconnected,
    this.pairedDevices = const <PrinterDevice>[],
    this.selectedDevice,
    this.message,
    this.isLoadingDevices = false,
    this.isPrinting = false,
    this.permissionPermanentlyDenied = false,
    this.hasLoaded = false,
  });

  final PrinterConnectionStatus status;
  final List<PrinterDevice> pairedDevices;
  final PrinterDevice? selectedDevice;

  /// User-facing Indonesian message (error or confirmation), never raw
  /// technical detail.
  final String? message;
  final bool isLoadingDevices;
  final bool isPrinting;
  final bool permissionPermanentlyDenied;
  final bool hasLoaded;

  bool get isConnected => status == PrinterConnectionStatus.connected;
  bool get isConnecting => status == PrinterConnectionStatus.connecting;
  bool get isBusy => isLoadingDevices || isConnecting || isPrinting;

  PrinterSettingsState copyWith({
    PrinterConnectionStatus? status,
    List<PrinterDevice>? pairedDevices,
    PrinterDevice? selectedDevice,
    bool clearSelectedDevice = false,
    String? message,
    bool clearMessage = false,
    bool? isLoadingDevices,
    bool? isPrinting,
    bool? permissionPermanentlyDenied,
    bool? hasLoaded,
  }) {
    return PrinterSettingsState(
      status: status ?? this.status,
      pairedDevices: pairedDevices ?? this.pairedDevices,
      selectedDevice: clearSelectedDevice
          ? null
          : (selectedDevice ?? this.selectedDevice),
      message: clearMessage ? null : (message ?? this.message),
      isLoadingDevices: isLoadingDevices ?? this.isLoadingDevices,
      isPrinting: isPrinting ?? this.isPrinting,
      permissionPermanentlyDenied:
          permissionPermanentlyDenied ?? this.permissionPermanentlyDenied,
      hasLoaded: hasLoaded ?? this.hasLoaded,
    );
  }
}

class PrinterController extends Notifier<PrinterSettingsState> {
  @override
  PrinterSettingsState build() => const PrinterSettingsState();

  PrinterRepository get _repository => ref.read(printerRepositoryProvider);
  PrinterSettingsStore get _store => ref.read(printerSettingsStoreProvider);

  /// Loads the saved selection and checks permission/Bluetooth state.
  ///
  /// Does not request the permission by itself; the page explains why the
  /// permission is needed first and the user taps the request button.
  Future<void> load() async {
    if (!_repository.isSupported) {
      state = state.copyWith(
        status: PrinterConnectionStatus.unsupported,
        hasLoaded: true,
        clearMessage: true,
      );
      return;
    }

    PrinterDevice? saved;
    try {
      saved = await _store.readSelectedPrinter();
    } catch (_) {
      saved = null;
    }

    final hasPermission = await _repository.hasBluetoothPermission();
    // Only a definite "no" blocks here. An undetermined answer falls
    // through to the status check, which distinguishes a real permission
    // denial from an unknown radio state.
    if (hasPermission == false) {
      state = state.copyWith(
        status: PrinterConnectionStatus.permissionDenied,
        selectedDevice: saved,
        hasLoaded: true,
        clearMessage: true,
      );
      return;
    }
    await _loadDevices(savedDevice: saved);
  }

  Future<void> requestPermission() async {
    if (!_repository.isSupported || state.isBusy) return;
    final result = await _repository.requestBluetoothPermission();
    switch (result) {
      case PrinterPermissionResult.granted:
        state = state.copyWith(
          permissionPermanentlyDenied: false,
          clearMessage: true,
        );
        await _loadDevices(savedDevice: state.selectedDevice);
      case PrinterPermissionResult.denied:
        state = state.copyWith(
          status: PrinterConnectionStatus.permissionDenied,
          permissionPermanentlyDenied: false,
          message:
              'Izin Bluetooth belum diberikan. Aplikasi membutuhkannya '
              'untuk terhubung ke printer kasir.',
        );
      case PrinterPermissionResult.permanentlyDenied:
        state = state.copyWith(
          status: PrinterConnectionStatus.permissionDenied,
          permissionPermanentlyDenied: true,
          message:
              'Izin Bluetooth ditolak permanen. Aktifkan izin '
              '"Perangkat di sekitar" untuk Kelvin Toys dari pengaturan '
              'aplikasi, lalu kembali ke halaman ini.',
        );
      case PrinterPermissionResult.unsupported:
        state = state.copyWith(status: PrinterConnectionStatus.unsupported);
    }
  }

  Future<void> openAppSettings() => _repository.openAppSettings();

  Future<void> refreshDevices() async {
    if (!_repository.isSupported || state.isBusy) return;
    if (await _repository.hasBluetoothPermission() == false) {
      state = state.copyWith(
        status: PrinterConnectionStatus.permissionDenied,
        clearMessage: true,
      );
      return;
    }
    await _loadDevices(savedDevice: state.selectedDevice);
  }

  Future<void> _loadDevices({PrinterDevice? savedDevice}) async {
    state = state.copyWith(isLoadingDevices: true, clearMessage: true);
    try {
      final radioStatus = await _repository.bluetoothStatus();
      final radio = radioStatus.radio;
      switch (radio) {
        case BluetoothRadioStatus.disabled:
          state = state.copyWith(
            status: PrinterConnectionStatus.bluetoothOff,
            selectedDevice: savedDevice,
            isLoadingDevices: false,
            hasLoaded: true,
            message:
                'Bluetooth belum menyala. Nyalakan Bluetooth, lalu '
                'tekan Muat Ulang.',
          );
          return;
        case BluetoothRadioStatus.permissionDenied:
          state = state.copyWith(
            status: PrinterConnectionStatus.permissionDenied,
            selectedDevice: savedDevice,
            isLoadingDevices: false,
            hasLoaded: true,
            message:
                'Izin Bluetooth ditolak Android. Berikan izin '
                '"Perangkat di sekitar" untuk Kelvin Toys, lalu coba lagi.\n'
                'Detail teknis: izin Bluetooth ditolak Android '
                '(${radioStatus.technicalDetail}).',
          );
          return;
        case BluetoothRadioStatus.unavailable:
          state = state.copyWith(
            status: PrinterConnectionStatus.bluetoothUnavailable,
            selectedDevice: savedDevice,
            isLoadingDevices: false,
            hasLoaded: true,
            message:
                'Bluetooth tidak tersedia di perangkat ini, jadi printer '
                'tidak dapat dihubungkan dari aplikasi Android ini.\n'
                'Detail teknis: Bluetooth tidak tersedia di perangkat ini '
                '(${radioStatus.technicalDetail}).',
          );
          return;
        case BluetoothRadioStatus.enabled:
        case BluetoothRadioStatus.unknown:
          // Unknown is not "off": keep going and let listing/connecting
          // produce the trustworthy diagnostic.
          break;
      }

      final devices = await _repository.pairedDevices();
      final connected = savedDevice != null && await _repository.isConnected;
      state = state.copyWith(
        status: connected
            ? PrinterConnectionStatus.connected
            : PrinterConnectionStatus.disconnected,
        pairedDevices: devices,
        selectedDevice: savedDevice,
        isLoadingDevices: false,
        hasLoaded: true,
        message: radio == BluetoothRadioStatus.unknown
            ? 'Status Bluetooth tidak dapat dipastikan dari Android, '
                  'tetapi daftar printer berhasil dimuat. Tekan Hubungkan '
                  'untuk mencoba koneksi.\n'
                  'Detail teknis: status Bluetooth tidak diketahui '
                  '(${radioStatus.technicalDetail}).'
            : null,
        clearMessage: radio != BluetoothRadioStatus.unknown,
      );
    } on PrinterBluetoothException catch (e) {
      state = state.copyWith(
        status: switch (e.code) {
          'izin_ditolak' => PrinterConnectionStatus.permissionDenied,
          'bluetooth_mati' => PrinterConnectionStatus.bluetoothOff,
          'bluetooth_tidak_tersedia' =>
            PrinterConnectionStatus.bluetoothUnavailable,
          _ => PrinterConnectionStatus.failed,
        },
        selectedDevice: savedDevice,
        isLoadingDevices: false,
        hasLoaded: true,
        message:
            'Daftar printer ter-pairing gagal dimuat. '
            'Coba muat ulang daftar perangkat.\n'
            'Detail teknis: ${PrinterConnectResult(connected: false, failureCode: e.code).failureDescription} '
            '(kode: ${e.code}).',
      );
    } catch (_) {
      state = state.copyWith(
        status: PrinterConnectionStatus.failed,
        selectedDevice: savedDevice,
        isLoadingDevices: false,
        hasLoaded: true,
        message:
            'Daftar printer ter-pairing gagal dimuat. '
            'Coba muat ulang daftar perangkat.\n'
            'Detail teknis: penyebab tidak diketahui '
            '(kode: kesalahan_tidak_dikenal).',
      );
    }
  }

  /// Saves [device] as the selected printer, then connects to it.
  ///
  /// The selection is saved before connecting so a failed attempt (printer
  /// off or out of range) does not force the user to pick it again.
  Future<void> selectAndConnect(PrinterDevice device) async {
    if (state.isBusy) return;
    try {
      await _store.saveSelectedPrinter(device);
    } catch (_) {
      // Connection can still proceed; selection just will not persist.
    }
    state = state.copyWith(selectedDevice: device, clearMessage: true);
    await _connect(device);
  }

  Future<void> connectSelected() async {
    final device = state.selectedDevice;
    if (device == null || state.isBusy) return;
    await _connect(device);
  }

  Future<void> _connect(PrinterDevice device) async {
    state = state.copyWith(
      status: PrinterConnectionStatus.connecting,
      selectedDevice: device,
      clearMessage: true,
    );
    try {
      final radioStatus = await _repository.bluetoothStatus();
      final radio = radioStatus.radio;
      switch (radio) {
        case BluetoothRadioStatus.disabled:
          state = state.copyWith(
            status: PrinterConnectionStatus.bluetoothOff,
            message:
                'Bluetooth belum menyala. Nyalakan Bluetooth, lalu '
                'coba hubungkan lagi.',
          );
          return;
        case BluetoothRadioStatus.permissionDenied:
          state = state.copyWith(
            status: PrinterConnectionStatus.permissionDenied,
            message:
                'Izin Bluetooth ditolak Android. Berikan izin '
                '"Perangkat di sekitar" untuk Kelvin Toys, lalu coba lagi.\n'
                'Detail teknis: izin Bluetooth ditolak Android '
                '(${radioStatus.technicalDetail}).',
          );
          return;
        case BluetoothRadioStatus.unavailable:
          state = state.copyWith(
            status: PrinterConnectionStatus.bluetoothUnavailable,
            message:
                'Bluetooth tidak tersedia di perangkat ini, jadi printer '
                'tidak dapat dihubungkan dari aplikasi Android ini.\n'
                'Detail teknis: Bluetooth tidak tersedia di perangkat ini '
                '(${radioStatus.technicalDetail}).',
          );
          return;
        case BluetoothRadioStatus.enabled:
        case BluetoothRadioStatus.unknown:
          // An unknown radio state must not block connecting; the connect
          // result below carries the real diagnostic code.
          break;
      }
      final result = await _repository.connect(device);
      if (result.connected) {
        state = state.copyWith(
          status: PrinterConnectionStatus.connected,
          message: 'Terhubung ke ${device.displayName}.',
        );
      } else {
        state = state.copyWith(
          status: switch (result.failureCode) {
            'izin_ditolak' => PrinterConnectionStatus.permissionDenied,
            'bluetooth_mati' => PrinterConnectionStatus.bluetoothOff,
            'bluetooth_tidak_tersedia' =>
              PrinterConnectionStatus.bluetoothUnavailable,
            _ => PrinterConnectionStatus.failed,
          },
          message:
              'Gagal terhubung ke ${device.displayName}. Pastikan printer '
              'menyala, berada dalam jangkauan, dan dalam mode struk, '
              'lalu coba lagi.\n'
              'Detail teknis: ${result.failureDescription} '
              '(kode: ${result.failureCode ?? 'tidak_diketahui'}, '
              '${result.attempts} percobaan'
              '${result.operation == null ? '' : ', operasi: ${result.operation}'}'
              '${result.bonded ? '' : ', printer tidak ter-pairing di Android'}'
              ').',
        );
      }
    } catch (_) {
      state = state.copyWith(
        status: PrinterConnectionStatus.failed,
        message:
            'Gagal terhubung ke ${device.displayName}. Pastikan printer '
            'menyala dan berada dalam jangkauan, lalu coba lagi.\n'
            'Detail teknis: penyebab tidak diketahui '
            '(kode: kesalahan_tidak_dikenal).',
      );
    }
  }

  Future<void> disconnect() async {
    if (state.isBusy) return;
    try {
      await _repository.disconnect();
    } catch (_) {
      // Treat as disconnected locally either way.
    }
    state = state.copyWith(
      status: PrinterConnectionStatus.disconnected,
      message: 'Koneksi printer diputuskan.',
    );
  }

  /// Disconnects and forgets the saved printer so another one can be chosen.
  Future<void> changePrinter() async {
    if (state.isBusy) return;
    try {
      await _repository.disconnect();
    } catch (_) {
      // Ignore; selection is cleared below regardless.
    }
    try {
      await _store.clearSelectedPrinter();
    } catch (_) {
      // Ignore; state below still reflects the user's intent.
    }
    state = state.copyWith(
      status: PrinterConnectionStatus.disconnected,
      clearSelectedDevice: true,
      message: 'Pilih printer lain dari daftar perangkat ter-pairing.',
    );
    await refreshDevices();
  }

  /// Loads saved selection/status once, for pages that only need to show
  /// printer status (e.g. the invoice print page).
  Future<void> ensureLoaded() async {
    if (state.hasLoaded || state.isBusy) return;
    await load();
  }

  /// Sends already-built ESC/POS [bytes] to the connected printer.
  /// Returns true only when the transport accepted the bytes. Never
  /// retries automatically, so a receipt is never printed twice silently.
  Future<bool> printBytes(List<int> bytes, {required String label}) async {
    final device = state.selectedDevice;
    if (device == null || state.isPrinting) return false;
    if (!state.isConnected) {
      await connectSelected();
      if (!state.isConnected) return false;
    }
    state = state.copyWith(isPrinting: true, clearMessage: true);
    try {
      final sent = await _repository.writeBytes(bytes);
      state = state.copyWith(
        isPrinting: false,
        status: sent
            ? PrinterConnectionStatus.connected
            : PrinterConnectionStatus.disconnected,
        message: sent
            ? '$label terkirim ke ${device.displayName}. '
                  'Periksa hasil cetak fisiknya.'
            : '$label gagal dicetak. Periksa kertas dan koneksi '
                  'printer, hubungkan ulang, lalu coba lagi.',
      );
      return sent;
    } catch (_) {
      state = state.copyWith(
        isPrinting: false,
        status: PrinterConnectionStatus.disconnected,
        message:
            '$label gagal dicetak. Periksa kertas dan koneksi '
            'printer, hubungkan ulang, lalu coba lagi.',
      );
      return false;
    }
  }

  /// Prints the 80 mm test receipt. Never retries automatically.
  Future<void> testPrint({DateTime? printedAt}) async {
    final device = state.selectedDevice;
    if (device == null || !state.isConnected || state.isPrinting) return;
    state = state.copyWith(isPrinting: true, clearMessage: true);
    try {
      final bytes = await buildTestReceiptBytes(
        printerName: device.displayName,
        printedAt: printedAt ?? DateTime.now(),
      );
      final sent = await _repository.writeBytes(bytes);
      if (sent) {
        state = state.copyWith(
          isPrinting: false,
          message:
              'Struk uji terkirim ke ${device.displayName}. Periksa hasil '
              'cetaknya: teks harus terbaca jelas dan tidak terpotong '
              'di tepi.',
        );
      } else {
        state = state.copyWith(
          isPrinting: false,
          status: PrinterConnectionStatus.disconnected,
          message:
              'Struk uji gagal dicetak. Periksa kertas dan koneksi '
              'printer, hubungkan ulang, lalu coba lagi.',
        );
      }
    } catch (_) {
      state = state.copyWith(
        isPrinting: false,
        status: PrinterConnectionStatus.disconnected,
        message:
            'Struk uji gagal dicetak. Periksa kertas dan koneksi '
            'printer, hubungkan ulang, lalu coba lagi.',
      );
    }
  }
}

final printerControllerProvider =
    NotifierProvider<PrinterController, PrinterSettingsState>(
      PrinterController.new,
    );
