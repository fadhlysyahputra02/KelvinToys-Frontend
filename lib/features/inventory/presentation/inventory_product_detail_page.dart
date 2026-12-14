import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/inventory_repository.dart';
import '../domain/inventory_product.dart';

class InventoryProductDetailPage extends ConsumerStatefulWidget {
  const InventoryProductDetailPage({required this.productId, super.key});

  final int productId;

  @override
  ConsumerState<InventoryProductDetailPage> createState() =>
      _InventoryProductDetailPageState();
}

class _InventoryProductDetailPageState
    extends ConsumerState<InventoryProductDetailPage> {
  bool _isLoading = true;
  ApiFailure? _error;
  InventoryProduct? _product;
  bool _didMutate = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadDetail);
  }

  Future<void> _loadDetail() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final product = await ref
          .read(inventoryRepositoryProvider)
          .fetchInventoryProductDetail(widget.productId);
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _product = product;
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
    final authState = ref.watch(authControllerProvider);
    final isAdmin =
        authState is AuthAuthenticated &&
        authState.user.role == UserRole.administrator;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _didMutate) {}
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: () => context.pop(_didMutate),
            icon: const Icon(Icons.arrow_back),
          ),
          title: const Text('Detail Stok Barang'),
          actions: [
            IconButton(
              tooltip: 'Muat Ulang',
              onPressed: _isLoading ? null : _loadDetail,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: ResponsiveCenterContainer(
            maxWidth: 680,
            child: _isLoading
                ? const Card(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  )
                : _error != null
                ? Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 40,
                            color: colorScheme.error,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _error!.title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: colorScheme.error,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(_error!.message, textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _loadDetail,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Coba Lagi'),
                          ),
                        ],
                      ),
                    ),
                  )
                : Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _product!.itemCode,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colorScheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _product!.name,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Divider(height: 28),
                          _Row(
                            label: 'Stok Layak Jual',
                            value: '${_product!.sellableStock} pcs',
                          ),
                          _Row(
                            label: 'Isi per Dus',
                            value: '${_product!.piecesPerBox} pcs/dus',
                          ),
                          _Row(
                            label: 'Harga Jual Pcs',
                            value: _product!.formattedPricePiece,
                          ),
                          _Row(
                            label: 'Harga Jual Dus',
                            value: _product!.formattedPriceBox,
                          ),
                          if (isAdmin) ...[
                            _Row(
                              label: 'Modal Terbaru',
                              value: _product!.formattedLatestCost,
                            ),
                            const SizedBox(height: 20),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                FilledButton.icon(
                                  onPressed: () async {
                                    final changed = await context.push<bool>(
                                      '/admin/products/${_product!.id}/cost',
                                    );
                                    if (changed == true && mounted) {
                                      _didMutate = true;
                                      _loadDetail();
                                    }
                                  },
                                  icon: const Icon(Icons.price_change_outlined),
                                  label: const Text('Ubah Modal Terbaru'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => context.push(
                                    '/admin/products/${_product!.id}/cost-history',
                                  ),
                                  icon: const Icon(Icons.history),
                                  label: const Text('Riwayat Modal'),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
