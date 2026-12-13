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

      expect(find.text('Kelvin Toys'), findsOneWidget);
      expect(find.text('Belum Valid'), findsOneWidget);
      expect(find.text('Konfigurasi Tidak Valid'), findsOneWidget);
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

      expect(find.text('Terkonfigurasi'), findsOneWidget);
      expect(find.text('Periksa Koneksi'), findsOneWidget);

      await tester.tap(find.text('Periksa Koneksi'));
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsWidgets);
      expect(
        find.text('Sedang memeriksa koneksi ke backend...'),
        findsOneWidget,
      );

      completer.complete(
        const HealthStatus(service: 'kelvin-toys-api', status: 'ok'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Backend Berhasil Diakses'), findsOneWidget);
      expect(find.text('Layanan: kelvin-toys-api'), findsOneWidget);
      expect(find.text('Status: ok'), findsOneWidget);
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

      await tester.tap(find.text('Periksa Koneksi'));
      await tester.pumpAndSettle();

      expect(find.text('Koneksi Gagal'), findsOneWidget);
      expect(find.text('Timeout'), findsOneWidget);
      expect(
        find.text('Waktu tunggu koneksi ke server habis.'),
        findsOneWidget,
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

      await tester.tap(find.text('Periksa Koneksi'));
      await tester.pumpAndSettle();

      expect(find.text('Respons Server Gagal'), findsOneWidget);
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

      await tester.tap(find.text('Periksa Koneksi'));
      await tester.pumpAndSettle();

      expect(find.text('Format Respons Tidak Sesuai'), findsOneWidget);
      expect(find.text('Format Data'), findsOneWidget);
      expect(find.text('Field "data" tidak valid.'), findsOneWidget);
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

      await tester.tap(find.text('Periksa Koneksi'));
      await tester.pump();

      await tester.tap(find.text('Memeriksa Koneksi...'), warnIfMissed: false);
      await tester.pump();

      expect(callCount, 1);

      completer.complete(
        const HealthStatus(service: 'kelvin-toys-api', status: 'ok'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Backend Berhasil Diakses'), findsOneWidget);
    });
  });
}
