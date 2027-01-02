import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/decimal_price.dart';
import '../domain/admin_dashboard.dart';

const List<String> _dayNames = <String>[
  'Sen',
  'Sel',
  'Rab',
  'Kam',
  'Jum',
  'Sab',
  'Min',
];
const List<String> _monthNames = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];
const List<String> _monthNamesFull = <String>[
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];

String _compactMoney(String canonical) {
  final value = double.tryParse(canonical) ?? 0;
  final sign = value < 0 ? '-' : '';
  final abs = value.abs();
  String trim(double v) {
    final text = v.toStringAsFixed(1).replaceAll('.', ',');
    return text.endsWith(',0') ? text.substring(0, text.length - 2) : text;
  }

  if (abs >= 1000000000) return '${sign}Rp ${trim(abs / 1000000000)} M';
  if (abs >= 1000000) return '${sign}Rp ${trim(abs / 1000000)} jt';
  if (abs >= 1000) return '${sign}Rp ${trim(abs / 1000)} rb';
  return DecimalPrice.formatSignedIdr(canonical);
}

String _fullDate(DateTime date) =>
    '${date.day} ${_monthNamesFull[date.month - 1]} ${date.year}';

/// Panel dasar dashboard: card lembut radius besar, judul + isi.
class DashboardPanel extends StatelessWidget {
  const DashboardPanel({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppTheme.subtleBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

/// Empat angka ringkas sejajar; 4 kolom di web lebar, 2x2 di mobile.
class DashboardStatRow extends StatelessWidget {
  const DashboardStatRow({super.key, required this.data});

  final AdminDashboardData data;

  @override
  Widget build(BuildContext context) {
    final stats = <_Stat>[
      _Stat(
        Icons.payments_outlined,
        'Omzet Hari Ini',
        DecimalPrice.formatSignedIdr(data.today.netSales),
      ),
      _Stat(
        Icons.receipt_long_outlined,
        'Transaksi Hari Ini',
        '${data.today.transactions}',
      ),
      _Stat(
        Icons.trending_up_rounded,
        'Omzet 7 Hari',
        DecimalPrice.formatSignedIdr(data.last7Days.netSales),
      ),
      _Stat(
        Icons.savings_outlined,
        'Laba Kotor 7 Hari',
        DecimalPrice.formatSignedIdr(data.last7Days.grossProfit),
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 900 ? 4 : 2;
        const spacing = 12.0;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: stats
              .map((stat) => SizedBox(width: width, child: _StatCard(stat)))
              .toList(growable: false),
        );
      },
    );
  }
}

class _Stat {
  const _Stat(this.icon, this.label, this.value);
  final IconData icon;
  final String label;
  final String value;
}

class _StatCard extends StatelessWidget {
  const _StatCard(this.stat);

  final _Stat stat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppTheme.subtleBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppTheme.orangeSoftTint,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: AppTheme.orangeBorderTint),
              ),
              child: Icon(stat.icon, size: 20, color: AppTheme.primaryOrange),
            ),
            const SizedBox(height: 12),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                stat.value,
                maxLines: 1,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              stat.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppTheme.mutedText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grafik batang penjualan 7 hari terakhir, digambar sendiri tanpa package.
class DashboardSalesChart extends StatefulWidget {
  const DashboardSalesChart({super.key, required this.daily});

  final List<DashboardDailyPoint> daily;

  @override
  State<DashboardSalesChart> createState() => _DashboardSalesChartState();
}

class _DashboardSalesChartState extends State<DashboardSalesChart> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final daily = widget.daily;
    final maxValue = daily.fold<double>(
      0,
      (max, point) => math.max(max, point.netSalesValue.abs()),
    );
    final selectedIndex = daily.isEmpty
        ? -1
        : (_selected ?? daily.length - 1).clamp(0, daily.length - 1);
    final selected = selectedIndex >= 0 ? daily[selectedIndex] : null;

    return DashboardPanel(
      title: 'Penjualan 7 Hari Terakhir',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (daily.isEmpty) ...[
            SizedBox(
              height: 150,
              child: Center(
                child: Text(
                  'Belum ada penjualan dalam 7 hari terakhir.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppTheme.mutedText,
                  ),
                ),
              ),
            ),
          ] else ...[
            SizedBox(
              height: 220,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < daily.length; i++)
                    Expanded(
                      child: _BarColumn(
                        point: daily[i],
                        fraction: maxValue == 0
                            ? 0
                            : daily[i].netSalesValue.abs() / maxValue,
                        isToday: i == daily.length - 1,
                        isSelected: i == selectedIndex,
                        onTap: () => setState(() => _selected = i),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppTheme.subtleBorder),
            const SizedBox(height: 10),
            if (selected != null) ...[
              Text(
                '${selected.date == null ? '-' : _fullDate(selected.date!)}'
                ' • ${DecimalPrice.formatSignedIdr(selected.netSales)}'
                ' • ${selected.transactions} transaksi',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              _SelectedDayTransactions(point: selected),
            ],
          ],
        ],
      ),
    );
  }
}

