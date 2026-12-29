import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/features/app_update/data/app_update_service.dart';
import 'package:kelvin_toys/features/app_update/domain/app_update_manifest.dart';
import 'package:kelvin_toys/features/app_update/platform/platform_app_update_delegate.dart';
import 'package:kelvin_toys/features/app_update/presentation/app_update_gate.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/auth/presentation/splash_gate.dart';
import 'package:kelvin_toys/features/home/data/admin_dashboard_repository.dart';
import 'package:kelvin_toys/features/home/domain/admin_dashboard.dart';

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

class _FakeService extends AppUpdateService {
  _FakeService({
    this.results = const <AppUpdateCheckResult?>[],
    this.delay = Duration.zero,
  }) : super(
         config: AppConfig.fromRaw('https://api.example.test/api/v1'),
         platform: _FakePlatform(),
       );

  final List<AppUpdateCheckResult?> results;
  final Duration delay;
  int checkCalls = 0;

  @override
  Future<AppUpdateCheckResult?> checkForUpdate() async {
    final index = checkCalls;
    checkCalls++;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (results.isEmpty) return null;
    return results[index < results.length ? index : results.length - 1];
  }
}

class _FakeAuthRepo implements AuthRepository {
  _FakeAuthRepo(this.user, {this.delay = Duration.zero});

  UserAccount? user;
  final Duration delay;

  @override
  Future<UserAccount?> restoreSession() async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return user;
  }

  @override
  Future<UserAccount> fetchMe() async => user!;

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) async => user!;

  @override
  Future<void> logout() async {
    user = null;
  }
}

class _FakeAdminDashboardRepo implements AdminDashboardRepository {
  @override
  Future<AdminDashboardData> fetchDashboard() async {
    return AdminDashboardData.fromJson(<String, dynamic>{
      'today_sales_total': 0,
      'today_sales_count': 0,
      'month_sales_total': 0,
      'month_sales_count': 0,
      'last_7_days': <String, dynamic>{
        'total': 0,
        'count': 0,
        'daily': <dynamic>[],
      },
      'pending': <String, dynamic>{
        'draft_orders': 0,
        'confirmed_orders': 0,
        'warehouse_checklists': 0,
        'returns_waiting_inspection': 0,
      },
      'low_stock': <String, dynamic>{
        'threshold': 5,
        'count': 0,
        'items': <dynamic>[],
      },
      'top_products': <dynamic>[],
      'recent_sales': <dynamic>[],
    });
  }
}

AppUpdateCheckResult _result({bool mandatory = false}) {
  final manifest = AppUpdateManifest.fromJson(<String, dynamic>{
    'update_available': true,
    'platform': 'android',
    'latest_version_code': 13,
    'latest_version_name': '1.0.12',
    'min_supported_version_code': 0,
    'mandatory': mandatory,
    'release_notes': 'Overlay update terpusat di level aplikasi.',
    'published_at': '2026-12-25T18:20:00+07:00',
    'downloads': <String, dynamic>{
      'arm64-v8a': <String, dynamic>{
        'url': 'https://api.example.test/app-updates/app-arm64.apk?v=109',
        'sha256': 'b' * 64,
        'size_bytes': 20 * 1024 * 1024,
      },
    },
  });
  return AppUpdateCheckResult(
    manifest: manifest,
    download: manifest.downloads['arm64-v8a']!,
    installed: const InstalledAppInfo(
      versionCode: 12,
      versionName: '1.0.11',
      supportedAbis: <String>['arm64-v8a'],
      cacheDirectoryPath: '/cache',
    ),
  );
}

const _adminUser = UserAccount(
  id: 1,
  name: 'Admin Toko',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
);

Widget _pumpRealApp({
  required _FakeService service,
  required _FakeAuthRepo authRepo,
  DateTime Function()? clock,
  Duration? cooldown,
}) {
  return ProviderScope(
    overrides: [
      splashDurationProvider.overrideWithValue(Duration.zero),
      appConfigProvider.overrideWithValue(
        AppConfig.fromRaw('https://api.example.test/api/v1'),
      ),
      authRepositoryProvider.overrideWithValue(authRepo),
      adminDashboardRepositoryProvider.overrideWithValue(
        _FakeAdminDashboardRepo(),
      ),
      appUpdateServiceProvider.overrideWithValue(service),
      if (clock != null) appUpdateClockProvider.overrideWithValue(clock),
      if (cooldown != null)
        appUpdateRetryCooldownProvider.overrideWithValue(cooldown),
    ],
    child: const KelvinToysApp(),
  );
}

