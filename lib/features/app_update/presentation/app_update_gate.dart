import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_update_service.dart';
import '../domain/app_update_manifest.dart';
import 'app_update_dialog.dart';

/// Session state for the in-app update prompt.
///
/// The manifest is checked exactly once per session. The result is
/// only *stored* here; rendering the prompt is the job of
/// [AppUpdateGate] widgets hosted by the destination pages
/// themselves (the authenticated shell and the login page).
///
/// Why an in-tree overlay and not a dialog route: every
/// `showDialog` strategy failed on a real device (2026-12-25) with
/// the same symptom — the dialog flashed over the splash/startup
/// and was gone by the time the dashboard landed, surviving only
/// on the login page after logout. Shown immediately, after auth
/// settled, re-shown when discarded, after a route-stability quiet
/// period, and finally hosted by the destination page: the
/// Navigator route was discarded by this app's startup navigation
/// chain every time, and widget tests never reproduced it.
///
/// So there is no route anymore. [AppUpdateGate] renders the
/// prompt as an overlay (dark barrier + card) inside its own
/// page's widget tree. Navigation cannot discard a widget that is
/// part of the page: with an active session the shell gate shows
/// it over the dashboard, without one the login gate shows it over
/// the login page, and it stays until the user decides.
class AppUpdatePrompt extends Notifier<AppUpdatePrompt> {
  @override
  AppUpdatePrompt build() => this;

  AppUpdateCheckResult? _result;
  bool _checkStarted = false;
  bool _postponed = false;

  /// The gate currently rendering the overlay, if any. Guards
  /// against two gates (shell + login during a transition, or
  /// nested pages) stacking two overlays.
  Object? _owner;

  AppUpdateCheckResult? get result => _result;
  bool get isPostponed => _postponed;

  /// Whether [gate] should render the overlay right now.
  bool isVisibleFor(Object gate) =>
      _result != null && !_postponed && _owner == gate;

  /// Checks the manifest once per session and stores the result.
  /// Safe to call from the app root and from every gate; only the
  /// first call does work. Web is a no-op via the service.
  Future<void> ensureChecked(AppUpdateService service) async {
    if (_checkStarted) return;
    _checkStarted = true;
    if (!service.isSupported) return;
    _result = await service.checkForUpdate();
    if (_result != null) ref.notifyListeners();
  }

  /// Atomically claims overlay ownership for [gate]. Returns true
  /// when this gate may render the overlay.
  bool claim(Object gate) {
    if (_result == null || _postponed) return false;
    if (_owner != null && _owner != gate) return false;
    _owner = gate;
    return true;
  }

  /// The owning gate unmounted (e.g. logout): free ownership so
  /// the next page's gate renders the overlay there instead.
  void release(Object gate) {
    if (_owner != gate) return;
    _owner = null;
    // Called from a gate's dispose(): notifying synchronously would
    // mark the unmounting gate's own watcher dirty. Defer so the
    // next page's gate rebuilds on the following microtask.
    scheduleMicrotask(() {
      if (ref.mounted) ref.notifyListeners();
    });
  }

  /// The user tapped "Nanti": hide for the rest of the session.
  void postpone() {
    _postponed = true;
    _owner = null;
    ref.notifyListeners();
  }
}

final appUpdatePromptProvider =
    NotifierProvider<AppUpdatePrompt, AppUpdatePrompt>(AppUpdatePrompt.new);

/// Hosts the update overlay for one destination page.
///
/// Wrap the authenticated shell and the login page with this. The
/// overlay is a [Stack] layer over [child] in this page's own
/// widget tree — not a Navigator route — so startup navigation
/// cannot discard it. It appears as soon as this page is mounted
/// and the stored check result is available, and stays until the
/// user taps "Nanti" (never again this session) or installs.
class AppUpdateGate extends ConsumerStatefulWidget {
  const AppUpdateGate({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AppUpdateGate> createState() => _AppUpdateGateState();
}

class _AppUpdateGateState extends ConsumerState<AppUpdateGate> {
  // Saved so dispose() can release ownership without touching ref
  // on an unmounting widget.
  late final AppUpdatePrompt _prompt;

  @override
  void initState() {
    super.initState();
    _prompt = ref.read(appUpdatePromptProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref
            .read(appUpdatePromptProvider)
            .ensureChecked(ref.read(appUpdateServiceProvider)),
      );
    });
  }

  @override
  void dispose() {
    // Free overlay ownership so the next page's gate (e.g. login
    // after logout) can render it there.
    _prompt.release(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prompt = ref.watch(appUpdatePromptProvider);
    // Claim during build only records ownership; the first gate to
    // build with a result wins, and the overlay is part of this
    // same frame — no route, no post-frame dialog to discard.
    final show = prompt.claim(this) && prompt.isVisibleFor(this);
    if (!show) return widget.child;

    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: ColoredBox(
            color: Colors.black54,
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: AppUpdateDialog(
                    result: prompt.result!,
                    actions: ref.read(appUpdateServiceProvider),
                    onPostpone: prompt.postpone,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
