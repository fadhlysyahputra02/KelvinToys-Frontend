import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import '../../../features/printer/domain/printer_connection_state.dart';
import '../../../features/printer/domain/printer_device.dart';
import 'platform_printer_delegate.dart';

PlatformPrinterDelegate createDelegate() => _IoPrinterDelegate();

/// Android Bluetooth Classic (SPP) transport via `print_bluetooth_thermal`.
///
/// That package only *checks* the Android 12+ `BLUETOOTH_CONNECT` permission,
/// it does not request it, so permission requests and opening the app
/// settings screen go through a small native channel in `MainActivity`
/// (the same pattern already used for the local draft database).
class _IoPrinterDelegate implements PlatformPrinterDelegate {
  static const MethodChannel _permissionChannel = MethodChannel(
    'kelvin_toys/printer_permission',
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
      return await PrintBluetoothThermal.bluetoothEnabled;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<PrinterDevice>> pairedDevices() async {
    if (!isSupported) return const <PrinterDevice>[];
    final devices = await PrintBluetoothThermal.pairedBluetooths;
    return devices
        .map(
          (device) =>
              PrinterDevice(name: device.name, macAddress: device.macAdress),
        )
        .toList(growable: false);
  }

  @override
  Future<bool> connect(String macAddress) async {
    if (!isSupported) return false;
    return PrintBluetoothThermal.connect(macPrinterAddress: macAddress);
  }

  @override
  Future<bool> disconnect() async {
    if (!isSupported) return false;
    return PrintBluetoothThermal.disconnect;
  }

  @override
  Future<bool> get isConnected async {
    if (!isSupported) return false;
    try {
      return await PrintBluetoothThermal.connectionStatus;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> writeBytes(List<int> bytes) async {
    if (!isSupported) return false;
    return PrintBluetoothThermal.writeBytes(bytes);
  }
}
