import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Root messenger key shared across [KelvinToysApp] so transition notifications
/// never hold onto disposed page/widget contexts.
final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

enum AppSnackBarKind { info, success, warning, error }

/// Centralized floating notification manager with icon + short copy,
/// desktop max-width constraint, mobile safe margin, deduplication/cooldown,
/// and anti-stacking behavior.
class AppSnackBar {
  AppSnackBar._();

  static String? _lastDedupeKey;
  static DateTime? _lastShownAt;

  /// Test hook to override time source for cooldown checks.
  static DateTime Function() nowProvider = DateTime.now;

  static void resetDeduplicationForTest() {
    _lastDedupeKey = null;
    _lastShownAt = null;
  }

  static void clearAll([BuildContext? context]) {
    rootScaffoldMessengerKey.currentState?.clearSnackBars();
    if (context != null && context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
    }
    _lastDedupeKey = null;
    _lastShownAt = null;
  }

  static void showInfo(
    String message, {
    BuildContext? context,
    String? dedupeKey,
    Duration cooldown = const Duration(seconds: 4),
    Duration duration = const Duration(seconds: 4),
    IconData icon = Icons.info_outline,
  }) {
    _show(
      message: message,
      kind: AppSnackBarKind.info,
      context: context,
      dedupeKey: dedupeKey,
      cooldown: cooldown,
      duration: duration,
      icon: icon,
    );
  }

  static void showSuccess(
    String message, {
    BuildContext? context,
    String? dedupeKey,
    Duration cooldown = const Duration(seconds: 3),
    Duration duration = const Duration(seconds: 3),
    IconData icon = Icons.check_circle_outline,
  }) {
    _show(
      message: message,
      kind: AppSnackBarKind.success,
      context: context,
      dedupeKey: dedupeKey,
      cooldown: cooldown,
      duration: duration,
      icon: icon,
    );
  }

  static void showWarning(
    String message, {
    BuildContext? context,
    String? dedupeKey,
    Duration cooldown = const Duration(seconds: 5),
    Duration duration = const Duration(seconds: 4),
    IconData icon = Icons.warning_amber_rounded,
  }) {
    _show(
      message: message,
      kind: AppSnackBarKind.warning,
      context: context,
      dedupeKey: dedupeKey,
      cooldown: cooldown,
      duration: duration,
      icon: icon,
    );
  }

  static void showError(
    String message, {
    BuildContext? context,
    String? dedupeKey,
    Duration cooldown = const Duration(seconds: 4),
    Duration duration = const Duration(seconds: 5),
    IconData icon = Icons.error_outline,
  }) {
    _show(
      message: message,
      kind: AppSnackBarKind.error,
      context: context,
      dedupeKey: dedupeKey,
      cooldown: cooldown,
      duration: duration,
      icon: icon,
    );
  }

  static void _show({
    required String message,
    required AppSnackBarKind kind,
    required IconData icon,
    required Duration cooldown,
    required Duration duration,
    BuildContext? context,
    String? dedupeKey,
  }) {
    final messenger =
        rootScaffoldMessengerKey.currentState ??
        (context != null && context.mounted
            ? ScaffoldMessenger.maybeOf(context)
            : null);
    if (messenger == null || !messenger.mounted) return;

    final now = nowProvider();
    final effectiveKey = dedupeKey ?? '${kind.name}:$message';
    if (_lastDedupeKey == effectiveKey &&
        _lastShownAt != null &&
        now.difference(_lastShownAt!) < cooldown) {
      return;
    }

    _lastDedupeKey = effectiveKey;
    _lastShownAt = now;

    final messengerContext = messenger.context;
    final theme = Theme.of(messengerContext);
    final colorScheme = theme.colorScheme;
    final media = MediaQuery.maybeOf(messengerContext);
    final screenWidth = media?.size.width ?? 800;

    final (Color bg, Color fg) = switch (kind) {
      AppSnackBarKind.info => (const Color(0xFF1C1917), Colors.white),
      AppSnackBarKind.success => (const Color(0xFF065F46), Colors.white),
      AppSnackBarKind.warning => (const Color(0xFF9A3412), Colors.white),
      AppSnackBarKind.error => (colorScheme.error, colorScheme.onError),
    };

    final maxCardWidth = math.min(460.0, math.max(240.0, screenWidth - 32));

    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor: Colors.transparent,
        padding: EdgeInsets.zero,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        duration: duration,
        dismissDirection: DismissDirection.horizontal,
        content: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxCardWidth),
            child: Semantics(
              liveRegion: true,
              child: Material(
                elevation: 4,
                shadowColor: const Color(0x330F172A),
                color: bg,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 18, color: fg),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          message,
                          softWrap: true,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: fg,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
