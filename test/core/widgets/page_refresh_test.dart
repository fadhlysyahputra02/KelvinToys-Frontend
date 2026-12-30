import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/routes.dart';
import 'package:kelvin_toys/core/drafts/local_draft_manager.dart';
import 'package:kelvin_toys/core/network/connection_status.dart';
import 'package:kelvin_toys/core/realtime/reverb_client.dart';
import 'package:kelvin_toys/core/widgets/app_shell.dart';
import 'package:kelvin_toys/core/widgets/page_refresh.dart';
import 'package:kelvin_toys/core/widgets/responsive_center_container.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/notifications/presentation/notifications_controller.dart';

const _adminUser = UserAccount(
  id: 1,
  name: 'Admin Toko',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
  storeName: 'Kelvin Toys',
);

class _FakeAuthController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(_adminUser);
}

class _FakeNotificationsController extends NotificationsController {
  @override
  NotificationsState build() => const NotificationsState();
}

class _FakeConnectionStatusNotifier extends ConnectionStatusNotifier {
  @override
  AppConnectionStatus build() => const AppConnectionStatus(
    apiReachability: ApiReachability.online,
    realtimeState: ReverbConnectionState.connected,
  );
}

class _FakeLocalDraftManager extends LocalDraftManager {
  @override
  LocalDraftIndexState build() =>
      const LocalDraftIndexState(envNamespace: 'test');
}

Widget _shellApp({
  required bool showPageRefreshButton,
  required PageRefreshHandler onRefresh,
}) {
  return ProviderScope(
    overrides: [
      authControllerProvider.overrideWith(_FakeAuthController.new),
      notificationsControllerProvider.overrideWith(
        _FakeNotificationsController.new,
      ),
      connectionStatusProvider.overrideWith(_FakeConnectionStatusNotifier.new),
      localDraftManagerProvider.overrideWith(_FakeLocalDraftManager.new),
    ],
    child: MaterialApp(
      home: AppShell(
        location: AppRoutes.adminHome,
        showPageRefreshButton: showPageRefreshButton,
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: onRefresh,
          child: const Text('Belum ada data.'),
        ),
      ),
    ),
  );
}

void main() {
  group('PageRefreshRegistry', () {
    test('halaman teratas yang di-refresh, lalu kembali ke bawahnya', () async {
      final registry = PageRefreshRegistry();
      addTearDown(registry.dispose);
      var bawah = 0;
      var atas = 0;
      registry.register(() async => bawah++);
      final tokenAtas = registry.register(() async => atas++);

      await registry.refreshCurrentPage();
      expect(atas, 1);
      expect(bawah, 0);

      registry.unregister(tokenAtas);
      await registry.refreshCurrentPage();
      expect(bawah, 1);
    });

    test('refresh bersamaan hanya jalan sekali dan error ditelan', () async {
      final registry = PageRefreshRegistry();
      addTearDown(registry.dispose);
      var calls = 0;
      final completer = Completer<void>();
      registry.register(() {
        calls++;
        return completer.future;
      });

      final first = registry.refreshCurrentPage();
      final second = registry.refreshCurrentPage();
      expect(registry.isRefreshing, isTrue);
      completer.complete();
      await Future.wait([first, second]);
      expect(calls, 1);
      expect(registry.isRefreshing, isFalse);

      registry.register(() async => throw StateError('gagal'));
      await registry.refreshCurrentPage();
      expect(registry.isRefreshing, isFalse);
    });
  });

  testWidgets('web: ikon refresh app bar di sebelah keterangan role memuat '
      'ulang halaman aktif (termasuk daftar kosong)', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var refreshCount = 0;

    await tester.pumpWidget(
      _shellApp(
        showPageRefreshButton: true,
        onRefresh: () async => refreshCount++,
      ),
    );
    await tester.pumpAndSettle();

    final refreshButton = find.byKey(
      const ValueKey<String>('appbar-refresh-button'),
    );
    expect(refreshButton, findsOneWidget);
    expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
    // Di sebelah kanan keterangan role, sebelum lonceng notifikasi.
    expect(
      tester.getRect(refreshButton).left,
      greaterThan(tester.getRect(find.text('Admin')).right),
    );
    expect(
      tester.getRect(refreshButton).right,
      lessThan(
        tester
            .getRect(find.byKey(const ValueKey<String>('notification-bell')))
            .left,
      ),
    );

    await tester.tap(refreshButton);
    await tester.pumpAndSettle();
    expect(refreshCount, 1);
  });

  testWidgets('mobile/APK: ikon refresh app bar tidak tampil, pull-to-refresh '
      'halaman kosong tetap memuat ulang', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var refreshCount = 0;

    await tester.pumpWidget(
      _shellApp(
        showPageRefreshButton: false,
        onRefresh: () async => refreshCount++,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('appbar-refresh-button')),
      findsNothing,
    );
    expect(find.byIcon(Icons.refresh_rounded), findsNothing);
    expect(find.byType(RefreshIndicator), findsOneWidget);

    await tester.fling(
      find.byType(SingleChildScrollView).first,
      const Offset(0, 320),
      1000,
    );
    await tester.pumpAndSettle();
    expect(refreshCount, greaterThan(0));
  });
}
