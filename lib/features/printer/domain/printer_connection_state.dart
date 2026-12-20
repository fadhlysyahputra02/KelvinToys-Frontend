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

/// Outcome of one connect request, including a short diagnostic code when
/// connecting failed so the UI can explain why instead of guessing.
class PrinterConnectResult {
  const PrinterConnectResult({
    required this.connected,
    this.failureCode,
    this.attempts = 0,
    this.method,
    this.bonded = true,
  });

  const PrinterConnectResult.success({this.attempts = 1, this.method})
    : connected = true,
      failureCode = null,
      bonded = true;

  final bool connected;

  /// Short machine-readable reason, for example `socket_ditolak`, `timeout`,
  /// or `layanan_spp_tidak_ditemukan`. Null when [connected].
  final String? failureCode;

  /// How many socket attempts were made (secure, then insecure fallbacks).
  final int attempts;

  /// Which socket type was used last: `aman` (secure) or `insecure`.
  final String? method;

  /// Whether Android still considers the printer paired (bonded).
  final bool bonded;

  /// Indonesian explanation of [failureCode] for the settings page.
  String get failureDescription => switch (failureCode) {
    'socket_ditolak' => 'socket Bluetooth ditolak printer',
    'koneksi_ditutup_printer' => 'koneksi ditutup oleh printer',
    'timeout' => 'printer tidak menjawab (timeout)',
    'layanan_spp_tidak_ditemukan' =>
      'layanan cetak Bluetooth (SPP) tidak ditemukan di printer',
    'izin_ditolak' => 'izin Bluetooth ditolak Android',
    'bluetooth_mati' => 'Bluetooth belum menyala',
    'bluetooth_tidak_tersedia' => 'Bluetooth tidak tersedia di perangkat ini',
    'alamat_tidak_valid' => 'alamat Bluetooth printer tidak valid',
    'socket_tidak_terhubung' => 'socket terbuka tetapi tidak terhubung',
    _ => 'penyebab tidak diketahui',
  };
}
