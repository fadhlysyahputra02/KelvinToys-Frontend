import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/escpos_test_receipt.dart';
import '../data/printer_repository.dart';
import '../data/printer_settings_store.dart';
import '../domain/printer_connection_state.dart';
import '../domain/printer_device.dart';
import '../domain/web_serial_diagnostics.dart';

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

  /// True on Chrome Web Serial: the printer is granted through
  /// Chrome's chooser instead of picked from an OS-paired list.
  bool get usesDeviceChooser => _repository.usesDeviceChooser;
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
                'tarik halaman ke bawah untuk memuat ulang.',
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
      // The native socket is the source of truth: it can be connected
      // even when no selection was saved (saving failed silently) or
      // Dart state was reset by a hot restart. Reconcile from the
      // connected MAC address, not only from the saved selection.
      final connectedAddress = await _readConnectedAddress();
      var selectedDevice = savedDevice;
      var connected = false;
      if (connectedAddress != null) {
        connected = true;
        selectedDevice =
            _deviceForAddress(
              connectedAddress,
              savedDevice: savedDevice,
              pairedDevices: devices,
            ) ??
            PrinterDevice(name: '', macAddress: connectedAddress);
        if (selectedDevice != savedDevice) {
          await _saveSelectionBestEffort(selectedDevice);
        }
      }
      if (!connected && _repository.usesDeviceChooser) {
        // Chrome grants survive reloads: a granted port is the saved
        // printer even before it is opened, so Cetak can reopen it
        // without the chooser. A saved id Chrome no longer grants is
        // dropped instead of failing every connect.
        selectedDevice =
            devices
                .where((device) => device.macAddress == savedDevice?.macAddress)
                .firstOrNull ??
            (devices.isNotEmpty ? devices.first : null);
      }
      state = state.copyWith(
        status: connected
            ? PrinterConnectionStatus.connected
            : PrinterConnectionStatus.disconnected,
        pairedDevices: devices,
        selectedDevice: selectedDevice,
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

  /// Chrome Web Serial flow: open Chrome's chooser (must stay inside
  /// the tap that called this, so no awaits before it), then connect
  /// to the granted printer. Cancelling the chooser is not an error.
  Future<void> requestAndConnect() async {
    if (!_repository.usesDeviceChooser || state.isBusy) return;
    final PrinterDevice? device;
    try {
      device = await _repository.requestDevice();
    } on PrinterBluetoothException catch (e) {
      state = state.copyWith(
        status: PrinterConnectionStatus.failed,
        message:
            'Pemilihan printer di Chrome gagal. Pastikan printer sudah '
            'ter-pairing di Bluetooth komputer ini dan menyala, lalu '
            'coba lagi. Cetak via PDF tetap bisa dipakai.\n'
            'Detail teknis: '
            '${PrinterConnectResult(connected: false, failureCode: e.code).failureDescription} '
            '(kode: ${e.code}'
            '${e.operation == null ? '' : ', operasi: ${e.operation}'}'
            '${PrinterConnectResult(connected: false, domErrorName: e.domErrorName, domErrorMessage: e.domErrorMessage).domErrorDetail}).',
      );
      return;
    } catch (_) {
      state = state.copyWith(
        status: PrinterConnectionStatus.failed,
        message:
            'Pemilihan printer di Chrome gagal. Coba lagi, atau cetak '
            'via PDF.\n'
            'Detail teknis: penyebab tidak diketahui '
            '(kode: kesalahan_tidak_dikenal).',
      );
      return;
    }
    if (device == null) {
      state = state.copyWith(
        status: state.isConnected
            ? PrinterConnectionStatus.connected
            : PrinterConnectionStatus.disconnected,
        message:
            'Pemilihan printer dibatalkan. Bila printer belum muncul '
            'di daftar Chrome, pairing dulu printer di Pengaturan '
            'Bluetooth komputer ini, lalu tekan Hubungkan lagi.\n'
            'Detail teknis: pemilihan printer dibatalkan '
            '(kode: pilihan_dibatalkan).',
      );
      return;
    }
    await selectAndConnect(device);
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
        // Save again on success: the pre-connect save in
        // selectAndConnect may have failed silently, which used to
        // leave a connected printer with no saved selection.
        await _saveSelectionBestEffort(device);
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
          message: _connectFailureMessage(device, result),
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

  /// Failure message with the outside-the-page checklist on Chrome
  /// (printer still on the phone, macOS pairing, other tab/app) and
  /// the raw Chrome error in the technical detail, so a screenshot
  /// of this banner is enough to diagnose the next step.
  String _connectFailureMessage(
    PrinterDevice device,
    PrinterConnectResult result,
  ) {
    final guidance = _repository.usesDeviceChooser
        ? webSerialFailureGuidance(result.failureCode)
        : null;
    return 'Gagal terhubung ke ${device.displayName}. Pastikan printer '
        'menyala, berada dalam jangkauan, dan dalam mode struk'
        '${_repository.usesDeviceChooser ? ', sudah ter-pairing di Bluetooth komputer ini, dan tidak sedang terhubung ke HP/tab/aplikasi lain' : ''}, '
        'lalu coba lagi.'
        '${guidance == null ? '' : '\n$guidance'}\n'
        'Detail teknis: ${result.failureDescription} '
        '(kode: ${result.failureCode ?? 'tidak_diketahui'}, '
        '${result.attempts} percobaan'
        '${result.operation == null ? '' : ', operasi: ${result.operation}'}'
        '${result.domErrorDetail}'
        '${result.bonded ? '' : ', printer tidak ter-pairing di Android'}'
        ').';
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

  /// Chooses another printer.
  ///
  /// On Chrome the chooser normally opens FIRST, inside the tap:
  /// awaiting disconnect/store work before `requestPort()` can let
  /// the user gesture expire, and Chrome then refuses with
  /// `SecurityError`. Cancelling then keeps the current printer
  /// untouched, and a different pick forgets the old grant
  /// (`port.forget()`).
  ///
  /// The exception is a selected printer that is not connected
  /// (the stale-grant case): its grant is forgotten BEFORE the
  /// chooser, because picking the same printer again would
  /// otherwise hand back the very grant that keeps failing to open.
  /// Forgetting is a fast local call, well inside Chrome's gesture
  /// window; cancelling after that leaves no selection, which the
  /// message explains.
  ///
  /// On Android this disconnects and clears the saved selection so
  /// another paired device can be chosen.
  Future<void> changePrinter() async {
    if (state.isBusy) return;
    if (_repository.usesDeviceChooser) {
      final previous = state.selectedDevice;
      final forgetFirst = previous != null && !state.isConnected;
      if (forgetFirst) {
        try {
          await _repository.disconnect();
        } catch (_) {
          // Ignore; forgetting below still revokes the grant.
        }
        try {
          await _repository.forgetDevice(previous);
        } catch (_) {
          // Ignore; the chooser below still asks for a fresh grant.
        }
        try {
          await _store.clearSelectedPrinter();
        } catch (_) {
          // Ignore; state is corrected by the pick/cancel below.
        }
      }
      final PrinterDevice? device;
      try {
        device = await _repository.requestDevice();
      } on PrinterBluetoothException catch (e) {
        state = state.copyWith(
          status: PrinterConnectionStatus.failed,
          message:
              'Pemilihan printer di Chrome gagal. Pastikan printer '
              'sudah ter-pairing di Bluetooth komputer ini dan '
              'menyala, lalu coba lagi. Cetak via PDF tetap bisa '
              'dipakai.\n'
              'Detail teknis: '
              '${PrinterConnectResult(connected: false, failureCode: e.code).failureDescription} '
              '(kode: ${e.code}'
              '${e.operation == null ? '' : ', operasi: ${e.operation}'}'
              '${PrinterConnectResult(connected: false, domErrorName: e.domErrorName, domErrorMessage: e.domErrorMessage).domErrorDetail}).',
        );
        return;
      } catch (_) {
        state = state.copyWith(
          status: PrinterConnectionStatus.failed,
          message:
              'Pemilihan printer di Chrome gagal. Coba lagi, atau '
              'cetak via PDF.\n'
              'Detail teknis: penyebab tidak diketahui '
              '(kode: kesalahan_tidak_dikenal).',
        );
        return;
      }
      if (device == null) {
        state = forgetFirst
            ? state.copyWith(
                status: PrinterConnectionStatus.disconnected,
                clearSelectedDevice: true,
                message:
                    'Pemilihan printer dibatalkan dan izin printer '
                    'sebelumnya sudah dilupakan Chrome. Tekan '
                    'Hubungkan Printer Bluetooth untuk memilih '
                    'printer lagi.\n'
                    'Detail teknis: pemilihan printer dibatalkan '
                    '(kode: pilihan_dibatalkan).',
              )
            : state.copyWith(
                message:
                    'Pemilihan printer dibatalkan; printer '
                    'sebelumnya tetap dipilih.\n'
                    'Detail teknis: pemilihan printer dibatalkan '
                    '(kode: pilihan_dibatalkan).',
              );
        return;
      }
      if (!forgetFirst &&
          previous != null &&
          previous.macAddress != device.macAddress) {
        try {
          await _repository.disconnect();
        } catch (_) {
          // Ignore; forgetting below still revokes the old grant.
        }
        try {
          await _repository.forgetDevice(previous);
        } catch (_) {
          // Ignore; the new selection below is what matters.
        }
      }
      await selectAndConnect(device);
      return;
    }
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

  /// Loads the saved selection if needed, then always re-syncs with the
  /// native socket. Pages that show printer status (invoice, return
  /// receipt) call this on entry: [PrinterSettingsState.hasLoaded] alone
  /// must never stop the sync, because the socket can connect (or drop)
  /// while this state is stale, e.g. after a hot restart.
  Future<void> ensureLoaded() async {
    if (state.isBusy) return;
    if (!state.hasLoaded) {
      await load();
    }
    await refreshConnectionStatus();
  }

  /// Aligns state with the native Bluetooth socket.
  ///
  /// If the socket is connected, the selected device is restored from
  /// its MAC address (matched against the saved/paired devices so the
  /// printer name survives) and the selection is saved best-effort. If
  /// the socket is gone but state still claims connected, the status
  /// drops to disconnected. Skipped while busy so it never races a
  /// connect/print already in flight.
  Future<void> refreshConnectionStatus() async {
    if (!_repository.isSupported || state.isBusy) return;
    final connectedAddress = await _readConnectedAddress();
    if (state.isBusy) return;
    if (connectedAddress == null) {
      if (state.isConnected) {
        state = state.copyWith(status: PrinterConnectionStatus.disconnected);
      }
      return;
    }
    var pairedDevices = state.pairedDevices;
    var device = _deviceForAddress(
      connectedAddress,
      savedDevice: state.selectedDevice,
      pairedDevices: pairedDevices,
    );
    if (device == null) {
      // No name known yet (fresh state after hot restart): look the MAC
      // up in the paired list, best-effort.
      try {
        pairedDevices = await _repository.pairedDevices();
        device = _deviceForAddress(
          connectedAddress,
          savedDevice: state.selectedDevice,
          pairedDevices: pairedDevices,
        );
      } catch (_) {
        // Keep the MAC-only device below; printing still works.
      }
    }
    device ??= PrinterDevice(name: '', macAddress: connectedAddress);
    await _saveSelectionBestEffort(device);
    if (state.isBusy) return;
    state = state.copyWith(
      status: PrinterConnectionStatus.connected,
      pairedDevices: pairedDevices,
      selectedDevice: device,
      hasLoaded: true,
      clearMessage: true,
    );
  }

  Future<String?> _readConnectedAddress() async {
    try {
      final address = await _repository.connectedAddress;
      return (address == null || address.trim().isEmpty) ? null : address;
    } catch (_) {
      return null;
    }
  }

  PrinterDevice? _deviceForAddress(
    String macAddress, {
    required PrinterDevice? savedDevice,
    required List<PrinterDevice> pairedDevices,
  }) {
    bool matches(PrinterDevice? device) =>
        device != null &&
        device.macAddress.toUpperCase() == macAddress.toUpperCase();
    if (matches(savedDevice)) return savedDevice;
    for (final device in pairedDevices) {
      if (matches(device)) return device;
    }
    return null;
  }

  Future<void> _saveSelectionBestEffort(PrinterDevice device) async {
    try {
      await _store.saveSelectedPrinter(device);
    } catch (_) {
      // The live socket state above still lets printing proceed; the
      // selection is re-saved on the next successful connect/refresh.
    }
  }

  /// Sends already-built ESC/POS [bytes] to the connected printer.
  /// Returns true only when the transport accepted the bytes. Never
  /// retries automatically, so a receipt is never printed twice silently.
  Future<bool> printBytes(List<int> bytes, {required String label}) async {
    if (state.isPrinting) return false;
    if (state.selectedDevice == null) {
      // The native socket may be connected even though Dart state has
      // no selection (hot restart, failed save). Recover it first.
      await refreshConnectionStatus();
    }
    final device = state.selectedDevice;
    if (device == null) {
      state = state.copyWith(
        message:
            'Printer belum dipilih atau belum terhubung. Pilih dan '
            'hubungkan printer di Pengaturan Printer, lalu coba lagi.\n'
            'Detail teknis: tidak ada printer terpilih/terhubung '
            '(kode: printer_belum_dipilih).',
      );
      return false;
    }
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
                  'printer, hubungkan ulang, lalu coba lagi.\n'
                  'Detail teknis: printer menolak data cetak '
                  '(kode: tulis_gagal).',
      );
      return sent;
    } catch (_) {
      state = state.copyWith(
        isPrinting: false,
        status: PrinterConnectionStatus.disconnected,
        message:
            '$label gagal dicetak. Periksa kertas dan koneksi '
            'printer, hubungkan ulang, lalu coba lagi.\n'
            'Detail teknis: penyebab tidak diketahui '
            '(kode: kesalahan_tidak_dikenal).',
      );
      return false;
    }
  }

  /// Prints the 80 mm test receipt. Never retries the bytes
  /// automatically. A selected-but-disconnected printer is reopened
  /// first (same as Cetak on invoice/return pages), so Test Print
  /// also works as the reconnect-and-verify step after fixing the
  /// cause of a failed connect, instead of staying disabled.
  Future<void> testPrint({DateTime? printedAt}) async {
    if (state.isPrinting || state.isConnecting) return;
    if (state.selectedDevice == null) {
      await refreshConnectionStatus();
    }
    if (state.selectedDevice == null) return;
    if (!state.isConnected) {
      await connectSelected();
      if (!state.isConnected) return;
    }
    final device = state.selectedDevice;
    if (device == null || state.isPrinting) return;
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
