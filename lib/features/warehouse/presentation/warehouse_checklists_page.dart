import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/indonesian_date.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/warehouse_repository.dart';
import '../domain/warehouse_models.dart';

/// Daftar checklist pengambilan. Dipakai Admin Gudang (item gudang
/// luar yang ditugaskan) dan Admin Utama ([adminMode], bisa checklist
/// semua lokasi dan melihat status per lokasi tersinkron).
class WarehouseChecklistsPage extends ConsumerStatefulWidget {
  const WarehouseChecklistsPage({this.adminMode = false, super.key});

  final bool adminMode;

  @override
  ConsumerState<WarehouseChecklistsPage> createState() =>
      _WarehouseChecklistsPageState();
}

class _WarehouseChecklistsPageState
    extends ConsumerState<WarehouseChecklistsPage> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  String _status = 'pending';
  bool _isLoading = true;
  ApiFailure? _error;
  List<WarehouseChecklistSummary> _items = const <WarehouseChecklistSummary>[];
  int _page = 1;
  int _lastPage = 1;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({int page = 1}) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(warehouseRepositoryProvider)
          .fetchChecklists(
            status: _status,
            search: _searchController.text,
            page: page,
          );
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _page = result.pagination.currentPage;
        _lastPage = result.pagination.lastPage;
        _total = result.pagination.total;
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

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _load());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ResponsiveCenterContainer(
      maxWidth: 1440,
      onRefresh: () => _load(page: _page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.adminMode ? 'Checklist Gudang' : 'Checklist Pengambilan',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            widget.adminMode
                ? 'Checklist pesanan terkonfirmasi/final semua lokasi. '
                      'Hasil checklist Admin Gudang tampil tersinkron per '
                      'lokasi; stok lokasi berkurang setelah checklist '
                      'lokasi itu lengkap.'
                : 'Pesanan terkonfirmasi atau final/lunas yang menunggu '
                      'pengecekan barang di gudang luar Anda.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppTheme.mutedText,
            ),
          ),
          const SizedBox(height: 16),
          AppFilterBar(
            search: AppSearchField(
              controller: _searchController,
              hintText: 'Cari nomor pesanan atau pelanggan...',
              onChanged: _onSearchChanged,
            ),
            filters: [
              AppFilterDropdown<String>(
                label: 'Status checklist',
                value: _status,
                options: const [
                  AppFilterOption(value: 'pending', label: 'Belum selesai'),
                  AppFilterOption(value: 'completed', label: 'Selesai'),
                  AppFilterOption(value: 'all', label: 'Semua'),
                ],
                onChanged: (value) {
                  setState(() => _status = value);
                  _load();
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            _ErrorCard(message: _error!.message, onRetry: _load)
          else if (_items.isEmpty)
            AppEmptyState(
              icon: Icons.fact_check_outlined,
              title: _status == 'pending'
                  ? 'Tidak ada checklist menunggu'
                  : 'Tidak ada checklist',
              message: _status == 'pending'
                  ? 'Pesanan yang terkonfirmasi atau final/lunas akan '
                        'muncul di sini untuk dicek gudang.'
                  : 'Belum ada checklist dengan status ini.',
            )
          else ...[
            for (final item in _items) ...[
              WarehouseChecklistCard(
                summary: item,
                onTap: () async {
                  await context.push(
                    widget.adminMode
                        ? AppRoutes.adminWarehouseChecklistDetail(item.orderId)
                        : AppRoutes.warehouseChecklistDetail(item.orderId),
                  );
                  if (mounted) await _load(page: _page);
                },
              ),
              const SizedBox(height: 12),
            ],
            if (_lastPage > 1)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  OutlinedButton.icon(
                    onPressed: _page > 1 ? () => _load(page: _page - 1) : null,
                    icon: const Icon(Icons.chevron_left),
                    label: const Text('Sebelumnya'),
                  ),
                  Text('Halaman $_page dari $_lastPage • $_total pesanan'),
                  OutlinedButton.icon(
                    onPressed: _page < _lastPage
                        ? () => _load(page: _page + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('Berikutnya'),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

class WarehouseChecklistCard extends StatelessWidget {
  const WarehouseChecklistCard({
    required this.summary,
    required this.onTap,
    super.key,
  });

  final WarehouseChecklistSummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final date = summary.finalizedAt ?? summary.confirmedAt;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final titleColumn = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        summary.orderNumber,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        summary.customerName,
                        style: theme.textTheme.bodyMedium,
                      ),
                      if (summary.locationStatuses.isNotEmpty)
                        for (final locationStatus in summary.locationStatuses)
                          Text(
                            locationStatus.label,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          )
                      else if (summary.locations.isNotEmpty)
                        Text(
                          summary.locationLabels,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      Text(
                        [
                          if (summary.salesOwner != null)
                            'Sales: ${summary.salesOwner!.displayName}',
                          if (summary.saleNumber != null) summary.saleNumber!,
                          if (date != null) formatIndonesianDateTime(date),
                        ].join(' • '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppTheme.mutedText,
                        ),
                      ),
                    ],
                  );
                  final badges = Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      StatusBadge(
                        label: summary.orderStatusLabel,
                        icon: summary.isFinalized
                            ? Icons.payments_outlined
                            : Icons.receipt_long_outlined,
                        backgroundColor: AppTheme.orangeSoftPill,
                        foregroundColor: AppTheme.deepOrange,
                        borderColor: AppTheme.orangeBorderTint,
                      ),
                      _checklistStatusBadge(summary.status),
                    ],
                  );
                  // Di layar sempit badge turun ke bawah judul supaya
                  // nomor pesanan tidak terjepit dan tidak overflow.
                  if (constraints.maxWidth < 560) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleColumn,
                        const SizedBox(height: 8),
                        badges,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: titleColumn),
                      const SizedBox(width: 8),
                      badges,
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: summary.progress,
                        minHeight: 8,
                        backgroundColor: AppTheme.orangeSoftPill,
                        color: summary.isCompleted
                            ? const Color(0xFF0F766E)
                            : AppTheme.primaryOrange,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${summary.checkedItems}/${summary.totalItems} item',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              if (summary.isCompleted &&
                  summary.completedBy != null &&
                  summary.completedAt != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Selesai dicek ${summary.completedBy!.displayName} • '
                  '${formatIndonesianDateTime(summary.completedAt!)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppTheme.mutedText,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

StatusBadge _checklistStatusBadge(WarehouseChecklistStatus status) {
  return switch (status) {
    WarehouseChecklistStatus.completed => const StatusBadge(
      label: 'Selesai dicek',
      icon: Icons.check_circle_outline,
      backgroundColor: Color(0xFFCCFBF1),
      foregroundColor: Color(0xFF0F3D38),
      borderColor: Color(0xFF99F6E4),
    ),
    WarehouseChecklistStatus.inProgress => const StatusBadge(
      label: 'Sedang dicek',
      icon: Icons.pending_actions_outlined,
      backgroundColor: Color(0xFFFEF3C7),
      foregroundColor: Color(0xFF92400E),
      borderColor: Color(0xFFFDE68A),
    ),
    WarehouseChecklistStatus.pending => const StatusBadge(
      label: 'Belum dicek',
      icon: Icons.fact_check_outlined,
      backgroundColor: Color(0xFFF5F5F4),
      foregroundColor: Color(0xFF44403C),
      borderColor: Color(0xFFE7E5E4),
    ),
  };
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      color: colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: colorScheme.onErrorContainer),
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('Coba lagi')),
          ],
        ),
      ),
    );
  }
}
