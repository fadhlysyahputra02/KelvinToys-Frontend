import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_update_service.dart';
import 'app_update_dialog.dart';

/// Runs the update check at most once per app session.
///
/// Wired from the app root right after the first frame: Android only
/// (the service is a no-op on web), and the dialog never repeats within
/// the session even if the user postpones an optional update.
class AppUpdateChecker {
  bool _hasChecked = false;

  bool get hasChecked => _hasChecked;

  Future<void> checkOnce({
    required BuildContext? Function() contextProvider,
    required AppUpdateService service,
  }) async {
    if (_hasChecked) return;
    _hasChecked = true;
    if (!service.isSupported) return;

    final result = await service.checkForUpdate();
    if (result == null) return;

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
