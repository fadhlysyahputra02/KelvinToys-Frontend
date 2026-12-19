import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/drafts/local_draft_manager.dart';
import '../../../core/drafts/widgets/form_draft_banner.dart';
import '../../../core/network/connection_status.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/status_badge.dart';
import '../../auth/presentation/auth_controller.dart';

class _HomeMenuItem {
  const _HomeMenuItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.route,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String route;
}

class AdminHomePage extends ConsumerWidget {
  const AdminHomePage({super.key});

  static const List<_HomeMenuItem> _menuItems = <_HomeMenuItem>[
    _HomeMenuItem(
      icon: Icons.receipt_long_outlined,
      title: 'Semua Pesanan',
      subtitle:
          'Periksa pesanan sales, booking stok, revisi, dan pembatalan pesanan.',
      route: AppRoutes.adminOrders,
    ),
    _HomeMenuItem(
      icon: Icons.inventory_2_outlined,
      title: 'Barang & Stok',
      subtitle:
          'Kelola master barang, stok layak jual, booking, tidak layak jual, '
          'modal terbaru, tambah stok, dan riwayat persediaan.',
      route: AppRoutes.adminProducts,
    ),
    _HomeMenuItem(
      icon: Icons.store_mall_directory_outlined,
      title: 'Pelanggan Langganan',
      subtitle:
          'Kelola master pelanggan langganan: daftar, tambah, ubah nama, '
          'dan status aktif.',
      route: AppRoutes.adminCustomers,
    ),
    _HomeMenuItem(
      icon: Icons.assignment_return_outlined,
      title: 'Retur Penjualan',
      subtitle:
          'Kelola retur barang, catat pengembalian uang, pemeriksaan kondisi '
          'barang, dan cetak bukti retur.',
      route: AppRoutes.adminReturns,
    ),
    _HomeMenuItem(
      icon: Icons.bar_chart_outlined,
      title: 'Laporan Penjualan & Laba Kotor',
      subtitle:
          'Lihat ringkasan harian/bulanan, laba kotor, pergerakan '
          'pembayaran/pengembalian uang, rekap sales, dan rekap produk.',
      route: AppRoutes.adminReports,
    ),
    _HomeMenuItem(
      icon: Icons.group_outlined,
      title: 'Pengguna Sales',
      subtitle:
          'Kelola akun sales: lihat daftar, tambah akun, ubah nama, '
          'aktifkan/nonaktifkan, dan reset password.',
      route: AppRoutes.adminSalesUsers,
    ),
    _HomeMenuItem(
      icon: Icons.settings_outlined,
      title: 'Pengaturan',
      subtitle: 'Ganti kata sandi akun administrator dan kelola keamanan akun.',
      route: AppRoutes.adminSettings,
    ),
    _HomeMenuItem(
      icon: Icons.point_of_sale_outlined,
      title: 'Riwayat Penjualan',
      subtitle: 'Lihat transaksi penjualan final, diskon, dan pembayaran.',
      route: AppRoutes.adminTransactions,
    ),
    _HomeMenuItem(
      icon: Icons.print_outlined,
      title: 'Pengaturan Printer',
      subtitle:
          'Hubungkan printer thermal Bluetooth 80 mm dan cetak struk uji.',
      route: AppRoutes.adminPrinter,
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
          maxWidth: 1120,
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
                              Container(
                                width: 48,
                                height: 48,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  gradient: AppTheme.brandGradient,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Icon(
                                  Icons.admin_panel_settings_outlined,
                                  color: Colors.white,
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Kelvin Toys — Administrator',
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
                            label: user?.role.displayLabel ?? 'Administrator',
                            icon: Icons.verified_user_outlined,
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

                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: _menuItems
                        .map(
                          (item) => SizedBox(
                            width: cardWidth,
                            child: _HomeMenuCard(
                              item: item,
                              onTap: () => context.go(item.route),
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

class _HomeMenuCard extends StatelessWidget {
  const _HomeMenuCard({required this.item, required this.onTap});

  final _HomeMenuItem item;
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
                child: Icon(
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
