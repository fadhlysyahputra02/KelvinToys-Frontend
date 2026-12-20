import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import '../../../features/printer/domain/printer_connection_state.dart';
import '../../../features/printer/domain/printer_device.dart';
import '../../../features/printer/domain/web_serial_diagnostics.dart';
import 'platform_printer_delegate.dart';

PlatformPrinterDelegate createDelegate() => _WebSerialPrinterDelegate();

/// Standard Bluetooth Classic Serial Port Profile service class id.
/// Chrome allows standard SIG service class ids automatically, so this
/// only needs to be a chooser filter, not an allowed-list entry.
const _sppServiceClassId = '00001101-0000-1000-8000-00805f9b34fb';

/// Chrome desktop transport: Web Serial API over RFCOMM/SPP.
///
/// The printer is paired in the OS (macOS Bluetooth settings) first;
/// Chrome then lists it in the `navigator.serial.requestPort()` chooser
/// filtered to the SPP service. The granted port can be recovered after
/// a reload with `getPorts()` without showing the chooser again. Web
/// Serial never exposes the Bluetooth name or MAC address, so granted
/// ports get a synthetic `web-serial:<index>` id and a generic label.
/// Safari/Firefox have no `navigator.serial`: [isSupported] is false
/// and the UI explains Chrome is needed, keeping PDF as the fallback.
///
/// Choosing in the chooser only grants permission; the RFCOMM link is
/// opened by `port.open()` in [connect]. When the OS cannot open it
/// (printer still connected to a phone, incomplete macOS pairing,
/// another tab/app holding the port) Chrome rejects with
/// `NetworkError`. Opening therefore retries a bounded number of
/// times with a pause and varied options, closes any half-open
/// handle between attempts, and reports the raw DOMException name and
/// message so the UI can name the likely cause instead of guessing.
/// See `web_serial_diagnostics.dart` for the policy.
class _WebSerialPrinterDelegate implements PlatformPrinterDelegate {
  /// Ports Chrome has granted this origin, in grant order. The index
  /// in this list is the synthetic id suffix, so it stays stable for
  /// the lifetime of the page and matches the saved selection after a
  /// reload as long as Chrome returns grants in the same order.
  /// Forgotten grants become null tombstones instead of being
  /// removed, so forgetting one printer never renumbers the others.
  final List<_SerialPort?> _knownPorts = <_SerialPort?>[];

  /// Port currently open for printing, if any.
  _SerialPort? _openPort;

  /// Writer holding the open port's writable lock, while a write is
  /// in flight. Tracked so disconnect/close can release the lock
  /// first: `port.close()` cannot finish while the writable stream
  /// is locked.
  _WritableStreamWriter? _activeWriter;

  /// In-flight connect, so a double tap (or Cetak auto-connect
  /// racing Hubungkan) joins the same attempt instead of issuing a
  /// second `port.open()` that Chrome would reject as already open.
  Future<PrinterConnectResult>? _connectInFlight;
  String? _connectInFlightId;

  /// In-flight write, so two prints never grab the writer lock at
  /// the same time.
  Future<bool>? _writeInFlight;

  _Serial? get _serial {
    final navigator = globalContext.getProperty<JSObject?>('navigator'.toJS);
    if (navigator == null || !navigator.has('serial')) return null;
    final serial = navigator.getProperty<JSAny?>('serial'.toJS);
    return serial == null ? null : _Serial(serial as JSObject);
  }

  @override
  bool get isSupported => _serial != null;

  @override
  bool get usesDeviceChooser => true;

  @override
  Future<bool?> hasBluetoothPermission() async => isSupported;

  @override
  Future<PrinterPermissionResult> requestBluetoothPermission() async =>
      isSupported
      ? PrinterPermissionResult.granted
      : PrinterPermissionResult.unsupported;

  @override
  Future<void> openAppSettings() async {}

