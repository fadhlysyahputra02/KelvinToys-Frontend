import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/printer_device.dart';

/// Persists the selected printer on this device only.
///
/// The selection is never sent to the backend and is not cleared on logout,
/// because it describes the cashier device, not the signed-in account.
abstract interface class PrinterSettingsStore {
  Future<PrinterDevice?> readSelectedPrinter();

  Future<void> saveSelectedPrinter(PrinterDevice device);

  Future<void> clearSelectedPrinter();
}

class SecurePrinterSettingsStore implements PrinterSettingsStore {
  SecurePrinterSettingsStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _nameKey = 'kelvin_toys_printer_name';
  static const String _macKey = 'kelvin_toys_printer_mac';

  final FlutterSecureStorage _storage;

  @override
  Future<PrinterDevice?> readSelectedPrinter() async {
    final macAddress = await _storage.read(key: _macKey);
    if (macAddress == null || macAddress.trim().isEmpty) return null;
    final name = await _storage.read(key: _nameKey);
    return PrinterDevice(name: name ?? '', macAddress: macAddress);
  }

  @override
  Future<void> saveSelectedPrinter(PrinterDevice device) async {
    await _storage.write(key: _nameKey, value: device.name);
    await _storage.write(key: _macKey, value: device.macAddress);
  }

  @override
  Future<void> clearSelectedPrinter() async {
    await _storage.delete(key: _nameKey);
    await _storage.delete(key: _macKey);
  }
}

final printerSettingsStoreProvider = Provider<PrinterSettingsStore>((ref) {
  return SecurePrinterSettingsStore();
});
