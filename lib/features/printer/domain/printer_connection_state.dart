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

  /// This device has no Bluetooth adapter available to the app.
  bluetoothUnavailable,
}

/// What Android could actually tell us about the Bluetooth radio.
///
/// [unknown] is deliberately separate from [disabled]: a channel error, a
/// null adapter from one lookup path, or any other exception must never be
/// presented to the user as "Bluetooth is off", and must not block a connect
/// attempt whose own diagnostic result is more trustworthy.
enum BluetoothRadioStatus {
  enabled,
  disabled,
  unknown,
  permissionDenied,
  unavailable,
}

/// Radio status plus the raw Android adapter state, so the settings page
/// can show exactly what Android reported (for example `STATE_TURNING_ON`
/// or a null adapter) instead of guessing.
class PrinterBluetoothStatus {
  const PrinterBluetoothStatus({
    required this.radio,
    this.rawState,
    this.adapterSource,
    this.detailCode,
  });

  final BluetoothRadioStatus radio;

  /// Raw `BluetoothAdapter.state` name from Android, when available.
  final String? rawState;

  /// Which lookup produced the adapter: `manager`, `legacy`, or `none`.
  final String? adapterSource;

  /// Short diagnostic code when [radio] is not [BluetoothRadioStatus.enabled].
  final String? detailCode;

  String get technicalDetail =>
      'kode: ${detailCode ?? 'status_tidak_diketahui'}'
      '${rawState == null ? '' : ', state adapter: $rawState'}'
      '${adapterSource == null ? '' : ', sumber adapter: $adapterSource'}';
}

/// A Bluetooth operation failed with a short diagnostic [code], for example
/// `izin_ditolak` or `bluetooth_tidak_tersedia`.
class PrinterBluetoothException implements Exception {
  const PrinterBluetoothException(
    this.code, {
    this.operation,
    this.domErrorName,
    this.domErrorMessage,
  });

  final String code;

  /// Operation that was refused, when known (for example Android
  /// `bonded_devices` or Web Serial `requestPort`), so diagnostics
  /// blame the right step.
  final String? operation;

  /// Raw Chrome DOMException name on Web Serial, for example
  /// `NetworkError`. Null on Android.
  final String? domErrorName;

  /// Raw Chrome DOMException message, sanitised for display.
  final String? domErrorMessage;

  @override
  String toString() => 'PrinterBluetoothException($code)';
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
    this.operation,
    this.domErrorName,
    this.domErrorMessage,
  });

  const PrinterConnectResult.success({this.attempts = 1, this.method})
    : connected = true,
      failureCode = null,
      bonded = true,
      operation = null,
      domErrorName = null,
      domErrorMessage = null;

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

  /// Operation that failed, when known (for example Android
  /// `socket_connect` or Web Serial `open`), shown in the technical
  /// detail.
  final String? operation;

  /// Raw Chrome DOMException name on Web Serial, for example
  /// `NetworkError` when the OS refused to open the RFCOMM port.
  /// Null on Android.
  final String? domErrorName;

  /// Raw Chrome DOMException message, sanitised for display.
  final String? domErrorMessage;

  /// Technical-detail fragment naming the raw browser error, for
  /// example `, error Chrome: NetworkError: Failed to open serial
  /// port`. Empty when there is none (Android).
  String get domErrorDetail {
    final name = domErrorName;
    if (name == null) return '';
    final message = domErrorMessage;
    return ', error Chrome: $name${message == null ? '' : ': $message'}';
  }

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
    'port_sibuk' =>
      'port printer sedang dipakai tab/aplikasi lain di komputer ini',
    'port_gagal_dibuka' =>
      'Chrome gagal membuka koneksi Bluetooth ke printer '
          '(printer mungkin masih terhubung ke HP, pairing di '
          'komputer belum tuntas, atau port dipakai tab/aplikasi lain)',
    'port_terputus' => 'koneksi ke printer terputus',
    'opsi_port_tidak_valid' => 'Chrome menolak opsi pembukaan port printer',
    'operasi_dibatalkan' => 'operasi printer dibatalkan Chrome',
    'port_tidak_ditemukan' =>
      'printer yang pernah diizinkan tidak ditemukan lagi di Chrome',
    'pilihan_dibatalkan' => 'pemilihan printer dibatalkan',
    'serial_tidak_tersedia' =>
      'browser ini tidak mendukung cetak Bluetooth langsung',
    'koneksi_gagal' => 'Chrome gagal membuka koneksi ke printer',
    _ => 'penyebab tidak diketahui',
  };
}
