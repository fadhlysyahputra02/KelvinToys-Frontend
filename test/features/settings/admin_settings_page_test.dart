import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/core/theme/app_theme.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/settings/data/admin_settings_repository.dart';
import 'package:kelvin_toys/features/settings/presentation/admin_settings_page.dart';

class _FakeAuthController extends AuthController {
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

class _FakeAdminSettingsRepository implements AdminSettingsRepository {
  _FakeAdminSettingsRepository({this.onChangePassword});

  final Future<String> Function(
    String currentPassword,
    String newPassword,
    String confirmation,
  )?
  onChangePassword;

  int calls = 0;
  String? lastCurrentPassword;
  String? lastNewPassword;
  String? lastConfirmation;

  @override
  Future<String> changePassword({
    required String currentPassword,
    required String newPassword,
    required String newPasswordConfirmation,
  }) async {
    calls++;
    lastCurrentPassword = currentPassword;
    lastNewPassword = newPassword;
    lastConfirmation = newPasswordConfirmation;
    if (onChangePassword != null) {
      return onChangePassword!(
        currentPassword,
        newPassword,
        newPasswordConfirmation,
      );
    }
    return 'Kata sandi berhasil diganti. Sesi di perangkat lain telah dicabut.';
  }
}

Future<void> _pumpPage(
  WidgetTester tester,
  _FakeAdminSettingsRepository repository,
) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(_FakeAuthController.new),
        adminSettingsRepositoryProvider.overrideWithValue(repository),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const AdminSettingsPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _fillForm(
  WidgetTester tester, {
  required String current,
  required String next,
  required String confirmation,
}) async {
  await tester.enterText(
    find.byKey(const Key('current_password_field')),
    current,
  );
  await tester.enterText(find.byKey(const Key('new_password_field')), next);
  await tester.enterText(
    find.byKey(const Key('confirmation_password_field')),
    confirmation,
  );
}

Future<void> _tapSubmit(WidgetTester tester) async {
  final submit = find.byKey(const Key('change_password_submit'));
  await tester.ensureVisible(submit);
  await tester.tap(submit);
  await tester.pump();
}

void main() {
  group('AdminSettingsPage change password', () {
    testWidgets('shows account info and validates empty fields locally', (
      tester,
    ) async {
      final repository = _FakeAdminSettingsRepository();
      await _pumpPage(tester, repository);

      expect(find.text('Pengaturan'), findsOneWidget);
      expect(find.text('Ganti Kata Sandi'), findsWidgets);
      expect(find.textContaining('@admin'), findsOneWidget);

      await _tapSubmit(tester);
      await tester.pumpAndSettle();

      expect(find.text('Kata sandi saat ini wajib diisi.'), findsOneWidget);
      expect(find.text('Kata sandi baru wajib diisi.'), findsOneWidget);
      expect(
        find.text('Konfirmasi kata sandi baru wajib diisi.'),
        findsOneWidget,
      );
      expect(repository.calls, 0);
    });

    testWidgets('rejects short, same, and mismatched passwords locally', (
      tester,
    ) async {
      final repository = _FakeAdminSettingsRepository();
      await _pumpPage(tester, repository);

      await _fillForm(
        tester,
        current: 'AdminPass123!',
        next: 'pendek',
        confirmation: 'pendek',
      );
      await _tapSubmit(tester);
      await tester.pumpAndSettle();
      expect(find.text('Kata sandi baru minimal 8 karakter.'), findsOneWidget);

      await _fillForm(
        tester,
        current: 'AdminPass123!',
        next: 'AdminPass123!',
        confirmation: 'AdminPass123!',
      );
      await _tapSubmit(tester);
      await tester.pumpAndSettle();
      expect(
        find.text('Kata sandi baru harus berbeda dari kata sandi saat ini.'),
        findsOneWidget,
      );

      await _fillForm(
        tester,
        current: 'AdminPass123!',
        next: 'PasswordBaru456!',
        confirmation: 'PasswordLain789!',
      );
      await _tapSubmit(tester);
      await tester.pumpAndSettle();
      expect(
        find.text('Konfirmasi kata sandi baru tidak cocok.'),
        findsOneWidget,
      );

      expect(repository.calls, 0);
    });

    testWidgets('success clears the form and shows the server message', (
      tester,
    ) async {
      final repository = _FakeAdminSettingsRepository();
      await _pumpPage(tester, repository);

      await _fillForm(
        tester,
        current: 'AdminPass123!',
        next: 'PasswordBaru456!',
        confirmation: 'PasswordBaru456!',
      );
      await _tapSubmit(tester);
      await tester.pumpAndSettle();

      expect(repository.calls, 1);
      expect(repository.lastCurrentPassword, 'AdminPass123!');
      expect(repository.lastNewPassword, 'PasswordBaru456!');
      expect(repository.lastConfirmation, 'PasswordBaru456!');
      expect(
        find.text(
          'Kata sandi berhasil diganti. '
          'Sesi di perangkat lain telah dicabut.',
        ),
        findsWidgets,
      );

      for (final key in const [
        Key('current_password_field'),
        Key('new_password_field'),
        Key('confirmation_password_field'),
      ]) {
        final field = tester.widget<TextFormField>(find.byKey(key));
        expect(field.controller?.text, isEmpty);
      }
    });

    testWidgets('server validation error is shown on the current field', (
      tester,
    ) async {
      final repository = _FakeAdminSettingsRepository(
        onChangePassword: (_, _, _) async {
          throw const ValidationFailure(
            message:
                'Data yang dikirim belum valid. Periksa kembali isian Anda.',
            fieldErrors: <String, List<String>>{
              'current_password': <String>['Kata sandi saat ini tidak cocok.'],
            },
          );
        },
      );
      await _pumpPage(tester, repository);

      await _fillForm(
        tester,
        current: 'BukanPasswordSaya!',
        next: 'PasswordBaru456!',
        confirmation: 'PasswordBaru456!',
      );
      await _tapSubmit(tester);
      await tester.pumpAndSettle();

      expect(find.text('Kata sandi saat ini tidak cocok.'), findsOneWidget);
      expect(
        find.text('Data yang dikirim belum valid. Periksa kembali isian Anda.'),
        findsOneWidget,
      );
    });

    testWidgets('submit is disabled while the request is in flight', (
      tester,
    ) async {
      final completer = Completer<String>();
      final repository = _FakeAdminSettingsRepository(
        onChangePassword: (_, _, _) => completer.future,
      );
      await _pumpPage(tester, repository);

      await _fillForm(
        tester,
        current: 'AdminPass123!',
        next: 'PasswordBaru456!',
        confirmation: 'PasswordBaru456!',
      );
      await _tapSubmit(tester);

      final button = tester.widget<FilledButton>(
        find.byKey(const Key('change_password_submit')),
      );
      expect(button.onPressed, isNull);
      expect(find.text('Menyimpan...'), findsOneWidget);

      completer.complete('Kata sandi berhasil diganti.');
      await tester.pumpAndSettle();
      expect(find.text('Kata sandi berhasil diganti.'), findsWidgets);
    });

    testWidgets('visibility toggle reveals the typed password', (tester) async {
      final repository = _FakeAdminSettingsRepository();
      await _pumpPage(tester, repository);

      await tester.enterText(
        find.byKey(const Key('current_password_field')),
        'AdminPass123!',
      );

      EditableText currentField() => tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const Key('current_password_field')),
          matching: find.byType(EditableText),
        ),
      );
      expect(currentField().obscureText, isTrue);

      await tester.tap(find.byTooltip('Tampilkan kata sandi').first);
      await tester.pumpAndSettle();
      expect(currentField().obscureText, isFalse);
    });
  });
}
