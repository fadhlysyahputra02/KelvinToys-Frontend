import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_update_service.dart';
import '../domain/app_update_manifest.dart';
import 'app_update_dialog.dart';

/// Session state for the in-app update prompt.
///
/// The manifest is checked exactly once per session. The result is
/// only *stored* here; showing the dialog is the job of
/// [AppUpdateGate] widgets hosted by the destination pages
/// themselves (the authenticated shell and the login page).
///
/// Why page-hosted: three startup-timing strategies failed on a real
/// device (2026-12-25). A dialog shown from the app root during
/// startup — immediately, after auth settled, re-shown when
/// discarded, or after a route-stability quiet period — was always
/// discarded by the startup redirect chain on the authenticated
/// path, flashing over the splash and never surviving to the
/// dashboard. A gate that lives inside the destination page cannot
/// be discarded by startup navigation, because it only exists once
/// that page has already landed: with an active session the shell
/// gate shows the dialog over the dashboard, without one the login
/// gate shows it over the login page.
class AppUpdatePrompt extends Notifier<AppUpdatePrompt> {
  @override
  AppUpdatePrompt build() => this;

  AppUpdateCheckResult? _result;
  bool _checkStarted = false;
  bool _showing = false;
  bool _postponed = false;

  AppUpdateCheckResult? get result => _result;
  bool get isShowing => _showing;
  bool get isPostponed => _postponed;

  /// Whether a gate may show the dialog right now.
  bool get canShow => _result != null && !_showing && !_postponed;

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

  /// Atomically claims the right to show the dialog, so two gates
  /// (shell + login during a transition, or nested pages) can never
  /// stack two dialogs.
  bool claimShow() {
    if (!canShow) return false;
    _showing = true;
    return true;
  }

  void releaseShow({required bool postponedByUser}) {
    _showing = false;
    if (postponedByUser) _postponed = true;
    ref.notifyListeners();
  }
}

final appUpdatePromptProvider =
    NotifierProvider<AppUpdatePrompt, AppUpdatePrompt>(AppUpdatePrompt.new);

/// Hosts the update dialog for one destination page.
///
/// Wrap the authenticated shell and the login page with this. When
/// the page mounts (or the stored check result arrives while it is
/// mounted), the dialog is shown from this page's own context after
/// the frame, i.e. after the page is already on screen — startup
/// redirects are finished by construction, so nothing can discard
/// it. If navigation later discards the dialog before the user
/// decides (e.g. logout to the login page), the next page's gate
/// shows it again; once the user taps "Nanti" it never reappears
/// this session.
class AppUpdateGate extends ConsumerStatefulWidget {
  const AppUpdateGate({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AppUpdateGate> createState() => _AppUpdateGateState();
}

class _AppUpdateGateState extends ConsumerState<AppUpdateGate> {
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _scheduleShow();
  }

  @override
  void didUpdateWidget(covariant AppUpdateGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Shell child changed (user navigated inside the shell): if a
    // dialog was discarded by that navigation, offer it again here.
    _scheduleShow();
  }

  void _scheduleShow() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) unawaited(_maybeShow());
    });
  }

  Future<void> _maybeShow() async {
    final prompt = ref.read(appUpdatePromptProvider);
    final service = ref.read(appUpdateServiceProvider);
    await prompt.ensureChecked(service);
    if (!mounted || !prompt.claimShow()) return;

    var postponedByUser = false;
    try {
      postponedByUser = await showAppUpdateDialog(
        context,
        result: prompt.result!,
        actions: service,
      );
    } finally {
      prompt.releaseShow(postponedByUser: postponedByUser);
    }

    // Completed without the user deciding: navigation discarded the
    // dialog while this page stayed alive. Offer it again on the
    // next frame. If this gate unmounted instead (logout), the
    // login page's gate takes over.
    if (!postponedByUser && mounted) _scheduleShow();
  }

  @override
  Widget build(BuildContext context) {
    // The check result may arrive after this page mounted; show the
    // dialog then, still from this page.
    ref.listen<AppUpdatePrompt>(appUpdatePromptProvider, (previous, next) {
      if (next.canShow) _scheduleShow();
    });
    return widget.child;
  }
}
