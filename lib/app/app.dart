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
import '../features/app_update/presentation/app_update_gate.dart';
import '../features/auth/presentation/auth_controller.dart';
import '../features/notifications/presentation/notifications_controller.dart';
import 'back_navigation.dart';
import 'router.dart';

class KelvinToysApp extends ConsumerStatefulWidget {
  const KelvinToysApp({super.key});

  @override
  ConsumerState<KelvinToysApp> createState() => _KelvinToysAppState();
}

/// Intercept system back at the root, before the Navigator pop
/// disposition runs. PopScope inside the shell route alone is not
/// reliable after navigating between top-level pages: the nested
/// shell Navigator can resolve the back press itself, so the shell
/// handler never runs and the app exits without the prompt.
/// Front pages always get the double-back prompt here; everything
/// else (inner pages, dialogs, form guards, update overlay)
/// delegates to the normal router handling.
class _RootDoubleBackDispatcher extends RootBackButtonDispatcher {
  _RootDoubleBackDispatcher({
    required this.currentLocation,
    required this.shouldIntercept,
    required this.clock,
    required this.onExit,
  });

  final String Function() currentLocation;
  final bool Function() shouldIntercept;
  final DateTime Function() clock;
  final Future<void> Function() onExit;

  final DoubleBackExitTracker _tracker = DoubleBackExitTracker();
  String? _lastLocation;

  @override
  Future<bool> didPopRoute() async {
    final location = currentLocation();
    if (location != _lastLocation) {
      _lastLocation = location;
      _tracker.reset();
    }
    if (!AppBackHistory.isFrontPage(location) || !shouldIntercept()) {
      return super.didPopRoute();
    }
    await _tracker.handleRootBack(now: clock, onExit: onExit);
    return true;
  }
}

class _KelvinToysAppState extends ConsumerState<KelvinToysApp>
    with WidgetsBindingObserver {
  StreamSubscription<ConnectionNoticeEvent>? _connNoticeSub;
  ProviderSubscription<AuthState>? _authSub;
  late final _RootDoubleBackDispatcher _backDispatcher;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _backDispatcher = _RootDoubleBackDispatcher(
      // router.state.uri adalah lokasi teratas yang sebenarnya.
      // currentConfiguration.uri tertinggal di halaman induk setelah
      // context.push halaman dalam (mis. /admin/barang saat Tambah
      // Barang terbuka), sehingga back halaman dalam salah dianggap
      // halaman depan dan memunculkan snackbar keluar.
      currentLocation: () => ref.read(appRouterProvider).state.uri.path,
      shouldIntercept: () {
        // Dialog/bottom sheet terbuka di root navigator: back harus
        // menutupnya dulu, bukan prompt keluar.
        if (rootNavigatorKey.currentState?.canPop() ?? false) {
          return false;
        }
        // Overlay update menahan back lebih dulu.
        final authState = ref.read(authControllerProvider);
        return !ref.read(appUpdatePromptProvider).isVisibleForAuth(authState);
      },
      clock: () => ref.read(backExitClockProvider)(),
      onExit: () => ref.read(appExitActionProvider)(),
    );

    _connNoticeSub = ref
        .read(connectionNoticeStreamProvider)
        .stream
        .listen(_onConnectionNotice);

    // Update in-app (Android saja): cek manifest sejak aplikasi dibuka,
    // dan overlay ditampilkan terpusat oleh AppUpdateOverlayHost di
    // MaterialApp.router(builder: ...), bukan per halaman atau dialog route.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref
            .read(appUpdatePromptProvider.notifier)
            .ensureChecked(ref.read(appUpdateServiceProvider)),
      );
    });

    _authSub = ref.listenManual<AuthState>(authControllerProvider, (
      previous,
      next,
    ) {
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
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isActive = state == AppLifecycleState.resumed;
    ref.read(authControllerProvider.notifier).setAppActive(isActive);
    if (isActive) {
      unawaited(
        ref
            .read(appUpdatePromptProvider.notifier)
            .ensureChecked(ref.read(appUpdateServiceProvider)),
      );
    }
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
        routeInformationProvider: router.routeInformationProvider,
        routeInformationParser: router.routeInformationParser,
        routerDelegate: router.routerDelegate,
        backButtonDispatcher: _backDispatcher,
        builder: (context, child) =>
            AppUpdateOverlayHost(child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}