void main() {
  testWidgets(
    'session login: update selesai sesudah restoreSession tetap tampil di dashboard',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = _FakeService(
        results: <AppUpdateCheckResult?>[_result()],
        delay: const Duration(milliseconds: 300),
      );
      await tester.pumpWidget(
        _pumpRealApp(
          service: service,
          authRepo: _FakeAuthRepo(
            _adminUser,
            delay: const Duration(milliseconds: 50),
          ),
        ),
      );

      // Saat masih di StartupPage, overlay belum boleh muncul.
      await tester.pump();
      expect(find.text('Pembaruan Tersedia'), findsNothing);

      // Mendarat di dashboard, lalu hasil update tiba.
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Pembaruan Tersedia'), findsNothing);

      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Pembaruan Tersedia'), findsOneWidget);
      expect(service.checkCalls, 1);

      // Bertahan di atas dashboard.
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Pembaruan Tersedia'), findsOneWidget);
    },
  );

  testWidgets(
    'session login: update selesai sebelum restoreSession tetap tampil di dashboard',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = _FakeService(
        results: <AppUpdateCheckResult?>[_result()],
        delay: const Duration(milliseconds: 50),
      );
      await tester.pumpWidget(
        _pumpRealApp(
          service: service,
          authRepo: _FakeAuthRepo(
            _adminUser,
            delay: const Duration(milliseconds: 300),
          ),
        ),
      );

      // Hasil update sudah siap saat masih di StartupPage -> belum tampil.
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Pembaruan Tersedia'), findsNothing);

      // Begitu auth selesai dan mendarat di dashboard -> langsung tampil.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Pembaruan Tersedia'), findsOneWidget);
      expect(service.checkCalls, 1);
    },
  );

  testWidgets('tanpa session: overlay tampil bertahan di login', (
    tester,
  ) async {
    final service = _FakeService(results: <AppUpdateCheckResult?>[_result()]);
    await tester.pumpWidget(
      _pumpRealApp(service: service, authRepo: _FakeAuthRepo(null)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Masuk'), findsOneWidget);
    expect(find.text('Pembaruan Tersedia'), findsOneWidget);
  });

  testWidgets('Nanti menyembunyikan overlay untuk sisa sesi termasuk logout', (
    tester,
  ) async {
    final service = _FakeService(results: <AppUpdateCheckResult?>[_result()]);
    await tester.pumpWidget(
      _pumpRealApp(service: service, authRepo: _FakeAuthRepo(_adminUser)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Tersedia'), findsOneWidget);

    await tester.tap(find.text('Nanti'));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Tersedia'), findsNothing);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(KelvinToysApp)),
    );
    await container.read(authControllerProvider.notifier).logout();
    await tester.pumpAndSettle();
    expect(find.text('Masuk'), findsOneWidget);
    expect(find.text('Pembaruan Tersedia'), findsNothing);
  });

  testWidgets('mandatory: tanpa Nanti dan tidak bisa ditunda', (tester) async {
    final service = _FakeService(
      results: <AppUpdateCheckResult?>[_result(mandatory: true)],
    );
    await tester.pumpWidget(
      _pumpRealApp(service: service, authRepo: _FakeAuthRepo(_adminUser)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Wajib Tersedia'), findsOneWidget);
    expect(find.text('Nanti'), findsNothing);
    expect(find.text('Unduh & Install'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(KelvinToysApp)),
    );
    container.read(appUpdatePromptProvider.notifier).postpone();
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Wajib Tersedia'), findsOneWidget);
  });

  test('gagal cek pertama boleh dicoba ulang setelah cooldown', () async {
    var now = DateTime(2026, 12, 25, 19, 0);
    final service = _FakeService(
      results: <AppUpdateCheckResult?>[null, _result()],
    );
    final container = ProviderContainer(
      overrides: [
        splashDurationProvider.overrideWithValue(Duration.zero),
        appUpdateClockProvider.overrideWithValue(() => now),
        appUpdateRetryCooldownProvider.overrideWithValue(
          const Duration(seconds: 30),
        ),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(appUpdatePromptProvider.notifier);
    await notifier.ensureChecked(service);
    expect(service.checkCalls, 1);
    expect(container.read(appUpdatePromptProvider).result, isNull);

    // Belum lewat cooldown: tidak memanggil ulang.
    now = now.add(const Duration(seconds: 10));
    await notifier.ensureChecked(service);
    expect(service.checkCalls, 1);

    // Sudah lewat cooldown: retry dan berhasil menemukan update.
    now = now.add(const Duration(seconds: 30));
    await notifier.ensureChecked(service);
    expect(service.checkCalls, 2);
    expect(container.read(appUpdatePromptProvider).result, isNotNull);

    // Setelah update ditemukan, tidak memanggil ulang lagi.
    now = now.add(const Duration(minutes: 5));
    await notifier.ensureChecked(service);
    expect(service.checkCalls, 2);
  });
}
