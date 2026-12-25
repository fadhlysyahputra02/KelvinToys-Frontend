import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/features/app_update/data/app_update_service.dart';
import 'package:kelvin_toys/features/app_update/domain/app_update_manifest.dart';
import 'package:kelvin_toys/features/app_update/platform/platform_app_update_delegate.dart';
import 'package:kelvin_toys/features/app_update/presentation/app_update_gate.dart';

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

AppUpdateCheckResult _result({bool mandatory = false}) {
  final manifest = AppUpdateManifest.fromJson(<String, dynamic>{
    'update_available': true,
    'platform': 'android',
    'latest_version_code': 12,
    'latest_version_name': '1.0.11',
    'min_supported_version_code': 0,
    'mandatory': mandatory,
    'release_notes': 'Overlay update di dashboard bila sudah login.',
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
      versionCode: 11,
      versionName: '1.0.10',
      supportedAbis: <String>['arm64-v8a'],
      cacheDirectoryPath: '/cache',
    ),
  );
}

Widget _page(String label, {bool gate = true}) {
  final scaffold = Scaffold(body: Center(child: Text(label)));
  return gate ? AppUpdateGate(child: scaffold) : scaffold;
}

Future<void> _pumpApp(
  WidgetTester tester,
  _FakeService service,
  Widget home,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appUpdateServiceProvider.overrideWithValue(service)],
      child: MaterialApp(home: home),
    ),
  );
}

void main() {
  testWidgets(
    'session login: startup berantakan, dialog bertahan di dashboard',
    (tester) async {
      final service = _FakeService(_result());
      // Splash tanpa gate, seperti StartupPage sungguhan.
      await _pumpApp(tester, service, _page('Splash', gate: false));
      await tester.pump();
      expect(find.text('Pembaruan Tersedia'), findsNothing);

      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      // Rangkaian redirect startup mengganti seluruh stack berkali-kali.
      for (var hop = 0; hop < 5; hop++) {
        navigator.pushAndRemoveUntil(
          MaterialPageRoute<void>(
            builder: (_) => _page('Redirect $hop', gate: false),
          ),
          (_) => false,
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Pembaruan Tersedia'), findsNothing);
      }
      // Mendarat di dashboard: shell bergate mount.
      navigator.pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => _page('Dashboard')),
        (_) => false,
      );
      await tester.pumpAndSettle();
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Pembaruan Tersedia'), findsOneWidget);
      // Bertahan, tidak kedip hilang.
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Pembaruan Tersedia'), findsOneWidget);
      expect(service.checkCalls, 1);
    },
  );

  testWidgets('tanpa session: dialog tampil bertahan di login', (tester) async {
    final service = _FakeService(_result());
    await _pumpApp(tester, service, _page('Splash', gate: false));
    await tester.pump();
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => _page('Login')),
      (_) => false,
    );
    await tester.pumpAndSettle();
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Pembaruan Tersedia'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Pembaruan Tersedia'), findsOneWidget);
  });

  testWidgets('Nanti tidak berulang antarhalaman bergate', (tester) async {
    final service = _FakeService(_result());
    await _pumpApp(tester, service, _page('Dashboard'));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Tersedia'), findsOneWidget);
    await tester.tap(find.text('Nanti'));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Tersedia'), findsNothing);

    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => _page('Login')),
      (_) => false,
    );
    await tester.pumpAndSettle();
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Pembaruan Tersedia'), findsNothing);
  });

  testWidgets('dua gate bersamaan tidak menggandakan dialog', (tester) async {
    final service = _FakeService(_result());
    await _pumpApp(tester, service, AppUpdateGate(child: _page('Dashboard')));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Tersedia'), findsOneWidget);
  });

  testWidgets('dialog terbuang navigasi tampil lagi di gate berikutnya', (
    tester,
  ) async {
    final service = _FakeService(_result());
    await _pumpApp(tester, service, _page('Dashboard'));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Tersedia'), findsOneWidget);

    // Logout: seluruh stack diganti halaman login bergate.
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => _page('Login')),
      (_) => false,
    );
    await tester.pumpAndSettle();
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Pembaruan Tersedia'), findsOneWidget);
  });

  testWidgets('mandatory: overlay tanpa Nanti di dashboard', (tester) async {
    final service = _FakeService(_result(mandatory: true));
    await _pumpApp(tester, service, _page('Dashboard'));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Wajib Tersedia'), findsOneWidget);
    expect(find.text('Nanti'), findsNothing);
    expect(find.text('Unduh & Install'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Pembaruan Wajib Tersedia'), findsOneWidget);
  });
}
