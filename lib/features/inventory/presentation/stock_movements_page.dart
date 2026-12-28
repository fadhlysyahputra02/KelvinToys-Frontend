import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/indonesian_date.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../stock_locations/data/stock_locations_repository.dart';
import '../../stock_locations/domain/stock_location.dart';
import '../domain/stock_movement.dart';
import 'stock_movements_controller.dart';

/// Riwayat pergerakan stok dengan filter lokasi, jenis pergerakan
/// (`movement_type`: transfer, pengurangan checklist, edit qty,
/// tambah/hapus barang, batal/release reservasi, retur), tanggal,
/// dan pencarian barang.
///
/// Admin Utama memakai `GET /admin/inventory/movements`; Admin
/// Gudang ([adminGudangMode]) memakai
/// `GET /admin-gudang/stock-movements` untuk lokasi tugasnya.
/// Deep-link: `?product_id=`, `?stock_location_id=`,
/// `?movement_type=`, `?date_from=`, `?date_to=`, `?search=`
/// (`?category=` lama dipetakan ke movement_type terdekat).
class StockMovementsPage extends ConsumerStatefulWidget {
  const StockMovementsPage({
    this.queryParameters = const <String, String>{},
    this.adminGudangMode = false,
    super.key,
  });

  final Map<String, String> queryParameters;
  final bool adminGudangMode;

  @override
  ConsumerState<StockMovementsPage> createState() => _StockMovementsPageState();
}

