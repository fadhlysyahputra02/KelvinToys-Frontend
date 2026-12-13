import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';

void main() {
  group('AppConfig.fromRaw', () {
    test('returns invalid config when API_BASE_URL is empty', () {
      final config = AppConfig.fromRaw('');

      expect(config.isValid, isFalse);
      expect(config.baseUri, isNull);
      expect(
        config.validationError,
        contains('API_BASE_URL belum dikonfigurasi'),
      );
    });

    test('returns invalid config when API_BASE_URL is whitespace only', () {
      final config = AppConfig.fromRaw('   ');

      expect(config.isValid, isFalse);
      expect(config.baseUri, isNull);
      expect(config.validationError, isNotNull);
    });

    test('returns invalid config when scheme is not http or https', () {
      final config = AppConfig.fromRaw('ftp://localhost:8000/api/v1');

      expect(config.isValid, isFalse);
      expect(config.baseUri, isNull);
      expect(
        config.validationError,
        contains('Format API_BASE_URL tidak valid'),
      );
    });

    test('returns invalid config when host is missing', () {
      final config = AppConfig.fromRaw('http://');

      expect(config.isValid, isFalse);
      expect(config.baseUri, isNull);
    });

    test('accepts valid http and https URLs', () {
      final httpConfig = AppConfig.fromRaw('http://localhost:8000/api/v1');
      final httpsConfig = AppConfig.fromRaw(
        'https://api.kelvintoys.id/api/v1/',
      );

      expect(httpConfig.isValid, isTrue);
      expect(httpConfig.baseUri.toString(), 'http://localhost:8000/api/v1');

      expect(httpsConfig.isValid, isTrue);
      expect(
        httpsConfig.baseUri.toString(),
        'https://api.kelvintoys.id/api/v1',
      );
    });
  });

  group('AppConfig.resolveEndpoint', () {
    test('preserves /api/v1 prefix when endpoint has leading slash', () {
      final config = AppConfig.fromRaw('http://localhost:8000/api/v1');

      final uri = config.resolveEndpoint('/health');

      expect(uri.toString(), 'http://localhost:8000/api/v1/health');
    });

    test('does not duplicate slashes when base has trailing slash', () {
      final config = AppConfig.fromRaw('http://localhost:8000/api/v1/');

      expect(
        config.resolveEndpoint('/health').toString(),
        'http://localhost:8000/api/v1/health',
      );
      expect(
        config.resolveEndpoint('health').toString(),
        'http://localhost:8000/api/v1/health',
      );
    });

    test('works when base URL has no path prefix', () {
      final config = AppConfig.fromRaw('http://10.0.2.2:8000');

      expect(
        config.resolveEndpoint('/health').toString(),
        'http://10.0.2.2:8000/health',
      );
    });

    test('throws StateError when resolving endpoint on invalid config', () {
      final config = AppConfig.fromRaw('');

      expect(() => config.resolveEndpoint('/health'), throwsStateError);
    });

    test(
      'resolveRootEndpoint resolves against origin without /api/v1 prefix',
      () {
        final config = AppConfig.fromRaw('http://localhost:8000/api/v1');

        expect(
          config.resolveRootEndpoint('/sanctum/csrf-cookie').toString(),
          'http://localhost:8000/sanctum/csrf-cookie',
        );
      },
    );

    test('isTrustedOrigin matches exact scheme, host, and port', () {
      final config = AppConfig.fromRaw('http://localhost:8000/api/v1');

      expect(
        config.isTrustedOrigin(
          Uri.parse('http://localhost:8000/api/v1/auth/me'),
        ),
        isTrue,
      );
      expect(
        config.isTrustedOrigin(Uri.parse('https://evil.example.com/steal')),
        isFalse,
      );
      expect(
        config.isTrustedOrigin(
          Uri.parse('http://localhost:9000/api/v1/auth/me'),
        ),
        isFalse,
      );
    });
  });
}
