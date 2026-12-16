import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../data/inventory_repository.dart';
import '../domain/stock_receipt.dart';

class StockReceiptDetailPage extends ConsumerStatefulWidget {
  const StockReceiptDetailPage({required this.receiptId, super.key});

  final int receiptId;

  @override
  ConsumerState<StockReceiptDetailPage> createState() =>
      _StockReceiptDetailPageState();
}

class _StockReceiptDetailPageState
    extends ConsumerState<StockReceiptDetailPage> {
  bool _isLoading = true;
  ApiFailure? _error;
  StockReceipt? _receipt;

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
      final receipt = await ref
          .read(inventoryRepositoryProvider)
          .fetchReceiptDetail(widget.receiptId);
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _receipt = receipt;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = failure;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 780,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Detail Dokumen Penerimaan',
                onBack: () => context.canPop()
                    ? context.pop()
                    : context.go(AppRoutes.adminReceipts),
                actions: [
                  IconButton(
                    tooltip: 'Muat Ulang',
                    onPressed: _isLoading ? null : _load,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (_isLoading)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (_error != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!.message),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _load,
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _receipt!.receiptNumber,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text('Jenis: ${_receipt!.type.displayLabel}'),
                            Text(
                              'Pelaku: ${_receipt!.actorName} '
                              '(${_receipt!.actorUsername})',
                            ),
                            if (_receipt!.postedAt != null)
                              Text(
                                'Diposting: '
                                '${_receipt!.postedAt!.toLocal()}',
                              ),
                            if (_receipt!.notes != null)
                              Text('Catatan: ${_receipt!.notes}'),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ..._receipt!.items.map(
                      (item) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${item.productCode} — ${item.productName}',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Input: ${item.inputQuantity} '
                                  '${item.inputUnit.displayLabel} '
                                  '(Snapshot isi dus: '
                                  '${item.snapshotPiecesPerBox} pcs) '
                                  '→ Total: ${item.totalPieces} pcs',
                                ),
                                Text(
                                  'Modal penerimaan per pcs: '
                                  '${DecimalPrice.formatIdr(item.unitCostPiece)} • '
                                  'Total nilai: '
                                  '${DecimalPrice.formatIdr(item.lineTotalCost)}',
                                ),
                                Text(
                                  item.setAsLatestCost
                                      ? 'Ditetapkan sebagai modal terbaru: Ya'
                                      : 'Ditetapkan sebagai modal terbaru: Tidak',
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
