import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../domain/stock_receipt.dart';
import 'stock_movements_controller.dart';

class StockMovementsPage extends ConsumerStatefulWidget {
  const StockMovementsPage({super.key});

  @override
  ConsumerState<StockMovementsPage> createState() => _StockMovementsPageState();
}

class _StockMovementsPageState extends ConsumerState<StockMovementsPage> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref
            .read(stockMovementsControllerProvider.notifier)
            .loadMovements(page: 1);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(stockMovementsControllerProvider);
    final controller = ref.read(stockMovementsControllerProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 960,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Riwayat Pergerakan Stok',
                onBack: () => context.go(AppRoutes.adminProducts),
                backTooltip: 'Kembali ke Barang & Stok',
                actions: [
                  IconButton(
                    tooltip: 'Muat Ulang',
                    onPressed: state.isLoading
                        ? null
                        : () => controller.loadMovements(),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SegmentedButton<StockReceiptType?>(
                    segments: const [
                      ButtonSegment<StockReceiptType?>(
                        value: null,
                        label: Text('Semua'),
                      ),
                      ButtonSegment<StockReceiptType?>(
                        value: StockReceiptType.initialStock,
                        label: Text('Stok Awal'),
                      ),
                      ButtonSegment<StockReceiptType?>(
                        value: StockReceiptType.restock,
                        label: Text('Tambah Stok'),
                      ),
                    ],
                    selected: <StockReceiptType?>{state.typeFilter},
                    onSelectionChanged: (selection) {
                      controller.loadMovements(
                        page: 1,
                        typeFilter: selection.first,
                        updateTypeFilter: true,
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (state.isLoading)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (state.error != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Text(
                          state.error!.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colorScheme.error,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(state.error!.message),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => controller.loadMovements(),
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (state.items.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Text('Belum ada riwayat pergerakan stok.'),
                    ),
                  ),
                )
              else ...[
                ...state.items.map(
                  (m) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    '${m.productCode} — ${m.productName}',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                                Chip(
                                  label: Text(
                                    '${m.quantityDelta >= 0 ? '+' : ''}'
                                    '${m.quantityDelta} pcs',
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Jenis: ${m.movementTypeLabel}'
                              '${m.stockBucket != null ? ' (${m.stockBucket!.displayLabel})' : ''} • '
                              'Saldo: ${m.balanceBefore} → ${m.balanceAfter} pcs',
                            ),
                            Text(
                              'Pelaku: ${m.actorName} (${m.actorUsername})'
                              '${m.referenceType != null && m.referenceId != null ? ' • Ref: ${m.referenceType} #${m.referenceId}' : ''}',
                            ),
                            if (m.createdAt != null)
                              Text('Waktu: ${m.createdAt!.toLocal()}'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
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
                            '(${state.pagination!.total} entri)',
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              OutlinedButton(
                                onPressed:
                                    !state.isLoading &&
                                        state.pagination!.hasPreviousPage
                                    ? () => controller.loadMovements(
                                        page: state.pagination!.currentPage - 1,
                                      )
                                    : null,
                                child: const Text('Sebelumnya'),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed:
                                    !state.isLoading &&
                                        state.pagination!.hasNextPage
                                    ? () => controller.loadMovements(
                                        page: state.pagination!.currentPage + 1,
                                      )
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
            ],
          ),
        ),
      ),
    );
  }
}
