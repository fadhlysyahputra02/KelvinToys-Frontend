import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_update_service.dart';
import 'app_update_dialog.dart';

/// Waits until startup navigation has truly finished, so the update
/// dialog is never shown during startup at all.
///
/// Two earlier strategies failed on a real device (2026-12-25):
///
/// * Showing right after the auth state settled: the go_router
///   redirect that follows replaces the whole route stack and
///   discards the dialog route (it flashed for milliseconds over the
///   splash, then the dashboard landed without it).
/// * Re-showing whenever navigation discarded the dialog: on the
///   authenticated path the startup redirect chain is longer than
///   the re-show attempts, so every attempt was discarded too and
///   the dialog only ever survived at the login page.
///
/// This gate instead listens to route changes and only completes
/// when ALL of these hold, continuously, for [quietPeriod]:
///
/// * the auth state has settled (not initializing),
/// * the current location is not a startup location, and
/// * no route change has happened during the quiet period
///   (debounce: every route change restarts the timer).
///
/// The manifest fetch runs in parallel; only the dialog waits. Once
/// the gate completes, the dialog is shown once over wherever the
/// user landed: dashboard with an active session, login without one,
/// or any other stable page.
class StableRouteWaiter {
  StableRouteWaiter({
    required Listenable routeChanges,
    required String? Function() currentLocation,
    required bool Function() isAuthSettled,
    this.quietPeriod = const Duration(milliseconds: 600),
    this.unstableLocations = const <String>{'/startup', '/'},
  }) : _routeChanges = routeChanges,
       _currentLocation = currentLocation,
       _isAuthSettled = isAuthSettled {
    _routeChanges.addListener(_evaluate);
    _evaluate();
  }

  final Listenable _routeChanges;
  final String? Function() _currentLocation;
  final bool Function() _isAuthSettled;

  /// How long the route must stay unchanged (with auth settled and a
  /// non-startup location) before it counts as stable.
  final Duration quietPeriod;

  /// Locations that mean startup is still running.
  final Set<String> unstableLocations;

  final Completer<void> _completer = Completer<void>();
  Timer? _timer;
  bool _disposed = false;

  /// Completes once the route is stable. Never completes if startup
  /// never settles; the dialog then simply does not appear this
  /// session, which is safer than flashing and vanishing.
  Future<void> get future => _completer.future;

  bool get isStable => _completer.isCompleted;

  /// Re-check conditions after something outside the router changed,
  /// e.g. the auth state settling.
  void poke() => _evaluate();

  void _evaluate() {
    if (_disposed || _completer.isCompleted) return;
    _timer?.cancel();
    _timer = null;

    final location = _currentLocation();
    final candidate =
        _isAuthSettled() &&
        location != null &&
        location.isNotEmpty &&
        !unstableLocations.contains(location);
    if (!candidate) return;

    _timer = Timer(quietPeriod, () {
      // Re-check at fire time: conditions may have changed without a
      // route notification (e.g. auth flipping back to initializing).
      if (_disposed || _completer.isCompleted) return;
      final locationNow = _currentLocation();
      if (_isAuthSettled() &&
          locationNow != null &&
          locationNow.isNotEmpty &&
          !unstableLocations.contains(locationNow)) {
        _routeChanges.removeListener(_evaluate);
        _completer.complete();
      } else {
        _evaluate();
      }
    });
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _routeChanges.removeListener(_evaluate);
  }
}

/// Runs the update check at most once per app session.
///
/// Wired from the app root right after the first frame: Android only
/// (the service is a no-op on web). The manifest fetch starts
/// immediately, but the dialog waits for [checkOnce]'s `readyToShow`,
/// which the app root completes only when startup navigation is
/// stable (see [StableRouteWaiter]). The dialog is therefore never
/// shown during splash/startup, where route replacements discard it.
///
/// As a safety net the dialog still reports whether the *user*
/// postponed it ("Nanti"); a completion without that report means
/// navigation discarded the route anyway, and it is shown again.
/// With the stability gate this should not happen during startup.
class AppUpdateChecker {
  bool _hasChecked = false;

  bool get hasChecked => _hasChecked;

  /// Upper bound on re-shows after navigation discards the dialog.
  static const int _maxShowAttempts = 10;

  Future<void> checkOnce({
    required BuildContext? Function() contextProvider,
    required AppUpdateService service,
    Future<void>? readyToShow,
  }) async {
    if (_hasChecked) return;
    _hasChecked = true;
    if (!service.isSupported) return;

    final result = await service.checkForUpdate();
    if (result == null) return;

    // Never show during startup: wait for a stable route, then one
    // more frame so the final page is actually on screen.
    if (readyToShow != null) {
      await readyToShow;
      await WidgetsBinding.instance.endOfFrame;
    }

    for (var attempt = 0; attempt < _maxShowAttempts; attempt++) {
      final context = await _waitForContext(contextProvider);
      if (context == null || !context.mounted) return;

      final postponedByUser = await showAppUpdateDialog(
        context,
        result: result,
        actions: service,
      );
      if (postponedByUser) return;

      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  /// The router's navigator may need a moment to mount on a cold
  /// start; wait briefly for a context instead of dropping the dialog.
  Future<BuildContext?> _waitForContext(
    BuildContext? Function() contextProvider,
  ) async {
    for (var attempt = 0; attempt < 20; attempt++) {
      final context = contextProvider();
      if (context != null && context.mounted) return context;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return null;
  }
}

final appUpdateCheckerProvider = Provider<AppUpdateChecker>((ref) {
  return AppUpdateChecker();
});
