import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../../../features/printer/domain/printer_connection_state.dart';
import '../../../features/printer/domain/printer_device.dart';
import 'platform_printer_delegate.dart';

PlatformPrinterDelegate createDelegate() => _IoPrinterDelegate();

/// Android Bluetooth Classic (SPP) transport.
///
/// Socket work lives in native Kotlin (`PrinterBluetooth.kt`) behind the
/// `kelvin_toys/printer_bluetooth` channel: it cancels discovery, tries a
/// secure RFCOMM socket first, then falls back to insecure RFCOMM with a
/// bounded retry, verifies the socket is really connected, and reports a
/// diagnostic code when connecting fails. The previous implementation used
/// the `print_bluetooth_thermal` plugin, which tried secure RFCOMM once,
/// swallowed the exception into a boolean, and could refuse every later
/// connect when a stale stream was left behind.
///
/// Permission requests and opening the app settings screen go through a
/// small native channel in `MainActivity` (the same pattern already used
/// for the local draft database).
class _IoPrinterDelegate implements PlatformPrinterDelegate {
  static const MethodChannel _permissionChannel = MethodChannel(
    'kelvin_toys/printer_permission',
  );
  static const MethodChannel _bluetoothChannel = MethodChannel(
    'kelvin_toys/printer_bluetooth',
  );

  @override
  bool get isSupported => Platform.isAndroid;

  @override
  Future<bool> hasBluetoothPermission() async {
    if (!isSupported) return false;
    try {
      final granted = await _permissionChannel.invokeMethod<bool>(
        'hasBluetoothConnectPermission',
      );
      return granted ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<PrinterPermissionResult> requestBluetoothPermission() async {
    if (!isSupported) return PrinterPermissionResult.unsupported;
    try {
      final result = await _permissionChannel.invokeMethod<String>(
        'requestBluetoothConnectPermission',
      );
      return switch (result) {
        'granted' => PrinterPermissionResult.granted,
        'permanentlyDenied' => PrinterPermissionResult.permanentlyDenied,
        _ => PrinterPermissionResult.denied,
      };
    } on PlatformException {
      return PrinterPermissionResult.denied;
    } on MissingPluginException {
      return PrinterPermissionResult.denied;
    }
  }

  @override
  Future<void> openAppSettings() async {
    if (!isSupported) return;
    try {
      await _permissionChannel.invokeMethod<void>('openAppSettings');
    } on PlatformException {
      // Nothing else we can do; the page keeps showing the explanation.
    } on MissingPluginException {
      // Same as above.
    }
  }

  @override
  Future<bool> isBluetoothEnabled() async {
    if (!isSupported) return false;
    try {
      return await _bluetoothChannel.invokeMethod<bool>('bluetoothEnabled') ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<PrinterDevice>> pairedDevices() async {
    if (!isSupported) return const <PrinterDevice>[];
    final devices = await _bluetoothChannel.invokeListMethod<Object?>(
      'pairedDevices',
    );
    if (devices == null) return const <PrinterDevice>[];
    return devices
        .whereType<Map<Object?, Object?>>()
        .map(
          (device) => PrinterDevice(
            name: device['name'] as String? ?? 'Perangkat Bluetooth',
            macAddress: device['address'] as String? ?? '',
          ),
        )
        .where((device) => device.macAddress.isNotEmpty)
        .toList(growable: false);
  }

  @override
  Future<PrinterConnectResult> connect(String macAddress) async {
    if (!isSupported) {
      return const PrinterConnectResult(
        connected: false,
        failureCode: 'tidak_didukung',
      );
    }
    try {
      final result = await _bluetoothChannel.invokeMapMethod<String, Object?>(
        'connect',
        <String, Object?>{'address': macAddress},
      );
      if (result == null) {
        return const PrinterConnectResult(
          connected: false,
          failureCode: 'kesalahan_tidak_dikenal',
        );
      }
      return PrinterConnectResult(
        connected: result['connected'] == true,
        failureCode: result['code'] as String?,
        attempts: result['attempts'] as int? ?? 0,
        method: result['method'] as String?,
        bonded: result['bonded'] as bool? ?? true,
      );
    } on PlatformException {
      return const PrinterConnectResult(
        connected: false,
        failureCode: 'kesalahan_tidak_dikenal',
      );
    } on MissingPluginException {
      return const PrinterConnectResult(
        connected: false,
        failureCode: 'kesalahan_tidak_dikenal',
      );
    }
  }

  @override
  Future<bool> disconnect() async {
    if (!isSupported) return false;
    try {
      return await _bluetoothChannel.invokeMethod<bool>('disconnect') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> get isConnected async {
    if (!isSupported) return false;
    try {
      return await _bluetoothChannel.invokeMethod<bool>('isConnected') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> writeBytes(List<int> bytes) async {
    if (!isSupported) return false;
    try {
      return await _bluetoothChannel.invokeMethod<bool>(
            'writeBytes',
            <String, Object?>{'bytes': Uint8List.fromList(bytes)},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