class _StockMovementsPageState extends ConsumerState<StockMovementsPage> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  List<StockLocation> _locations = const <StockLocation>[];

  @override
  void initState() {
    super.initState();
    _searchController.text = widget.queryParameters['search'] ?? '';
    Future.microtask(() async {
      if (!mounted) return;
      if (!widget.adminGudangMode) await _loadLocations();
      if (!mounted) return;
      final movementType =
          widget.queryParameters['movement_type'] ??
          _movementTypeForCategoryParam(widget.queryParameters['category']);
      ref
          .read(stockMovementsControllerProvider.notifier)
          .loadMovements(
            page: 1,
            movementTypeFilter: movementType,
            updateMovementTypeFilter: true,
            dateFrom: widget.queryParameters['date_from'],
            updateDateFrom: true,
            dateTo: widget.queryParameters['date_to'],
            updateDateTo: true,
            stockLocationIdFilter: int.tryParse(
              widget.queryParameters['stock_location_id'] ?? '',
            ),
            updateStockLocationIdFilter: true,
            searchQuery: _searchController.text,
            productIdFilter: int.tryParse(
              widget.queryParameters['product_id'] ?? '',
            ),
            updateProductIdFilter: true,
          );
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadLocations() async {
    try {
      final locations = await ref
          .read(stockLocationsRepositoryProvider)
          .fetchStockLocations();
      if (!mounted) return;
      setState(() => _locations = locations);
    } catch (_) {
      // Filter lokasi bersifat pelengkap; riwayat tetap bisa dibuka
      // dengan pilihan "Semua lokasi" bila daftar lokasi gagal dimuat.
    }
  }

  static String? _movementTypeForCategoryParam(String? category) {
    return switch (category) {
      'transfer' => 'transfer',
      'checklist_deduction' => 'checklist_deduction',
      'quantity_edit' => 'quantity_edit',
      'add_delete' => 'product_added',
      'cancel_release' => 'reservation_release',
      'return' => 'sales_return',
      _ => null,
    };
  }

  static String _dateParam(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  Future<void> _pickDate({required bool isFrom}) async {
    final state = ref.read(stockMovementsControllerProvider);
    final current = DateTime.tryParse(
      (isFrom ? state.dateFrom : state.dateTo) ?? '',
    );
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    final controller = ref.read(stockMovementsControllerProvider.notifier);
    if (isFrom) {
      controller.loadMovements(
        page: 1,
        dateFrom: _dateParam(picked),
        updateDateFrom: true,
      );
    } else {
      controller.loadMovements(
        page: 1,
        dateTo: _dateParam(picked),
        updateDateTo: true,
      );
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      ref
          .read(stockMovementsControllerProvider.notifier)
          .loadMovements(page: 1, searchQuery: value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(stockMovementsControllerProvider);
    final controller = ref.read(stockMovementsControllerProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: () => controller.loadMovements(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Riwayat Pergerakan Stok',
                subtitle: widget.adminGudangMode
                    ? 'Pergerakan stok gudang luar yang ditugaskan '
                          'kepada Anda.'
                    : 'Transfer, pengurangan checklist, edit qty, '
                          'tambah/hapus barang, batal/release reservasi, '
                          'dan retur per lokasi.',
                onBack: () => context.go(
                  widget.adminGudangMode
                      ? AppRoutes.warehouseProducts
                      : AppRoutes.adminProducts,
                ),
                backTooltip: widget.adminGudangMode
                    ? 'Kembali ke Barang Gudang Luar'
                    : 'Kembali ke Barang & Stok',
              ),
              AppFilterBar(
                search: AppSearchField(
                  controller: _searchController,
                  hintText: 'Cari kode atau nama barang...',
                  onChanged: _onSearchChanged,
                  onSubmitted: (value) =>
                      controller.loadMovements(page: 1, searchQuery: value),
                  onClear: () =>
                      controller.loadMovements(page: 1, searchQuery: ''),
                ),
                filters: [
                  if (!widget.adminGudangMode)
                    AppFilterDropdown<int?>(
                      label: 'Lokasi',
                      value: state.stockLocationIdFilter,
                      options: [
                        const AppFilterOption<int?>(
                          value: null,
                          label: 'Semua lokasi',
                        ),
                        for (final location in _locations)
                          AppFilterOption<int?>(
                            value: location.id,
                            label: location.receiptLabel,
                          ),
                      ],
                      onChanged: (nextLocationId) {
                        controller.loadMovements(
                          page: 1,
                          stockLocationIdFilter: nextLocationId,
                          updateStockLocationIdFilter: true,
                        );
                      },
                    ),
                  AppFilterDropdown<String?>(
                    label: 'Jenis Pergerakan',
                    value: state.movementTypeFilter,
                    options: [
                      const AppFilterOption<String?>(
                        value: null,
                        label: 'Semua jenis',
                      ),
                      for (final type in StockMovement.knownMovementTypes)
                        AppFilterOption<String?>(
                          value: type,
                          label: StockMovement.labelForMovementType(type),
                        ),
                    ],
                    onChanged: (nextType) {
                      controller.loadMovements(
                        page: 1,
                        movementTypeFilter: nextType,
                        updateMovementTypeFilter: true,
                      );
                    },
                  ),
                  _DateFilterButton(
                    label: 'Dari',
                    value: state.dateFrom,
                    onPick: () => _pickDate(isFrom: true),
                    onClear: state.dateFrom == null
                        ? null
                        : () => controller.loadMovements(
                            page: 1,
                            dateFrom: null,
                            updateDateFrom: true,
                          ),
                  ),
                  _DateFilterButton(
                    label: 'Sampai',
                    value: state.dateTo,
                    onPick: () => _pickDate(isFrom: false),
                    onClear: state.dateTo == null
                        ? null
                        : () => controller.loadMovements(
                            page: 1,
                            dateTo: null,
                            updateDateTo: true,
                          ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (state.isLoading)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (state.error != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Text(
                          state.error!.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colorScheme.error,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(state.error!.message),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => controller.loadMovements(),
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (state.items.isEmpty)
                const AppEmptyState(
                  icon: Icons.swap_vert_circle_outlined,
                  title: 'Belum ada riwayat pergerakan stok.',
                  message:
                      'Coba ubah filter lokasi, jenis, tanggal, atau pencarian '
                      'barang.',
                )
              else ...[
                ...state.items.map(
                  (movement) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _MovementCard(movement: movement),
                  ),
                ),
                if (state.pagination != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Halaman ${state.pagination!.currentPage} dari '
                            '${state.pagination!.lastPage} '
                            '(${state.pagination!.total} entri)',
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              OutlinedButton(
                                onPressed:
                                    !state.isLoading &&
                                        state.pagination!.hasPreviousPage
                                    ? () => controller.loadMovements(
                                        page: state.pagination!.currentPage - 1,
                                      )
                                    : null,
                                child: const Text('Sebelumnya'),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed:
                                    !state.isLoading &&
                                        state.pagination!.hasNextPage
                                    ? () => controller.loadMovements(
                                        page: state.pagination!.currentPage + 1,
                                      )
                                    : null,
                                child: const Text('Berikutnya'),
                              ),
                            ],
                          ),
                        ],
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
}

class _MovementCard extends StatelessWidget {
  const _MovementCard({required this.movement});

  final StockMovement movement;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final delta = movement.quantityDelta;
    // Transfer gabungan menampilkan qty yang dipindahkan, bukan
    // selisih bertanda satu lokasi.
    final deltaLabel = movement.isCombinedTransfer
        ? '${delta.abs()} pcs'
        : '${delta >= 0 ? '+' : ''}$delta pcs';
    final bucket = movement.stockBucket;
    final headline =
        movement.headlineLabel +
        (bucket != null && !movement.headlineLabel.contains(bucket.displayLabel)
            ? ' (${bucket.displayLabel})'
            : '');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    '${movement.productCode} — ${movement.productName}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Chip(
                  label: Text(deltaLabel),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              headline,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Chip(
                  avatar: const Icon(Icons.category_outlined, size: 16),
                  label: Text(movement.category.displayLabel),
                  visualDensity: VisualDensity.compact,
                ),
                if (movement.locationLabel != null)
                  Chip(
                    avatar: const Icon(Icons.location_on_outlined, size: 16),
                    label: Text(movement.locationLabel!),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            _DetailLine(label: 'Saldo', value: movement.balanceSummaryLabel),
            _DetailLine(label: 'Pelaku', value: movement.actorLabel),
            if (movement.createdAt != null)
              _DetailLine(
                label: 'Waktu',
                value: formatIndonesianDateTimeWib(movement.createdAt!),
              ),
            if (movement.referenceDisplay != null)
              _DetailLine(
                label: 'Referensi',
                value: movement.referenceDisplay!,
              ),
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

class _DateFilterButton extends StatelessWidget {
  const _DateFilterButton({
    required this.label,
    required this.value,
    required this.onPick,
    required this.onClear,
  });

  final String label;
  final String? value;
  final VoidCallback onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: OutlinedButton.icon(
            onPressed: onPick,
            icon: const Icon(Icons.calendar_month_outlined, size: 18),
            label: Text(
              value == null ? label : '$label: $value',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        if (onClear != null)
          IconButton(
            tooltip: 'Hapus filter tanggal $label',
            onPressed: onClear,
            icon: const Icon(Icons.close, size: 18),
          ),
      ],
    );
  }
}
