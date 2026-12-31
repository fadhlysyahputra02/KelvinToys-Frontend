import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/app/router.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_client.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/core/network/platform/platform_auth_delegate.dart';
import 'package:kelvin_toys/core/widgets/app_version_label.dart';
import 'package:kelvin_toys/core/widgets/brand_logo.dart';
import 'package:kelvin_toys/features/app_update/data/app_update_service.dart';
import 'package:kelvin_toys/features/app_update/domain/app_update_manifest.dart';
import 'package:kelvin_toys/features/app_update/platform/platform_app_update_delegate.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/splash_gate.dart';
import 'package:kelvin_toys/features/home/data/admin_dashboard_repository.dart';
import 'package:kelvin_toys/features/home/domain/admin_dashboard.dart';
import 'package:kelvin_toys/features/sales_management/data/sales_management_repository.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_delete_result.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

class _FakePlatformAuthDelegate implements PlatformAuthDelegate {
  @override
  bool get usesCookieSession => false;

  String? token;

  @override
  void configureDio(dynamic dio) {}

  @override
  String? readXsrfToken() => null;

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> saveToken(String value) async {
    token = value;
  }

  @override
  Future<void> clearToken() async {
    token = null;
  }

  @override
  String? get deviceName => 'TestDevice';
}

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository({this.onRestore, this.onLogin});

  final Future<UserAccount?> Function()? onRestore;
  final Future<UserAccount> Function(String username, String password)? onLogin;

  int logoutCalls = 0;

  @override
  Future<UserAccount?> restoreSession() async {
    if (onRestore != null) return onRestore!();
    return null;
  }

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) async {
    if (onLogin != null) return onLogin!(username, password);
    throw const InvalidCredentialsFailure(message: 'Kredensial salah.');
  }

  @override
  Future<UserAccount> fetchMe() async {
    throw const UnauthenticatedFailure(message: 'Sesi berakhir.');
  }

  @override
  Future<void> logout() async {
    logoutCalls++;
  }
}

class _EmptySalesRepository implements SalesManagementRepository {
  @override
  Future<UserAccount> createSales({
    required String name,
    required String username,
    required String password,
    required bool isActive,
  }) => throw UnimplementedError();

