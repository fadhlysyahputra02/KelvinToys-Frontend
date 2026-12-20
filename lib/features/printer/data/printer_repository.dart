import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/printer/platform/platform_printer_delegate.dart';
import '../domain/printer_connection_state.dart';
import '../domain/printer_device.dart';

/// Transport operations for the Bluetooth thermal printer.
///
/// The controller depends on this abstraction so it can be tested with a
/// fake repository, without Bluetooth hardware.
abstract interface class PrinterRepository {
  bool get isSupported;

  Future<bool?> hasBluetoothPermission();

  Future<PrinterPermissionResult> requestBluetoothPermission();

  Future<void> openAppSettings();

  Future<PrinterBluetoothStatus> bluetoothStatus();

  Future<List<PrinterDevice>> pairedDevices();

  Future<PrinterConnectResult> connect(PrinterDevice device);

  Future<bool> disconnect();

  Future<bool> get isConnected;

  /// MAC address the native socket is connected to, or null.
  Future<String?> get connectedAddress;

  Future<bool> writeBytes(List<int> bytes);
}

class PlatformPrinterRepository implements PrinterRepository {
  PlatformPrinterRepository({PlatformPrinterDelegate? delegate})
    : _delegate = delegate ?? createPlatformPrinterDelegate();

  final PlatformPrinterDelegate _delegate;

  @override
  bool get isSupported => _delegate.isSupported;

  @override
  Future<bool?> hasBluetoothPermission() => _delegate.hasBluetoothPermission();

  @override
  Future<PrinterPermissionResult> requestBluetoothPermission() =>
      _delegate.requestBluetoothPermission();

  @override
  Future<void> openAppSettings() => _delegate.openAppSettings();

  @override
  Future<PrinterBluetoothStatus> bluetoothStatus() =>
      _delegate.bluetoothStatus();

  @override
  Future<List<PrinterDevice>> pairedDevices() => _delegate.pairedDevices();

  @override
  Future<PrinterConnectResult> connect(PrinterDevice device) =>
      _delegate.connect(device.macAddress);

  @override
  Future<bool> disconnect() => _delegate.disconnect();

  @override
  Future<bool> get isConnected => _delegate.isConnected;

  @override
  Future<String?> get connectedAddress => _delegate.connectedAddress;

  @override
  Future<bool> writeBytes(List<int> bytes) => _delegate.writeBytes(bytes);
}

final printerRepositoryProvider = Provider<PrinterRepository>((ref) {
  return PlatformPrinterRepository();
});
