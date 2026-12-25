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
    'latest_version_code': 8,
    'latest_version_name': '1.0.7',
    'min_supported_version_code': 0,
    'mandatory': false,
    'release_notes': 'Dialog update tampil meski sudah login.',
    'published_at': '2026-12-25T18:10:00+07:00',
    'downloads': <String, dynamic>{
      'arm64-v8a': <String, dynamic>{
        'url': 'https://api.example.test/app-updates/app-arm64.apk?v=107',
        'sha256': 'b' * 64,
        'size_bytes': 20 * 1024 * 1024,
      },
    },
  });
  return AppUpdateCheckResult(
    manifest: manifest,
    download: manifest.downloads['arm64-v8a']!,
    installed: const InstalledAppInfo(
      versionCode: 7,
      versionName: '1.0.6',
      supportedAbis: <String>['arm64-v8a'],
      cacheDirectoryPath: '/cache',
    ),
  );
}

/// Simulates the router during startup: a mutable location plus a
/// change notifier, like go_router's routerDelegate.
class _FakeRouter extends ChangeNotifier {
  String location = '/startup';

  void go(String next) {
    location = next;
    notifyListeners();
  }
}

void main() {
  testWidgets(
    'sudah login: dialog tidak tampil selama rangkaian redirect startup, '
    'lalu tampil sekali dan bertahan di dashboard setelah route stabil',
    (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      final checker = AppUpdateChecker();
      final service = _FakeService(_result());
      final router = _FakeRouter();
      var authSettled = false;
      final waiter = StableRouteWaiter(
        routeChanges: router,
        currentLocation: () => router.location,
        isAuthSettled: () => authSettled,
      );
      addTearDown(waiter.dispose);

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
          readyToShow: waiter.future,
        ),
      );
      await tester.pump();
      expect(service.checkCalls, 1);
      expect(find.text('Pembaruan Tersedia'), findsNothing);

      // Session aktif pulih cepat, tetapi rangkaian redirect startup
      // di perangkat nyata panjang: splash -> beberapa penggantian
      // stack berturut-turut sebelum dashboard mendarat. Dialog
      // tidak boleh tampil sama sekali selama rangkaian ini (dua
      // strategi sebelumnya tampil di sini lalu terbuang).
      authSettled = true;
      waiter.poke();

      final chain = <String>[
        '/admin',
        '/admin/beranda',
        '/admin',
        '/admin/dashboard',
        '/admin',
      ];
      for (final location in chain) {
        router.go(location);
        unawaited(
          navigatorKey.currentState!.pushAndRemoveUntil(
            MaterialPageRoute<void>(
              builder: (_) =>
                  const Scaffold(body: Center(child: Text('Dashboard'))),
            ),
            (route) => false,
          ),
        );
        // Each hop lands well inside the 600ms quiet period, so the
        // debounce keeps restarting.
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.text('Pembaruan Tersedia'),
          findsNothing,
          reason: 'dialog tampil selama startup di $location',
        );
        expect(waiter.isStable, isFalse);
      }

      // Route finally quiet: after the quiet period the dialog
      // appears once, over the dashboard, and stays.
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(waiter.isStable, isTrue);
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Pembaruan Tersedia'), findsOneWidget);
      expect(find.textContaining('versi 1.0.7'), findsWidgets);

      // Later navigation does not resurrect it after "Nanti", and
      // the once-per-session guard holds.
      await tester.tap(find.text('Nanti'));
      await tester.pumpAndSettle();
      expect(find.text('Pembaruan Tersedia'), findsNothing);

      router.go('/admin/barang');
      await tester.pump(const Duration(seconds: 1));
      await checker.checkOnce(
        contextProvider: () => navigatorKey.currentContext,
        service: service,
        readyToShow: waiter.future,
      );
      await tester.pumpAndSettle();
      expect(service.checkCalls, 1);
      expect(find.text('Pembaruan Tersedia'), findsNothing);
    },
  );

  testWidgets('belum login: dialog tampil bertahan di halaman login', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    final checker = AppUpdateChecker();
    final service = _FakeService(_result());
    final router = _FakeRouter();
    var authSettled = false;
    final waiter = StableRouteWaiter(
      routeChanges: router,
      currentLocation: () => router.location,
      isAuthSettled: () => authSettled,
    );
    addTearDown(waiter.dispose);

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
        readyToShow: waiter.future,
      ),
    );
    await tester.pump();
    expect(find.text('Pembaruan Tersedia'), findsNothing);

    // Auth selesai tanpa sesi: splash -> login, lalu tenang.
    authSettled = true;
    waiter.poke();
    router.go('/masuk');
    unawaited(
      navigatorKey.currentState!.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Center(child: Text('Login'))),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Pembaruan Tersedia'), findsNothing);

    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Pembaruan Tersedia'), findsOneWidget);

    await tester.tap(find.text('Nanti'));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Tersedia'), findsNothing);
  });

  testWidgets('auth belum selesai: route non-startup pun tidak memicu dialog', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    final checker = AppUpdateChecker();
    final service = _FakeService(_result());
    final router = _FakeRouter()..location = '/admin';
    final waiter = StableRouteWaiter(
      routeChanges: router,
      currentLocation: () => router.location,
      isAuthSettled: () => false,
    );
    addTearDown(waiter.dispose);

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const Scaffold(body: Center(child: Text('Dashboard'))),
      ),
    );

    unawaited(
      checker.checkOnce(
        contextProvider: () => navigatorKey.currentContext,
        service: service,
        readyToShow: waiter.future,
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(waiter.isStable, isFalse);
    expect(find.text('Pembaruan Tersedia'), findsNothing);
  });
}
