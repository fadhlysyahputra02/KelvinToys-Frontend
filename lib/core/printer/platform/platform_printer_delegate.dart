import '../../../features/printer/domain/printer_connection_state.dart';
import '../../../features/printer/domain/printer_device.dart';
import 'platform_printer_delegate_stub.dart'
    if (dart.library.js_interop) 'platform_printer_delegate_web.dart'
    if (dart.library.io) 'platform_printer_delegate_io.dart'
    as platform_impl;

/// Platform-specific Bluetooth thermal printer transport.
///
/// Android talks to a paired Bluetooth Classic (SPP) printer natively.
/// Chrome desktop talks to the same SPP service through the Web Serial
/// API (RFCOMM over a port the user grants in Chrome's chooser). Other
/// browsers/platforms report [isSupported] as false so the UI can explain
/// that direct printing needs Android or Chrome, with PDF as fallback.
abstract interface class PlatformPrinterDelegate {
  bool get isSupported;

  Future<bool?> hasBluetoothPermission();

  Future<PrinterPermissionResult> requestBluetoothPermission();

  Future<void> openAppSettings();

  Future<PrinterBluetoothStatus> bluetoothStatus();

  /// Devices already paired in Android Bluetooth settings. No discovery.
  Future<List<PrinterDevice>> pairedDevices();

  /// True when the platform picks the printer through a browser chooser
  /// (Chrome Web Serial) instead of listing OS-paired devices (Android).
  bool get usesDeviceChooser;

  /// Opens the browser device chooser and returns the granted printer,
  /// or null when the user cancels. Throws [PrinterBluetoothException]
  /// with a diagnostic code on failure. Chooser platforms only; must be
  /// called from a user gesture.
  Future<PrinterDevice?> requestDevice();

  Future<PrinterConnectResult> connect(String macAddress);

  /// Forgets a previously granted printer so the next chooser pick is
  /// a genuinely fresh grant (Chrome Web Serial `port.forget()`).
  /// No-op on Android, where pairing lives in OS settings.
  Future<void> forgetDevice(String macAddress);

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
