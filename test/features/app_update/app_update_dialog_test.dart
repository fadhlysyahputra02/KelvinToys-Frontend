import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/features/app_update/data/app_update_service.dart';
import 'package:kelvin_toys/features/app_update/platform/platform_app_update_delegate.dart';
import 'package:kelvin_toys/features/app_update/domain/app_update_manifest.dart';
import 'package:kelvin_toys/features/app_update/presentation/app_update_gate.dart';
import 'package:kelvin_toys/features/app_update/presentation/app_update_dialog.dart';

class _FakeActions implements AppUpdateActions {
  bool canInstall = true;
  int downloadCalls = 0;
  int installCalls = 0;
  int openSettingsCalls = 0;
  AppUpdateException? downloadError;

  /// When set, download stays in the downloading phase until completed.
  Completer<String>? downloadGate;

  @override
  Future<bool> canInstallPackages() async => canInstall;

  @override
  Future<void> openInstallPermissionSettings() async {
    openSettingsCalls++;
  }

  @override
  Future<String> download(
    AppUpdateCheckResult result, {
    void Function(double? progress)? onProgress,
  }) async {
    downloadCalls++;
    onProgress?.call(0.49);
    final gate = downloadGate;
    if (gate != null) return gate.future;
    final error = downloadError;
    if (error != null) throw error;
    onProgress?.call(1.0);
    return '/cache/app-updates/kelvin-toys.apk';
  }

  @override
  Future<void> install(String path) async {
    installCalls++;
  }
}

