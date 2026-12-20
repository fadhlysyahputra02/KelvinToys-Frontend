// Pure-Dart diagnostics and retry policy for the Chrome Web Serial
// (Bluetooth RFCOMM/SPP) transport.
//
// This file deliberately has no `dart:js_interop` dependency so the
// error mapping and retry behaviour can be unit-tested on the VM with
// a fake transport. The web delegate only translates JS objects into
// the plain values consumed here.
//
// Background for the failure this addresses: Chrome's chooser
// (`requestPort`) succeeding only grants permission. The actual
// RFCOMM connection happens in `port.open()`, and when the operating
// system cannot open the port Chrome rejects with a `NetworkError`
// DOMException ("Failed to open serial port"). For a Bluetooth SPP
// printer the usual causes are outside the page: the printer is
// still connected to a phone (SPP allows a single connection), the
// macOS pairing is incomplete, or another tab/app holds the port.
// A single immediate attempt also loses races right after pairing
// or right after disconnecting the phone, so opening is retried a
// bounded number of times with a pause, and the raw DOMException
// name/message is preserved for the technical detail instead of
// being flattened into one vague code.

/// One failed Web Serial operation, as reported by Chrome.
class WebSerialErrorInfo {
  const WebSerialErrorInfo({
    required this.code,
    required this.operation,
    this.domErrorName,
    this.domErrorMessage,
  });

  /// Short machine-readable code shown in the UI, for example
  /// `port_gagal_dibuka`.
  final String code;

  /// Which step failed: `requestPort`, `open`, `write`, or `close`.
  final String operation;

  /// Raw DOMException name from Chrome, for example `NetworkError`.
  final String? domErrorName;

  /// Raw DOMException message from Chrome, sanitised for display.
  final String? domErrorMessage;

  /// Whether another attempt has a realistic chance of succeeding
  /// without the user changing anything first. `NetworkError` on
  /// open and `InvalidStateError` (stale/other-tab open handle) are
  /// worth a bounded retry after a pause and a best-effort close;
  /// permission, not-found, and invalid-option errors are not.
  bool get isRetryable =>
      domErrorName == 'NetworkError' || domErrorName == 'InvalidStateError';
}

/// Maps a Chrome DOMException to a diagnostic [WebSerialErrorInfo].
///
/// [operation] matters: a `NetworkError` while opening means the OS
/// refused the RFCOMM connection (`port_gagal_dibuka`), while the
/// same name while writing means an established link dropped
/// (`port_terputus`). Previously both were reported as
/// `port_terputus`, which hid where the failure actually happened.
WebSerialErrorInfo mapWebSerialError({
  required String operation,
  String? domErrorName,
  String? domErrorMessage,
}) {
  final code = switch (domErrorName) {
    'NetworkError' =>
      operation == 'open' ? 'port_gagal_dibuka' : 'port_terputus',
    // Already open: in another tab/app, or a stale handle here.
    'InvalidStateError' => 'port_sibuk',
    'NotFoundError' => 'port_tidak_ditemukan',
    'SecurityError' => 'izin_ditolak',
    'TypeError' => 'opsi_port_tidak_valid',
    'AbortError' => 'operasi_dibatalkan',
    'NotSupportedError' => 'serial_tidak_tersedia',
    _ => 'koneksi_gagal',
  };
  return WebSerialErrorInfo(
    code: code,
    operation: operation,
    domErrorName: domErrorName,
    domErrorMessage: sanitizeDomErrorMessage(domErrorMessage),
  );
}

/// Keeps a raw browser message safe and short for the technical
/// detail line: single line, collapsed whitespace, truncated.
String? sanitizeDomErrorMessage(String? message, {int maxLength = 140}) {
  if (message == null) return null;
  final cleaned = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (cleaned.isEmpty) return null;
  if (cleaned.length <= maxLength) return cleaned;
  return '${cleaned.substring(0, maxLength - 1)}…';
}

/// Options for one `port.open()` attempt.
///
/// Baud rate is ignored over RFCOMM (there is no UART), but the API
/// requires it. Later attempts vary the options anyway: an explicit
/// 8N1/no-flow-control open rules out a macOS serial-emulation quirk
/// rejecting defaults, and the common POS80 alternate baud rate
/// covers stacks that do forward the value to the device.
class WebSerialOpenOptions {
  const WebSerialOpenOptions({
    required this.baudRate,
    this.explicitFraming = false,
  });

  final int baudRate;

  /// Send dataBits/stopBits/parity/flowControl explicitly instead of
  /// relying on Chrome's defaults.
  final bool explicitFraming;
}

