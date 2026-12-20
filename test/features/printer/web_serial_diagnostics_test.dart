import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/features/printer/domain/web_serial_diagnostics.dart';

/// Fake Web Serial transport: opening fails with a scripted sequence
/// of DOMException names, then succeeds. Records the options and
/// pauses the retry policy asked for, without real waiting.
class FakeSerialTransport {
  FakeSerialTransport(this.failuresBeforeSuccess);

  /// DOMException names to throw on successive open attempts.
  final List<String> failuresBeforeSuccess;
  final List<WebSerialOpenOptions> openOptions = <WebSerialOpenOptions>[];
  final List<Duration> pauses = <Duration>[];
  int closeCalls = 0;
  int _attempt = 0;

  Future<bool> open(int attempt, WebSerialOpenOptions options) async {
    openOptions.add(options);
    if (_attempt < failuresBeforeSuccess.length) {
      final name = failuresBeforeSuccess[_attempt++];
      throw mapWebSerialError(
        operation: 'open',
        domErrorName: name,
        domErrorMessage: 'Failed to open serial port',
      );
    }
    return true;
  }

  Future<WebSerialOpenOutcome<bool>> connect() {
    return runWebSerialOpenWithRetry<bool>(
      attempt: open,
      beforeRetry: () async => closeCalls++,
      delay: (duration) async => pauses.add(duration),
    );
  }
}

void main() {
  group('mapWebSerialError', () {
    test('NetworkError on open is port_gagal_dibuka, not terputus', () {
      final info = mapWebSerialError(
        operation: 'open',
        domErrorName: 'NetworkError',
        domErrorMessage: 'Failed to open serial port',
      );

      expect(info.code, 'port_gagal_dibuka');
      expect(info.domErrorName, 'NetworkError');
      expect(info.domErrorMessage, 'Failed to open serial port');
      expect(info.isRetryable, isTrue);
    });

    test('NetworkError on write is port_terputus', () {
      final info = mapWebSerialError(
        operation: 'write',
        domErrorName: 'NetworkError',
      );

      expect(info.code, 'port_terputus');
    });

    test('each DOMException name maps to its own code', () {
      String codeFor(String name) =>
          mapWebSerialError(operation: 'open', domErrorName: name).code;

      expect(codeFor('InvalidStateError'), 'port_sibuk');
      expect(codeFor('NotFoundError'), 'port_tidak_ditemukan');
      expect(codeFor('SecurityError'), 'izin_ditolak');
      expect(codeFor('TypeError'), 'opsi_port_tidak_valid');
      expect(codeFor('AbortError'), 'operasi_dibatalkan');
      expect(codeFor('NotSupportedError'), 'serial_tidak_tersedia');
      expect(codeFor('SomethingElse'), 'koneksi_gagal');
      expect(mapWebSerialError(operation: 'open').code, 'koneksi_gagal');
    });

    test('only NetworkError and InvalidStateError are retryable', () {
      bool retryable(String name) =>
          mapWebSerialError(operation: 'open', domErrorName: name).isRetryable;

      expect(retryable('NetworkError'), isTrue);
      expect(retryable('InvalidStateError'), isTrue);
      expect(retryable('NotFoundError'), isFalse);
      expect(retryable('SecurityError'), isFalse);
      expect(retryable('TypeError'), isFalse);
    });

    test('raw message is single-line and truncated for display', () {
      final info = mapWebSerialError(
        operation: 'open',
        domErrorName: 'NetworkError',
        domErrorMessage: 'Failed\n  to   open ${'x' * 300}',
      );

      expect(info.domErrorMessage, startsWith('Failed to open'));
      expect(info.domErrorMessage, isNot(contains('\n')));
      expect(info.domErrorMessage!.length, lessThanOrEqualTo(140));
      expect(sanitizeDomErrorMessage('   '), isNull);
      expect(sanitizeDomErrorMessage(null), isNull);
    });
  });

  group('runWebSerialOpenWithRetry (fake transport)', () {
    test('succeeds on first attempt without pauses', () async {
      final transport = FakeSerialTransport(const <String>[]);

      final outcome = await transport.connect();

      expect(outcome.succeeded, isTrue);
      expect(outcome.attempts, 1);
      expect(transport.pauses, isEmpty);
      expect(transport.closeCalls, 0);
      expect(transport.openOptions.single.baudRate, 9600);
      expect(transport.openOptions.single.explicitFraming, isFalse);
    });

    test(
      'NetworkError twice then success: close + pause + varied options',
      () async {
        final transport = FakeSerialTransport(const <String>[
          'NetworkError',
          'NetworkError',
        ]);

        final outcome = await transport.connect();

        expect(outcome.succeeded, isTrue);
        expect(outcome.attempts, 3);
        // Half-open handle closed before each retry.
        expect(transport.closeCalls, 2);
        expect(transport.pauses, webSerialRetryDelays);
        // Options vary per attempt: plain, explicit 8N1, alternate baud.
        expect(transport.openOptions.map((options) => options.baudRate), <int>[
          9600,
          9600,
          115200,
        ]);
        expect(
          transport.openOptions.map((options) => options.explicitFraming),
          <bool>[false, true, true],
        );
      },
    );

    test('persistent NetworkError stops after bounded attempts', () async {
      final transport = FakeSerialTransport(const <String>[
        'NetworkError',
        'NetworkError',
        'NetworkError',
        'NetworkError',
      ]);

      final outcome = await transport.connect();

      expect(outcome.succeeded, isFalse);
      expect(outcome.attempts, webSerialOpenAttempts.length);
      expect(outcome.error!.code, 'port_gagal_dibuka');
      expect(outcome.error!.domErrorName, 'NetworkError');
      expect(outcome.error!.domErrorMessage, 'Failed to open serial port');
    });

    test('InvalidStateError (busy/stale handle) is retried', () async {
      final transport = FakeSerialTransport(const <String>[
        'InvalidStateError',
      ]);

      final outcome = await transport.connect();

      expect(outcome.succeeded, isTrue);
      expect(outcome.attempts, 2);
      expect(transport.closeCalls, 1);
    });

    test('non-retryable error stops immediately', () async {
      final transport = FakeSerialTransport(const <String>['SecurityError']);

      final outcome = await transport.connect();

      expect(outcome.succeeded, isFalse);
      expect(outcome.attempts, 1);
      expect(outcome.error!.code, 'izin_ditolak');
      expect(transport.pauses, isEmpty);
      expect(transport.closeCalls, 0);
    });
  });

  group('webSerialFailureGuidance', () {
    test('failed open names phone, pairing, other tab, fresh grant', () {
      final guidance = webSerialFailureGuidance('port_gagal_dibuka')!;

      expect(guidance, contains('Putuskan printer dari HP'));
      expect(guidance, contains('matikan Bluetooth HP'));
      expect(guidance, contains('pairing di Pengaturan Bluetooth'));
      expect(guidance, contains('tutup tab Kelvin Toys lain'));
      expect(guidance, contains('Ganti Printer'));
    });

    test('busy and stale-grant codes get their own steps', () {
      expect(
        webSerialFailureGuidance('port_sibuk'),
        contains('tab Kelvin Toys lain'),
      );
      expect(
        webSerialFailureGuidance('port_tidak_ditemukan'),
        contains('Ganti Printer'),
      );
      expect(webSerialFailureGuidance('koneksi_gagal'), isNull);
      expect(webSerialFailureGuidance(null), isNull);
    });
  });
}
