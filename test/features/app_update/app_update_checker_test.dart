import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/features/app_update/data/app_update_service.dart';
import 'package:kelvin_toys/features/app_update/domain/app_update_manifest.dart';
import 'package:kelvin_toys/features/app_update/platform/platform_app_update_delegate.dart';
import 'package:kelvin_toys/features/app_update/presentation/app_update_checker.dart';

class _FakePlatform implements PlatformAppUpdateDelegate {
  @override
  bool get isSupported => true;

  @override
  Future<InstalledAppInfo?> installedInfo() async => null;

  @override
  Future<String> downloadApk(
    AppUpdateDownload download, {
    required String cacheDirectoryPath,
    required String fileName,
    void Function(double? progress)? onProgress,
  }) async => '/cache/app-updates/kelvin-toys.apk';

  @override
  Future<bool> canInstallPackages() async => true;

  @override
  Future<void> openInstallPermissionSettings() async {}

  @override
  Future<void> installApk(String path) async {}
}

/// Manifest returns instantly, like a fast network during splash.
class _FakeService extends AppUpdateService {
  _FakeService(this.result)
    : super(
        config: AppConfig.fromRaw('https://api.example.test/api/v1'),
        platform: _FakePlatform(),
      );

  final AppUpdateCheckResult result;
  int checkCalls = 0;

  @override
  Future<AppUpdateCheckResult?> checkForUpdate() async {
    checkCalls++;
    return result;
  }
}

AppUpdateCheckResult _result() {
  final manifest = AppUpdateManifest.fromJson(<String, dynamic>{
    'update_available': true,
    'platform': 'android',
    'latest_version_code': 4,
    'latest_version_name': '1.0.3',
    'min_supported_version_code': 0,
    'mandatory': false,
    'release_notes': 'Uji update in-app versi 1.0.3.',
    'published_at': '2026-12-25T17:36:00+07:00',
    'downloads': <String, dynamic>{
      'arm64-v8a': <String, dynamic>{
        'url': 'https://api.example.test/app-updates/app-arm64.apk',
        'sha256': 'b' * 64,
        'size_bytes': 20 * 1024 * 1024,
      },
    },
  });
  return AppUpdateCheckResult(
    manifest: manifest,
    download: manifest.downloads['arm64-v8a']!,
    installed: const InstalledAppInfo(
      versionCode: 3,
      versionName: '1.0.2',
      supportedAbis: <String>['arm64-v8a'],
      cacheDirectoryPath: '/cache',
    ),
  );
}

void main() {
  testWidgets('dialog menunggu auth selesai, lalu bertahan di atas dashboard', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    final checker = AppUpdateChecker();
    final service = _FakeService(_result());
    // Auth still restoring: splash is on screen.
    final authSettled = Completer<void>();

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const Scaffold(body: Center(child: Text('Splash'))),
      ),
    );

    unawaited(
      checker.checkOnce(
        contextProvider: () => navigatorKey.currentContext,
        service: service,
        readyToShow: authSettled.future,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Manifest already back, but no dialog while startup runs:
    // shown now it would be discarded by the redirect.
    expect(service.checkCalls, 1);
    expect(find.text('Pembaruan Tersedia'), findsNothing);

    // Auth restored: splash -> dashboard redirect, then ready.
    unawaited(
      navigatorKey.currentState!.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) =>
              const Scaffold(body: Center(child: Text('Dashboard'))),
        ),
      ),
    );
    authSettled.complete();
    await tester.pumpAndSettle();

    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Pembaruan Tersedia'), findsOneWidget);
    expect(find.textContaining('versi 1.0.3'), findsWidgets);

    // Postponing closes it, and the once-per-session guard keeps it
    // from reappearing.
    await tester.tap(find.text('Nanti'));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Tersedia'), findsNothing);

    await checker.checkOnce(
      contextProvider: () => navigatorKey.currentContext,
      service: service,
      readyToShow: authSettled.future,
    );
    await tester.pumpAndSettle();
    expect(service.checkCalls, 1);
    expect(find.text('Pembaruan Tersedia'), findsNothing);
  });

  testWidgets(
    'sudah login: dialog terbuang redirect dashboard tampil lagi dan bertahan',
    (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      final checker = AppUpdateChecker();
      final service = _FakeService(_result());
      final authSettled = Completer<void>();

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: const Scaffold(body: Center(child: Text('Splash'))),
        ),
      );

      unawaited(
        checker.checkOnce(
          contextProvider: () => navigatorKey.currentContext,
          service: service,
          readyToShow: authSettled.future,
        ),
      );
      await tester.pump();

      // Session aktif: auth selesai lebih dulu, dialog tampil, lalu
      // redirect go_router mengganti seluruh stack ke dashboard dan
      // membuang route dialog (perilaku perangkat nyata 1.0.4).
      authSettled.complete();
      await tester.pumpAndSettle();
      expect(find.text('Pembaruan Tersedia'), findsOneWidget);

      unawaited(
        navigatorKey.currentState!.pushAndRemoveUntil(
          MaterialPageRoute<void>(
            builder: (_) =>
                const Scaffold(body: Center(child: Text('Dashboard'))),
          ),
          (route) => false,
        ),
      );
      await tester.pumpAndSettle();

      // Dialog harus kembali di atas dashboard tanpa logout.
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Pembaruan Tersedia'), findsOneWidget);

      await tester.tap(find.text('Nanti'));
      await tester.pumpAndSettle();
      expect(find.text('Pembaruan Tersedia'), findsNothing);
      expect(service.checkCalls, 1);
    },
  );

  testWidgets('belum login: dialog tampil bertahan di halaman login', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    final checker = AppUpdateChecker();
    final service = _FakeService(_result());
    final authSettled = Completer<void>();

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const Scaffold(body: Center(child: Text('Splash'))),
      ),
    );

    unawaited(
      checker.checkOnce(
        contextProvider: () => navigatorKey.currentContext,
        service: service,
        readyToShow: authSettled.future,
      ),
    );
    await tester.pump();
    expect(find.text('Pembaruan Tersedia'), findsNothing);

    unawaited(
      navigatorKey.currentState!.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Center(child: Text('Login'))),
        ),
      ),
    );
    authSettled.complete();
    await tester.pumpAndSettle();

    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Pembaruan Tersedia'), findsOneWidget);

    await tester.tap(find.text('Nanti'));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Tersedia'), findsNothing);
  });
}