/// Detail singkat transaksi hari yang batangnya dipilih: maksimal
/// 10 transaksi terakhir, bukan area kosong di bawah grafik.
class _SelectedDayTransactions extends StatelessWidget {
  const _SelectedDayTransactions({required this.point});

  final DashboardDailyPoint point;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sales = point.recentSales.take(10).toList(growable: false);
    if (sales.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text(
          point.transactions == 0
              ? 'Tidak ada transaksi pada hari ini.'
              : 'Detail transaksi hari ini belum tersedia.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: AppTheme.mutedText,
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < sales.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: AppTheme.subtleBorder),
          _SelectedDayTransactionRow(sale: sales[i]),
        ],
      ],
    );
  }
}

class _SelectedDayTransactionRow extends StatelessWidget {
  const _SelectedDayTransactionRow({required this.sale});

  final DashboardRecentSale sale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final number = (sale.orderNumber == null || sale.orderNumber!.isEmpty)
        ? sale.invoiceNumber
        : sale.orderNumber!;
    final customer = (sale.customerName == null || sale.customerName!.isEmpty)
        ? 'Tanpa nama pelanggan'
        : sale.customerName!;
    final time = sale.finalizedAt == null
        ? '-'
        : '${sale.finalizedAt!.hour.toString().padLeft(2, '0')}.'
              '${sale.finalizedAt!.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  number,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$customer • $time',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppTheme.mutedText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                DecimalPrice.formatSignedIdr(sale.netTotal),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppTheme.deepOrange,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _saleStatusLabel(sale.status),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppTheme.mutedText,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _saleStatusLabel(String? status) {
  return switch (status) {
    'finalized' => 'Selesai',
    'confirmed' => 'Terkonfirmasi',
    'draft' => 'Draft',
    'cancelled' => 'Dibatalkan',
    null || '' => 'Selesai',
    _ => status,
  };
}

class _BarColumn extends StatelessWidget {
  const _BarColumn({
    required this.point,
    required this.fraction,
    required this.isToday,
    required this.isSelected,
    required this.onTap,
  });

  final DashboardDailyPoint point;
  final double fraction;
  final bool isToday;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = point.date;
    final barHeight = 24 + 110 * fraction.clamp(0.0, 1.0);
    final color = isToday
        ? AppTheme.deepOrange
        : AppTheme.accentOrange.withValues(alpha: isSelected ? 0.95 : 0.55);
    return Tooltip(
      message:
          '${date == null ? '-' : _fullDate(date)}\n'
          '${DecimalPrice.formatSignedIdr(point.netSales)} • '
          '${point.transactions} transaksi',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _compactMoney(point.netSales),
                maxLines: 1,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: isSelected ? AppTheme.deepOrange : AppTheme.mutedText,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Container(
              height: barHeight,
              margin: const EdgeInsets.symmetric(horizontal: 7),
              decoration: BoxDecoration(
                color: color,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(8),
                ),
                border: isSelected
                    ? Border.all(color: AppTheme.deepOrange, width: 1.5)
                    : null,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              date == null ? '-' : _dayNames[date.weekday - 1],
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                color: isToday ? AppTheme.deepOrange : AppTheme.mutedText,
              ),
            ),
            Text(
              date == null ? '' : '${date.day} ${_monthNames[date.month - 1]}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: AppTheme.mutedText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Daftar stok menipis; klik item masuk detail barang admin.
class DashboardLowStockPanel extends StatelessWidget {
  const DashboardLowStockPanel({super.key, required this.lowStock});

  final DashboardLowStock lowStock;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DashboardPanel(
      title: 'Stok Menipis (<${lowStock.threshold} pcs)',
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: lowStock.count == 0
              ? const Color(0xFFDCFCE7)
              : const Color(0xFFFEE2E2),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '${lowStock.count} barang',
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: lowStock.count == 0
                ? const Color(0xFF15803D)
                : const Color(0xFFB91C1C),
          ),
        ),
      ),
      child: lowStock.items.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                'Stok aman, tidak ada barang di bawah ${lowStock.threshold} pcs.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppTheme.mutedText,
                ),
              ),
            )
          : Column(
              children: [
                for (var i = 0; i < lowStock.items.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, color: AppTheme.subtleBorder),
                  _LowStockRow(item: lowStock.items[i]),
                ],
              ],
            ),
    );
  }
}

class _LowStockRow extends StatelessWidget {
  const _LowStockRow({required this.item});

