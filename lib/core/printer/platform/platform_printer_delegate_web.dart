import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import '../../../features/printer/domain/printer_connection_state.dart';
import '../../../features/printer/domain/printer_device.dart';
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
class _WebSerialPrinterDelegate implements PlatformPrinterDelegate {
  /// Ports Chrome has granted this origin, in grant order. The index
  /// in this list is the synthetic id suffix, so it stays stable for
  /// the lifetime of the page and matches the saved selection after a
  /// reload as long as Chrome returns grants in the same order.
  final List<_SerialPort> _knownPorts = <_SerialPort>[];

  /// Port currently open for printing, if any.
  _SerialPort? _openPort;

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
    var index = _knownPorts.indexWhere((known) => identical(known, port));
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
      if (_errorName(error) == 'NotFoundError') return null;
      throw PrinterBluetoothException(_codeForError(error));
    }
  }

  bool _isOpen(_SerialPort port) =>
      port.readable != null && port.writable != null;

  @override
  Future<PrinterConnectResult> connect(String macAddress) async {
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
      );
    }
    if (_isOpen(port)) {
      _openPort = port;
      return const PrinterConnectResult.success(method: 'web-serial');
    }
    // Another granted port may still be open; close it so only the
    // selected printer holds a connection.
    await _closeOpenPort();
    try {
      // Baud rate is ignored for RFCOMM, but the API requires it.
      final options = JSObject()..setProperty('baudRate'.toJS, 9600.toJS);
      await port.open(options).toDart;
    } catch (error) {
      return PrinterConnectResult(
        connected: false,
        failureCode: _codeForError(error),
        attempts: 1,
        method: 'web-serial',
      );
    }
    if (!_isOpen(port)) {
      return const PrinterConnectResult(
        connected: false,
        failureCode: 'socket_tidak_terhubung',
        attempts: 1,
        method: 'web-serial',
      );
    }
    _openPort = port;
    return const PrinterConnectResult.success(method: 'web-serial');
  }

  Future<void> _closeOpenPort() async {
    final port = _openPort;
    _openPort = null;
    if (port == null) return;
    try {
      await port.close().toDart;
    } catch (_) {
      // Already closed or unplugged; nothing else to release.
    }
  }

  /// Closes the port but keeps Chrome's grant, so Hubungkan can reopen
  /// it without the chooser.
  @override
  Future<bool> disconnect() async {
    await _closeOpenPort();
    return true;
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
  Future<bool> writeBytes(List<int> bytes) async {
    final port = _openPort;
    if (port == null || !_isOpen(port)) return false;
    final writable = port.writable;
    if (writable == null) return false;
    final writer = writable.getWriter();
    try {
      // Small chunks: RFCOMM printers have tiny buffers and Chrome
      // applies backpressure per write.
      const chunkSize = 512;
      for (var offset = 0; offset < bytes.length; offset += chunkSize) {
        final end = offset + chunkSize > bytes.length
            ? bytes.length
            : offset + chunkSize;
        final chunk = Uint8List.fromList(bytes.sublist(offset, end));
        await writer.write(chunk.toJS).toDart;
      }
      return true;
    } catch (_) {
      // A failed write means the link is gone (printer off, out of
      // range, port taken). Close so the next connect starts clean.
      await _closeOpenPort();
      return false;
    } finally {
      try {
        writer.releaseLock();
      } catch (_) {
        // Lock already released by the stream erroring.
      }
    }
  }

  String? _errorName(Object error) {
    try {
      final name = _JsError(error as JSObject).name;
      return name?.toDart;
    } catch (_) {
      return null;
    }
  }

  String _codeForError(Object error) => switch (_errorName(error)) {
    // Port already open in another tab/app, or a stale open handle.
    'InvalidStateError' => 'port_sibuk',
    'NotFoundError' => 'port_tidak_ditemukan',
    'SecurityError' => 'izin_ditolak',
    'NetworkError' => 'port_terputus',
    _ => 'koneksi_gagal',
  };
}

extension type _Serial(JSObject _) implements JSObject {
  external JSPromise<JSArray<_SerialPort>> getPorts();
  external JSPromise<_SerialPort> requestPort(JSAny options);
}

extension type _SerialPort(JSObject _) implements JSObject {
  external JSPromise<JSAny?> open(JSAny options);
  external JSPromise<JSAny?> close();
  external _WritableStream? get writable;
  external JSAny? get readable;
}

extension type _WritableStream(JSObject _) implements JSObject {
  external _WritableStreamWriter getWriter();
}

extension type _WritableStreamWriter(JSObject _) implements JSObject {
  external JSPromise<JSAny?> write(JSAny chunk);
  external void releaseLock();
}

extension type _JsError(JSObject _) implements JSObject {
  external JSString? get name;
}
