import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/drafts/local_draft_manager.dart';
import '../../../core/drafts/widgets/form_draft_banner.dart';
import '../../../core/network/connection_status.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/domain/user_account.dart';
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
      icon: Icons.warehouse_outlined,
      title: 'Pengguna Gudang',
      subtitle:
          'Kelola akun gudang: tambah akun, ubah nama, '
          'aktifkan/nonaktifkan, dan reset password.',
      route: AppRoutes.adminWarehouseUsers,
    ),
    _HomeMenuItem(
      icon: Icons.fact_check_outlined,
      title: 'Checklist Gudang',
      subtitle:
          'Pantau pesanan terkonfirmasi/final yang sudah dicek '
          'pengambilan barangnya oleh gudang.',
      route: AppRoutes.adminWarehouseChecklists,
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
              _AdminHeroCard(user: user),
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
                  color: AppTheme.orangeSoftTint,
                  borderRadius: BorderRadius.circular(10),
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

/// Card utama (hero) dashboard admin: sapaan, nama toko, identitas admin,
/// dan badge peran di atas gradasi oranye khas Kelvin Toys.
class _AdminHeroCard extends StatelessWidget {
  const _AdminHeroCard({required this.user});

  final UserAccount? user;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final storeName = (user?.storeName?.trim().isNotEmpty ?? false)
        ? user!.storeName!.trim()
        : 'Kelvin Toys';
    final roleLabel = user?.role.displayLabel ?? 'Administrator';

    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.verified_user_outlined,
            size: 16,
            color: Colors.white,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              roleLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    final identity = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 56,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
          ),
          child: const Icon(
            Icons.storefront_outlined,
            color: Colors.white,
            size: 28,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Selamat datang kembali',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                storeName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${user?.name ?? '-'} \u2022 Username: ${user?.username ?? '-'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Colors.white.withValues(alpha: 0.88),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            AppTheme.deepOrange,
            AppTheme.primaryOrange,
            AppTheme.accentOrange,
          ],
          stops: <double>[0, 0.55, 1],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppTheme.primaryOrange.withValues(alpha: 0.28),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: -70,
            right: -40,
            child: Container(
              width: 190,
              height: 190,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ),
          Positioned(
            top: -30,
            right: 70,
            child: Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: 1.5,
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -90,
            left: -30,
            child: Container(
              width: 170,
              height: 170,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.05),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 640) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: identity),
                      const SizedBox(width: 20),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: badge,
                      ),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [identity, const SizedBox(height: 16), badge],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
