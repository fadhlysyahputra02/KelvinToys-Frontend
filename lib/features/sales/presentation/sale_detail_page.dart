import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/utils/indonesian_date.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/detail_label_value_row.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/status_badge.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../orders/domain/order.dart';
import '../../stock_locations/presentation/stock_location_widgets.dart';
import '../data/sales_repository.dart';
import '../domain/sale.dart';

class SaleDetailPage extends ConsumerStatefulWidget {
  const SaleDetailPage({required this.saleId, super.key});

  final int saleId;

  @override
  ConsumerState<SaleDetailPage> createState() => _SaleDetailPageState();
}

class _SaleDetailPageState extends ConsumerState<SaleDetailPage> {
  bool _isLoading = true;
  ApiFailure? _loadError;
  Sale? _sale;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadSale);
  }

  Future<void> _loadSale() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final sale = await ref
          .read(salesRepositoryProvider)
          .fetchSaleDetail(widget.saleId);
      if (!mounted) return;
      setState(() {
        _sale = sale;
        _isLoading = false;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = failure;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final role = authState is AuthAuthenticated
        ? authState.user.role
        : UserRole.sales;
    final isAdmin = role == UserRole.administrator;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 960,
          onRefresh: _loadSale,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: _sale?.saleNumber ?? 'Detail Penjualan',
                onBack: () => context.canPop()
                    ? context.pop()
                    : context.go(AppRoutes.transactionsFor(role)),
                actions: [
                  if (isAdmin && _sale != null) ...[
                    OutlinedButton.icon(
                      onPressed: () => context.push(
                        AppRoutes.adminSaleReturnCreate(_sale!.id),
                      ),
                      icon: const Icon(Icons.assignment_return_outlined),
                      label: const Text('Retur Barang'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () =>
                          context.push(AppRoutes.adminSaleInvoice(_sale!.id)),
                      icon: const Icon(Icons.receipt_long_outlined),
                      label: const Text('Invoice'),
                    ),
                  ],
                ],
              ),
              if (_isLoading)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (_loadError != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Text(_loadError!.message),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _loadSale,
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                _buildBody(theme, colorScheme, isAdmin),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(ThemeData theme, ColorScheme colorScheme, bool isAdmin) {
    final s = _sale!;
    final p = s.payment;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.saleDate != null
                            ? formatIndonesianDateTime(s.saleDate!)
                            : s.saleNumber,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    StatusBadge(
                      label: 'Penjualan Selesai',
                      icon: Icons.check_circle_outline,
                      backgroundColor: colorScheme.secondaryContainer,
                      foregroundColor: colorScheme.onSecondaryContainer,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (s.saleDate != null)
                  DetailLabelValueRow(
                    label: 'No. Invoice',
                    value: s.saleNumber,
                  ),
                DetailLabelValueRow(
                  label: 'Pelanggan',
                  value:
                      '${s.displayCustomerName}'
                      '${s.customerType == OrderCustomerType.master
                          ? ' (Langganan)'
                          : s.customerType == OrderCustomerType.manual
                          ? ' (Manual)'
                          : ''}',
                ),
                if (s.salesOwner != null)
                  DetailLabelValueRow(
                    label: 'Sales Pemilik',
                    value: s.salesOwner!.name,
                  ),
                if (s.finalizedBy != null)
                  DetailLabelValueRow(
                    label: 'Diproses Admin',
                    value: s.finalizedBy!.name,
                  ),
                if (s.saleDate != null)
                  DetailLabelValueRow(
                    label: 'Tanggal Penjualan',
                    value: formatIndonesianDateTime(s.saleDate!),
                  ),
                if (s.notes != null)
                  DetailLabelValueRow(
                    label: 'Catatan',
                    value: s.notes!,
                    bottomPadding: 0,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Rincian Barang (${s.items.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                ...s.items.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${item.itemCodeSnapshot} — ${item.productNameSnapshot}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${item.inputQuantity} ${item.inputUnit.displayLabel} '
                                '(${item.totalPieces} pcs) @ ${DecimalPrice.formatIdr(item.unitPriceSnapshot)}',
                                style: theme.textTheme.bodySmall,
                              ),
                              if (item.allocations.isNotEmpty)
                                StockAllocationLabel(
                                  allocations: item.allocations,
                                ),
                              if (!DecimalPrice.isZero(item.discountAmount))
                                Text(
                                  'Gross: ${DecimalPrice.formatIdr(item.grossLineAmount)} • '
                                  'Diskon: -${DecimalPrice.formatIdr(item.discountAmount)}',
                                  style: theme.textTheme.bodySmall,
                                ),
                              if (isAdmin &&
                                  (item.unitCostSnapshot != null ||
                                      item.lineCostTotal != null ||
                                      item.lineGrossProfit != null))
                                Text(
                                  [
                                    if (item.unitCostSnapshot != null)
                                      'Modal/pcs saat penjualan: ${DecimalPrice.formatIdr(item.unitCostSnapshot!)}',
                                    if (item.lineCostTotal != null)
                                      'Total modal barang: ${DecimalPrice.formatIdr(item.lineCostTotal!)}',
                                    if (item.lineGrossProfit != null)
                                      'Laba kotor: ${DecimalPrice.formatSignedIdr(item.lineGrossProfit!)}',
                                  ].join(' • '),
                                  style: theme.textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        Text(
                          DecimalPrice.formatIdr(item.netLineAmount),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Penjualan Sebelum Diskon'),
                    Text(DecimalPrice.formatIdr(s.grossTotal)),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Diskon Total'),
                    Text(DecimalPrice.formatIdr(s.discountTotal)),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Penjualan Setelah Diskon',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      DecimalPrice.formatIdr(s.netTotal),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.primary,
                      ),
                    ),
                  ],
                ),
                if (isAdmin && s.costTotal != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Total Modal Barang Terjual',
                        style: theme.textTheme.bodySmall,
                      ),
                      Text(
                        DecimalPrice.formatIdr(s.costTotal!),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ],
                if (isAdmin && s.grossProfit != null) ...[
                  const SizedBox(height: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Laba Kotor', style: theme.textTheme.bodySmall),
                      Text(
                        DecimalPrice.formatSignedIdr(s.grossProfit!),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Rincian Pembayaran',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                DetailLabelValueRow(
                  label: 'Metode',
                  value: p.paymentMethod.displayLabel,
                ),
                DetailLabelValueRow(
                  label: 'Transfer',
                  value: DecimalPrice.formatIdr(p.transferAmount),
                ),
                DetailLabelValueRow(
                  label: 'Tunai Diterima',
                  value: DecimalPrice.formatIdr(p.cashTendered),
                ),
                DetailLabelValueRow(
                  label: 'Tunai Digunakan',
                  value: DecimalPrice.formatIdr(p.cashApplied),
                ),
                DetailLabelValueRow(
                  label: 'Kembalian',
                  value: DecimalPrice.formatIdr(p.changeAmount),
                  bottomPadding: p.transferReference != null ? 5 : 0,
                ),
                if (p.transferReference != null)
                  DetailLabelValueRow(
                    label: 'Referensi Transfer',
                    value: p.transferReference!,
                    bottomPadding: 0,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
