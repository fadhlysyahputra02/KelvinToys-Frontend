import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/drafts/local_draft_manager.dart';
import '../core/network/connection_status.dart';
import '../core/realtime/reverb_client.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/app_snackbar.dart';
import '../features/app_update/data/app_update_service.dart';
import '../features/app_update/presentation/app_update_checker.dart';
import '../features/auth/presentation/auth_controller.dart';
import '../features/notifications/presentation/notifications_controller.dart';
import 'router.dart';

class KelvinToysApp extends ConsumerStatefulWidget {
  const KelvinToysApp({super.key});

  @override
  ConsumerState<KelvinToysApp> createState() => _KelvinToysAppState();
}

class _KelvinToysAppState extends ConsumerState<KelvinToysApp>
    with WidgetsBindingObserver {
  StreamSubscription<ConnectionNoticeEvent>? _connNoticeSub;
  ProviderSubscription<AuthState>? _authSub;

  /// True once the auth state first settles (authenticated,
  /// unauthenticated, or restore failed).
  bool _authSettled = false;

  /// Gates the update dialog until startup navigation is stable:
  /// auth settled, location not splash/startup, and no route change
  /// for a quiet period. Showing the dialog any earlier failed on a
  /// real device twice: the startup redirect chain discarded it, so
  /// with an active session it only flashed over the splash and the
  /// dashboard landed without it.
  StableRouteWaiter? _stableRouteWaiter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _connNoticeSub = ref
        .read(connectionNoticeStreamProvider)
        .stream
        .listen(_onConnectionNotice);

    final router = ref.read(appRouterProvider);
    _stableRouteWaiter = StableRouteWaiter(
      routeChanges: router.routerDelegate,
      currentLocation: () =>
          router.routerDelegate.currentConfiguration.uri.path,
      isAuthSettled: () => _authSettled,
    );

    // Update in-app (Android saja): cek sekali per sesi saat aplikasi
    // dibuka. Di web service-nya no-op. Manifest diambil paralel,
    // dialog menunggu route stabil.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(appUpdateCheckerProvider)
          .checkOnce(
            contextProvider: () => rootNavigatorKey.currentContext,
            service: ref.read(appUpdateServiceProvider),
            readyToShow: _stableRouteWaiter!.future,
          );
    });

    _authSub = ref.listenManual<AuthState>(authControllerProvider, (
      previous,
      next,
    ) {
      if (next is! AuthInitializing && !_authSettled) {
        _authSettled = true;
        _stableRouteWaiter?.poke();
      }
      final prevUserId = previous is AuthAuthenticated
          ? previous.user.id
          : null;
      final nextUserId = next is AuthAuthenticated ? next.user.id : null;
      if (next is AuthUnauthenticated ||
          (prevUserId != null && prevUserId != nextUserId)) {
        AppSnackBar.clearAll();
      }
    }, fireImmediately: true);
  }

  void _onConnectionNotice(ConnectionNoticeEvent event) {
    if (!mounted) return;
    switch (event.kind) {
      case ConnectionNoticeKind.disconnected:
        AppSnackBar.showWarning(
          event.message,
          dedupeKey: 'conn:${event.kind.name}:${event.message}',
          cooldown: ref.read(connectionNoticeCooldownProvider),
          icon: Icons.cloud_off_outlined,
        );
      case ConnectionNoticeKind.serviceDegraded:
        AppSnackBar.showWarning(
          event.message,
          dedupeKey: 'conn:${event.kind.name}:${event.message}',
          cooldown: ref.read(connectionNoticeCooldownProvider),
          icon: Icons.warning_amber_rounded,
        );
      case ConnectionNoticeKind.reconnected:
        AppSnackBar.showSuccess(
          event.message,
          dedupeKey: 'conn:${event.kind.name}',
          cooldown: ref.read(connectionNoticeCooldownProvider),
          icon: Icons.cloud_done_outlined,
        );
    }
  }

  @override
  void dispose() {
    _connNoticeSub?.cancel();
    _authSub?.close();
    _stableRouteWaiter?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isActive = state == AppLifecycleState.resumed;
    ref.read(authControllerProvider.notifier).setAppActive(isActive);
  }

  @override
  Widget build(BuildContext context) {
    // Keep Reverb, ConnectionStatusNotifier, and LocalDraftManager initialized
    // at app root so auth restore/login/revocation and transitions work cleanly.
    ref.watch(reverbClientProvider);
    // Notifikasi: muat awal setelah login + dengarkan broadcast realtime
    // sejak aplikasi terbuka, bukan hanya saat halaman notifikasi dibuka.
    ref.watch(notificationsControllerProvider);
    ref.watch(connectionStatusProvider);
    ref.watch(localDraftManagerProvider);
    final router = ref.watch(appRouterProvider);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.lightSystemUiOverlayStyle,
      child: MaterialApp.router(
        title: 'Kelvin Toys',
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: rootScaffoldMessengerKey,
        theme: AppTheme.light(),
        routerConfig: router,
      ),
    );
  }
}
