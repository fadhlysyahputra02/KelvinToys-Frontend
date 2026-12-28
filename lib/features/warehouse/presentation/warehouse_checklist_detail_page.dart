import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/indonesian_date.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../data/warehouse_repository.dart';
import '../domain/warehouse_models.dart';

/// Detail checklist satu pesanan. Gudang mencentang item yang sudah
/// diambil lalu menandai selesai; admin ([readOnly]) hanya memantau.
class WarehouseChecklistDetailPage extends ConsumerStatefulWidget {
  const WarehouseChecklistDetailPage({
    required this.orderId,
    this.readOnly = false,
    super.key,
  });

  final int orderId;
  final bool readOnly;

  @override
  ConsumerState<WarehouseChecklistDetailPage> createState() =>
      _WarehouseChecklistDetailPageState();
}

class _WarehouseChecklistDetailPageState
    extends ConsumerState<WarehouseChecklistDetailPage> {
  bool _isLoading = true;
  bool _isSubmitting = false;
  final Set<int> _busyItemIds = <int>{};
  ApiFailure? _error;
  WarehouseChecklistDetail? _detail;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final detail = await ref
          .read(warehouseRepositoryProvider)
          .fetchChecklistDetail(widget.orderId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _isLoading = false;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _error = failure;
        _isLoading = false;
      });
    }
  }

  Future<void> _toggleItem(WarehouseChecklistItem item, bool value) async {
    if (_busyItemIds.contains(item.id)) return;
    setState(() => _busyItemIds.add(item.id));
    try {
      final detail = await ref
          .read(warehouseRepositoryProvider)
          .setItemChecked(
            orderId: widget.orderId,
            itemId: item.id,
            isChecked: value,
          );
      if (!mounted) return;
      setState(() => _detail = detail);
    } on ApiFailure catch (failure) {
      AppSnackBar.showError(failure.message);
      await _load();
    } finally {
      if (mounted) setState(() => _busyItemIds.remove(item.id));
    }
  }

  Future<void> _complete(WarehouseChecklistLocationGroup group) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tandai checklist selesai?'),
        content: Text(
          'Pastikan semua barang ${group.label} sudah diambil sesuai '
          'qty lokasi ini. Checklist lokasi lain tidak ikut selesai, '
          'dan checklist ini masih bisa dibuka lagi bila perlu.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Ya, selesai'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      final detail = await ref
          .read(warehouseRepositoryProvider)
          .completeChecklist(
            widget.orderId,
            stockLocationId: group.location.id == 0 ? null : group.location.id,
          );
      if (!mounted) return;
      setState(() => _detail = detail);
      AppSnackBar.showSuccess(
        'Checklist gudang selesai. Admin dan sales diberi tahu.',
      );
    } on ApiFailure catch (failure) {
      AppSnackBar.showError(failure.message);
      await _load();
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _reopen(WarehouseChecklistLocationGroup group) async {
    setState(() => _isSubmitting = true);
    try {
      final detail = await ref
          .read(warehouseRepositoryProvider)
          .reopenChecklist(
            widget.orderId,
            stockLocationId: group.location.id == 0 ? null : group.location.id,
          );
      if (!mounted) return;
      setState(() => _detail = detail);
      AppSnackBar.showInfo('Checklist dibuka lagi.');
    } on ApiFailure catch (failure) {
      AppSnackBar.showError(failure.message);
      await _load();
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null || _detail == null) {
      return ResponsiveCenterContainer(
        maxWidth: 1440,
        child: Card(
          color: theme.colorScheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _error?.message ?? 'Checklist tidak ditemukan.',
                    style: TextStyle(color: theme.colorScheme.onErrorContainer),
                  ),
                ),
                TextButton(onPressed: _load, child: const Text('Coba lagi')),
              ],
            ),
          ),
        ),
      );
    }

    final detail = _detail!;
    final summary = detail.summary;
    final date = summary.finalizedAt ?? summary.confirmedAt;

    return ResponsiveCenterContainer(
      maxWidth: 1440,
      onRefresh: _load,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          summary.orderNumber,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Chip(label: Text(summary.orderStatusLabel)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _SummaryRow(label: 'Pelanggan', value: summary.customerName),
                  if (summary.salesOwner != null)
                    _SummaryRow(
                      label: 'Sales',
                      value: summary.salesOwner!.displayName,
                    ),
                  if (summary.saleNumber != null)
                    _SummaryRow(label: 'Penjualan', value: summary.saleNumber!),
                  if (date != null)
                    _SummaryRow(
                      label: summary.isFinalized
                          ? 'Final/lunas'
                          : 'Terkonfirmasi',
                      value: formatIndonesianDateTime(date),
                    ),
                  if (summary.notes != null && summary.notes!.trim().isNotEmpty)
                    _SummaryRow(label: 'Catatan', value: summary.notes!),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: summary.progress,
                            minHeight: 10,
                            backgroundColor: AppTheme.orangeSoftPill,
                            color: summary.isCompleted
                                ? const Color(0xFF0F766E)
                                : AppTheme.primaryOrange,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '${summary.checkedItems}/${summary.totalItems} item • '
                        '${summary.status.displayLabel}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  if (summary.isCompleted &&
                      summary.completedBy != null &&
                      summary.completedAt != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Selesai dicek ${summary.completedBy!.displayName} • '
                      '${formatIndonesianDateTime(summary.completedAt!)}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: const Color(0xFF0F766E),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (widget.readOnly) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Mode pantau admin: centang dan penyelesaian dilakukan '
                      'oleh akun gudang.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppTheme.mutedText,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Satu kelompok per lokasi pengambilan: qty item adalah qty
          // lokasi itu saja (Stock Gudang Store / Stock Gudang Luar).
          for (final group in detail.displayGroups) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            group.label,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          Text(
                            'Barang yang harus diambil dari lokasi ini '
                            '(${group.items.length} item • '
                            '${group.totalPieces} pcs) • '
                            '${group.effectiveCheckedItems}/'
                            '${group.effectiveTotalItems} dicek • '
                            '${group.status.displayLabel}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppTheme.mutedText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (final item in group.items)
                      CheckboxListTile(
                        value: item.isChecked,
                        onChanged:
                            widget.readOnly ||
                                group.isCompleted ||
                                _busyItemIds.contains(item.id)
                            ? null
                            : (value) => _toggleItem(item, value ?? false),
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(
                          '${item.itemCode} — ${item.productName}',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            decoration: item.isChecked
                                ? TextDecoration.lineThrough
                                : null,
                            color: item.isChecked ? AppTheme.mutedText : null,
                          ),
                        ),
                        subtitle: Text(
                          [
                            item.qtyLabel,
                            if (item.isChecked && item.checkedBy != null)
                              'Dicek ${item.checkedBy!.displayName}'
                                  '${item.checkedAt != null ? ' • ${formatIndonesianDateTime(item.checkedAt!)}' : ''}',
                          ].join('\n'),
                        ),
                        secondary: _busyItemIds.contains(item.id)
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : null,
                      ),
                    if (!widget.readOnly)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                        child: group.isCompleted
                            ? OutlinedButton.icon(
                                onPressed: _isSubmitting
                                    ? null
                                    : () => _reopen(group),
                                icon: const Icon(Icons.lock_open_outlined),
                                label: Text(
                                  'Buka Lagi Checklist ${group.label}',
                                ),
                              )
                            : FilledButton.icon(
                                onPressed:
                                    _isSubmitting ||
                                        group.items.isEmpty ||
                                        !group.items.every(
                                          (item) => item.isChecked,
                                        )
                                    ? null
                                    : () => _complete(group),
                                icon: const Icon(Icons.fact_check_outlined),
                                label: Text(
                                  group.items.every((item) => item.isChecked)
                                      ? 'Tandai Checklist ${group.label} Selesai'
                                      : 'Centang semua item ${group.label} '
                                            'untuk menyelesaikan '
                                            '(${group.effectiveCheckedItems}/'
                                            '${group.effectiveTotalItems})',
                                ),
                              ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

/// Baris ringkasan label : nilai dengan lebar label tetap, supaya titik
/// dua sejajar vertikal dan nilai panjang wrap tanpa menggesernya.
class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(
      color: AppTheme.mutedText,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 116, child: Text(label, style: labelStyle)),
          Text(':', style: labelStyle),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
