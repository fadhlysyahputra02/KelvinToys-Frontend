import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_controller.dart';
import '../data/app_update_service.dart';
import '../domain/app_update_manifest.dart';
import 'app_update_dialog.dart';

/// Injectable clock for update-check cooldowns (overridable in tests).
final appUpdateClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Minimum delay before retrying a failed/empty update check automatically.
final appUpdateRetryCooldownProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 30),
);

/// Immutable state for the in-app update prompt.
@immutable
class AppUpdatePromptState {
  const AppUpdatePromptState({
    this.result,
    this.postponed = false,
    this.isChecking = false,
    this.lastAttemptAt,
  });

  final AppUpdateCheckResult? result;
  final bool postponed;
  final bool isChecking;
  final DateTime? lastAttemptAt;

  /// True when a newer build was found and the user has not postponed it.
  bool get hasActivePrompt => result != null && !postponed;

  /// The overlay should only render after startup auth settles on either an
  /// authenticated session or the login screen — never over the splash/error
  /// screen during initialization.
  bool isVisibleForAuth(AuthState authState) =>
      hasActivePrompt &&
      (authState is AuthAuthenticated || authState is AuthUnauthenticated);

  AppUpdatePromptState copyWith({
    AppUpdateCheckResult? result,
    bool? postponed,
    bool? isChecking,
    DateTime? lastAttemptAt,
  }) {
    return AppUpdatePromptState(
      result: result ?? this.result,
      postponed: postponed ?? this.postponed,
      isChecking: isChecking ?? this.isChecking,
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
    );
  }
}

/// Manages checking `GET /app-update` and displaying the single app-level
/// update overlay via [AppUpdateOverlayHost].
///
/// Using an immutable [Notifier] state with a single host above `GoRouter`'s
/// `Navigator` (inside `MaterialApp.router(builder: ...)`) avoids both:
/// - `showDialog` routes being discarded by startup navigation redirects; and
/// - page-scoped gates competing over ownership or tearing down / reparenting
///   `AppShell` (`LayoutBuilder` + `ShellRoute` navigator `GlobalObjectKey`)
///   when the update check completes after the dashboard mounts.
class AppUpdatePromptNotifier extends Notifier<AppUpdatePromptState> {
  @override
  AppUpdatePromptState build() => const AppUpdatePromptState();

  /// Checks the manifest if supported, not currently in flight, no update has
  /// been found yet, and (unless [force] is true) the retry cooldown elapsed.
  Future<void> ensureChecked(
    AppUpdateService service, {
    bool force = false,
  }) async {
    if (!service.isSupported) return;
    if (state.isChecking) return;
    if (state.result != null) return;

    final now = ref.read(appUpdateClockProvider)();
    final lastAttemptAt = state.lastAttemptAt;
    if (!force && lastAttemptAt != null) {
      final cooldown = ref.read(appUpdateRetryCooldownProvider);
      if (now.difference(lastAttemptAt) < cooldown) return;
    }

    state = state.copyWith(isChecking: true, lastAttemptAt: now);
    AppUpdateCheckResult? result;
    try {
      result = await service.checkForUpdate();
    } finally {
      if (ref.mounted) {
        final finishedAt = ref.read(appUpdateClockProvider)();
        state = state.copyWith(
          result: result,
          isChecking: false,
          lastAttemptAt: finishedAt,
        );
      }
    }
  }

  /// The user tapped "Nanti": hide for the rest of the session (ignored for
  /// mandatory updates).
  void postpone() {
    final result = state.result;
    if (result == null || result.isMandatory) return;
    state = state.copyWith(postponed: true);
  }
}

final appUpdatePromptProvider =
    NotifierProvider<AppUpdatePromptNotifier, AppUpdatePromptState>(
      AppUpdatePromptNotifier.new,
    );

/// Permanent app-level overlay host rendered in `MaterialApp.router(builder:)`.
///
/// The `Stack` structure and [child] slot never change when the update overlay
/// appears or disappears, so `GoRouter`, `AppShell`, and `LoginPage` are never
/// unmounted or reparented, and both authenticated and unauthenticated flows
/// share the exact same rendering path.
class AppUpdateOverlayHost extends ConsumerWidget {
  const AppUpdateOverlayHost({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prompt = ref.watch(appUpdatePromptProvider);
    final authState = ref.watch(authControllerProvider);
    final show = prompt.isVisibleForAuth(authState);

    return Stack(
      children: [
        IgnorePointer(
          ignoring: show,
          child: ExcludeFocus(excluding: show, child: child),
        ),
        if (show)
          Positioned.fill(
            child: Stack(
              children: [
                const Positioned.fill(child: _UpdateBarrier()),
                SafeArea(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: AppUpdateDialog(
                        result: prompt.result!,
                        actions: ref.read(appUpdateServiceProvider),
                        onPostpone: ref
                            .read(appUpdatePromptProvider.notifier)
                            .postpone,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Halus: latar halaman di belakang overlay diburamkan dan digelapkan
/// gradien biru tua, supaya kartu update terasa terangkat. Murni visual;
/// mekanisme host overlay terpusat tidak berubah.
class _UpdateBarrier extends StatelessWidget {
  const _UpdateBarrier();

  @override
  Widget build(BuildContext context) {
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFF172554).withValues(alpha: 0.48),
              Colors.black.withValues(alpha: 0.58),
            ],
          ),
        ),
      ),
    );
  }
}
