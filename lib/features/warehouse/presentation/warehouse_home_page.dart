import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/warehouse_repository.dart';
import '../domain/warehouse_models.dart';
import 'warehouse_checklists_page.dart';

/// Beranda gudang: ringkasan checklist menunggu + jalan pintas ke
/// checklist dan barang/qty.
class WarehouseHomePage extends ConsumerStatefulWidget {
  const WarehouseHomePage({super.key});

  @override
  ConsumerState<WarehouseHomePage> createState() => _WarehouseHomePageState();
}

class _WarehouseHomePageState extends ConsumerState<WarehouseHomePage> {
  bool _isLoading = true;
  ApiFailure? _error;
  List<WarehouseChecklistSummary> _pending =
      const <WarehouseChecklistSummary>[];
  int _pendingTotal = 0;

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
      final result = await ref
          .read(warehouseRepositoryProvider)
          .fetchChecklists(status: 'pending', perPage: 5);
      if (!mounted) return;
      setState(() {
        _pending = result.items;
        _pendingTotal = result.pagination.total;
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final authState = ref.watch(authControllerProvider);
    final user = authState is AuthAuthenticated ? authState.user : null;

    return ResponsiveCenterContainer(
      maxWidth: 1440,
      onRefresh: _load,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const BrandLogo(size: 52, borderRadius: 14, padding: 4),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Halo, ${user?.name ?? 'Gudang'}',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      (user?.hasWarehouseAdminAccess ?? false) &&
                              !(user?.hasWarehouseAccess ?? false)
                          ? 'Admin Gudang Luar'
                                '${user?.stockLocationName != null ? ' ${user!.stockLocationName}' : ''}: '
                                'kelola qty stok dan checklist gudang luar ini saja, '
                                'tanpa harga/modal.'
                          : 'Cek barang pesanan yang sudah terkonfirmasi/final dan sesuaikan '
                                'qty fisik barang di gudang.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: AppTheme.mutedText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 720;
              final cards = <Widget>[
                _MenuCard(
                  icon: Icons.checklist_rounded,
                  title: 'Checklist Pengambilan',
                  subtitle: _isLoading
                      ? 'Memuat...'
                      : '$_pendingTotal pesanan menunggu dicek',
                  onTap: () => context.go(AppRoutes.warehouseChecklists),
                ),
                if (user?.hasWarehouseAccess ?? true)
                  _MenuCard(
                    icon: Icons.inventory_2_outlined,
                    title: (user?.hasWarehouseAdminAccess ?? false)
                        ? 'Barang Gudang Store'
                        : 'Barang & Qty',
                    subtitle: 'Lihat stok store dan edit qty fisik saja',
                    onTap: () => context.go(AppRoutes.warehouseStoreProducts),
                  ),
                if (user?.hasWarehouseAdminAccess ?? false)
                  _MenuCard(
                    icon: Icons.warehouse_outlined,
                    title: 'Barang Gudang Luar',
                    subtitle:
                        'Tambah, hapus, dan edit qty stok gudang luar ini',
                    onTap: () =>
                        context.go(AppRoutes.warehouseExternalProducts),
                  ),
                // Akun multi-akses: jalan pintas area sales juga tampil.
                if (user?.hasSalesAccess ?? false)
                  _MenuCard(
                    icon: Icons.receipt_long_outlined,
                    title: 'Pesanan Sales',
                    subtitle: 'Pesanan, pelanggan, dan penjualan Anda',
                    onTap: () => context.go(AppRoutes.salesOrders),
                  ),
                _MenuCard(
                  icon: Icons.notifications_outlined,
                  title: 'Notifikasi',
                  subtitle: 'Pesanan siap dicek dan kabar lainnya',
                  onTap: () => context.go(AppRoutes.warehouseNotifications),
                ),
              ];
              if (!wide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(height: 12),
                      cards[i],
                    ],
                  ],
                );
              }
              final cardWidth = (constraints.maxWidth - 24) / 3;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final card in cards)
                    SizedBox(width: cardWidth, child: card),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Checklist menunggu',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => context.go(AppRoutes.warehouseChecklists),
                child: const Text('Lihat semua'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(child: Text(_error!.message)),
                    TextButton(
                      onPressed: _load,
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            )
          else if (_pending.isEmpty)
            const AppEmptyState(
              icon: Icons.task_alt_outlined,
              title: 'Semua checklist beres',
              message:
                  'Tidak ada pesanan terkonfirmasi/final yang menunggu '
                  'pengecekan gudang.',
            )
          else
            for (final item in _pending) ...[
              WarehouseChecklistCard(
                summary: item,
                onTap: () async {
                  await context.push(
                    AppRoutes.warehouseChecklistDetail(item.orderId),
                  );
                  if (mounted) await _load();
                },
              ),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }
}

class _MenuCard extends StatelessWidget {
  const _MenuCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    // Sama seperti kartu menu beranda admin: full width, ikon kiri,
    // judul + deskripsi di sampingnya, chevron di kanan.
    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppTheme.subtleBorder),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppTheme.orangeSoftTint,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.orangeBorderTint),
                ),
                child: Icon(icon, color: AppTheme.primaryOrange),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: AppTheme.orangeSoftTint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: AppTheme.deepOrange,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
