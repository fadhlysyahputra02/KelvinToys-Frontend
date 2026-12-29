import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/navigation/navigation_guard.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/app_notification.dart';
import 'notification_ui_helpers.dart';
import 'notifications_controller.dart';

/// Daftar notifikasi untuk admin, sales, dan admin gudang.
///
/// Daftar menonton state bersama [notificationsControllerProvider] yang
/// sama dengan badge lonceng dan toast, jadi notifikasi baru dari
/// realtime/polling langsung tampil di halaman yang sedang terbuka
/// (terbaru di atas) tanpa reload, dan tandai dibaca langsung sinkron
/// dengan badge. Item belum dibaca ditandai titik oranye dan latar
/// lembut; klik item menandai dibaca lalu membuka `target_path`-nya.
/// Mendukung tarik untuk menyegarkan dan muat halaman berikutnya.
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  @override
  void initState() {
    super.initState();
    // Segarkan setiap halaman dibuka agar daftar selalu mutakhir.
    Future.microtask(() {
      if (mounted) {
        unawaited(ref.read(notificationsControllerProvider.notifier).refresh());
      }
    });
  }

  Future<void> _openNotification(AppNotification notification) async {
    final auth = ref.read(authControllerProvider);
    final target = auth is AuthAuthenticated
        ? resolveNotificationTargetForUser(notification, user: auth.user)
        : resolveNotificationTarget(notification, role: UserRole.sales);

    if (target != null) {
      final canLeave = await ref
          .read(navigationGuardRegistryProvider)
          .confirmCanLeave();
      if (!canLeave || !mounted) return;
    }

    final ok = await ref
        .read(notificationsControllerProvider.notifier)
        .markRead(notification.id);
    if (!mounted) return;
    if (!ok) {
      AppSnackBar.showWarning(
        'Gagal menandai notifikasi dibaca. Periksa koneksi lalu coba lagi.',
        context: context,
        icon: Icons.cloud_off_outlined,
      );
    }
    if (target != null) {
      context.go(target);
    }
  }

  Future<void> _markAllRead() async {
    final ok = await ref
        .read(notificationsControllerProvider.notifier)
        .markAllRead();
    if (!mounted) return;
    if (ok) {
      AppSnackBar.showSuccess(
        'Semua notifikasi ditandai sudah dibaca.',
        context: context,
        icon: Icons.done_all_rounded,
      );
    } else {
      AppSnackBar.showWarning(
        'Gagal menandai semua dibaca. Periksa koneksi lalu coba lagi.',
        context: context,
        icon: Icons.cloud_off_outlined,
      );
    }
  }

  Widget _markAllReadButton(NotificationsState state, {bool expand = false}) {
    return OutlinedButton.icon(
      key: const ValueKey<String>('notifications-mark-all-read'),
      onPressed: state.unreadCount > 0 && !state.isMarkingAllRead
          ? _markAllRead
          : null,
      style: OutlinedButton.styleFrom(
        minimumSize: Size(expand ? double.infinity : 0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
      icon: state.isMarkingAllRead
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.done_all_rounded, size: 18),
      label: const Text('Tandai Semua Dibaca'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(notificationsControllerProvider);
    final auth = ref.watch(authControllerProvider);
    final homePath = auth is AuthAuthenticated
        ? AppRoutes.homeForUser(auth.user)
        : AppRoutes.salesHome;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isWide = MediaQuery.sizeOf(context).width >= 1024;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: () =>
              ref.read(notificationsControllerProvider.notifier).refresh(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Notifikasi',
                subtitle: state.unreadCount > 0
                    ? '${state.unreadCount} notifikasi belum dibaca.'
                    : 'Semua notifikasi sudah dibaca.',
                onBack: () => context.go(homePath),
                backTooltip: 'Kembali ke Beranda',
                actions: isWide ? [_markAllReadButton(state)] : const [],
              ),
              if (!isWide) ...[
                // Mobile/tablet: tombol selebar konten, simetris kiri-kanan
                // sejajar card notifikasi di bawahnya.
                _markAllReadButton(state, expand: true),
                const SizedBox(height: 12),
              ],
              if (state.isLoading && state.items.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: LinearProgressIndicator(minHeight: 3),
                ),
              if (state.error != null && state.items.isEmpty)
                _buildErrorCard(theme, colorScheme, state.error!.message)
              else if (state.isLoading && state.items.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (state.items.isEmpty)
                const AppEmptyState(
                  icon: Icons.notifications_none_rounded,
                  title: 'Belum ada notifikasi',
                  message:
                      'Kabar terbaru soal pesanan, stok, dan penjualan akan '
                      'muncul di sini. Santai dulu, semua aman.',
                )
              else ...[
                if (state.error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: MaterialBanner(
                      content: Text(state.error!.message),
                      actions: [
                        TextButton(
                          onPressed: () => ref
                              .read(notificationsControllerProvider.notifier)
                              .refresh(),
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                ...state.items.map(
                  (item) => _NotificationTile(
                    // Identitas per id agar item baru yang menyisip di
                    // atas tidak menggeser identitas tile di bawahnya.
                    key: ValueKey<String>('notification-tile-${item.id}'),
                    notification: item,
                    onTap: () => _openNotification(item),
                  ),
                ),
                if (state.hasMore)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 8),
                    child: Center(
                      child: OutlinedButton.icon(
                        key: const ValueKey<String>('notifications-load-more'),
                        onPressed: state.isLoadingMore
                            ? null
                            : () => ref
                                  .read(
                                    notificationsControllerProvider.notifier,
                                  )
                                  .loadMore(),
                        icon: state.isLoadingMore
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.expand_more_rounded, size: 18),
                        label: const Text('Muat Lebih Banyak'),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorCard(
    ThemeData theme,
    ColorScheme colorScheme,
    String message,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              Icons.cloud_off_outlined,
              size: 36,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              'Notifikasi belum bisa dimuat',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () =>
                  ref.read(notificationsControllerProvider.notifier).refresh(),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Coba Lagi'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.notification,
    required this.onTap,
    super.key,
  });

  final AppNotification notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final unread = notification.isUnread;
    final timeLabel = notificationJakartaTimeLabel(notification.createdAt);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: unread ? AppTheme.orangeSoftTint : colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey<String>('notification-item-${notification.id}'),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: unread
                    ? AppTheme.orangeBorderTint
                    : colorScheme.outlineVariant,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: unread
                        ? AppTheme.orangeSoftPill
                        : colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    notificationIconFor(notification),
                    size: 20,
                    color: unread
                        ? AppTheme.deepOrange
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        notification.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: unread
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                      if (notification.body.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          notification.body,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ],
                      if (timeLabel.isNotEmpty || unread) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            if (timeLabel.isNotEmpty) ...[
                              Icon(
                                Icons.schedule_rounded,
                                size: 14,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  timeLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  key: ValueKey<String>(
                                    'notification-time-${notification.id}',
                                  ),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                            if (timeLabel.isEmpty) const Spacer(),
                            if (unread) ...[
                              const SizedBox(width: 8),
                              Text(
                                'Belum dibaca',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: AppTheme.deepOrange,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: unread
                      ? Container(
                          key: ValueKey<String>(
                            'notification-unread-dot-${notification.id}',
                          ),
                          width: 9,
                          height: 9,
                          decoration: const BoxDecoration(
                            color: AppTheme.primaryOrange,
                            shape: BoxShape.circle,
                          ),
                        )
                      : Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: colorScheme.onSurfaceVariant,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
