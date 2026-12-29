import 'package:flutter/material.dart';

import '../../../app/routes.dart';
import '../../auth/domain/user_account.dart';
import '../domain/app_notification.dart';

/// Ikon lembut per jenis notifikasi; jenis tak dikenal memakai lonceng.
IconData notificationIconFor(AppNotification notification) {
  final type = notification.type.toLowerCase();
  final target = (notification.targetType ?? '').toLowerCase();
  bool has(String needle) => type.contains(needle) || target.contains(needle);

  // Hasil keputusan pengajuan perpindahan + transfer stok: ikon
  // persetujuan/transfer, judul + isi notifikasi tetap persis dari
  // backend dan target_path-nya diarahkan ke halaman persetujuan /
  // pengajuan oleh resolveNotificationTarget di bawah.
  if (has('transfer_request') || has('persetujuan') || has('pengajuan')) {
    return Icons.fact_check_outlined;
  }
  if (has('transfer')) return Icons.swap_horiz_outlined;
  if (has('order') || has('pesanan')) return Icons.receipt_long_outlined;
  if (has('stock') || has('stok') || has('inventory')) {
    return Icons.inventory_2_outlined;
  }
  if (has('return') || has('retur')) {
    return Icons.assignment_return_outlined;
  }
  if (has('sale') || has('penjualan') || has('payment') || has('bayar')) {
    return Icons.point_of_sale_outlined;
  }
  if (has('customer') || has('pelanggan')) {
    return Icons.store_mall_directory_outlined;
  }
  if (has('product') || has('barang')) return Icons.shopping_bag_outlined;
  if (has('import')) return Icons.upload_file_outlined;
  if (has('user') || has('sales')) return Icons.group_outlined;
  return Icons.notifications_outlined;
}

/// Waktu relatif berbahasa Indonesia, mis. "5 menit lalu".
String notificationRelativeTime(DateTime? time, {DateTime? now}) {
  if (time == null) return '';
  final current = now ?? DateTime.now();
  final local = time.toLocal();
  final diff = current.difference(local);

  if (diff.isNegative || diff.inSeconds < 60) return 'Baru saja';
  if (diff.inMinutes < 60) return '${diff.inMinutes} menit lalu';
  if (diff.inHours < 24) return '${diff.inHours} jam lalu';

  final today = DateTime(current.year, current.month, current.day);
  final thatDay = DateTime(local.year, local.month, local.day);
  final dayDiff = today.difference(thatDay).inDays;
  if (dayDiff == 1) return 'Kemarin';
  if (dayDiff < 7) return '$dayDiff hari lalu';

  const months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  final base = '${local.day} ${months[local.month - 1]}';
  return local.year == current.year ? base : '$base ${local.year}';
}

/// Ubah `target_path` dari server menjadi path internal yang aman untuk
/// role pengguna. Mengembalikan `null` bila tidak ada tujuan valid
/// (mis. path eksternal atau milik role lain).
String? resolveNotificationTarget(
  AppNotification notification, {
  required UserRole role,
}) {
  final raw = notification.targetPath?.trim();
  if (raw == null || raw.isEmpty) return null;
  final withSlash = raw.startsWith('/') ? raw : '/$raw';
  return AppRoutes.sanitizeInternalRedirect(withSlash, role: role);
}

/// Seperti [resolveNotificationTarget], tetapi menerima semua area
/// sesuai gabungan akses akun karyawan multi-akses.
String? resolveNotificationTargetForUser(
  AppNotification notification, {
  required UserAccount user,
}) {
  final raw = notification.targetPath?.trim();
  if (raw == null || raw.isEmpty) return null;
  final withSlash = raw.startsWith('/') ? raw : '/$raw';
  return AppRoutes.sanitizeInternalRedirectForUser(withSlash, user: user);
}

/// Label badge lonceng; dibatasi "99+" agar tidak melebar.
String notificationBadgeLabel(int count) => count > 99 ? '99+' : '$count';

/// Jam notifikasi dalam waktu Indonesia Barat (Asia/Jakarta, UTC+7),
/// mis. "25 Des 2026 • 20.14 WIB". Selalu tanggal + jam agar tiap card
/// jelas kapan notifikasi masuk, apa pun zona waktu perangkat.
String notificationJakartaTimeLabel(DateTime? time) {
  if (time == null) return '';
  final jakarta = time.toUtc().add(const Duration(hours: 7));
  const months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  final hour = jakarta.hour.toString().padLeft(2, '0');
  final minute = jakarta.minute.toString().padLeft(2, '0');
  return '${jakarta.day} ${months[jakarta.month - 1]} ${jakarta.year} '
      '• $hour.$minute WIB';
}