  @override
  Future<PrinterBluetoothStatus> bluetoothStatus() async => isSupported
      ? const PrinterBluetoothStatus(radio: BluetoothRadioStatus.enabled)
      : const PrinterBluetoothStatus(
          radio: BluetoothRadioStatus.unavailable,
          detailCode: 'serial_tidak_tersedia',
        );

  String _idFor(_SerialPort port) {
    var index = _knownPorts.indexWhere(
      (known) => known != null && identical(known, port),
    );
    if (index < 0) {
      _knownPorts.add(port);
      index = _knownPorts.length - 1;
    }
    return 'web-serial:$index';
  }

  PrinterDevice _deviceFor(_SerialPort port) => PrinterDevice(
    name: 'Printer Bluetooth (Chrome)',
    macAddress: _idFor(port),
  );

  _SerialPort? _portForId(String id) {
    final index = int.tryParse(id.replaceFirst('web-serial:', ''));
    if (index == null || index < 0 || index >= _knownPorts.length) {
      return null;
    }
    return _knownPorts[index];
  }

  /// Ports already granted to this origin. This is how a printer
  /// connected before a reload is found again without the chooser.
  @override
  Future<List<PrinterDevice>> pairedDevices() async {
    final serial = _serial;
    if (serial == null) return const <PrinterDevice>[];
    try {
      final ports = await serial.getPorts().toDart;
      return ports.toDart.map(_deviceFor).toList(growable: false);
    } catch (_) {
      return const <PrinterDevice>[];
    }
  }

  /// Opens Chrome's chooser filtered to SPP printers. Must be called
  /// from a user gesture; cancelling returns null.
  @override
  Future<PrinterDevice?> requestDevice() async {
    final serial = _serial;
    if (serial == null) {
      throw const PrinterBluetoothException('serial_tidak_tersedia');
    }
    final filter = JSObject()
      ..setProperty('bluetoothServiceClassId'.toJS, _sppServiceClassId.toJS);
    final options = JSObject()
      ..setProperty('filters'.toJS, <JSObject>[filter].toJS);
    try {
      final port = await serial.requestPort(options).toDart;
      return _deviceFor(port);
    } catch (error) {
      // NotFoundError is Chrome's "user dismissed the chooser" (or no
      // matching paired device); surface it as a calm cancellation.
      final info = _errorInfo(error, operation: 'requestPort');
      if (info.domErrorName == 'NotFoundError') return null;
      throw PrinterBluetoothException(
        info.code,
        operation: info.operation,
        domErrorName: info.domErrorName,
        domErrorMessage: info.domErrorMessage,
      );
    }
  }

  bool _isOpen(_SerialPort port) =>
      port.readable != null && port.writable != null;

  @override
  Future<PrinterConnectResult> connect(String macAddress) {
    final inFlight = _connectInFlight;
    if (inFlight != null) {
      if (_connectInFlightId == macAddress) return inFlight;
      // A different printer was asked for mid-connect; wait for the
      // current attempt to settle, then start fresh rather than
      // opening two ports at once.
      return inFlight.then((_) => connect(macAddress));
    }
    final future = _connect(macAddress);
    _connectInFlight = future;
    _connectInFlightId = macAddress;
    return future.whenComplete(() {
      if (identical(_connectInFlight, future)) {
        _connectInFlight = null;
        _connectInFlightId = null;
      }
    });
  }

