import 'dart:typed_data';

import 'package:kelvin_toys/features/printer/data/pdf_raster_escpos.dart';
import 'package:kelvin_toys/features/printer/data/printer_repository.dart';
import 'package:kelvin_toys/features/printer/data/printer_settings_store.dart';
import 'package:kelvin_toys/features/printer/domain/printer_connection_state.dart';
import 'package:kelvin_toys/features/printer/domain/printer_device.dart';

const testPrinter = PrinterDevice(
  name: 'POS80-01',
  macAddress: 'AA:BB:CC:DD:EE:FF',
);

class FakePrinterRepository implements PrinterRepository {
  FakePrinterRepository({
    this.supported = true,
    this.permissionGranted = true,
    this.permissionResult = PrinterPermissionResult.granted,
    this.radioStatus = BluetoothRadioStatus.enabled,
    this.pairedErrorCode,
    this.devices = const <PrinterDevice>[testPrinter],
    this.connectResult = const PrinterConnectResult.success(),
    this.writeResult = true,
    this.usesChooser = false,
    this.requestDeviceResult,
    this.requestDeviceErrorCode,
  });

  bool supported;
  bool permissionGranted;
  PrinterPermissionResult permissionResult;
  BluetoothRadioStatus radioStatus;
  String? pairedErrorCode;
  List<PrinterDevice> devices;
  PrinterConnectResult connectResult;
  bool writeResult;

  /// Simulates Chrome Web Serial: chooser-granted printer.
  bool usesChooser;
  PrinterDevice? requestDeviceResult;
  String? requestDeviceErrorCode;
  int requestDeviceCalls = 0;
  bool connected = false;
  String? connectedAddressValue;
  int connectCalls = 0;
  int disconnectCalls = 0;
  int forgetCalls = 0;
  String? lastForgottenAddress;

  /// Call order log, e.g. to prove Ganti Printer forgets a stale
  /// grant before opening Chrome's chooser.
  final List<String> callLog = <String>[];
  int openSettingsCalls = 0;
  List<int>? lastWrittenBytes;

  @override
  bool get isSupported => supported;

  @override
  Future<bool?> hasBluetoothPermission() async => permissionGranted;

  @override
  Future<PrinterPermissionResult> requestBluetoothPermission() async {
    if (permissionResult == PrinterPermissionResult.granted) {
      permissionGranted = true;
    }
    return permissionResult;
  }

  @override
  Future<void> openAppSettings() async {
    openSettingsCalls++;
  }

  @override
  Future<PrinterBluetoothStatus> bluetoothStatus() async =>
      PrinterBluetoothStatus(
        radio: radioStatus,
        rawState: radioStatus == BluetoothRadioStatus.unknown
            ? 'STATE_TURNING_ON'
            : null,
        adapterSource: 'manager',
        detailCode: switch (radioStatus) {
          BluetoothRadioStatus.unknown => 'status_tidak_diketahui',
          BluetoothRadioStatus.permissionDenied => 'izin_ditolak',
          BluetoothRadioStatus.unavailable => 'bluetooth_tidak_tersedia',
          BluetoothRadioStatus.disabled => 'bluetooth_mati',
          BluetoothRadioStatus.enabled => null,
        },
      );

  @override
  Future<List<PrinterDevice>> pairedDevices() async {
    final code = pairedErrorCode;
    if (code != null) throw PrinterBluetoothException(code);
    return devices;
  }

  @override
  bool get usesDeviceChooser => usesChooser;

  @override
  Future<PrinterDevice?> requestDevice() async {
    requestDeviceCalls++;
    callLog.add('requestDevice');
    final code = requestDeviceErrorCode;
    if (code != null) throw PrinterBluetoothException(code);
    return requestDeviceResult;
  }

  @override
  Future<PrinterConnectResult> connect(PrinterDevice device) async {
    connectCalls++;
    connected = connectResult.connected;
    connectedAddressValue = connected ? device.macAddress : null;
    return connectResult;
  }

  @override
  Future<void> forgetDevice(PrinterDevice device) async {
    forgetCalls++;
    lastForgottenAddress = device.macAddress;
    callLog.add('forgetDevice');
    devices = devices
        .where((known) => known.macAddress != device.macAddress)
        .toList();
  }

  @override
  Future<bool> disconnect() async {
    disconnectCalls++;
    connected = false;
    connectedAddressValue = null;
    return true;
  }

  @override
  Future<bool> get isConnected async => connected;

  @override
  Future<String?> get connectedAddress async {
    if (!connected) return null;
    return connectedAddressValue ??
        (devices.isNotEmpty ? devices.first.macAddress : null);
  }

  @override
  Future<bool> writeBytes(List<int> bytes) async {
    lastWrittenBytes = bytes;
    if (!writeResult) connected = false;
    return writeResult;
  }
}

class FakePrinterSettingsStore implements PrinterSettingsStore {
  FakePrinterSettingsStore({this.saved});

  PrinterDevice? saved;

  @override
  Future<PrinterDevice?> readSelectedPrinter() async => saved;

  @override
  Future<void> saveSelectedPrinter(PrinterDevice device) async {
    saved = device;
  }

  @override
  Future<void> clearSelectedPrinter() async {
    saved = null;
  }
}

/// Fake PDF rasterizer: records the exact PDF bytes it was asked to
/// render (so tests can prove print uses the preview document) and
/// returns one small page with a black block, or throws when
/// [fail] is set.
class FakePdfPageRasterizer implements PdfPageRasterizer {
  FakePdfPageRasterizer({this.fail = false, this.pageCount = 1});

  bool fail;
  int pageCount;
  Uint8List? lastPdfBytes;
  double? lastDpi;
  int calls = 0;

  @override
  Future<List<PdfRasterPage>> rasterize(
    Uint8List pdfBytes, {
    required double dpi,
  }) async {
    calls++;
    lastPdfBytes = pdfBytes;
    lastDpi = dpi;
    if (fail) throw StateError('rasterizer unavailable');
    const width = 120;
    const height = 80;
    final pixels = Uint8List(width * height * 4);
    for (var i = 0; i < width * height; i++) {
      final x = i % width;
      final y = i ~/ width;
      final black = x >= 10 && x < 110 && y >= 10 && y < 30;
      final v = black ? 0 : 255;
      pixels[i * 4] = v;
      pixels[i * 4 + 1] = v;
      pixels[i * 4 + 2] = v;
      pixels[i * 4 + 3] = 255;
    }
    return List<PdfRasterPage>.generate(
      pageCount,
      (_) => PdfRasterPage(width: width, height: height, pixels: pixels),
    );
  }
}
