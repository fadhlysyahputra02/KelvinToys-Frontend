import 'package:flutter/material.dart';

import '../../../core/utils/indonesian_date.dart';
import '../domain/customer.dart';

/// Label tanggal order terakhir pelanggan dalam Asia/Jakarta,
/// mis. `29 Desember 2026`. `—` bila belum pernah order.
String customerLastOrderDateLabel(Customer customer) {
  final lastOrderAt = customer.lastOrderAt;
  if (lastOrderAt == null) return '—';
  return formatIndonesianDateWib(lastOrderAt);
}

/// Label total hari sejak order terakhir sampai sekarang
/// (kalender Asia/Jakarta): `Hari ini (0 hari)` untuk order hari ini,
/// `1 hari lalu`, `5 hari lalu`, dan seterusnya. `null` bila pelanggan
/// belum pernah order.
String? customerDaysSinceLastOrderLabel(Customer customer, {DateTime? now}) {
  final days = customer.effectiveDaysSinceLastOrder(now: now);
  if (days == null) return null;
  if (days == 0) return 'Hari ini (0 hari)';
  return '$days hari lalu';
}

/// Ringkasan satu baris order terakhir untuk kartu/detail:
/// `Order terakhir 29 Desember 2026 • Hari ini (0 hari)`, atau
/// `Belum pernah order` bila pelanggan belum pernah order.
String customerLastOrderSummaryLabel(Customer customer, {DateTime? now}) {
  if (!customer.hasOrdered) return 'Belum pernah order';
  final daysLabel = customerDaysSinceLastOrderLabel(customer, now: now);
  final dateLabel = customerLastOrderDateLabel(customer);
  if (dateLabel == '—') return 'Order terakhir • $daysLabel';
  return 'Order terakhir $dateLabel • $daysLabel';
}

/// Pill jarak order terakhir: hijau untuk hari ini, makin hangat
/// warnanya makin lama pelanggan tidak order (kuning lewat seminggu,
/// merah lewat 15 hari — sejalan batas auto-nonaktif pelanggan).
/// Pelanggan yang belum pernah order tampil pill netral
/// `Belum pernah order`.
class CustomerLastOrderChip extends StatelessWidget {
  const CustomerLastOrderChip({required this.customer, this.now, super.key});

  final Customer customer;

  /// Acuan "sekarang" untuk hitungan hari; bawaan waktu perangkat.
  /// Diisi eksplisit hanya untuk pengujian.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final days = customer.effectiveDaysSinceLastOrder(now: now);

    final (label, icon, background, foreground, border) = switch (days) {
      null => (
        'Belum pernah order',
        Icons.history_toggle_off_rounded,
        colorScheme.surfaceContainerHighest,
        colorScheme.onSurfaceVariant,
        colorScheme.outlineVariant,
      ),
      0 => (
        'Hari ini (0 hari)',
        Icons.today_rounded,
        const Color(0xFFCCFBF1),
        const Color(0xFF0F3D38),
        const Color(0xFF99F6E4),
      ),
      <= 7 => (
        '$days hari lalu',
        Icons.schedule_rounded,
        colorScheme.primaryContainer,
        colorScheme.onPrimaryContainer,
        colorScheme.primary.withValues(alpha: 0.30),
      ),
      <= 15 => (
        '$days hari lalu',
        Icons.schedule_rounded,
        const Color(0xFFFEF3C7),
        const Color(0xFF713F12),
        const Color(0xFFFDE68A),
      ),
      _ => (
        '$days hari lalu',
        Icons.warning_amber_rounded,
        colorScheme.errorContainer,
        colorScheme.onErrorContainer,
        colorScheme.error.withValues(alpha: 0.30),
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: foreground),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foreground,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Kotak ringkasan order terakhir dua kolom simetris untuk kartu
/// pelanggan mobile: kiri tanggal order terakhir, kanan pill jarak
/// harinya rata kanan.
class CustomerLastOrderSummaryBox extends StatelessWidget {
  const CustomerLastOrderSummaryBox({
    required this.customer,
    this.now,
    super.key,
  });

  final Customer customer;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.receipt_long_outlined,
            size: 20,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Order terakhir',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  customerLastOrderDateLabel(customer),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          CustomerLastOrderChip(customer: customer, now: now),
        ],
      ),
    );
  }
}
