import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_update_service.dart';
import 'app_update_dialog.dart';

/// Runs the update check at most once per app session.
///
/// Wired from the app root right after the first frame: Android only
/// (the service is a no-op on web), and the dialog never repeats within
/// the session once the user postpones an optional update.
///
/// Startup navigation is the hazard, in both directions:
///
/// * Shown during splash, the dialog is discarded by the redirect that
///   follows the auth restore. Callers therefore pass [checkOnce]'s
///   `readyToShow`, which completes when the auth state has settled;
///   the manifest fetch runs in parallel, only the dialog waits.
/// * That wait alone is not enough on the authenticated path. The auth
///   state settling and the go_router redirect it triggers are not the
///   same moment: the redirect replaces the whole route stack a frame
///   or more later, and the dialog lives on that same root navigator,
///   so a dialog shown right after `readyToShow` is still discarded
///   when the dashboard route lands. On a real device this made the
///   dialog appear only at the login page, never over the dashboard
///   of an already signed-in session.
///
/// The dialog therefore reports whether the *user* postponed it
/// ("Nanti"). A completion without that report means navigation
/// discarded the route, and the dialog is shown again after the
/// navigation settles, until the user decides. This holds over the
/// dashboard, the login page, or anywhere else, with or without an
/// active session.
class AppUpdateChecker {
  bool _hasChecked = false;

  bool get hasChecked => _hasChecked;

  /// Upper bound on re-shows after navigation discards the dialog.
  /// Startup redirects settle within a couple of replacements; the
  /// bound only guards against a pathological navigation loop.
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

    // Wait out the auth restore before showing anything, then one
    // more frame so the redirect it triggered can start landing.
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

      // Discarded by navigation (e.g. the startup redirect landing
      // after the auth state settled). Let that navigation finish,
      // then show the dialog again over wherever the user landed.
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
