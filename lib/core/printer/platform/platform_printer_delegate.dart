import '../../../features/printer/domain/printer_connection_state.dart';
import '../../../features/printer/domain/printer_device.dart';
import 'platform_printer_delegate_stub.dart'
    if (dart.library.js_interop) 'platform_printer_delegate_web.dart'
    if (dart.library.io) 'platform_printer_delegate_io.dart'
    as platform_impl;

/// Platform-specific Bluetooth thermal printer transport.
///
/// Android talks to a paired Bluetooth Classic (SPP) printer. Web and other
/// platforms report [isSupported] as false so the UI can explain that direct
/// printing is Android-only and the OS print dialog remains the fallback.
abstract interface class PlatformPrinterDelegate {
  bool get isSupported;

  Future<bool?> hasBluetoothPermission();

  Future<PrinterPermissionResult> requestBluetoothPermission();

  Future<void> openAppSettings();

  Future<PrinterBluetoothStatus> bluetoothStatus();

  /// Devices already paired in Android Bluetooth settings. No discovery.
  Future<List<PrinterDevice>> pairedDevices();

  Future<PrinterConnectResult> connect(String macAddress);

  Future<bool> disconnect();

  Future<bool> get isConnected;

  /// MAC address of the printer the native socket is currently bound
  /// to, or null when no socket is connected. This is the source of
  /// truth after a hot restart, when Dart state resets but the
  /// native socket stays connected.
  Future<String?> get connectedAddress;

  Future<bool> writeBytes(List<int> bytes);
}

PlatformPrinterDelegate createPlatformPrinterDelegate() =>
    platform_impl.createDelegate();
