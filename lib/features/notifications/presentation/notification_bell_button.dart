import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import 'notification_ui_helpers.dart';
import 'notifications_controller.dart';

/// Ikon lonceng dengan badge jumlah belum dibaca, dipakai di top bar shell
/// admin maupun sales (web dan Android).
class NotificationBellButton extends ConsumerWidget {
  const NotificationBellButton({
    required this.onTap,
    this.isSelected = false,
    super.key,
  });

  final VoidCallback onTap;
  final bool isSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unreadCount = ref.watch(
      notificationsControllerProvider.select((state) => state.unreadCount),
    );
    final colorScheme = Theme.of(context).colorScheme;

    final bell = Icon(
      isSelected || unreadCount > 0
          ? Icons.notifications_rounded
          : Icons.notifications_outlined,
      size: 20,
      color: isSelected ? AppTheme.deepOrange : colorScheme.onSurfaceVariant,
    );

    return Tooltip(
      message: unreadCount > 0
          ? 'Notifikasi ($unreadCount belum dibaca)'
          : 'Notifikasi',
      child: Material(
        color: isSelected ? AppTheme.orangeSoftTint : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: const ValueKey<String>('notification-bell'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Center(
              child: unreadCount > 0
                  ? Badge(
                      key: const ValueKey<String>('notification-badge'),
                      label: Text(notificationBadgeLabel(unreadCount)),
                      backgroundColor: AppTheme.primaryOrange,
                      textColor: Colors.white,
                      child: bell,
                    )
                  : bell,
            ),
          ),
        ),
      ),
    );
  }
}