  final DashboardLowStockItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stock = item.availableStock;
    final (Color bg, Color fg, String label) = stock <= 0
        ? (const Color(0xFFFEE2E2), const Color(0xFFB91C1C), 'Habis')
        : stock <= 5
        ? (const Color(0xFFFFEDD5), AppTheme.deepOrange, '$stock pcs')
        : (const Color(0xFFFEF3C7), const Color(0xFFB45309), '$stock pcs');
    return InkWell(
      onTap: () => context.go(AppRoutes.adminProductDetail(item.id)),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    item.itemCode,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppTheme.mutedText,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Angka yang menunggu tindakan admin, masing-masing bisa diklik.
class DashboardPendingPanel extends StatelessWidget {
  const DashboardPendingPanel({super.key, required this.pending});

  final DashboardPending pending;

  @override
  Widget build(BuildContext context) {
    return DashboardPanel(
      title: 'Perlu Ditindaklanjuti',
      child: Column(
        children: [
          _PendingRow(
            icon: Icons.receipt_long_outlined,
            label: 'Pesanan menunggu finalisasi',
            count: pending.ordersConfirmed,
            route: AppRoutes.adminOrders,
          ),
          const Divider(height: 1, color: AppTheme.subtleBorder),
          _PendingRow(
            icon: Icons.assignment_return_outlined,
            label: 'Retur menunggu inspeksi',
            count: pending.returnsPendingInspection,
            route: AppRoutes.adminReturns,
          ),
          const Divider(height: 1, color: AppTheme.subtleBorder),
          _PendingRow(
            icon: Icons.checklist_rounded,
            label: 'Checklist gudang belum selesai',
            count: pending.warehouseChecklistsUnfinished,
            route: AppRoutes.adminWarehouseChecklists,
          ),
        ],
      ),
    );
  }
}

class _PendingRow extends StatelessWidget {
  const _PendingRow({
    required this.icon,
    required this.label,
    required this.count,
    required this.route,
  });

  final IconData icon;
  final String label;
  final int count;
  final String route;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => context.go(route),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppTheme.orangeSoftTint,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: AppTheme.orangeBorderTint),
              ),
              child: Icon(icon, size: 20, color: AppTheme.primaryOrange),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              '$count',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: count > 0 ? AppTheme.deepOrange : AppTheme.mutedText,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppTheme.mutedText,
            ),
          ],
        ),
      ),
    );
  }
}

/// Produk terlaris 7 hari terakhir.
class DashboardTopProductsPanel extends StatelessWidget {
  const DashboardTopProductsPanel({super.key, required this.products});

  final List<DashboardTopProduct> products;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DashboardPanel(
      title: 'Produk Terlaris 7 Hari',
      child: products.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                'Belum ada produk terjual dalam 7 hari terakhir.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppTheme.mutedText,
                ),
              ),
            )
          : Column(
              children: [
                for (var i = 0; i < products.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, color: AppTheme.subtleBorder),
                  InkWell(
                    onTap: () => context.go(
                      AppRoutes.adminProductDetail(products[i].productId),
                    ),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 4,
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 15,
                            backgroundColor: AppTheme.orangeSoftPill,
                            child: Text(
                              '${i + 1}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: AppTheme.deepOrange,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  products[i].name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${products[i].pcsSold} pcs terjual',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: AppTheme.mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            DecimalPrice.formatSignedIdr(products[i].netSales),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

/// Penjualan final terakhir; klik masuk detail riwayat penjualan.
class DashboardRecentSalesPanel extends StatelessWidget {
  const DashboardRecentSalesPanel({super.key, required this.sales});

  final List<DashboardRecentSale> sales;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DashboardPanel(
      title: 'Penjualan Terakhir',
      child: sales.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                'Belum ada penjualan.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppTheme.mutedText,
                ),
              ),
            )
          : Column(
              children: [
                for (var i = 0; i < sales.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, color: AppTheme.subtleBorder),
                  InkWell(
                    onTap: () =>
                        context.go(AppRoutes.adminSaleDetail(sales[i].id)),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 4,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  sales[i].customerName ?? 'Pelanggan umum',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  _saleSubtitle(sales[i]),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: AppTheme.mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            DecimalPrice.formatSignedIdr(sales[i].netTotal),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  String _saleSubtitle(DashboardRecentSale sale) {
    final at = sale.finalizedAt;
    final when = at == null
        ? sale.invoiceNumber
        : '${at.day} ${_monthNames[at.month - 1]} ${at.year}, '
              '${at.hour.toString().padLeft(2, '0')}.'
              '${at.minute.toString().padLeft(2, '0')}';
    final salesName = sale.salesName;
    return salesName == null ? when : '$when • $salesName';
  }
}
