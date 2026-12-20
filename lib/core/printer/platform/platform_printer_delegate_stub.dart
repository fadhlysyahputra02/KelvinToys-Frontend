import '../../../features/printer/domain/printer_connection_state.dart';
import '../../../features/printer/domain/printer_device.dart';
import 'platform_printer_delegate.dart';

PlatformPrinterDelegate createDelegate() => const _UnsupportedPrinterDelegate();

class _UnsupportedPrinterDelegate implements PlatformPrinterDelegate {
  const _UnsupportedPrinterDelegate();

  @override
  bool get isSupported => false;

  @override
  Future<bool?> hasBluetoothPermission() async => false;

  @override
  Future<PrinterPermissionResult> requestBluetoothPermission() async =>
      PrinterPermissionResult.unsupported;

  @override
  Future<void> openAppSettings() async {}

  @override
  Future<PrinterBluetoothStatus> bluetoothStatus() async =>
      const PrinterBluetoothStatus(
        radio: BluetoothRadioStatus.unavailable,
        detailCode: 'bluetooth_tidak_tersedia',
      );

  @override
  Future<List<PrinterDevice>> pairedDevices() async => const <PrinterDevice>[];

  @override
  bool get usesDeviceChooser => false;

  @override
  Future<PrinterDevice?> requestDevice() async => null;

  @override
  Future<PrinterConnectResult> connect(String macAddress) async =>
      const PrinterConnectResult(
        connected: false,
        failureCode: 'tidak_didukung',
      );

  @override
  Future<void> forgetDevice(String macAddress) async {}

  @override
  Future<bool> disconnect() async => false;

  @override
  Future<bool> get isConnected async => false;

  @override
  Future<String?> get connectedAddress async => null;

  @override
  Future<bool> writeBytes(List<int> bytes) async => false;
}