/// Bounded open attempts: immediate, then after short pauses so a
/// just-disconnected phone or a just-finished pairing can settle.
const webSerialOpenAttempts = <WebSerialOpenOptions>[
  WebSerialOpenOptions(baudRate: 9600),
  WebSerialOpenOptions(baudRate: 9600, explicitFraming: true),
  WebSerialOpenOptions(baudRate: 115200, explicitFraming: true),
];

/// Pause before retry number 2, 3, ... (index 0 = before attempt 2).
const webSerialRetryDelays = <Duration>[
  Duration(milliseconds: 700),
  Duration(milliseconds: 1800),
];

/// Outcome of [runWebSerialOpenWithRetry].
class WebSerialOpenOutcome<T> {
  const WebSerialOpenOutcome({required this.attempts, this.value, this.error});

  /// How many open attempts were actually made.
  final int attempts;

  /// Value returned by the successful attempt, when it succeeded.
  final T? value;

  /// Last failure, when every attempt failed.
  final WebSerialErrorInfo? error;

  bool get succeeded => error == null;
}

/// Runs [attempt] until it succeeds, fails non-retryably, or the
/// bounded attempt list is exhausted.
///
/// [attempt] receives the 1-based attempt number and its options,
/// and throws [WebSerialErrorInfo] on failure. [beforeRetry] runs
/// before each retry (the web delegate closes the port there so a
/// half-open handle cannot poison the next attempt), then [delay]
/// pauses. Both are injected so tests can use a fake transport and
/// record pauses without waiting in real time.
Future<WebSerialOpenOutcome<T>> runWebSerialOpenWithRetry<T>({
  required Future<T> Function(int attempt, WebSerialOpenOptions options)
  attempt,
  Future<void> Function()? beforeRetry,
  Future<void> Function(Duration duration)? delay,
  List<WebSerialOpenOptions> attempts = webSerialOpenAttempts,
  List<Duration> retryDelays = webSerialRetryDelays,
}) async {
  final pause = delay ?? Future<void>.delayed;
  WebSerialErrorInfo? lastError;
  for (var index = 0; index < attempts.length; index++) {
    if (index > 0) {
      await beforeRetry?.call();
      final wait = index - 1 < retryDelays.length
          ? retryDelays[index - 1]
          : retryDelays.last;
      await pause(wait);
    }
    try {
      final value = await attempt(index + 1, attempts[index]);
      return WebSerialOpenOutcome(attempts: index + 1, value: value);
    } on WebSerialErrorInfo catch (error) {
      lastError = error;
      if (!error.isRetryable) {
        return WebSerialOpenOutcome(attempts: index + 1, error: error);
      }
    }
  }
  return WebSerialOpenOutcome(attempts: attempts.length, error: lastError);
}

/// Indonesian next steps for a failed Web Serial connect, naming the
/// causes that live outside the page. Returns null for codes that
/// need no extra checklist beyond the generic message.
String? webSerialFailureGuidance(String? failureCode) {
  return switch (failureCode) {
    'port_gagal_dibuka' || 'port_terputus' =>
      'Printer Bluetooth hanya bisa terhubung ke satu perangkat. '
          'Putuskan printer dari HP dulu (matikan Bluetooth HP '
          'sementara agar tidak menyambung lagi sendiri), pastikan '
          'printer menyala dalam mode struk dan pairing di '
          'Pengaturan Bluetooth komputer ini sudah tuntas, tutup tab '
          'Kelvin Toys lain dan aplikasi lain yang mungkin memakai '
          'printer, lalu tekan Hubungkan lagi. Bila tetap gagal, '
          'tekan Ganti Printer untuk meminta izin baru dari Chrome, '
          'atau lupakan (forget) printer di Bluetooth komputer lalu '
          'pairing ulang.',
    'port_sibuk' =>
      'Tutup tab Kelvin Toys lain di Chrome dan aplikasi lain yang '
          'mungkin membuka printer ini, putuskan printer dari HP, '
          'lalu tekan Hubungkan lagi.',
    'port_tidak_ditemukan' =>
      'Izin printer di Chrome sudah tidak berlaku. Tekan Ganti '
          'Printer, lalu pilih printer lagi di jendela Chrome.',
    'izin_ditolak' =>
      'Chrome menolak membuka jendela pilihan printer. Tekan '
          'Hubungkan Printer Bluetooth sekali lagi dan langsung '
          'pilih printer pada jendela Chrome.',
    _ => null,
  };
}
