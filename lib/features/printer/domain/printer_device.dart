/// A Bluetooth printer that is already paired at the Android OS level.
///
/// Pairing itself is intentionally handled from Android Bluetooth settings;
/// the app only lists paired devices and connects to the selected one.
class PrinterDevice {
  const PrinterDevice({required this.name, required this.macAddress});

  final String name;
  final String macAddress;

  String get displayName => name.trim().isEmpty ? 'Printer Bluetooth' : name;

  /// True for a Chrome Web Serial grant, whose [macAddress] is a
  /// synthetic port id (Web Serial never exposes the real MAC or the
  /// Bluetooth device name), so the UI must not show it as an address.
  bool get isWebSerialPort => macAddress.startsWith('web-serial:');

  @override
  bool operator ==(Object other) =>
      other is PrinterDevice &&
      other.name == name &&
      other.macAddress == macAddress;

  @override
  int get hashCode => Object.hash(name, macAddress);

  @override
  String toString() => 'PrinterDevice($displayName, $macAddress)';
}
