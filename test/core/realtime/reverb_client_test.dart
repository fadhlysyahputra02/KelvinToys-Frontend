import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_client.dart';
import 'package:kelvin_toys/core/realtime/reverb_client.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _FakeApiClient extends ApiClient {
  _FakeApiClient(this._config) : super(config: _config);

  final AppConfig _config;

  /// Respons berikutnya untuk GET /realtime-config; bila [error] terisi,
  /// request melempar error itu (mis. endpoint belum ter-deploy).
  Object? response;
  Object? error;
  final List<String> calls = <String>[];
  bool? lastNotifyAuthFailure;

  @override
  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParameters,
    bool notifyAuthFailure = true,
  }) async {
    calls.add('GET $endpoint');
    lastNotifyAuthFailure = notifyAuthFailure;
    final failure = error;
    if (failure != null) throw failure;
    return response;
  }

  AppConfig get config => _config;
}

class _FakeWebSocketSink implements WebSocketSink {
  _FakeWebSocketSink(this._inner);

  final StreamSink<dynamic> _inner;

  @override
  void add(dynamic data) => _inner.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _inner.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<dynamic> stream) => _inner.addStream(stream);

  @override
  Future<void> close([int? closeCode, String? closeReason]) => _inner.close();

  @override
  Future<void> get done => _inner.done;
}

class _FakeWebSocketChannel implements WebSocketChannel {
  _FakeWebSocketChannel({required this.stream, required this.sink});

  @override
  final Stream<dynamic> stream;

  @override
  final WebSocketSink sink;

  @override
  Future<void> get ready => Future<void>.value();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('WebSocketReverbClient key dari /realtime-config', () {
    late AppConfig config;
    late _FakeApiClient apiClient;
    late List<Uri> openedUris;
    late StreamController<dynamic> incoming;
    late StreamController<dynamic> outgoing;

    WebSocketReverbClient buildClient() {
      final client = WebSocketReverbClient(
        config: config,
        apiClient: apiClient,
        channelFactory: (uri) {
          openedUris.add(uri);
          return _FakeWebSocketChannel(
            stream: incoming.stream,
            sink: _FakeWebSocketSink(outgoing.sink),
          );
        },
      );
      addTearDown(client.dispose);
      return client;
    }

    setUp(() {
      config = AppConfig.fromRaw(
        'https://api.example.test/api/v1',
        reverbAppKey: 'key-tertanam-lama',
        reverbHost: 'api.example.test',
        reverbPort: '443',
        reverbScheme: 'wss',
      );
      apiClient = _FakeApiClient(config);
      openedUris = <Uri>[];
      incoming = StreamController<dynamic>.broadcast();
      outgoing = StreamController<dynamic>.broadcast();
      addTearDown(() async {
        await incoming.close();
        await outgoing.close();
      });
    });

    test(
      'connect memakai reverb_app_key dari endpoint mengalahkan key tertanam',
      () async {
        apiClient.response = <String, dynamic>{
          'success': true,
          'data': <String, dynamic>{'reverb_app_key': 'key-server-baru'},
        };
        final client = buildClient();

        await client.connect();

        expect(apiClient.calls, <String>['GET /realtime-config']);
        expect(apiClient.lastNotifyAuthFailure, isFalse);
        expect(openedUris, hasLength(1));
        expect(openedUris.single.path, '/app/key-server-baru');
        expect(openedUris.single.scheme, 'wss');
        expect(openedUris.single.host, 'api.example.test');
      },
    );

    test('endpoint gagal: fallback key tertanam', () async {
      apiClient.error = Exception('404 belum ter-deploy');
      final client = buildClient();

      await client.connect();

      expect(openedUris, hasLength(1));
      expect(openedUris.single.path, '/app/key-tertanam-lama');
    });

    test('respons tanpa key: fallback key tertanam', () async {
      apiClient.response = <String, dynamic>{
        'success': true,
        'data': <String, dynamic>{'reverb_app_key': '  '},
      };
      final client = buildClient();

      await client.connect();

      expect(openedUris.single.path, '/app/key-tertanam-lama');
    });

    test('key hasil fetch di-cache: reconnect saat endpoint gagal tetap '
        'memakai key server, bukan key tertanam lama', () async {
      apiClient.response = <String, dynamic>{
        'success': true,
        'data': <String, dynamic>{'reverb_app_key': 'key-server-baru'},
      };
      final client = buildClient();
      await client.connect();
      await client.disconnect();

      apiClient.error = Exception('jaringan putus');
      await client.connect();

      expect(openedUris.map((uri) => uri.path), <String>[
        '/app/key-server-baru',
        '/app/key-server-baru',
      ]);
    });

    test(
      'tanpa key tertanam pun connect jalan bila server memberi key',
      () async {
        config = AppConfig.fromRaw(
          'https://api.example.test/api/v1',
          reverbHost: 'api.example.test',
          reverbPort: '443',
          reverbScheme: 'wss',
        );
        apiClient = _FakeApiClient(config)
          ..response = <String, dynamic>{
            'success': true,
            'data': <String, dynamic>{'reverb_app_key': 'key-server-baru'},
          };
        final client = buildClient();

        await client.connect();

        expect(openedUris.single.path, '/app/key-server-baru');
        expect(client.currentState, ReverbConnectionState.connecting);
      },
    );

    test('disconnect saat fetch key berjalan membatalkan connect', () async {
      final completer = Completer<dynamic>();
      apiClient = _FakeApiClient(config);
      // Ganti get dengan versi yang menggantung sampai completer selesai.
      final hangingApi = _HangingApiClient(config, completer);
      final client = WebSocketReverbClient(
        config: config,
        apiClient: hangingApi,
        channelFactory: (uri) {
          openedUris.add(uri);
          return _FakeWebSocketChannel(
            stream: incoming.stream,
            sink: _FakeWebSocketSink(outgoing.sink),
          );
        },
      );
      addTearDown(client.dispose);

      final connecting = client.connect();
      await client.disconnect();
      completer.complete(<String, dynamic>{
        'success': true,
        'data': <String, dynamic>{'reverb_app_key': 'key-server-baru'},
      });
      await connecting;

      expect(openedUris, isEmpty);
      expect(client.currentState, ReverbConnectionState.disconnected);
    });
  });

  group('AppConfig.reverbWebSocketUriWithKey', () {
    test('mengganti key saja, host/port/scheme tetap dari konfigurasi', () {
      final config = AppConfig.fromRaw(
        'http://localhost:8000/api/v1',
        reverbAppKey: 'key-lama',
        reverbHost: '127.0.0.1',
        reverbPort: '8081',
        reverbScheme: 'ws',
      );

      expect(
        config.reverbWebSocketUriWithKey('key-baru').toString(),
        'ws://127.0.0.1:8081/app/key-baru'
        '?protocol=7&client=js&version=8.4.0&flash=false',
      );
      expect(config.reverbWebSocketUriWithKey('  '), isNull);
      expect(config.reverbWebSocketUri?.path, '/app/key-lama');
    });
  });
}

class _HangingApiClient extends ApiClient {
  _HangingApiClient(AppConfig config, this._completer) : super(config: config);

  final Completer<dynamic> _completer;

  @override
  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParameters,
    bool notifyAuthFailure = true,
  }) {
    return _completer.future;
  }
}
