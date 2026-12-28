import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/navigation/navigation_guard.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/app_notification.dart';
import 'notification_ui_helpers.dart';
import 'notifications_controller.dart';

/// Durasi toast bertahan sebelum meluncur keluar ke kanan.
const Duration notificationToastHoldDuration = Duration(seconds: 5);

/// Overlay toast notifikasi in-app.
///
/// Toast meluncur masuk dari kanan ke kiri menuju posisinya di kanan atas,
/// bertahan beberapa detik, lalu menutup kembali meluncur ke kanan.
/// Bila banyak notifikasi masuk berurutan, toast ditampilkan satu per satu
/// sesuai antrian. Klik toast menandai dibaca dan membuka tujuan
/// `target_path`-nya. Berlaku di web maupun Android saat aplikasi terbuka
/// (tanpa push notification).
class NotificationToastOverlay extends ConsumerWidget {
  const NotificationToastOverlay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeToast = ref.watch(notificationsControllerProvider).activeToast;
    if (activeToast == null) return const SizedBox.shrink();

    final isCompact =
        ResponsiveBreakpoints.of(context) == ScreenSizeClass.compact;

    return Positioned(
      top: isCompact ? 66 : 70,
      right: isCompact ? 12 : 20,
      left: isCompact ? 12 : null,
      child: Align(
        alignment: Alignment.topRight,
        child: _NotificationToastCard(
          // Key per notifikasi agar animasi masuk berulang untuk toast
          // berikutnya dalam antrian.
          key: ValueKey<String>('notification-toast-${activeToast.id}'),
          notification: activeToast,
        ),
      ),
    );
  }
}

class _NotificationToastCard extends ConsumerStatefulWidget {
  const _NotificationToastCard({required this.notification, super.key});

  final AppNotification notification;

  @override
  ConsumerState<_NotificationToastCard> createState() =>
      _NotificationToastCardState();
}

class _NotificationToastCardState extends ConsumerState<_NotificationToastCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _slide;
  late final Animation<double> _fade;
  Timer? _holdTimer;
  bool _isLeaving = false;
  bool _isHovered = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
      reverseDuration: const Duration(milliseconds: 320),
    );
    _slide = Tween<Offset>(
      begin: const Offset(1.15, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _controller.forward();
    _startHoldTimer();
  }

  void _startHoldTimer() {
    _holdTimer?.cancel();
    _holdTimer = Timer(notificationToastHoldDuration, _leave);
  }

  Future<void> _leave() async {
    if (_isLeaving || !mounted) return;
    _isLeaving = true;
    _holdTimer?.cancel();
    await _controller.reverse();
    if (!mounted) return;
    ref
        .read(notificationsControllerProvider.notifier)
        .dismissToast(widget.notification.id);
  }

  Future<void> _open() async {
    if (_isLeaving) return;
    final auth = ref.read(authControllerProvider);
    final target = auth is AuthAuthenticated
        ? resolveNotificationTargetForUser(
                widget.notification,
                user: auth.user,
              ) ??
              AppRoutes.notificationsForUser(auth.user)
        : resolveNotificationTarget(
                widget.notification,
                role: UserRole.sales,
              ) ??
              AppRoutes.salesNotifications;

    final canLeave = await ref
        .read(navigationGuardRegistryProvider)
        .confirmCanLeave();
    if (!canLeave || !mounted) return;

    _isLeaving = true;
    _holdTimer?.cancel();
    unawaited(
      ref
          .read(notificationsControllerProvider.notifier)
          .markRead(widget.notification.id),
    );
    context.go(target);
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final notification = widget.notification;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final width = screenWidth < 420 ? screenWidth - 24 : 360.0;

    return SlideTransition(
      position: _slide,
      child: FadeTransition(
        opacity: _fade,
        child: MouseRegion(
          onEnter: (_) {
            _isHovered = true;
            _holdTimer?.cancel();
          },
          onExit: (_) {
            if (_isHovered && !_isLeaving) _startHoldTimer();
            _isHovered = false;
          },
          child: Material(
            color: colorScheme.surface,
            elevation: 8,
            shadowColor: const Color(0x261C1917),
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const ValueKey<String>('notification-toast'),
              onTap: _open,
              child: Container(
                width: width,
                decoration: BoxDecoration(
                  border: Border.all(color: AppTheme.orangeBorderTint),
                  borderRadius: BorderRadius.circular(16),
                ),
                padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppTheme.orangeSoftTint,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        notificationIconFor(notification),
                        size: 20,
                        color: AppTheme.deepOrange,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  notification.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: AppTheme.primaryOrange,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ),
                          if (notification.body.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              notification.body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                height: 1.35,
                              ),
                            ),
                          ],
                          const SizedBox(height: 5),
                          Text(
                            'Ketuk untuk membuka',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: AppTheme.deepOrange,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const ValueKey<String>('notification-toast-close'),
                      tooltip: 'Tutup',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      onPressed: _leave,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
