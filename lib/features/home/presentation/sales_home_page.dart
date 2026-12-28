import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/drafts/local_draft_manager.dart';
import '../../../core/drafts/widgets/form_draft_banner.dart';
import '../../../core/network/connection_status.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/status_badge.dart';
import '../../auth/presentation/auth_controller.dart';

class _SalesMenuItem {
  const _SalesMenuItem({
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

class SalesHomePage extends ConsumerWidget {
  const SalesHomePage({super.key});

  static const List<_SalesMenuItem> _menuItems = <_SalesMenuItem>[
    _SalesMenuItem(
      icon: Icons.receipt_long_outlined,
      title: 'Pesanan Saya',
      subtitle:
          'Lihat daftar pesanan draft, confirmed (booking), dan dibatalkan.',
      route: AppRoutes.salesOrders,
    ),
    _SalesMenuItem(
      icon: Icons.add_shopping_cart_outlined,
      title: 'Buat Pesanan',
      subtitle:
          'Buat draft pesanan baru atau konfirmasi pesanan untuk booking stok.',
      route: AppRoutes.salesOrderCreate,
      usePush: true,
    ),
    _SalesMenuItem(
      icon: Icons.inventory_2_outlined,
      title: 'Barang & Stok',
      subtitle:
          'Lihat dan cari barang aktif beserta stok layak jual, dibooking, '
          'tersedia, dan harga jual.',
      route: AppRoutes.salesProducts,
    ),
    _SalesMenuItem(
      icon: Icons.assignment_return_outlined,
      title: 'Ringkasan Retur',
      subtitle:
          'Lihat status retur, pengembalian uang, dan pemeriksaan barang dari '
          'penjualan Anda (hanya baca).',
      route: AppRoutes.salesReturns,
    ),
    _SalesMenuItem(
      icon: Icons.store_mall_directory_outlined,
      title: 'Pelanggan Langganan',
      subtitle: 'Lihat dan cari daftar pelanggan langganan aktif.',
      route: AppRoutes.salesCustomers,
    ),
    _SalesMenuItem(
      icon: Icons.point_of_sale_outlined,
      title: 'Penjualan Saya',
      subtitle: 'Lihat riwayat transaksi penjualan final milik Anda.',
      route: AppRoutes.salesTransactions,
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);
    final user = authState is AuthAuthenticated ? authState.user : null;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: () async {
            await ref.read(connectionStatusProvider.notifier).probeHealth();
            if (user != null) {
              await ref
                  .read(localDraftManagerProvider.notifier)
                  .refreshForAuthenticatedUser(user);
            }
          },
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
                                      'Kelvin Toys — Sales',
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.2,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${user?.name ?? '-'} • Username: ${user?.username ?? '-'}',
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
                          StatusBadge(
                            label: user?.accessDisplayLabel ?? 'Sales',
                            icon: Icons.badge_outlined,
                            backgroundColor: AppTheme.orangeSoftTint,
                            foregroundColor: AppTheme.deepOrange,
                            borderColor: AppTheme.orangeBorderTint,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const UnfinishedDraftsHomeSection(),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  final columns = width >= 920 ? 3 : (width >= 600 ? 2 : 1);
                  const spacing = 12.0;
                  final cardWidth =
                      (width - (spacing * (columns - 1))) / columns;

                  final menuItems = <_SalesMenuItem>[
                    ..._menuItems,
                    // Akun multi-akses: jalan pintas area gudang juga
                    // tampil di beranda sales.
                    if (user != null && user.hasWarehouseAreaAccess)
                      const _SalesMenuItem(
                        icon: Icons.checklist_rounded,
                        title: 'Checklist Gudang',
                        subtitle:
                            'Cek barang pesanan terkonfirmasi/final di gudang.',
                        route: AppRoutes.warehouseChecklists,
                      ),
                    if (user != null && user.hasWarehouseAccess)
                      const _SalesMenuItem(
                        icon: Icons.inventory_2_outlined,
                        title: 'Barang & Qty Gudang',
                        subtitle: 'Lihat stok store dan edit qty fisik saja.',
                        route: AppRoutes.warehouseStoreProducts,
                      ),
                    if (user != null && user.hasWarehouseAdminAccess)
                      const _SalesMenuItem(
                        icon: Icons.warehouse_outlined,
                        title: 'Barang Gudang Luar',
                        subtitle:
                            'Tambah, hapus, dan edit qty stok gudang luar Anda.',
                        route: AppRoutes.warehouseExternalProducts,
                      ),
                  ];
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: menuItems
                        .map(
                          (item) => SizedBox(
                            width: cardWidth,
                            child: _SalesMenuCard(
                              item: item,
                              onTap: () => item.usePush
                                  ? context.push(item.route)
                                  : context.go(item.route),
                            ),
                          ),
                        )
                        .toList(growable: false),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SalesMenuCard extends StatelessWidget {
  const _SalesMenuCard({required this.item, required this.onTap});

  final _SalesMenuItem item;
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
                child: Icon(item.icon, color: AppTheme.primaryOrange),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.subtitle,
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
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(8),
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
