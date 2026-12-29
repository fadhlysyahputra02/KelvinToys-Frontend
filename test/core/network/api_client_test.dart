import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_client.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/core/network/platform/platform_auth_delegate.dart';

class _TestPlatformDelegate implements PlatformAuthDelegate {
  _TestPlatformDelegate({
    this.usesCookieSession = false,
    this.xsrfToken,
    this.token,
  });

  @override
  final bool usesCookieSession;

  String? xsrfToken;
  String? token;

  @override
  void configureDio(Dio dio) {}

  @override
  String? readXsrfToken() => xsrfToken;

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> saveToken(String value) async => token = value;

  @override
  Future<void> clearToken() async => token = null;

  @override
  String? get deviceName => 'TestDevice';
}

typedef _AdapterHandler = Future<ResponseBody> Function(RequestOptions options);

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter(this._handler);

  final _AdapterHandler _handler;
  Uri? lastRequestUri;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    lastRequestUri = options.uri;
    return _handler(options);
  }
}

void main() {
  group('ApiClient', () {
    test('requests full URL preserving /api/v1 prefix', () async {
      final adapter = _FakeHttpClientAdapter((options) async {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'success': true,
            'data': <String, dynamic>{
              'service': 'kelvin-toys-api',
              'status': 'ok',
            },
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final dio = Dio()..httpClientAdapter = adapter;
      final client = ApiClient(
        config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
        platformDelegate: _TestPlatformDelegate(),
        dio: dio,
      );

      final result = await client.get('/health');

      expect(
        adapter.lastRequestUri.toString(),
        'http://localhost:8000/api/v1/health',
      );
      expect(result, isA<Map<String, dynamic>>());
    });

    test('throws ConfigurationFailure when config is empty', () async {
      final client = ApiClient(config: AppConfig.fromRaw(''));

      expect(() => client.get('/health'), throwsA(isA<ConfigurationFailure>()));
    });

    test(
      'maps timeout DioException to NetworkConnectionFailure(isTimeout: true)',
      () async {
        final adapter = _FakeHttpClientAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionTimeout,
          );
        });

        final dio = Dio()..httpClientAdapter = adapter;
        final client = ApiClient(
          config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
          platformDelegate: _TestPlatformDelegate(),
          dio: dio,
        );

        await expectLater(
          () => client.get('/health'),
          throwsA(
            isA<NetworkConnectionFailure>().having(
              (e) => e.isTimeout,
              'isTimeout',
              isTrue,
            ),
          ),
        );
      },
    );

    test(
      'maps connectionError DioException to NetworkConnectionFailure',
      () async {
        final adapter = _FakeHttpClientAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        });

        final dio = Dio()..httpClientAdapter = adapter;
        final client = ApiClient(
          config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
          platformDelegate: _TestPlatformDelegate(),
          dio: dio,
        );

        await expectLater(
          () => client.get('/health'),
          throwsA(
            isA<NetworkConnectionFailure>().having(
              (e) => e.isTimeout,
              'isTimeout',
              isFalse,
            ),
          ),
        );
      },
    );

    test(
      'maps badResponse 503 to ServerErrorFailure with statusCode',
      () async {
        final adapter = _FakeHttpClientAdapter((options) async {
          return ResponseBody.fromString('{"message":"Server Error"}', 503);
        });

        final dio = Dio()..httpClientAdapter = adapter;
        final client = ApiClient(
          config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
          platformDelegate: _TestPlatformDelegate(),
          dio: dio,
        );

        await expectLater(
          () => client.get('/health'),
          throwsA(
            isA<ServerErrorFailure>().having(
              (e) => e.statusCode,
              'statusCode',
              503,
            ),
          ),
        );
      },
    );

    test('maps contract errors incl. login codes 409/401/500', () async {
      Future<void> expectError(
        int status,
        Map<String, dynamic> body,
        Matcher matcher,
      ) async {
        final adapter = _FakeHttpClientAdapter((options) async {
          return ResponseBody.fromString(
            jsonEncode(body),
            status,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>[Headers.jsonContentType],
            },
          );
        });
        final dio = Dio()..httpClientAdapter = adapter;
        final client = ApiClient(
          config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
          platformDelegate: _TestPlatformDelegate(),
          dio: dio,
        );
        await expectLater(() => client.get('/admin/sales'), throwsA(matcher));
      }

      await expectError(403, <String, dynamic>{
        'success': false,
        'error': <String, dynamic>{
          'code': 'FORBIDDEN',
          'message': 'Akses ditolak.',
        },
      }, isA<ForbiddenFailure>());

      // Validasi username duplikat dibakukan jadi UsernameTakenFailure
      // dengan pesan jelas, bukan keterangan generik backend.
      await expectError(
        422,
        <String, dynamic>{
          'success': false,
          'error': <String, dynamic>{
            'code': 'VALIDATION_ERROR',
            'message':
                'Data yang dikirim belum valid. Periksa kembali isian Anda.',
            'details': <String, dynamic>{
              'username': <String>['Username sudah dipakai.'],
            },
          },
        },
        isA<UsernameTakenFailure>()
            .having((e) => e.message, 'message', 'Username sudah terpakai.')
            .having(
              (e) => e.firstErrorFor('username'),
              'username error',
              'Username sudah terpakai.',
            ),
      );

      // Redaksi baku backend "Username sudah terpakai.".
      await expectError(422, <String, dynamic>{
        'success': false,
        'error': <String, dynamic>{
          'code': 'VALIDATION_ERROR',
          'message':
              'Data yang dikirim belum valid. Periksa kembali isian Anda.',
          'details': <String, dynamic>{
            'username': <String>['Username sudah terpakai.'],
          },
        },
      }, isA<UsernameTakenFailure>());

      // Pesan bawaan validasi Laravel berbahasa Inggris.
      await expectError(422, <String, dynamic>{
        'success': false,
        'error': <String, dynamic>{
          'code': 'VALIDATION_ERROR',
          'message':
              'Data yang dikirim belum valid. Periksa kembali isian Anda.',
          'details': <String, dynamic>{
            'username': <String>['The username has already been taken.'],
          },
        },
      }, isA<UsernameTakenFailure>());

      // Kode khusus USERNAME_TAKEN, pesan mentah apa pun dibakukan.
      await expectError(
        409,
        <String, dynamic>{
          'success': false,
          'error': <String, dynamic>{
            'code': 'USERNAME_TAKEN',
            'message': 'Conflict.',
          },
        },
        isA<UsernameTakenFailure>().having(
          (e) => e.message,
          'message',
          'Username sudah terpakai.',
        ),
      );

      // Bentuk bawaan Laravel: errors di level atas tanpa envelope.
      await expectError(422, <String, dynamic>{
        'message': 'The username has already been taken.',
        'errors': <String, dynamic>{
          'username': <String>['The username has already been taken.'],
        },
      }, isA<UsernameTakenFailure>());

      // Validasi username lain tetap ValidationFailure biasa.
      await expectError(422, <String, dynamic>{
        'success': false,
        'error': <String, dynamic>{
          'code': 'VALIDATION_ERROR',
          'message': 'Data tidak valid.',
          'details': <String, dynamic>{
            'username': <String>['Username minimal 3 karakter.'],
          },
        },
      }, allOf(isA<ValidationFailure>(), isNot(isA<UsernameTakenFailure>())));

      await expectError(429, <String, dynamic>{
        'success': false,
        'error': <String, dynamic>{
          'code': 'RATE_LIMITED',
          'message': 'Terlalu banyak percobaan.',
        },
      }, isA<RateLimitedFailure>());

      await expectError(
        401,
        <String, dynamic>{
          'success': false,
          'error': <String, dynamic>{
            'code': 'SESSION_REPLACED',
            'message': 'Replaced',
          },
        },
        isA<SessionReplacedFailure>().having(
          (e) => e.message,
          'message',
          'Replaced',
        ),
      );

      // Sales yang sudah login di perangkat lain ditolak backend dengan
      // 409 SALES_ALREADY_LOGGED_IN; pesannya harus tampil apa adanya,
      // bukan keterangan gangguan server.
      await expectError(
        409,
        <String, dynamic>{
          'success': false,
          'error': <String, dynamic>{
            'code': 'SALES_ALREADY_LOGGED_IN',
            'message':
                'Akun sales ini sedang login di perangkat lain. Logout '
                'dulu dari perangkat tersebut, lalu coba lagi.',
          },
        },
        isA<SalesAlreadyLoggedInFailure>().having(
          (e) => e.message,
          'message',
          'Akun sales ini sedang login di perangkat lain. Logout dulu '
              'dari perangkat tersebut, lalu coba lagi.',
        ),
      );

      // Kredensial salah tetap pesan kredensial backend.
      await expectError(
        401,
        <String, dynamic>{
          'success': false,
          'error': <String, dynamic>{
            'code': 'INVALID_CREDENTIALS',
            'message': 'Username atau password tidak valid.',
          },
        },
        isA<InvalidCredentialsFailure>().having(
          (e) => e.message,
          'message',
          'Username atau password tidak valid.',
        ),
      );

      // 500 sungguhan tetap gangguan generik; pesan internal server
      // tidak boleh bocor ke pengguna.
      await expectError(
        500,
        <String, dynamic>{
          'success': false,
          'error': <String, dynamic>{
            'code': 'SERVER_ERROR',
            'message': 'SQLSTATE[HY000] connection refused',
          },
        },
        isA<ServerErrorFailure>()
            .having((e) => e.statusCode, 'statusCode', 500)
            .having(
              (e) => e.message,
              'message',
              'Layanan sedang mengalami gangguan. Silakan coba kembali '
                  'beberapa saat lagi.',
            ),
      );
    });

    test(
      'keeps SALES_ALREADY_LOGGED_IN message when body is not JSON-typed',
      () async {
        // Content-Type non-JSON membuat Dio menyerahkan body sebagai
        // String mentah; pesan berkode khusus tetap harus terbaca.
        final adapter = _FakeHttpClientAdapter((options) async {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'success': false,
              'error': <String, dynamic>{
                'code': 'SALES_ALREADY_LOGGED_IN',
                'message':
                    'Akun sales ini sedang login di perangkat lain. Logout '
                    'dulu dari perangkat tersebut, lalu coba lagi.',
              },
            }),
            409,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>['text/plain'],
            },
          );
        });
        final dio = Dio()..httpClientAdapter = adapter;
        final client = ApiClient(
          config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
          platformDelegate: _TestPlatformDelegate(),
          dio: dio,
        );

        await expectLater(
          () => client.post('/auth/mobile/login', data: <String, dynamic>{}),
          throwsA(
            isA<SalesAlreadyLoggedInFailure>().having(
              (e) => e.message,
              'message',
              'Akun sales ini sedang login di perangkat lain. Logout dulu '
                  'dari perangkat tersebut, lalu coba lagi.',
            ),
          ),
        );
      },
    );

    test('attaches Bearer token on mobile and X-XSRF-TOKEN on web', () async {
      final requestedHeaders = <Map<String, dynamic>>[];
      final adapter = _FakeHttpClientAdapter((options) async {
        requestedHeaders.add(Map<String, dynamic>.from(options.headers));
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'success': true,
            'data': <String, dynamic>{},
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final mobileClient = ApiClient(
        config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
        platformDelegate: _TestPlatformDelegate(
          usesCookieSession: false,
          token: 'secret-token',
        ),
        dio: Dio()..httpClientAdapter = adapter,
      );
      await mobileClient.get('/auth/me');
      expect(requestedHeaders.last['Authorization'], 'Bearer secret-token');

      final webClient = ApiClient(
        config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
        platformDelegate: _TestPlatformDelegate(
          usesCookieSession: true,
          xsrfToken: 'decoded-xsrf',
        ),
        dio: Dio()..httpClientAdapter = adapter,
      );
      await webClient.post('/auth/web/login', data: <String, dynamic>{});
      expect(requestedHeaders.last['X-XSRF-TOKEN'], 'decoded-xsrf');
      expect(requestedHeaders.last.containsKey('Authorization'), isFalse);
    });

    test('getBytes accepts octet-stream and json and returns bytes', () async {
      String? acceptHeader;
      final adapter = _FakeHttpClientAdapter((options) async {
        acceptHeader = options.headers['Accept'] as String?;
        return ResponseBody.fromBytes(
          <int>[0x50, 0x4B, 0x03, 0x04],
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            ],
          },
        );
      });
      final client = ApiClient(
        config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
        platformDelegate: _TestPlatformDelegate(),
        dio: Dio()..httpClientAdapter = adapter,
      );

      final bytes = await client.getBytes('/admin/products/import/template');

      expect(bytes, <int>[0x50, 0x4B, 0x03, 0x04]);
      // application/json harus ikut agar error 401/500 tetap JSON.
      expect(acceptHeader, contains('application/octet-stream'));
      expect(acceptHeader, contains('application/json'));
    });

    test('getBytes rejects empty download body', () async {
      final adapter = _FakeHttpClientAdapter((options) async {
        return ResponseBody.fromBytes(<int>[], 200);
      });
      final client = ApiClient(
        config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
        platformDelegate: _TestPlatformDelegate(),
        dio: Dio()..httpClientAdapter = adapter,
      );

      await expectLater(
        () => client.getBytes('/admin/products/import/template'),
        throwsA(isA<InvalidResponseFormatFailure>()),
      );
    });

    test(
      'refreshes CSRF cookie once on 419 without looping mutation',
      () async {
        final paths = <String>[];
        final adapter = _FakeHttpClientAdapter((options) async {
          paths.add(options.uri.path);
          if (options.uri.path == '/sanctum/csrf-cookie') {
            return ResponseBody.fromString('', 204);
          }
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'success': false,
              'error': <String, dynamic>{
                'code': 'CSRF_TOKEN_MISMATCH',
                'message': 'CSRF mismatch',
              },
            }),
            419,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>[Headers.jsonContentType],
            },
          );
        });

        final webClient = ApiClient(
          config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
          platformDelegate: _TestPlatformDelegate(
            usesCookieSession: true,
            xsrfToken: 'stale-xsrf',
          ),
          dio: Dio()..httpClientAdapter = adapter,
        );

        await expectLater(
          () => webClient.post('/auth/web/login', data: <String, dynamic>{}),
          throwsA(isA<CsrfMismatchFailure>()),
        );
        expect(paths, <String>[
          '/api/v1/auth/web/login',
          '/sanctum/csrf-cookie',
        ]);
      },
    );
  });
}