  @override
  Future<SalesPageResult> fetchSales({
    int page = 1,
    int perPage = 15,
    String? search,
    bool? isActive,
  }) async {
    return const SalesPageResult(
      items: <UserAccount>[],
      pagination: PaginationMeta(
        currentPage: 1,
        perPage: 15,
        total: 0,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<String> resetSalesPassword({
    required int id,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<UserAccount> updateSalesName({
    required int id,
    required String name,
  }) => throw UnimplementedError();

  @override
  Future<UserAccount> updateSalesStatus({
    required int id,
    required bool isActive,
  }) => throw UnimplementedError();

  @override
  Future<SalesDeleteResult> deleteSales({required int id}) =>
      throw UnimplementedError();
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

class _FakeUpdatePlatform implements PlatformAppUpdateDelegate {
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

class _FakeUpdateService extends AppUpdateService {
  _FakeUpdateService(this.result)
    : super(
        config: AppConfig.fromRaw('https://api.example.test/api/v1'),
        platform: _FakeUpdatePlatform(),
      );

  final AppUpdateCheckResult? result;

  @override
  Future<AppUpdateCheckResult?> checkForUpdate() async => result;
}

AppUpdateCheckResult _updateResult() {
  final manifest = AppUpdateManifest.fromJson(<String, dynamic>{
    'update_available': true,
    'platform': 'android',
    'latest_version_code': 26,
    'latest_version_name': '1.0.24',
    'min_supported_version_code': 0,
    'mandatory': false,
    'release_notes': 'Splash animasi logo Kelvin Toys.',
    'published_at': '2026-12-29T16:00:00+07:00',
    'downloads': <String, dynamic>{
      'arm64-v8a': <String, dynamic>{
        'url': 'https://api.example.test/app-updates/app-arm64.apk?v=124',
        'sha256': 'b' * 64,
        'size_bytes': 20 * 1024 * 1024,
      },
    },
  });
  return AppUpdateCheckResult(
    manifest: manifest,
    download: manifest.downloads['arm64-v8a']!,
    installed: const InstalledAppInfo(
      versionCode: 25,
      versionName: '1.0.23',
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

Finder _splashGif() {
  return find.byWidgetPredicate(
    (widget) =>
        widget is Image &&
        widget.image is AssetImage &&
        (widget.image as AssetImage).assetName == splashAnimationAssetPath,
  );
}

Widget _buildApp({
  required AuthRepository authRepository,
  Duration splashDuration = splashAnimationDuration,
  String version = '1.0.24',
  AppUpdateService? updateService,
}) {
  return ProviderScope(
    overrides: [
      appConfigProvider.overrideWithValue(
        AppConfig.fromRaw('http://localhost:8000/api/v1'),
      ),
      platformAuthDelegateProvider.overrideWithValue(
        _FakePlatformAuthDelegate(),
      ),
      authRepositoryProvider.overrideWithValue(authRepository),
      salesManagementRepositoryProvider.overrideWithValue(
        _EmptySalesRepository(),
      ),
      adminDashboardRepositoryProvider.overrideWithValue(
        _FakeAdminDashboardRepo(),
      ),
      appVersionProvider.overrideWith((ref) async => version),
      splashDurationProvider.overrideWithValue(splashDuration),
      if (updateService != null)
        appUpdateServiceProvider.overrideWithValue(updateService),
    ],
    child: const KelvinToysApp(),
  );
}

void main() {
  test('durasi, asset, dan ukuran splash sesuai animasi final', () {
    expect(splashAnimationDuration, const Duration(milliseconds: 2400));
    expect(
      splashAnimationAssetPath,
      'assets/images/kelvin_toys_splash_anak_koin.gif',
    );
    expect(splashAnimationMaxSize, 240);
    expect(splashBackgroundColor, const Color(0xFFFFFFFF));
  });

  test('startup web dan Android tidak menampilkan logo lama/spinner', () {
    final index = File('web/index.html').readAsStringSync();
    expect(index, contains('rel="preload"'));
    expect(
      index,
      contains('assets/assets/images/kelvin_toys_splash_anak_koin.gif'),
    );
    expect(index, isNot(contains('kt-splash-badge')));
    expect(index, isNot(contains('kt-splash-spinner')));
    expect(index, isNot(contains('id="kt-splash"')));
    expect(index, contains('background-color: #ffffff;'));
    expect(index, isNot(contains('#be391d')));
    final colors = File(
      'android/app/src/main/res/values/colors.xml',
    ).readAsStringSync();
    expect(colors, contains('<color name="splash_background">#FFFFFF</color>'));

    for (final path in <String>[
      'android/app/src/main/res/drawable/launch_background.xml',
      'android/app/src/main/res/drawable-v21/launch_background.xml',
    ]) {
      final launch = File(path).readAsStringSync();
      expect(launch, contains('@color/splash_background'));
      expect(launch, isNot(contains('launch_logo')));
    }
    for (final path in <String>[
      'android/app/src/main/res/values-v31/styles.xml',
      'android/app/src/main/res/values-night-v31/styles.xml',
    ]) {
      final styles = File(path).readAsStringSync();
      expect(styles, contains('@android:color/transparent'));
      expect(styles, isNot(contains('launch_splash_icon')));
    }
  });

  testWidgets('splash GIF dan versi ditahan penuh sebelum lanjut ke login', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp(authRepository: _FakeAuthRepository()));
    await tester.pump();

    expect(_splashGif(), findsOneWidget);
    final image = tester.widget<Image>(_splashGif());
    expect(image.errorBuilder, isNotNull);
    final gifSize = tester.getSize(_splashGif());
    expect(gifSize.width, lessThanOrEqualTo(splashAnimationMaxSize));
    expect(gifSize.width, greaterThan(200));
    // Latar scaffold putih, GIF transparan di tengah, versi gelap di bawah.
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.backgroundColor, splashBackgroundColor);
    expect(find.text('Versi 1.0.24'), findsOneWidget);
    expect(find.textContaining('+26'), findsNothing);
    expect(find.byType(BrandLogo), findsNothing);
    expect(find.byType(Card), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Masuk'), findsNothing);

    // Sesi sudah selesai diperiksa (tidak ada sesi), tetapi animasi
    // belum selesai: tetap di splash sampai 2400 ms.
    await tester.pump(const Duration(milliseconds: 2399));
    expect(_splashGif(), findsOneWidget);
    expect(find.text('Masuk'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(_splashGif(), findsNothing);
    expect(find.text('Masuk'), findsOneWidget);
  });

  testWidgets(
    'splash ditahan sebelum dashboard dan logout tidak memutar lagi',
    (tester) async {
      final repo = _FakeAuthRepository(onRestore: () async => _adminUser);
      await tester.pumpWidget(_buildApp(authRepository: repo));
      await tester.pump();

      expect(_splashGif(), findsOneWidget);
      expect(find.text('Selamat datang kembali'), findsNothing);

      await tester.pump(splashAnimationDuration);
      await tester.pumpAndSettle();
      expect(_splashGif(), findsNothing);
      expect(find.text('Selamat datang kembali'), findsOneWidget);

      await tester.tap(find.text('Keluar'));
      await tester.pumpAndSettle();

      expect(repo.logoutCalls, 1);
      expect(find.text('Masuk'), findsOneWidget);
      expect(_splashGif(), findsNothing);
    },
  );

  testWidgets('pendingRedirect deep link dipertahankan selama splash', (
    tester,
  ) async {
    final repo = _FakeAuthRepository(
      onLogin: (username, password) async => _adminUser,
    );
    await tester.pumpWidget(_buildApp(authRepository: repo));
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(KelvinToysApp)),
    );
    container.read(appRouterProvider).go('/admin/home');
    await tester.pump();

    // Deep link selama splash tidak memotong animasi.
    expect(_splashGif(), findsOneWidget);
    expect(find.text('Masuk'), findsNothing);

    await tester.pump(splashAnimationDuration);
    await tester.pump();
    expect(find.text('Masuk'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'admin');
    await tester.enterText(find.byType(TextFormField).last, 'secret123');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Masuk'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Masuk'));
    await tester.pumpAndSettle();

    expect(find.text('Selamat datang kembali'), findsOneWidget);
    expect(container.read(appRouterProvider).state.uri.path, '/admin/home');
    expect(_splashGif(), findsNothing);
  });

  testWidgets('animasi selesai tetapi sesi belum selesai: tanpa logo lama', (
    tester,
  ) async {
    final restoreCompleter = Completer<UserAccount?>();
    final repo = _FakeAuthRepository(onRestore: () => restoreCompleter.future);
    await tester.pumpWidget(
      _buildApp(
        authRepository: repo,
        splashDuration: const Duration(milliseconds: 500),
        version: '1.0.0',
      ),
    );
    await tester.pump();
    expect(_splashGif(), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    // Tidak berulang dan tidak kembali ke logo lama/spinner.
    expect(_splashGif(), findsNothing);
    expect(find.byType(BrandLogo), findsNothing);
    expect(find.text('Memeriksa sesi pengguna...'), findsOneWidget);
    expect(find.text('Versi 1.0.0'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Masuk'), findsNothing);

    restoreCompleter.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('Masuk'), findsOneWidget);
  });

  testWidgets('error restore tampil setelah animasi dan retry tanpa replay', (
    tester,
  ) async {
    var attempts = 0;
    final repo = _FakeAuthRepository(
      onRestore: () async {
        attempts++;
        if (attempts == 1) {
          throw const NetworkConnectionFailure(
            isTimeout: false,
            message: 'Tidak dapat menghubungi server.',
          );
        }
        return _adminUser;
      },
    );
    await tester.pumpWidget(
      _buildApp(
        authRepository: repo,
        splashDuration: const Duration(milliseconds: 500),
      ),
    );
    await tester.pump();

    // Error sudah terjadi, tetapi UI error menunggu animasi selesai.
    expect(_splashGif(), findsOneWidget);
    expect(find.text('Coba Lagi'), findsNothing);

    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(_splashGif(), findsNothing);
    expect(find.text('Koneksi Gagal'), findsOneWidget);
    expect(find.text('Coba Lagi'), findsOneWidget);
    expect(find.text('Versi 1.0.24'), findsOneWidget);

    await tester.tap(find.text('Coba Lagi'));
    await tester.pump();
    expect(_splashGif(), findsNothing);

    await tester.pumpAndSettle();
    expect(find.text('Selamat datang kembali'), findsOneWidget);
  });

  testWidgets('dialog update tampil di atas splash lalu bertahan', (
    tester,
  ) async {
    final repo = _FakeAuthRepository(onRestore: () async => _adminUser);
    await tester.pumpWidget(
      _buildApp(
        authRepository: repo,
        updateService: _FakeUpdateService(_updateResult()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Auth sudah mendarat dan update ditemukan: overlay terpusat
    // tampil di atas splash yang masih berjalan.
    expect(_splashGif(), findsOneWidget);
    expect(find.text('Pembaruan Tersedia'), findsOneWidget);
    expect(find.text('Selamat datang kembali'), findsNothing);

    await tester.pump(const Duration(milliseconds: 2540));
    await tester.pump();

    expect(_splashGif(), findsNothing);
    expect(find.text('Pembaruan Tersedia'), findsOneWidget);
    expect(find.text('Selamat datang kembali'), findsOneWidget);

    await tester.tap(find.text('Nanti'));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Tersedia'), findsNothing);
  });
}
