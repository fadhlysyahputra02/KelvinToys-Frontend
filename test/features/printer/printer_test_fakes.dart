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
    this.bluetoothEnabled = true,
    this.devices = const <PrinterDevice>[testPrinter],
    this.connectResult = const PrinterConnectResult.success(),
    this.writeResult = true,
  });

  bool supported;
  bool permissionGranted;
  PrinterPermissionResult permissionResult;
  bool bluetoothEnabled;
  List<PrinterDevice> devices;
  PrinterConnectResult connectResult;
  bool writeResult;
  bool connected = false;
  int connectCalls = 0;
  int disconnectCalls = 0;
  int openSettingsCalls = 0;
  List<int>? lastWrittenBytes;

  @override
  bool get isSupported => supported;

  @override
  Future<bool> hasBluetoothPermission() async => permissionGranted;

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
  Future<bool> isBluetoothEnabled() async => bluetoothEnabled;

  @override
  Future<List<PrinterDevice>> pairedDevices() async => devices;

  @override
  Future<PrinterConnectResult> connect(PrinterDevice device) async {
    connectCalls++;
    connected = connectResult.connected;
    return connectResult;
  }

  @override
  Future<bool> disconnect() async {
    disconnectCalls++;
    connected = false;
    return true;
  }

  @override
  Future<bool> get isConnected async => connected;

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
