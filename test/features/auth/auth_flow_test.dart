import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/app/router.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_client.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/core/network/platform/platform_auth_delegate.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/splash_gate.dart';
import 'package:kelvin_toys/features/sales_management/data/sales_management_repository.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_delete_result.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

class _FakePlatformAuthDelegate implements PlatformAuthDelegate {
  _FakePlatformAuthDelegate();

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

  int loginCalls = 0;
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
    loginCalls++;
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

const _adminUser = UserAccount(
  id: 1,
  name: 'Admin Toko',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
);

const _salesUser = UserAccount(
  id: 2,
  name: 'Budi Sales',
  username: 'budi_sales',
  role: UserRole.sales,
  isActive: true,
);

Widget _buildApp({
  required AuthRepository authRepository,
  PlatformAuthDelegate? platformDelegate,
}) {
  return ProviderScope(
    overrides: [
      splashDurationProvider.overrideWithValue(Duration.zero),
      appConfigProvider.overrideWithValue(
        AppConfig.fromRaw('http://localhost:8000/api/v1'),
      ),
      platformAuthDelegateProvider.overrideWithValue(
        platformDelegate ?? _FakePlatformAuthDelegate(),
      ),
      authRepositoryProvider.overrideWithValue(authRepository),
      salesManagementRepositoryProvider.overrideWithValue(
        _EmptySalesRepository(),
      ),
    ],
    child: const KelvinToysApp(),
  );
}

void main() {
  group('Auth flow, routing, and session handling', () {
    testWidgets(
      'validates required login fields and toggles password visibility',
      (tester) async {
        await tester.pumpWidget(
          _buildApp(authRepository: _FakeAuthRepository()),
        );
        await tester.pumpAndSettle();

        expect(find.text('Masuk'), findsOneWidget);

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();

        expect(find.text('Username wajib diisi.'), findsOneWidget);
        expect(find.text('Password wajib diisi.'), findsOneWidget);

        final passwordField = tester.widget<EditableText>(
          find.byType(EditableText).last,
        );
        expect(passwordField.obscureText, isTrue);

        await tester.tap(find.byIcon(Icons.visibility_outlined));
        await tester.pump();

        final revealedField = tester.widget<EditableText>(
          find.byType(EditableText).last,
        );
        expect(revealedField.obscureText, isFalse);
      },
    );

    testWidgets(
      'disables submit button during login and prevents duplicate submits',
      (tester) async {
        // Dashboard admin sesudah login butuh layar cukup tinggi agar
        // menu Akun Karyawan ikut terbangun (bukan di bawah fold).
        tester.view.physicalSize = const Size(1280, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final completer = Completer<UserAccount>();
        final repo = _FakeAuthRepository(
          onLogin: (username, password) => completer.future,
        );

        await tester.pumpWidget(_buildApp(authRepository: repo));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextFormField).first, 'admin');
        await tester.enterText(find.byType(TextFormField).last, 'secret123');

        await tester.tap(find.text('Masuk'));
        await tester.pump();

        await tester.tap(find.byType(FilledButton), warnIfMissed: false);
        await tester.pump();

        expect(repo.loginCalls, 1);

        completer.complete(_adminUser);
        await tester.pumpAndSettle();

        expect(find.text('Selamat datang kembali'), findsOneWidget);
        expect(find.text('Akun Karyawan'), findsOneWidget);
      },
    );

    testWidgets('shows invalid credentials error on failed login', (
      tester,
    ) async {
      final repo = _FakeAuthRepository(
        onLogin: (_, __) async {
          throw const InvalidCredentialsFailure(
            message: 'Username atau password salah.',
          );
        },
      );

      await tester.pumpWidget(_buildApp(authRepository: repo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'salah');
      await tester.enterText(find.byType(TextFormField).last, 'salah');
      await tester.tap(find.text('Masuk'));
      await tester.pumpAndSettle();

      expect(find.text('Username atau password salah.'), findsOneWidget);
      expect(find.text('Masuk'), findsOneWidget);
    });

    testWidgets(
      'shows backend message when sales already logged in on another device',
      (tester) async {
        const message =
            'Akun sales ini sedang login di perangkat lain. Logout dulu '
            'dari perangkat tersebut, lalu coba lagi.';
        final repo = _FakeAuthRepository(
          onLogin: (_, __) async {
            throw const SalesAlreadyLoggedInFailure(message: message);
          },
        );

        await tester.pumpWidget(_buildApp(authRepository: repo));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextFormField).first, 'budi_sales');
        await tester.enterText(find.byType(TextFormField).last, 'secret123');
        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();

        expect(find.text(message), findsOneWidget);
        expect(find.text('Masuk'), findsOneWidget);
      },
    );

    testWidgets('restores sales session and blocks deep link to /admin/sales', (
      tester,
    ) async {
      final repo = _FakeAuthRepository(onRestore: () async => _salesUser);

      await tester.pumpWidget(_buildApp(authRepository: repo));
      await tester.pumpAndSettle();

      expect(find.text('Kelvin Toys — Sales'), findsOneWidget);
      expect(find.text('Pesanan Saya'), findsOneWidget);
      expect(find.text('Buat Pesanan'), findsOneWidget);

      final element = tester.element(find.byType(KelvinToysApp));
      final container = ProviderScope.containerOf(element);
      container.read(appRouterProvider).go('/admin/sales');
      await tester.pumpAndSettle();

      expect(find.text('Kelvin Toys — Sales'), findsOneWidget);
      expect(find.text('Akun Karyawan'), findsNothing);
    });

    testWidgets(
      'network failure on restore shows retry and does not open protected page',
      (tester) async {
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

        await tester.pumpWidget(_buildApp(authRepository: repo));
        await tester.pumpAndSettle();

        expect(find.text('Koneksi Gagal'), findsOneWidget);
        expect(find.text('Coba Lagi'), findsOneWidget);
        expect(find.text('Selamat datang kembali'), findsNothing);

        await tester.tap(find.text('Coba Lagi'));
        await tester.pumpAndSettle();

        expect(find.text('Selamat datang kembali'), findsOneWidget);
      },
    );

    testWidgets(
      'SESSION_REPLACED clears token and returns to login with required message',
      (tester) async {
        final platform = _FakePlatformAuthDelegate()..token = 'old-token';
        final repo = _FakeAuthRepository(onRestore: () async => _salesUser);

        await tester.pumpWidget(
          _buildApp(authRepository: repo, platformDelegate: platform),
        );
        await tester.pumpAndSettle();

        expect(find.text('Kelvin Toys — Sales'), findsOneWidget);

        final element = tester.element(find.byType(KelvinToysApp));
        final container = ProviderScope.containerOf(element);
        final events = container.read(authFailureEventsProvider);

        // Simulate multiple concurrent protected requests failing with SESSION_REPLACED.
        events.add(const SessionReplacedFailure());
        events.add(const SessionReplacedFailure());
        await tester.pumpAndSettle();

        expect(platform.token, isNull);
        expect(find.text('Masuk'), findsOneWidget);
        expect(
          find.text('Akun Anda digunakan untuk login pada perangkat lain.'),
          findsOneWidget,
        );
        expect(repo.logoutCalls, 0);
      },
    );

    testWidgets('logout returns to login and calls repository logout', (
      tester,
    ) async {
      final repo = _FakeAuthRepository(onRestore: () async => _adminUser);

      await tester.pumpWidget(_buildApp(authRepository: repo));
      await tester.pumpAndSettle();

      expect(find.text('Selamat datang kembali'), findsOneWidget);

      await tester.tap(find.text('Keluar'));
      await tester.pumpAndSettle();

      expect(repo.logoutCalls, 1);
      expect(find.text('Masuk'), findsOneWidget);
    });
  });
}
