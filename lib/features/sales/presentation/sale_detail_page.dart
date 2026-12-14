import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../orders/domain/order.dart';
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
    final isAdmin =
        authState is AuthAuthenticated &&
        authState.user.role == UserRole.administrator;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(_sale?.saleNumber ?? 'Detail Penjualan'),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            onPressed: _isLoading ? null : _loadSale,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 920,
          child: _isLoading
              ? const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              : _loadError != null
              ? Card(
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
              : _buildBody(theme, colorScheme, isAdmin),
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
                        s.saleNumber,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Chip(
                      label: const Text('Final (Lunas)'),
                      backgroundColor: colorScheme.primaryContainer,
                      labelStyle: TextStyle(
                        color: colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Customer: ${s.displayCustomerName}'
                  '${s.customerType == OrderCustomerType.master
                      ? ' (Langganan)'
                      : s.customerType == OrderCustomerType.manual
                      ? ' (Manual)'
                      : ''}',
                ),
                if (s.salesOwner != null)
                  Text('Sales Pemilik: ${s.salesOwner!.name}'),
                if (s.finalizedBy != null)
                  Text('Diproses Admin: ${s.finalizedBy!.name}'),
                if (p.paidAt != null)
                  Text('Waktu Finalisasi: ${p.paidAt!.toLocal()}'),
                if (s.notes != null) Text('Catatan: ${s.notes}'),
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
                              if (!DecimalPrice.isZero(item.discountAmount))
                                Text(
                                  'Gross: ${DecimalPrice.formatIdr(item.grossLineAmount)} • '
                                  'Diskon: -${DecimalPrice.formatIdr(item.discountAmount)}',
                                  style: theme.textTheme.bodySmall,
                                ),
                              if (isAdmin && item.lineCostTotal != null)
                                Text(
                                  'HPP Baris: ${DecimalPrice.formatIdr(item.lineCostTotal!)}',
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
                    const Text('Gross Total'),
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
                      'Total Penjualan (Net)',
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
                      Text('Total HPP', style: theme.textTheme.bodySmall),
                      Text(
                        DecimalPrice.formatIdr(s.costTotal!),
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
                Text('Metode: ${p.paymentMethod.displayLabel}'),
                Text('Transfer: ${DecimalPrice.formatIdr(p.transferAmount)}'),
                Text(
                  'Cash Diterima: ${DecimalPrice.formatIdr(p.cashTendered)}',
                ),
                Text(
                  'Cash Digunakan: ${DecimalPrice.formatIdr(p.cashApplied)}',
                ),
                Text('Kembalian: ${DecimalPrice.formatIdr(p.changeAmount)}'),
                if (p.transferReference != null)
                  Text('Referensi Transfer: ${p.transferReference}'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
