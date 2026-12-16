import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../data/inventory_repository.dart';
import '../domain/cost_history.dart';

class CostHistoryPage extends ConsumerStatefulWidget {
  const CostHistoryPage({required this.productId, super.key});

  final int productId;

  @override
  ConsumerState<CostHistoryPage> createState() => _CostHistoryPageState();
}

class _CostHistoryPageState extends ConsumerState<CostHistoryPage> {
  bool _isLoading = true;
  ApiFailure? _error;
  CostHistoryPageResult? _result;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => _load(1));
  }

  Future<void> _load(int page) async {
    setState(() {
      _isLoading = true;
      _error = null;
      _page = page;
    });
    try {
      final result = await ref
          .read(inventoryRepositoryProvider)
          .fetchCostHistory(productId: widget.productId, page: page);
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _result = result;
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
                title: 'Riwayat Modal Terbaru',
                onBack: () => context.canPop()
                    ? context.pop()
                    : context.go(
                        AppRoutes.adminProductDetail(widget.productId),
                      ),
                actions: [
                  IconButton(
                    tooltip: 'Muat Ulang',
                    onPressed: _isLoading ? null : () => _load(_page),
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
                          onPressed: () => _load(_page),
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
                              '${_result!.product.itemCode} — '
                              '${_result!.product.name}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Modal Terbaru: '
                              '${_result!.product.latestCostPiece == null ? 'Belum ditetapkan' : DecimalPrice.formatIdr(_result!.product.latestCostPiece!)}',
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_result!.items.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(
                            child: Text('Belum ada riwayat perubahan modal.'),
                          ),
                        ),
                      )
                    else ...[
                      ..._result!.items.map(
                        (entry) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${entry.costBefore == null ? 'Belum ditetapkan' : DecimalPrice.formatIdr(entry.costBefore!)} '
                                    '→ ${DecimalPrice.formatIdr(entry.costAfter)}',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Sumber: ${entry.changeSource.displayLabel} • '
                                    'Pelaku: ${entry.actorName}',
                                  ),
                                  if (entry.reason != null)
                                    Text('Alasan: ${entry.reason}'),
                                  if (entry.createdAt != null)
                                    Text(
                                      'Waktu: ${entry.createdAt!.toLocal()}',
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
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
                                'Halaman ${_result!.pagination.currentPage} '
                                'dari ${_result!.pagination.lastPage}',
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  OutlinedButton(
                                    onPressed:
                                        _result!.pagination.hasPreviousPage
                                        ? () => _load(
                                            _result!.pagination.currentPage - 1,
                                          )
                                        : null,
                                    child: const Text('Sebelumnya'),
                                  ),
                                  const SizedBox(width: 8),
                                  OutlinedButton(
                                    onPressed: _result!.pagination.hasNextPage
                                        ? () => _load(
                                            _result!.pagination.currentPage + 1,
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
            ],
          ),
        ),
      ),
    );
  }
}
