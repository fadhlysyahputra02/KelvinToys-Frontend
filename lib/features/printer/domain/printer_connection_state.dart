/// High-level connection status shown on the printer settings page.
enum PrinterConnectionStatus {
  /// Direct printing is not available on this platform (for example Web).
  unsupported,

  /// Bluetooth permission has not been granted yet.
  permissionDenied,

  /// Bluetooth radio is turned off.
  bluetoothOff,

  /// No printer is connected. A saved selection may still exist.
  disconnected,

  /// A connection attempt is in progress.
  connecting,

  /// Connected and ready to print.
  connected,

  /// The last connection or print attempt failed.
  failed,
}

/// Result of asking Android for the Bluetooth connect permission.
enum PrinterPermissionResult {
  granted,
  denied,

  /// Android will no longer show the permission dialog; the user has to
  /// enable the permission from the app settings screen.
  permanentlyDenied,
  unsupported,
}
