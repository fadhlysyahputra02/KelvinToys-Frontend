import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/theme/app_theme.dart';
import 'package:kelvin_toys/core/widgets/user_account_card.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';

void main() {
  group('Tombol aksi UserAccountCard', () {
    const actionKeys = [
      ValueKey('user-account-action-edit'),
      ValueKey('user-account-action-toggle'),
      ValueKey('user-account-action-reset'),
      ValueKey('user-account-action-delete'),
    ];

    Future<List<String>> pumpCard(
      WidgetTester tester, {
      required double cardWidth,
      bool isActive = true,
    }) async {
      final tapped = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: cardWidth,
                child: UserAccountCard(
                  account: UserAccount(
                    id: 1,
                    name: 'Pengguna Satu',
                    username: 'pengguna1',
                    role: UserRole.sales,
                    isActive: isActive,
                  ),
                  isBusy: false,
                  onEditName: () => tapped.add('edit'),
                  onToggleStatus: () => tapped.add('toggle'),
                  onResetPassword: () => tapped.add('reset'),
                  onDelete: () => tapped.add('delete'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tapped;
    }

    testWidgets('mobile 390px: grid 2x2 sama lebar/tinggi, label utuh', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Lebar card seperti di halaman: layar 390 dikurangi padding halaman.
      final tapped = await pumpCard(tester, cardWidth: 358);

      final rects = [
        for (final key in actionKeys) tester.getRect(find.byKey(key)),
      ];
      // Sama lebar dan sama tinggi semua.
      for (final rect in rects) {
        expect(rect.width, closeTo(rects.first.width, 0.5));
        expect(rect.height, closeTo(48, 0.5));
      }
      // Baris pertama: Ubah Nama | Nonaktifkan sejajar.
      expect(rects[0].top, closeTo(rects[1].top, 0.5));
      expect(rects[0].left, lessThan(rects[1].left));
      // Baris kedua: Reset Password | Hapus sejajar di bawahnya.
      expect(rects[2].top, closeTo(rects[3].top, 0.5));
      expect(rects[2].top, greaterThan(rects[0].bottom));
      expect(rects[2].left, closeTo(rects[0].left, 0.5));
      expect(rects[3].right, closeTo(rects[1].right, 0.5));
      // Tepi grid sejajar isi card (padding card 16).
      expect(rects[0].left, closeTo(16, 0.5));
      expect(rects[1].right, closeTo(358 - 16, 0.5));

      // Label tampil utuh satu baris, termasuk yang terpanjang.
      expect(find.text('Ubah Nama'), findsOneWidget);
      expect(find.text('Nonaktifkan'), findsOneWidget);
      expect(find.text('Reset Password'), findsOneWidget);
      expect(find.text('Hapus'), findsOneWidget);
      final resetText = tester.widget<Text>(find.text('Reset Password'));
      expect(resetText.maxLines, 1);
      expect(resetText.softWrap, isFalse);

      // Keempat aksi tetap bisa ditekan.
      for (final key in actionKeys) {
        await tester.tap(find.byKey(key));
        await tester.pump();
      }
      expect(tapped, ['edit', 'toggle', 'reset', 'delete']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('card lebar web: 4 tombol satu baris sama lebar/tinggi', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpCard(tester, cardWidth: 1376);

      final rects = [
        for (final key in actionKeys) tester.getRect(find.byKey(key)),
      ];
      for (final rect in rects) {
        expect(rect.width, closeTo(rects.first.width, 0.5));
        expect(rect.height, closeTo(48, 0.5));
        expect(rect.top, closeTo(rects.first.top, 0.5));
      }
      expect(rects.first.left, closeTo(16, 0.5));
      expect(rects.last.right, closeTo(1376 - 16, 0.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('akun nonaktif: tombol Aktifkan, grid tetap rapi', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpCard(tester, cardWidth: 358, isActive: false);

      expect(find.text('Aktifkan'), findsOneWidget);
      expect(find.text('Nonaktifkan'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
