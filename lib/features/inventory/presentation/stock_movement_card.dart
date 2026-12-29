import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/indonesian_date.dart';
import '../domain/stock_movement.dart';

/// Kartu satu event riwayat pergerakan stok.
///
/// Dipakai bersama oleh halaman Riwayat Pergerakan Stok (Admin Utama
/// dan Admin Gudang) dan tab Pergerakan di detail barang Admin Utama,
/// supaya semua event tampil sama jelasnya: narasi pelaku + qty +
/// lokasi + sisa, saldo per lokasi dan total, pelaku nama + username,
/// waktu lengkap WIB, referensi, dan alasan bila ada.
class StockMovementCard extends StatelessWidget {
  const StockMovementCard({
    required this.movement,
    this.showProduct = true,
    super.key,
  });

  final StockMovement movement;

  /// Nama barang ditampilkan di halaman riwayat umum; di detail
  /// barang konteksnya sudah jelas sehingga bisa disembunyikan.
  final bool showProduct;

  String get _deltaLabel {
    if (movement.isTransfer) {
      // Qty yang dipindahkan, tidak pernah `+0 pcs`: total memang
      // tetap, tetapi stok berpindah lokasi.
      if (movement.isReturnToStoreTransfer &&
          !movement.isAdminPullToStoreTransfer) {
        return '${movement.eventQuantity} pcs kembali ke Store';
      }
      return '${movement.eventQuantity} pcs dipindahkan';
    }
    final delta = movement.quantityDelta;
    if (delta == 0) return 'Tanpa perubahan qty';
    return '${delta > 0 ? '+' : ''}$delta pcs';
  }

  String get _typeLabel {
    if (movement.isExternalStockRowDeletion) return 'Hapus Baris Stok';
    if (movement.isReturnToStoreTransfer &&
        !movement.isAdminPullToStoreTransfer) {
      return 'Turun Qty ke Store';
    }
    if (movement.isTransfer) return 'Transfer Stok';
    if (movement.isChecklistDeduction) return 'Checklist Pesanan';
    return movement.headlineLabel;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bucket = movement.stockBucket;
    final orderNumber = movement.orderNumber?.trim();
    final reference = movement.referenceDisplay;
    final showOrderLine =
        orderNumber != null &&
        orderNumber.isNotEmpty &&
        (reference == null || !reference.contains(orderNumber));
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showProduct) ...[
              Text(
                '${movement.productCode} — ${movement.productName}',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    movement.narrativeLabel,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _InfoChip(label: _deltaLabel),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _InfoChip(icon: Icons.category_outlined, label: _typeLabel),
                if (movement.locationLabel != null)
                  _InfoChip(
                    icon: Icons.location_on_outlined,
                    label: movement.locationLabel!,
                  ),
                if (bucket != null)
                  _InfoChip(
                    icon: Icons.inventory_2_outlined,
                    label: bucket.displayLabel,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            _DetailLine(label: 'Saldo', value: movement.balanceSummaryLabel),
            if (movement.locationLabel != null)
              _DetailLine(label: 'Lokasi', value: movement.locationLabel!),
            _DetailLine(label: 'Pelaku', value: movement.actorLabel),
            if (movement.createdAt != null)
              _DetailLine(
                label: 'Waktu',
                value: formatIndonesianDateTimeWib(movement.createdAt!),
              ),
            if (showOrderLine)
              _DetailLine(label: 'Pesanan', value: orderNumber),
            if (reference != null)
              _DetailLine(label: 'Referensi', value: reference),
            if (movement.reasonLabel != null)
              _DetailLine(label: 'Alasan', value: movement.reasonLabel!),
          ],
        ),
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(
      color: AppTheme.mutedText,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 84, child: Text(label, style: labelStyle)),
          Text(':', style: labelStyle),
          const SizedBox(width: 8),
          Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}

/// Chip informasi kartu pergerakan dengan ukuran seragam: tinggi,
/// padding, ikon, dan baseline teks sama untuk semua chip supaya
/// sejajar dan simetris di web maupun mobile saat wrap.
class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.label, this.icon});

  final String label;
  final IconData? icon;

  static const double height = 32;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const ValueKey('stock-movement-info-chip'),
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(height / 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(height: 1),
            ),
          ),
        ],
      ),
    );
  }
}
