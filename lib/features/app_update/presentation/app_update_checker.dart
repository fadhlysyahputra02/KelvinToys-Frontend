import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_update_service.dart';
import 'app_update_dialog.dart';

/// Runs the update check at most once per app session.
///
/// Wired from the app root right after the first frame: Android only
/// (the service is a no-op on web), and the dialog never repeats within
/// the session even if the user postpones an optional update.
///
/// The manifest fetch may finish while the splash screen is still up.
/// Showing the dialog then loses it: the splash -> dashboard redirect
/// (go_router, once the auth state is restored) discards the dialog
/// route, and the once-per-session guard means it never comes back.
/// Callers therefore pass [checkOnce]'s `readyToShow`, which completes
/// when the auth state has settled and the destination route is
/// stable; the fetch runs in parallel, only the dialog waits.
class AppUpdateChecker {
  bool _hasChecked = false;

  bool get hasChecked => _hasChecked;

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

    // Wait out the startup transition before showing anything, then
    // one more frame so the redirect it triggered has landed.
    if (readyToShow != null) {
      await readyToShow;
      await WidgetsBinding.instance.endOfFrame;
    }

    // The router's navigator may need a moment to mount on a cold
    // start; wait briefly for a context instead of dropping the dialog.
    for (var attempt = 0; attempt < 20; attempt++) {
      final context = contextProvider();
      if (context != null && context.mounted) {
        await showAppUpdateDialog(context, result: result, actions: service);
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }
}

final appUpdateCheckerProvider = Provider<AppUpdateChecker>((ref) {
  return AppUpdateChecker();
});