  Future<PrinterConnectResult> _connect(String macAddress) async {
    if (!isSupported) {
      return const PrinterConnectResult(
        connected: false,
        failureCode: 'serial_tidak_tersedia',
      );
    }
    var port = _portForId(macAddress);
    if (port == null) {
      // After a reload the grant list has not been read yet; recover
      // it from Chrome before declaring the printer gone.
      await pairedDevices();
      port = _portForId(macAddress);
    }
    if (port == null) {
      return const PrinterConnectResult(
        connected: false,
        failureCode: 'port_tidak_ditemukan',
        attempts: 1,
        method: 'web-serial',
        operation: 'open',
      );
    }
    if (_isOpen(port)) {
      _openPort = port;
      return const PrinterConnectResult.success(method: 'web-serial');
    }
    // Another granted port may still be open; close it so only the
    // selected printer holds a connection.
    if (_openPort != null && !identical(_openPort, port)) {
      await _closeOpenPort();
    }
    final targetPort = port;
    final outcome = await runWebSerialOpenWithRetry<bool>(
      attempt: (attempt, options) async {
        if (_isOpen(targetPort)) return true;
        try {
          await targetPort.open(_openOptions(options)).toDart;
        } catch (error) {
          // InvalidStateError with live streams means the port is in
          // fact open (this page opened it and state was reset);
          // that is success, not "busy".
          if (_isOpen(targetPort)) return true;
          throw _errorInfo(error, operation: 'open');
        }
        if (!_isOpen(targetPort)) {
          // Open resolved but no streams: the link is not usable.
          // Treat it like a refused open so it is retried after a
          // close, and reported with its own code if it persists.
          throw const WebSerialErrorInfo(
            code: 'socket_tidak_terhubung',
            operation: 'open',
            domErrorName: 'NetworkError',
            domErrorMessage:
                'port terbuka tetapi readable/writable tidak tersedia',
          );
        }
        return true;
      },
      // Between attempts, drop any half-open handle so the retry
      // starts from a clean closed port.
      beforeRetry: () => _closePort(targetPort),
    );
    if (!outcome.succeeded) {
      final error = outcome.error!;
      _openPort = null;
      await _closePort(targetPort);
      return PrinterConnectResult(
        connected: false,
        failureCode: error.code,
        attempts: outcome.attempts,
        method: 'web-serial',
        operation: error.operation,
        domErrorName: error.domErrorName,
        domErrorMessage: error.domErrorMessage,
      );
    }
    _openPort = targetPort;
    return PrinterConnectResult.success(
      attempts: outcome.attempts,
      method: 'web-serial',
    );
  }

  JSObject _openOptions(WebSerialOpenOptions options) {
    final jsOptions = JSObject()
      ..setProperty('baudRate'.toJS, options.baudRate.toJS);
    if (options.explicitFraming) {
      jsOptions
        ..setProperty('dataBits'.toJS, 8.toJS)
        ..setProperty('stopBits'.toJS, 1.toJS)
        ..setProperty('parity'.toJS, 'none'.toJS)
        ..setProperty('flowControl'.toJS, 'none'.toJS);
    }
    return jsOptions;
  }

  /// Releases the writer lock (if held) and closes [port], awaiting
  /// the close so a following open never races a closing port.
  Future<void> _closePort(_SerialPort port) async {
    _releaseActiveWriter();
    if (identical(_openPort, port)) _openPort = null;
    try {
      await port.close().toDart;
    } catch (_) {
      // Already closed, never opened, or unplugged; nothing else to
      // release. A failed close must not block reconnecting.
    }
  }

  Future<void> _closeOpenPort() async {
    final port = _openPort;
    _openPort = null;
    if (port == null) return;
    await _closePort(port);
  }

  void _releaseActiveWriter() {
    final writer = _activeWriter;
    _activeWriter = null;
    if (writer == null) return;
    try {
      writer.releaseLock();
    } catch (_) {
      // Lock already released by the stream erroring.
    }
  }

  /// Closes the port but keeps Chrome's grant, so Hubungkan can reopen
  /// it without the chooser.
  @override
  Future<bool> disconnect() async {
    await _closeOpenPort();
    return true;
  }

