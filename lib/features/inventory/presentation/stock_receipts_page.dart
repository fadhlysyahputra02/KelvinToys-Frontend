import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../domain/stock_receipt.dart';
import 'stock_receipts_controller.dart';

class StockReceiptsPage extends ConsumerStatefulWidget {
  const StockReceiptsPage({super.key});

  @override
  ConsumerState<StockReceiptsPage> createState() => _StockReceiptsPageState();
}

class _StockReceiptsPageState extends ConsumerState<StockReceiptsPage> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref
            .read(stockReceiptsControllerProvider.notifier)
            .loadReceipts(page: 1);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(stockReceiptsControllerProvider);
    final controller = ref.read(stockReceiptsControllerProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: () => controller.loadReceipts(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Dokumen Penerimaan',
                subtitle: 'Dokumen stok awal dan tambah stok.',
                onBack: () => context.go(AppRoutes.adminProducts),
                backTooltip: 'Kembali ke Barang & Stok',
              ),
              AppFilterBar(
                filters: [
                  AppFilterDropdown<StockReceiptType?>(
                    label: 'Jenis Penerimaan',
                    options: const [
                      AppFilterOption<StockReceiptType?>(
                        value: null,
                        label: 'Semua',
                      ),
                      AppFilterOption<StockReceiptType?>(
                        value: StockReceiptType.initialStock,
                        label: 'Stok Awal',
                      ),
                      AppFilterOption<StockReceiptType?>(
                        value: StockReceiptType.restock,
                        label: 'Tambah Stok',
                      ),
                    ],
                    value: state.typeFilter,
                    onChanged: (nextType) {
                      controller.loadReceipts(
                        page: 1,
                        typeFilter: nextType,
                        updateTypeFilter: true,
                      );
                    },
                  ),
                ],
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
                          onPressed: () => controller.loadReceipts(),
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (state.items.isEmpty)
                const AppEmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: 'Belum ada dokumen penerimaan.',
                  message: 'Coba pilih jenis dokumen lain.',
                )
              else ...[
                ...state.items.map(
                  (receipt) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        title: Text(
                          receipt.receiptNumber,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${receipt.type.displayLabel} • '
                          'Oleh ${receipt.actorName}'
                          '${receipt.notes != null ? ' • ${receipt.notes}' : ''}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push(
                          AppRoutes.adminReceiptDetail(receipt.id),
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
                            '(${state.pagination!.total} dokumen)',
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              OutlinedButton(
                                onPressed:
                                    !state.isLoading &&
                                        state.pagination!.hasPreviousPage
                                    ? () => controller.loadReceipts(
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
                                    ? () => controller.loadReceipts(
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
