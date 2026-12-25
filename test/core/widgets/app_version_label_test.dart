import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/theme/app_theme.dart';
import 'package:kelvin_toys/core/widgets/app_version_label.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/auth/presentation/login_page.dart';
import 'package:kelvin_toys/features/settings/presentation/admin_settings_page.dart';

class _FakeUnauthenticatedController extends AuthController {
  @override
  AuthState build() => const AuthUnauthenticated();
}

class _FakeAdminController extends AuthController {
  @override
  AuthState build() {
    return const AuthAuthenticated(
      UserAccount(
        id: 1,
        name: 'Admin Toko',
        username: 'admin',
        role: UserRole.administrator,
        isActive: true,
      ),
    );
  }
}

void main() {
  Future<void> pumpPage(
    WidgetTester tester, {
    required Widget page,
    required AuthController Function() authController,
  }) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(authController),
          appVersionProvider.overrideWith((ref) async => '1.0.1'),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('halaman login menampilkan versi tanpa nomor build', (
    tester,
  ) async {
    await pumpPage(
      tester,
      page: const LoginPage(),
      authController: _FakeUnauthenticatedController.new,
    );

    expect(find.text('Versi 1.0.1'), findsOneWidget);
    expect(find.textContaining('+2'), findsNothing);
    // Label harus di dalam kartu login, tepat di bawah tombol Masuk,
    // supaya langsung terlihat tanpa scroll.
    expect(
      find.ancestor(of: find.text('Versi 1.0.1'), matching: find.byType(Card)),
      findsOneWidget,
    );
    final masukY = tester.getCenter(find.text('Masuk')).dy;
    final versiY = tester.getCenter(find.text('Versi 1.0.1')).dy;
    final periksaY = tester.getCenter(find.text('Periksa Koneksi Backend')).dy;
    expect(versiY, greaterThan(masukY));
    expect(versiY, lessThan(periksaY));
  });

  testWidgets('halaman pengaturan menampilkan versi tanpa nomor build', (
    tester,
  ) async {
    await pumpPage(
      tester,
      page: const AdminSettingsPage(),
      authController: _FakeAdminController.new,
    );

    expect(find.text('Versi Aplikasi'), findsOneWidget);
    expect(find.text('Versi 1.0.1'), findsOneWidget);
    expect(find.textContaining('+2'), findsNothing);
  });

  test('parseVersionJson mengambil versi tanpa nomor build', () {
    expect(
      parseVersionJson({
        'app_name': 'kelvin_toys',
        'version': '1.0.1',
        'build_number': '2',
        'package_name': 'kelvin_toys',
      }),
      '1.0.1',
    );
    expect(
      parseVersionJson('{"version":"1.0.1+2","build_number":"2"}'),
      '1.0.1',
    );
    expect(parseVersionJson({'build_number': '2'}), isNull);
    expect(parseVersionJson('bukan json'), isNull);
    expect(parseVersionJson(null), isNull);
  });

  test('versionJsonUri memuat cache-buster berbasis waktu', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1766640000000);
    final uri = versionJsonUri(
      base: Uri.parse('https://dev.kelvintoys.web.id/masuk'),
      now: now,
    );
    expect(uri.scheme, 'https');
    expect(uri.host, 'dev.kelvintoys.web.id');
    expect(uri.path, '/version.json');
    expect(uri.queryParameters['v'], '1766640000000');

    // Waktu berbeda menghasilkan URL berbeda, jadi cache lama
    // version.json tidak pernah dipakai ulang setelah deploy.
    final later = versionJsonUri(
      base: Uri.parse('https://dev.kelvintoys.web.id/masuk'),
      now: now.add(const Duration(minutes: 1)),
    );
    expect(later, isNot(uri));
  });

  testWidgets('label versi tersembunyi bila versi gagal dibaca', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appVersionProvider.overrideWith((ref) async => null)],
        child: const MaterialApp(home: Scaffold(body: AppVersionLabel())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Versi'), findsNothing);
  });
}
