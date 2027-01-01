import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/widgets/brand_logo.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/auth/presentation/login_page.dart';
import 'package:kelvin_toys/features/connection/presentation/connection_page.dart';
import 'package:kelvin_toys/features/home/presentation/admin_home_page.dart';
import 'package:kelvin_toys/features/home/presentation/sales_home_page.dart';

class _IdleAuthController extends AuthController {
  _IdleAuthController(this._initial);
  final AuthState _initial;

  @override
  AuthState build() => _initial;

  @override
  Future<void> restoreSession() async {}
}

class _FakeAuthRepo implements AuthRepository {
  @override
  Future<UserAccount> fetchMe() => throw UnimplementedError();

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> logout() async {}

  @override
  Future<UserAccount?> restoreSession() async => null;
}

final _testConfig = AppConfig.fromRaw('http://localhost:8000/api/v1');

void main() {
  testWidgets('BrandLogo loads Kelvin Toys image asset cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: BrandLogo())),
      ),
    );
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as AssetImage).assetName, BrandLogo.assetPath);
    expect(find.bySemanticsLabel('Logo Kelvin Toys'), findsOneWidget);
  });

  // StartupPage tidak lagi memakai BrandLogo selama splash karena
  // menampilkan animasi GIF logo; logo statis di sana hanya fallback
  // asset dan tampilan menunggu sesi, diuji di splash_screen_test.
  testWidgets(
    'Connection, AdminHome, and SalesHome use BrandLogo; login memakai logo asli di atas card kaca',
    (tester) async {
      for (final page in <Widget>[
        const LoginPage(),
        const ConnectionPage(),
        const AdminHomePage(),
        const SalesHomePage(),
      ]) {
        final authState = page is AdminHomePage
            ? const AuthAuthenticated(
                UserAccount(
                  id: 1,
                  name: 'Admin',
                  username: 'admin',
                  role: UserRole.administrator,
                  isActive: true,
                ),
              )
            : page is SalesHomePage
            ? const AuthAuthenticated(
                UserAccount(
                  id: 2,
                  name: 'Sales 1',
                  username: 'sales1',
                  role: UserRole.sales,
                  isActive: true,
                ),
              )
            : const AuthInitializing();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(_testConfig),
              authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
              authControllerProvider.overrideWith(
                () => _IdleAuthController(authState),
              ),
            ],
            child: MaterialApp(home: Scaffold(body: page)),
          ),
        );
        await tester.pump();
        if (page is LoginPage) {
          // Login glassmorphism menampilkan logo asli langsung di atas
          // card kaca, bukan badge BrandLogo.
          expect(find.byType(BrandLogo), findsNothing);
          expect(find.bySemanticsLabel('Logo Kelvin Toys'), findsOneWidget);
        } else {
          expect(find.byType(BrandLogo), findsOneWidget);
        }
        expect(find.byIcon(Icons.storefront_rounded), findsNothing);
        expect(find.byIcon(Icons.storefront_outlined), findsNothing);
      }
    },
  );
}
