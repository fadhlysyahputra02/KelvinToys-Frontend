import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/realtime/reverb_client.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/status_badge.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../inventory/domain/inventory_product.dart';
import '../../inventory/presentation/inventory_products_controller.dart';
import '../../orders/presentation/orders_controller.dart';
import '../../stock_locations/presentation/stock_location_widgets.dart';

class UnifiedProductsPage extends ConsumerStatefulWidget {
  const UnifiedProductsPage({
    this.queryParameters = const <String, String>{},
    super.key,
  });

  final Map<String, String> queryParameters;

  @override
  ConsumerState<UnifiedProductsPage> createState() =>
      _UnifiedProductsPageState();
}

class _UnifiedProductsPageState extends ConsumerState<UnifiedProductsPage>
    with WidgetsBindingObserver {
  final _searchController = TextEditingController();
  Timer? _pollingTimer;
  Timer? _realtimeDebounce;
  StreamSubscription<InventoryAvailabilityEvent>? _realtimeSub;
  StreamSubscription<ReverbConnectionState>? _reverbStateSub;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() {
      if (mounted) {
        final page = int.tryParse(widget.queryParameters['page'] ?? '') ?? 1;
        final rawStatus = widget.queryParameters['status']?.toLowerCase();
        final statusFilter = switch (rawStatus) {
          'aktif' => true,
          'nonaktif' => false,
          _ => null,
        };
        ref
            .read(inventoryProductsControllerProvider.notifier)
            .loadProducts(
              page: page < 1 ? 1 : page,
              statusFilter: statusFilter,
              updateStatusFilter: true,
            );
      }
    });
    _listenRealtime();
    _startPolling();
  }

  void _listenRealtime() {
    final reverb = ref.read(reverbClientProvider);
    _realtimeSub = reverb.availabilityEvents.listen((event) {
      if (!mounted) return;
      final items = ref.read(inventoryProductsControllerProvider).items;
      final match = items.where((p) => p.id == event.productId).firstOrNull;
      if (match == null || event.inventoryRevision <= match.inventoryRevision) {
        return;
      }
      _realtimeDebounce?.cancel();
      _realtimeDebounce = Timer(const Duration(milliseconds: 250), () {
        if (!mounted || _lifecycleState != AppLifecycleState.resumed) return;
        ref
            .read(inventoryProductsControllerProvider.notifier)
            .loadProducts(background: true);
      });
    });
    _reverbStateSub = reverb.connectionStateStream.listen((state) {
      if (!mounted) return;
      if (state == ReverbConnectionState.connected &&
          _lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent != false) {
        ref
            .read(inventoryProductsControllerProvider.notifier)
            .loadProducts(background: true);
      }
    });
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    final interval = ref.read(orderPollingIntervalProvider);
    if (interval <= Duration.zero) return;
    _pollingTimer = Timer.periodic(interval, (_) {
      if (!mounted) return;
      if (_lifecycleState != AppLifecycleState.resumed) return;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      if (ref.read(authControllerProvider) is! AuthAuthenticated) {
        _pollingTimer?.cancel();
        return;
      }
      // Fallback polling only when Reverb WebSocket is not connected.
      if (ref.read(reverbClientProvider).currentState ==
          ReverbConnectionState.connected) {
        return;
      }
      ref
          .read(inventoryProductsControllerProvider.notifier)
          .loadProducts(background: true);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollingTimer?.cancel();
    _realtimeDebounce?.cancel();
    _realtimeSub?.cancel();
    _reverbStateSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _syncUrlQuery({
    required UserRole role,
    required int page,
    required bool? statusFilter,
  }) {
    final params = <String, String>{};
    if (role == UserRole.administrator && statusFilter != null) {
      params['status'] = statusFilter ? 'aktif' : 'nonaktif';
    }
    if (page > 1) {
      params['page'] = '$page';
    }
    final uri = Uri(
      path: AppRoutes.productsFor(role),
      queryParameters: params.isEmpty ? null : params,
    );
    context.go(uri.toString());
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final role = authState is AuthAuthenticated
        ? authState.user.role
        : UserRole.sales;
    final isAdmin = role == UserRole.administrator;
    final state = ref.watch(inventoryProductsControllerProvider);
    final controller = ref.read(inventoryProductsControllerProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final homePath = AppRoutes.homeFor(role);
    final isCompactViewport =
        ResponsiveBreakpoints.of(context) == ScreenSizeClass.compact;

    return Scaffold(
      floatingActionButton: isAdmin && isCompactViewport
          ? FloatingActionButton.extended(
              onPressed: () async {
                final created = await context.push<bool>(
                  AppRoutes.adminProductCreate,
                );
                if (created == true && mounted) {
                  controller.loadProducts(page: 1);
                }
              },
              icon: const Icon(Icons.add),
              label: const Text('Tambah Barang'),
            )
          : null,
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: () => controller.loadProducts(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Barang & Stok',
                subtitle: 'Stok, harga, dan status barang dalam satu daftar.',
                onBack: () => context.go(homePath),
                backTooltip: 'Kembali ke Beranda',
                actions: [
                  if (isAdmin) ...[
                    Tooltip(
                      message: 'Dokumen Penerimaan',
                      child: FilledButton.tonalIcon(
                        onPressed: () => context.push(AppRoutes.adminReceipts),
                        icon: const Icon(Icons.receipt_long_outlined, size: 18),
                        label: const Text('Penerimaan'),
                        style: _softHeaderButtonStyle,
                      ),
                    ),
                    Tooltip(
                      message: 'Riwayat Pergerakan Stok',
                      child: FilledButton.tonalIcon(
                        onPressed: () => context.push(AppRoutes.adminMovements),
                        icon: const Icon(
                          Icons.swap_vert_circle_outlined,
                          size: 18,
                        ),
                        label: const Text('Pergerakan'),
                        style: _softHeaderButtonStyle,
                      ),
                    ),
                    Tooltip(
                      message: 'Import Barang dari Excel',
                      child: FilledButton.tonalIcon(
                        onPressed: () async {
                          await context.push(AppRoutes.adminProductImport);
                          if (mounted) {
                            controller.loadProducts(background: true);
                          }
                        },
                        icon: const Icon(Icons.upload_file_outlined, size: 18),
                        label: const Text('Import Excel'),
                        style: _softHeaderButtonStyle,
                      ),
                    ),
                  ],
                  if (isAdmin && !isCompactViewport)
                    FilledButton.icon(
                      onPressed: () async {
                        final created = await context.push<bool>(
                          AppRoutes.adminProductCreate,
                        );
                        if (created == true && mounted) {
                          controller.loadProducts(page: 1);
                        }
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Tambah Barang'),
                    ),
                ],
              ),
              AppFilterBar(
                search: AppSearchField(
                  controller: _searchController,
                  hintText: 'Cari kode atau nama barang...',
                  onChanged: controller.onSearchChanged,
                  onSubmitted: (value) =>
                      controller.loadProducts(page: 1, searchQuery: value),
                ),
                filters: [
                  if (isAdmin)
                    AppFilterDropdown<bool?>(
                      label: 'Status Barang',
                      options: const [
                        AppFilterOption<bool?>(value: null, label: 'Semua'),
                        AppFilterOption<bool?>(value: true, label: 'Aktif'),
                        AppFilterOption<bool?>(value: false, label: 'Nonaktif'),
                      ],
                      value: state.statusFilter,
                      onChanged: (nextStatus) {
                        controller.loadProducts(
                          page: 1,
                          statusFilter: nextStatus,
                          updateStatusFilter: true,
                        );
                        _syncUrlQuery(
                          role: role,
                          page: 1,
                          statusFilter: nextStatus,
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              if (state.isLoading && !state.hasLoaded)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Memuat daftar barang & stok...'),
                        ],
                      ),
                    ),
                  ),
                )
              else if (state.error != null && state.items.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 40,
                          color: colorScheme.error,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          state.error!.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.error,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(state.error!.message, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => controller.loadProducts(),
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (state.hasLoaded &&
                  !state.isLoading &&
                  state.error == null &&
                  state.items.isEmpty)
                const AppEmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: 'Belum ada barang yang sesuai pencarian.',
                  message: 'Coba ubah kata kunci pencarian atau filter status.',
                )
              else if (state.items.isNotEmpty) ...[
                if (state.isLoading) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                ],
                if (state.error != null) ...[
                  Card(
                    color: colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            color: colorScheme.onErrorContainer,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              state.error!.message,
                              style: TextStyle(
                                color: colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => controller.loadProducts(),
                            child: const Text('Coba Lagi'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >= 820) {
                      return UnifiedProductsTable(
                        items: state.items,
                        isAdmin: isAdmin,
                        onOpenDetail: (product) async {
                          final changed = await context.push<bool>(
                            AppRoutes.productDetailFor(role, product.id),
                          );
                          if (changed == true && mounted) {
                            controller.loadProducts();
                          }
                        },
                      );
                    }
                    return Column(
                      children: state.items
                          .map(
                            (product) => Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _UnifiedProductCard(
                                product: product,
                                isAdmin: isAdmin,
                                onTap: () async {
                                  final changed = await context.push<bool>(
                                    AppRoutes.productDetailFor(
                                      role,
                                      product.id,
                                    ),
                                  );
                                  if (changed == true && mounted) {
                                    controller.loadProducts();
                                  }
                                },
                              ),
                            ),
                          )
                          .toList(),
                    );
                  },
                ),
                const SizedBox(height: 12),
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
                            '(${state.pagination!.total} barang)',
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton(
                                onPressed:
                                    !state.isLoading &&
                                        state.pagination!.hasPreviousPage
                                    ? () {
                                        final target =
                                            state.pagination!.currentPage - 1;
                                        controller.loadProducts(page: target);
                                        _syncUrlQuery(
                                          role: role,
                                          page: target,
                                          statusFilter: state.statusFilter,
                                        );
                                      }
                                    : null,
                                child: const Text('Sebelumnya'),
                              ),
                              OutlinedButton(
                                onPressed:
                                    !state.isLoading &&
                                        state.pagination!.hasNextPage
                                    ? () {
                                        final target =
                                            state.pagination!.currentPage + 1;
                                        controller.loadProducts(page: target);
                                        _syncUrlQuery(
                                          role: role,
                                          page: target,
                                          statusFilter: state.statusFilter,
                                        );
                                      }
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
              const SizedBox(height: 72),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tabel Barang & Stok layar lebar (web full-width).
///
/// Tinggi baris dihitung dari rincian lokasi stok terbanyak
/// (Store + gudang luar + Total) supaya isi kolom Lokasi Stok
/// tampil penuh dan tidak overlap dengan baris item berikutnya.
/// Tabel direntangkan selebar area konten; bila kolomnya lebih
/// lebar dari layar, tabel tetap bisa digeser horizontal.
class UnifiedProductsTable extends StatelessWidget {
  const UnifiedProductsTable({
    required this.items,
    required this.isAdmin,
    required this.onOpenDetail,
    super.key,
  });

  final List<InventoryProduct> items;
  final bool isAdmin;
  final Future<void> Function(InventoryProduct product) onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
    var maxBreakdownHeight = 0.0;
    if (isAdmin) {
      for (final item in items) {
        if (item.stockLocations.isEmpty) continue;
        final height = StockLocationBreakdown(
          locations: item.stockLocations,
        ).heightForTextScale(textScale);
        if (height > maxBreakdownHeight) maxBreakdownHeight = height;
      }
    }
    // Napas vertikal 12 atas + 12 bawah di sekitar rincian lokasi;
    // baris tanpa rincian tetap setinggi baris tabel biasa.
    final rowHeight = maxBreakdownHeight + 24 > 56
        ? maxBreakdownHeight + 24
        : 56.0;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: DataTable(
                showCheckboxColumn: false,
                headingRowHeight: 48,
                dataRowMinHeight: rowHeight,
                dataRowMaxHeight: rowHeight,
                columns: [
                  const DataColumn(label: Text('Kode')),
                  const DataColumn(label: Text('Nama')),
                  const DataColumn(label: Text('Isi/Dus')),
                  const DataColumn(label: Text('Stok Layak Jual')),
                  const DataColumn(label: Text('Dibooking')),
                  const DataColumn(label: Text('Ditahan')),
                  const DataColumn(label: Text('Tersedia')),
                  if (isAdmin) const DataColumn(label: Text('Lokasi Stok')),
                  if (isAdmin) const DataColumn(label: Text('Modal/Pcs')),
                  const DataColumn(label: Text('Harga Pcs')),
                  const DataColumn(label: Text('Harga Dus')),
                  if (isAdmin) const DataColumn(label: Text('Status')),
                ],
                rows: items
                    .map(
                      (p) => DataRow(
                        onSelectChanged: (_) => onOpenDetail(p),
                        cells: [
                          DataCell(
                            Text(
                              p.itemCode,
                              style: TextStyle(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DataCell(Text(p.name)),
                          DataCell(Text('${p.piecesPerBox} pcs')),
                          DataCell(Text('${p.sellableStock} pcs')),
                          DataCell(Text('${p.reservedStock} pcs')),
                          DataCell(Text('${p.tempReservedStock} pcs')),
                          DataCell(Text('${p.effectiveAvailableStock} pcs')),
                          if (isAdmin)
                            DataCell(
                              p.stockLocations.isEmpty
                                  ? const Text('Store')
                                  : StockLocationBreakdown(
                                      locations: p.stockLocations,
                                      totalAvailablePieces:
                                          p.effectiveAvailableStock,
                                    ),
                            ),
                          if (isAdmin) DataCell(Text(p.formattedLatestCost)),
                          DataCell(Text(p.formattedPricePiece)),
                          DataCell(Text(p.formattedPriceBox)),
                          if (isAdmin)
                            DataCell(
                              p.isActive
                                  ? StatusBadge.active(colorScheme)
                                  : StatusBadge.inactive(colorScheme),
                            ),
                        ],
                      ),
                    )
                    .toList(),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _UnifiedProductCard extends StatelessWidget {
  const _UnifiedProductCard({
    required this.product,
    required this.isAdmin,
    required this.onTap,
  });

  final InventoryProduct product;
  final bool isAdmin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.itemCode,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          product.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isAdmin)
                    product.isActive
                        ? StatusBadge.active(colorScheme)
                        : StatusBadge.inactive(colorScheme),
                ],
              ),
              const SizedBox(height: 12),
              AppInfoGrid(
                entries: [
                  ('Stok layak jual', '${product.sellableStock} pcs'),
                  ('Tersedia', '${product.effectiveAvailableStock} pcs'),
                  ('Dibooking', '${product.reservedStock} pcs'),
                  ('Ditahan sementara', '${product.tempReservedStock} pcs'),
                  ('Isi dus', '${product.piecesPerBox} pcs/dus'),
                  if (isAdmin) ('Modal terbaru', product.formattedLatestCost),
                  ('Harga pcs', product.formattedPricePiece),
                  ('Harga dus', product.formattedPriceBox),
                ],
              ),
              if (isAdmin && product.stockLocations.isNotEmpty) ...[
                const SizedBox(height: 10),
                StockLocationBreakdown(
                  locations: product.stockLocations,
                  totalAvailablePieces: product.effectiveAvailableStock,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Soft tonal style for the labelled header shortcut buttons.
final ButtonStyle _softHeaderButtonStyle = FilledButton.styleFrom(
  backgroundColor: const Color(0xFFFFF4EC),
  foregroundColor: const Color(0xFFC2410C),
  elevation: 0,
  minimumSize: const Size(0, 40),
  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
  textStyle: const TextStyle(fontWeight: FontWeight.w600),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
);
