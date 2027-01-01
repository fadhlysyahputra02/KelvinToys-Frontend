import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/core/theme/app_theme.dart';
import 'package:kelvin_toys/features/connection/data/connection_repository.dart';
import 'package:kelvin_toys/features/connection/domain/health_status.dart';
import 'package:kelvin_toys/features/connection/presentation/connection_page.dart';

class _FakeConnectionRepository implements ConnectionRepository {
  _FakeConnectionRepository(this._handler);

  final Future<HealthStatus> Function() _handler;

  @override
  Future<HealthStatus> checkHealth() => _handler();
}

Widget _buildTestApp({
  required AppConfig config,
  required ConnectionRepository repository,
}) {
  return ProviderScope(
    overrides: [
      appConfigProvider.overrideWithValue(config),
      connectionRepositoryProvider.overrideWithValue(repository),
    ],
    child: MaterialApp(theme: AppTheme.light(), home: const ConnectionPage()),
  );
}

Future<void> _tapCheckButton(WidgetTester tester) async {
  final button = find.widgetWithText(FilledButton, 'Periksa Koneksi');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
}

void main() {
  group('ConnectionPage', () {
    testWidgets('shows configuration error when API_BASE_URL is empty', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          config: AppConfig.fromRaw(''),
          repository: _FakeConnectionRepository(
            () async =>
                const HealthStatus(service: 'kelvin-toys-api', status: 'ok'),
          ),
        ),
      );

      expect(find.text('Periksa Koneksi'), findsOneWidget);
      expect(find.text('Koneksi Bermasalah'), findsOneWidget);
      expect(find.text('Belum Valid'), findsWidgets);
      expect(
        find.textContaining('API_BASE_URL belum dikonfigurasi'),
        findsWidgets,
      );
    });

    testWidgets('shows loading indicator then success status', (tester) async {
      final completer = Completer<HealthStatus>();

      await tester.pumpWidget(
        _buildTestApp(
          config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
          repository: _FakeConnectionRepository(() => completer.future),
        ),
      );

      expect(find.text('Belum Diperiksa'), findsWidgets);
      expect(find.text('Aplikasi'), findsOneWidget);
      expect(find.text('Server'), findsOneWidget);
      expect(find.text('Layanan API'), findsOneWidget);
      expect(find.text('Periksa Koneksi'), findsWidgets);

      await _tapCheckButton(tester);
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsWidgets);
      expect(find.text('Memeriksa Koneksi'), findsOneWidget);

      completer.complete(
        const HealthStatus(service: 'kelvin-toys-api', status: 'ok'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Koneksi Sehat'), findsOneWidget);
      expect(find.text('Terhubung'), findsOneWidget);
      expect(find.text('Sehat'), findsOneWidget);
      expect(find.text('Periksa Lagi'), findsOneWidget);
      // Detail teknis tersembunyi sampai dibuka.
      await tester.ensureVisible(find.text('Detail teknis'));
      await tester.tap(find.text('Detail teknis'));
      await tester.pumpAndSettle();
      expect(find.text('kelvin-toys-api'), findsOneWidget);
      expect(find.text('ok'), findsOneWidget);
      expect(
        find.text('http://localhost:8000/api/v1'),
        findsOneWidget,
      );
    });

    testWidgets('shows network failure and retry button', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
          repository: _FakeConnectionRepository(() async {
            throw const NetworkConnectionFailure(
              isTimeout: true,
              message: 'Waktu tunggu koneksi ke server habis.',
            );
          }),
        ),
      );

      await _tapCheckButton(tester);
      await tester.pumpAndSettle();

      expect(find.text('Koneksi Bermasalah'), findsOneWidget);
      expect(find.text('Tidak Terjangkau'), findsOneWidget);
      expect(find.text('Timeout'), findsOneWidget);
      expect(
        find.text('Waktu tunggu koneksi ke server habis.'),
        findsWidgets,
      );
      expect(find.text('Coba Lagi'), findsWidgets);
    });

    testWidgets('shows HTTP failure details', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
          repository: _FakeConnectionRepository(() async {
            throw const HttpResponseFailure(
              statusCode: 500,
              message: 'Server mengembalikan respons gagal (HTTP 500).',
            );
          }),
        ),
      );

      await _tapCheckButton(tester);
      await tester.pumpAndSettle();

      expect(find.text('Koneksi Bermasalah'), findsOneWidget);
      // Server menjawab, jadi baris Server tetap Terhubung.
      expect(find.text('Terhubung'), findsOneWidget);
      expect(find.text('HTTP 500'), findsOneWidget);
    });

    testWidgets('shows invalid response format failure', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          config: AppConfig.fromRaw('http://localhost:8000/api/v1'),
          repository: _FakeConnectionRepository(() async {
            throw const InvalidResponseFormatFailure(
              message: 'Field "data" tidak valid.',
            );
          }),
        ),
      );

      await _tapCheckButton(tester);
      await tester.pumpAndSettle();

      expect(find.text('Koneksi Bermasalah'), findsOneWidget);
      expect(find.text('Format Data'), findsOneWidget);
      expect(find.text('Field "data" tidak valid.'), findsWidgets);
    });

    testWidgets('fits narrow phone width without cropping', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _buildTestApp(
          config: AppConfig.fromRaw(
            'https://dev-api.kelvintoys.web.id/api/v1',
            envNamespace: 'development',
          ),
          repository: _FakeConnectionRepository(
            () async =>
                const HealthStatus(service: 'kelvin-toys-api', status: 'ok'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('DEV'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      final button = find.widgetWithText(FilledButton, 'Periksa Koneksi');
      expect(tester.getRect(button).right, lessThanOrEqualTo(360));
    });

    testWidgets('does not send duplicate requests while loading', (
      tester,
    ) async {
      var callCount = 0;
      final completer = Completer<HealthStatus>();

      await tester.pumpWidget(
        _buildTestApp(
          config: AppConfig.fromRaw('http://127.0.0.1:8000/api/v1'),
          repository: _FakeConnectionRepository(() {
            callCount++;
            return completer.future;
          }),
        ),
      );

      await _tapCheckButton(tester);
      await tester.pump();

      await tester.tap(find.text('Memeriksa Koneksi...'), warnIfMissed: false);
      await tester.pump();

      expect(callCount, 1);

      completer.complete(
        const HealthStatus(service: 'kelvin-toys-api', status: 'ok'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Koneksi Sehat'), findsOneWidget);
    });
  });
}