AppUpdateCheckResult _result({
  bool mandatory = false,
  int minSupported = 2,
  int installed = 2,
  String installedName = '1.0.1',
  int latestCode = 3,
  String latestName = '1.0.2',
}) {
  final manifest = AppUpdateManifest.fromJson(<String, dynamic>{
    'update_available': true,
    'platform': 'android',
    'latest_version_code': latestCode,
    'latest_version_name': latestName,
    'min_supported_version_code': minSupported,
    'mandatory': mandatory,
    'release_notes': '- Perbaikan cetak struk',
    'published_at': '2026-12-22T10:00:00+07:00',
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
    installed: InstalledAppInfo(
      versionCode: installed,
      versionName: installedName,
      supportedAbis: const <String>['arm64-v8a'],
      cacheDirectoryPath: '/cache',
    ),
  );
}

/// Hosts the card as an in-tree overlay exactly like AppUpdateGate:
/// Stack + dark barrier + card, no Navigator route.
Widget _host(AppUpdateCheckResult result, _FakeActions actions) {
  var visible = false;
  return MaterialApp(
    home: StatefulBuilder(
      builder: (context, setState) => Scaffold(
        body: Stack(
          children: [
            Center(
              child: FilledButton(
                onPressed: () => setState(() => visible = true),
                child: const Text('Buka'),
              ),
            ),
            if (visible)
              Positioned.fill(
                child: ColoredBox(
                  color: Colors.black54,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: AppUpdateDialog(
                        result: result,
                        actions: actions,
                        onPostpone: () => setState(() => visible = false),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('dialog opsional tampil dengan versi, catatan, dan Nanti', (
    tester,
  ) async {
    await tester.pumpWidget(_host(_result(), _FakeActions()));
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();

    expect(find.text('Pembaruan Tersedia'), findsOneWidget);
    expect(find.text('1.0.2'), findsOneWidget);
    expect(find.text('1.0.1'), findsOneWidget);
    expect(find.text('Terpasang'), findsOneWidget);
    expect(find.text('Terbaru'), findsOneWidget);
    expect(find.textContaining('Ukuran unduhan'), findsOneWidget);
    expect(find.text('Catatan rilis'), findsOneWidget);
    expect(find.text('- Perbaikan cetak struk'), findsOneWidget);
    expect(find.text('Nanti'), findsOneWidget);
    expect(find.text('Unduh & Install'), findsOneWidget);
  });

  testWidgets('Nanti menutup dialog opsional', (tester) async {
    await tester.pumpWidget(_host(_result(), _FakeActions()));
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nanti'));
    await tester.pumpAndSettle();

    expect(find.text('Pembaruan Tersedia'), findsNothing);
  });

  testWidgets('mandatory: tanpa Nanti dan tidak bisa ditutup dari luar', (
    tester,
  ) async {
    await tester.pumpWidget(_host(_result(mandatory: true), _FakeActions()));
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();

    expect(find.text('Pembaruan Wajib Tersedia'), findsOneWidget);
    expect(find.text('Nanti'), findsNothing);
    expect(find.text('Unduh & Install'), findsOneWidget);

    // Ketuk di luar dialog: mandatory tidak boleh tertutup.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan Wajib Tersedia'), findsOneWidget);
  });

  testWidgets('di bawah min_supported juga mandatory', (tester) async {
    await tester.pumpWidget(_host(_result(minSupported: 3), _FakeActions()));
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();

    expect(find.text('Pembaruan Wajib Tersedia'), findsOneWidget);
    expect(find.text('Nanti'), findsNothing);
  });

  testWidgets('Unduh & Install mengunduh lalu membuka installer', (
    tester,
  ) async {
    final actions = _FakeActions();
    await tester.pumpWidget(_host(_result(), actions));
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unduh & Install'));
    await tester.pumpAndSettle();

    expect(actions.downloadCalls, 1);
    expect(actions.installCalls, 1);
    expect(find.text('Install'), findsOneWidget);
  });

  testWidgets('izin install belum ada: diarahkan ke Pengaturan', (
    tester,
  ) async {
    final actions = _FakeActions()..canInstall = false;
    await tester.pumpWidget(_host(_result(), actions));
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unduh & Install'));
    await tester.pumpAndSettle();

    expect(actions.downloadCalls, 0);
    expect(find.text('Buka Pengaturan'), findsOneWidget);
    expect(find.text('Lanjutkan'), findsOneWidget);

    await tester.ensureVisible(find.text('Buka Pengaturan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buka Pengaturan'));
    await tester.pumpAndSettle();
    expect(actions.openSettingsCalls, 1);

    // Setelah izin diberikan, Lanjutkan meneruskan unduhan.
    actions.canInstall = true;
    await tester.ensureVisible(find.text('Lanjutkan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lanjutkan'));
    await tester.pumpAndSettle();
    expect(actions.downloadCalls, 1);
    expect(actions.installCalls, 1);
  });

  testWidgets('error unduhan tampil bahasa Indonesia dan bisa dicoba lagi', (
    tester,
  ) async {
    final actions = _FakeActions()
      ..downloadError = const AppUpdateException(
        'checksum_tidak_cocok',
        'File pembaruan tidak lolos verifikasi keamanan (SHA-256 tidak '
            'cocok), jadi pembaruan dibatalkan.',
      );
    await tester.pumpWidget(_host(_result(), actions));
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unduh & Install'));
    await tester.pumpAndSettle();

    expect(find.textContaining('SHA-256 tidak cocok'), findsOneWidget);
    expect(find.text('Coba Lagi'), findsOneWidget);
    expect(actions.installCalls, 0);
  });

  testWidgets(
    'lebar 360: versi penuh simetris, unduhan persen tunggal font wajar',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final actions = _FakeActions()..downloadGate = Completer<String>();
      await tester.pumpWidget(
        _host(
          _result(
            installed: 16,
            installedName: '1.0.15',
            latestCode: 17,
            latestName: '1.0.16',
          ),
          actions,
        ),
      );
      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();

      // Full numbers, no ellipsis, symmetric pills inside the screen.
      expect(find.text('1.0.15'), findsOneWidget);
      expect(find.text('1.0.16'), findsOneWidget);
      expect(find.textContaining('…'), findsNothing);
      final installedRect = tester.getRect(find.text('Terpasang'));
      final latestRect = tester.getRect(find.text('Terbaru'));
      expect(installedRect.center.dx, lessThan(180));
      expect(latestRect.center.dx, greaterThan(180));
      expect(
        (180 - installedRect.center.dx) - (latestRect.center.dx - 180),
        closeTo(0, 1),
      );
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('Unduh & Install'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unduh & Install'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Percent shown exactly once, label and percent at normal sizes.
      expect(find.text('Mengunduh pembaruan…'), findsOneWidget);
      expect(find.text('49%'), findsOneWidget);
      expect(find.textContaining('49%'), findsOneWidget);
      final label = tester.widget<Text>(find.text('Mengunduh pembaruan…'));
      final percent = tester.widget<Text>(find.text('49%'));
      expect(label.style?.fontSize, lessThanOrEqualTo(16));
      expect(percent.style?.fontSize, lessThanOrEqualTo(16));
      expect(
        tester.getSize(find.text('Mengunduh pembaruan…')).height,
        lessThan(30),
      );
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);

      actions.downloadGate!.complete('/cache/app-updates/kelvin-toys.apk');
      await tester.pumpAndSettle();
      expect(actions.installCalls, 1);
    },
  );

  test('prompt unsupported tidak mengecek endpoint', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(appUpdatePromptProvider.notifier);
    final service = _UnsupportedService();
    await notifier.ensureChecked(service);
    await notifier.ensureChecked(service);
    final state = container.read(appUpdatePromptProvider);
    expect(service.checkCalls, 0);
    expect(state.result, isNull);
    expect(state.postponed, isFalse);
  });
}

class _UnsupportedService extends AppUpdateService {
  _UnsupportedService()
    : super(
        config: AppConfig.fromRaw('https://api.example.test/api/v1'),
        platform: createPlatformAppUpdateDelegate(),
      );

  int checkCalls = 0;

  @override
  bool get isSupported => false;

  @override
  Future<AppUpdateCheckResult?> checkForUpdate() async {
    checkCalls++;
    return null;
  }
}