  /// Revokes Chrome's grant for this printer (`port.forget()`), so
  /// Ganti Printer asks for a genuinely fresh grant instead of
  /// reusing a stale one that keeps failing to open. The slot stays
  /// as a tombstone so other printers keep their synthetic ids.
  @override
  Future<void> forgetDevice(String macAddress) async {
    final index = int.tryParse(macAddress.replaceFirst('web-serial:', ''));
    if (index == null || index < 0 || index >= _knownPorts.length) return;
    final port = _knownPorts[index];
    if (port == null) return;
    _knownPorts[index] = null;
    await _closePort(port);
    try {
      await port.forget().toDart;
    } catch (_) {
      // Older Chrome without forget(), or grant already gone. The
      // tombstone above still forces a fresh chooser pick here.
    }
  }

  @override
  Future<bool> get isConnected async {
    final port = _openPort;
    return port != null && _isOpen(port);
  }

  @override
  Future<String?> get connectedAddress async {
    final port = _openPort;
    if (port == null || !_isOpen(port)) {
      _openPort = null;
      return null;
    }
    return _idFor(port);
  }

  @override
  Future<bool> writeBytes(List<int> bytes) {
    final inFlight = _writeInFlight;
    if (inFlight != null) return inFlight;
    final future = _writeBytes(bytes);
    _writeInFlight = future;
    return future.whenComplete(() {
      if (identical(_writeInFlight, future)) _writeInFlight = null;
    });
  }

  Future<bool> _writeBytes(List<int> bytes) async {
    final port = _openPort;
    if (port == null || !_isOpen(port)) return false;
    final writable = port.writable;
    if (writable == null) return false;
    final _WritableStreamWriter writer;
    try {
      writer = writable.getWriter();
    } catch (_) {
      // Writable already locked or errored; the link is not usable.
      await _closePort(port);
      return false;
    }
    _activeWriter = writer;
    var sent = false;
    try {
      // Small chunks: RFCOMM printers have tiny buffers and Chrome
      // applies backpressure per write.
      const chunkSize = 512;
      for (var offset = 0; offset < bytes.length; offset += chunkSize) {
        final end = offset + chunkSize > bytes.length
            ? bytes.length
            : offset + chunkSize;
        final chunk = Uint8List.fromList(bytes.sublist(offset, end));
        await writer.ready.toDart;
        await writer.write(chunk.toJS).toDart;
      }
      sent = true;
    } catch (_) {
      // A failed write means the link is gone (printer off, out of
      // range, port taken). Close below so the next connect starts
      // clean. Never auto-retry the bytes: a receipt must not print
      // twice silently.
      sent = false;
    } finally {
      // Release the lock BEFORE closing: port.close() cannot finish
      // while the writable stream is locked, so closing first could
      // hang or fail and leave a stale open handle behind.
      _releaseActiveWriter();
    }
    if (!sent) {
      await _closePort(port);
    }
    return sent;
  }

  WebSerialErrorInfo _errorInfo(Object error, {required String operation}) {
    String? name;
    String? message;
    try {
      final jsError = _JsError(error as JSObject);
      name = jsError.name?.toDart;
      message = jsError.message?.toDart;
    } catch (_) {
      // Not a DOMException-shaped object; report it generically.
    }
    return mapWebSerialError(
      operation: operation,
      domErrorName: name,
      domErrorMessage: message,
    );
  }
}

extension type _Serial(JSObject _) implements JSObject {
  external JSPromise<JSArray<_SerialPort>> getPorts();
  external JSPromise<_SerialPort> requestPort(JSAny options);
}

extension type _SerialPort(JSObject _) implements JSObject {
  external JSPromise<JSAny?> open(JSAny options);
  external JSPromise<JSAny?> close();
  external JSPromise<JSAny?> forget();
  external _WritableStream? get writable;
  external JSAny? get readable;
}

extension type _WritableStream(JSObject _) implements JSObject {
  external _WritableStreamWriter getWriter();
}

extension type _WritableStreamWriter(JSObject _) implements JSObject {
  external JSPromise<JSAny?> get ready;
  external JSPromise<JSAny?> write(JSAny chunk);
  external void releaseLock();
}

extension type _JsError(JSObject _) implements JSObject {
  external JSString? get name;
  external JSString? get message;
}
