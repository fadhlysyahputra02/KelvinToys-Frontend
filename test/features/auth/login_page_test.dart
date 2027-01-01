import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/widgets/app_version_label.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/data/last_username_store.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/auth/presentation/login_page.dart';

class _IdleAuthController extends AuthController {
  @override
  AuthState build() => const AuthUnauthenticated();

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

class _FakeLastUsernameStore implements LastUsernameStore {
  _FakeLastUsernameStore(this.username);

  String? username;

  @override
  Future<String?> readLastUsername() async => username;

  @override
  Future<void> saveLastUsername(String username) async {
    this.username = username;
  }
}

Finder _assetImage(String assetName) {
  return find.byWidgetPredicate(
    (widget) =>
        widget is Image &&
        widget.image is AssetImage &&
        (widget.image as AssetImage).assetName == assetName,
  );
}

void main() {
  Future<void> pumpLogin(
    WidgetTester tester,
    Size size, {
    String? lastUsername,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(
            AppConfig.fromRaw('http://localhost:8000/api/v1'),
          ),
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
          authControllerProvider.overrideWith(_IdleAuthController.new),
          lastUsernameStoreProvider.overrideWithValue(
            _FakeLastUsernameStore(lastUsername),
          ),
          appVersionProvider.overrideWith((ref) async => '1.0.14'),
        ],
        child: const MaterialApp(home: LoginPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('login mobile kaca: bg portrait, logo, field, tombol, versi', (
    tester,
  ) async {
    await pumpLogin(tester, const Size(390, 844));

    // Background portrait mobile + logo asli di atas card kaca
    // (logo tampil dua kali: bayangan lembut + logo utama).
    // Background satu lapis memenuhi layar penuh (fill), mainan utuh.
    expect(
      _assetImage('assets/images/kelvin_toys_login_bg_portrait.webp'),
      findsOneWidget,
    );
    final bgImage = tester.widget<Image>(
      _assetImage('assets/images/kelvin_toys_login_bg_portrait.webp'),
    );
    expect(bgImage.fit, BoxFit.fill);
    expect(
      _assetImage('assets/images/kelvin_toys_login_bg_landscape.webp'),
      findsNothing,
    );
    expect(
      _assetImage('assets/images/kelvin_toys_login_logo.png'),
      findsNWidgets(2),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.text('Kelvin Toys'), findsNothing);
    expect(find.text('Selamat datang kembali'), findsOneWidget);
    expect(find.text('Akses toko'), findsNothing);
    expect(
      find.text('Masuk untuk melanjutkan pengelolaan toko Anda.'),
      findsNothing,
    );
    expect(find.widgetWithText(TextFormField, 'Username'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Password'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Masuk'), findsOneWidget);
    expect(find.text('Versi 1.0.14'), findsOneWidget);
    expect(find.text('Periksa Koneksi Backend'), findsOneWidget);

    // Fokus field premium tidak boleh overflow/error.
    await tester.tap(find.widgetWithText(TextFormField, 'Username'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('background tidak ceper saat keyboard muncul', (tester) async {
    await pumpLogin(tester, const Size(390, 844));
    final bgFinder = _assetImage(
      'assets/images/kelvin_toys_login_bg_portrait.webp',
    );
    expect(tester.getSize(bgFinder), const Size(390, 844));

    // Simulasi keyboard setinggi 300 logical px (900 physical px pada
    // devicePixelRatio tes 3.0).
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();

    // Background tetap layar penuh, form tetap ada dan bisa di-scroll.
    expect(tester.getSize(bgFinder), const Size(390, 844));
    expect(find.widgetWithText(TextFormField, 'Username'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Masuk'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('login layar lebar kaca: bg landscape dan form di tengah', (
    tester,
  ) async {
    await pumpLogin(tester, const Size(1280, 800));

    expect(
      _assetImage('assets/images/kelvin_toys_login_bg_landscape.webp'),
      findsOneWidget,
    );
    final bgImage = tester.widget<Image>(
      _assetImage('assets/images/kelvin_toys_login_bg_landscape.webp'),
    );
    expect(bgImage.fit, BoxFit.fill);
    expect(
      _assetImage('assets/images/kelvin_toys_login_bg_portrait.webp'),
      findsNothing,
    );
    expect(
      _assetImage('assets/images/kelvin_toys_login_logo.png'),
      findsNWidgets(2),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.text('Kasir'), findsNothing);
    expect(find.text('Stok Barang'), findsNothing);
    expect(find.widgetWithText(TextFormField, 'Username'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Masuk'), findsOneWidget);
    expect(find.text('Versi 1.0.14'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('login layar sempit tidak overflow', (tester) async {
    await pumpLogin(tester, const Size(320, 568));

    expect(find.widgetWithText(TextFormField, 'Username'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Masuk'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('username terakhir terisi lagi, password tetap kosong', (
    tester,
  ) async {
    await pumpLogin(
      tester,
      const Size(390, 844),
      lastUsername: 'kelvintoystesting',
    );

    final usernameField = tester.widget<TextFormField>(
      find.widgetWithText(TextFormField, 'Username'),
    );
    final passwordField = tester.widget<TextFormField>(
      find.widgetWithText(TextFormField, 'Password'),
    );
    expect(usernameField.controller?.text, 'kelvintoystesting');
    expect(passwordField.controller?.text, isEmpty);
  });
}
