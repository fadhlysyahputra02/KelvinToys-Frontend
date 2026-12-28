import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/status_badge.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../warehouse/data/warehouse_repository.dart';

/// Beranda gabungan karyawan multi-akses.
///
/// Menampilkan jalan pintas sesuai gabungan akses akun (Sales, Gudang,
/// Admin Gudang) tanpa memilih role. Akun satu akses tetap memakai
/// beranda areanya, tetapi halaman ini juga aman dibuka akun satu akses.
class EmployeeHomePage extends ConsumerStatefulWidget {
  const EmployeeHomePage({super.key});

  @override
  ConsumerState<EmployeeHomePage> createState() => _EmployeeHomePageState();
}

class _EmployeeHomePageState extends ConsumerState<EmployeeHomePage> {
  int? _pendingChecklistTotal;
  bool _isLoadingChecklists = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadChecklistSummary);
  }

  Future<void> _loadChecklistSummary() async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated || !auth.user.hasWarehouseAreaAccess) {
      return;
    }
    setState(() => _isLoadingChecklists = true);
    try {
      final result = await ref
          .read(warehouseRepositoryProvider)
          .fetchChecklists(status: 'pending', perPage: 1);
      if (!mounted) return;
      setState(() {
        _pendingChecklistTotal = result.pagination.total;
        _isLoadingChecklists = false;
      });
    } on ApiFailure {
      if (!mounted) return;
      // Ringkasan gagal dimuat tidak menghalangi jalan pintas lain.
      setState(() => _isLoadingChecklists = false);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingChecklists = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final authState = ref.watch(authControllerProvider);
    final user = authState is AuthAuthenticated ? authState.user : null;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: _loadChecklistSummary,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppTheme.orangeBorderTint),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0F1C1917),
                      blurRadius: 14,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      height: 4,
                      decoration: const BoxDecoration(
                        gradient: AppTheme.brandGradient,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(18),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const BrandLogo(
                                size: 52,
                                borderRadius: 14,
                                padding: 4,
                              ),
                              const SizedBox(width: 14),
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Halo, ${user?.name ?? 'Karyawan'}',
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.2,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Username: ${user?.username ?? '-'}'
                                      '${user?.stockLocationName != null && (user?.hasWarehouseAdminAccess ?? false) ? ' • Gudang Luar ${user!.stockLocationName}' : ''}',
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final access in UserAccess.values)
                                if (user?.accesses.contains(access) ?? false)
                                  StatusBadge(
                                    label: access.displayLabel,
                                    icon: switch (access) {
                                      UserAccess.sales => Icons.badge_outlined,
                                      UserAccess.warehouse =>
                                        Icons.inventory_2_outlined,
                                      UserAccess.warehouseAdmin =>
                                        Icons.warehouse_outlined,
                                    },
                                    backgroundColor: AppTheme.orangeSoftTint,
                                    foregroundColor: AppTheme.deepOrange,
                                    borderColor: AppTheme.orangeBorderTint,
                                  ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (user != null && user.hasSalesAccess) ...[
                const SizedBox(height: 24),
                _SectionTitle(
                  title: 'Sales',
                  subtitle: 'Pesanan, pelanggan, dan penjualan Anda.',
                ),
                const SizedBox(height: 12),
                _ShortcutGrid(
                  items: const [
                    _Shortcut(
                      icon: Icons.receipt_long_outlined,
                      title: 'Pesanan Saya',
                      subtitle: 'Draft, confirmed (booking), dan dibatalkan.',
                      route: AppRoutes.salesOrders,
                    ),
                    _Shortcut(
                      icon: Icons.add_shopping_cart_outlined,
                      title: 'Buat Pesanan',
                      subtitle: 'Draft baru atau konfirmasi booking stok.',
                      route: AppRoutes.salesOrderCreate,
                      usePush: true,
                    ),
                    _Shortcut(
                      icon: Icons.inventory_2_outlined,
                      title: 'Barang & Stok',
                      subtitle: 'Stok tersedia dan harga jual barang aktif.',
                      route: AppRoutes.salesProducts,
                    ),
                    _Shortcut(
                      icon: Icons.store_mall_directory_outlined,
                      title: 'Pelanggan',
                      subtitle: 'Daftar pelanggan langganan aktif.',
                      route: AppRoutes.salesCustomers,
                    ),
                    _Shortcut(
                      icon: Icons.point_of_sale_outlined,
                      title: 'Penjualan Saya',
                      subtitle: 'Riwayat transaksi penjualan final Anda.',
                      route: AppRoutes.salesTransactions,
                    ),
                    _Shortcut(
                      icon: Icons.assignment_return_outlined,
                      title: 'Retur',
                      subtitle: 'Status retur penjualan Anda (hanya baca).',
                      route: AppRoutes.salesReturns,
                    ),
                  ],
                ),
              ],
              if (user != null && user.hasWarehouseAreaAccess) ...[
                const SizedBox(height: 24),
                _SectionTitle(
                  title: user.hasWarehouseAccess && user.hasWarehouseAdminAccess
                      ? 'Gudang & Admin Gudang'
                      : user.hasWarehouseAdminAccess
                      ? 'Admin Gudang'
                      : 'Gudang',
                  subtitle: _isLoadingChecklists
                      ? 'Memuat ringkasan checklist...'
                      : _pendingChecklistTotal != null
                      ? '$_pendingChecklistTotal pesanan menunggu dicek.'
                      : 'Checklist pengambilan dan qty stok gudang.',
                ),
                const SizedBox(height: 12),
                _ShortcutGrid(
                  items: [
                    _Shortcut(
                      icon: Icons.checklist_rounded,
                      title: 'Checklist Pengambilan',
                      subtitle: _pendingChecklistTotal != null
                          ? '$_pendingChecklistTotal pesanan menunggu dicek.'
                          : 'Pesanan terkonfirmasi/final yang siap dicek.',
                      route: AppRoutes.warehouseChecklists,
                    ),
                    if (user.hasWarehouseAccess)
                      const _Shortcut(
                        icon: Icons.inventory_2_outlined,
                        title: 'Barang & Qty Gudang',
                        subtitle: 'Lihat stok store dan edit qty fisik saja.',
                        route: AppRoutes.warehouseStoreProducts,
                      ),
                    if (user.hasWarehouseAdminAccess)
                      _Shortcut(
                        icon: Icons.warehouse_outlined,
                        title: 'Barang Gudang Luar',
                        subtitle:
                            'Tambah, hapus, dan edit qty stok gudang luar'
                            '${user.stockLocationName != null ? ' ${user.stockLocationName}' : ''} saja.',
                        route: AppRoutes.warehouseExternalProducts,
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 24),
              _ShortcutGrid(
                items: [
                  _Shortcut(
                    icon: Icons.notifications_outlined,
                    title: 'Notifikasi',
                    subtitle: 'Kabar pesanan dan aktivitas akun Anda.',
                    route: user == null
                        ? AppRoutes.salesNotifications
                        : AppRoutes.notificationsForUser(user),
                  ),
                ],
              ),
              const SizedBox(height: 72),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _Shortcut {
  const _Shortcut({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.route,
    this.usePush = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String route;
  final bool usePush;
}

class _ShortcutGrid extends StatelessWidget {
  const _ShortcutGrid({required this.items});

  final List<_Shortcut> items;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 920 ? 3 : (width >= 600 ? 2 : 1);
        const spacing = 12.0;
        final cardWidth = (width - (spacing * (columns - 1))) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: items
              .map(
                (item) => SizedBox(
                  width: cardWidth,
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => item.usePush
                          ? context.push(item.route)
                          : context.go(item.route),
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
                                border: Border.all(
                                  color: AppTheme.orangeBorderTint,
                                ),
                              ),
                              child: Icon(
                                item.icon,
                                color: AppTheme.primaryOrange,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    item.subtitle,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: AppTheme.deepOrange,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              )
              .toList(growable: false),
        );
      },
    );
  }
}
