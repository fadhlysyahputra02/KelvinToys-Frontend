import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/products_repository.dart';
import '../domain/product.dart';
import 'product_detail_controller.dart';

class ProductDetailPage extends ConsumerStatefulWidget {
  const ProductDetailPage({required this.productId, super.key});

  final int productId;

  @override
  ConsumerState<ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends ConsumerState<ProductDetailPage> {
  bool _isUpdatingStatus = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref
            .read(productDetailControllerProvider.notifier)
            .loadDetail(widget.productId);
      }
    });
  }

  Future<void> _confirmToggleStatus(Product product) async {
    if (_isUpdatingStatus) return;
    final nextActive = !product.isActive;
    final actionLabel = nextActive ? 'Aktifkan' : 'Nonaktifkan';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$actionLabel Barang?'),
        content: Text(
          nextActive
              ? 'Barang "${product.name}" akan diaktifkan kembali.'
              : 'Barang "${product.name}" akan dinonaktifkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(actionLabel),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isUpdatingStatus = true);
    try {
      final updated = await ref
          .read(productsRepositoryProvider)
          .updateProductStatus(
            id: product.id,
            isActive: nextActive,
            version: product.version,
          );
      if (!mounted) return;
      ref
          .read(productDetailControllerProvider.notifier)
          .applyUpdatedProduct(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextActive
                ? 'Barang berhasil diaktifkan.'
                : 'Barang berhasil dinonaktifkan.',
          ),
        ),
      );
    } on VersionConflictFailure catch (failure) {
      if (!mounted) return;
      final reload = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Konflik Versi Data'),
          content: Text(failure.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Tutup'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Muat Ulang Data Terbaru'),
            ),
          ],
        ),
      );
      if (reload == true && mounted) {
        if (failure.currentProductJson != null) {
          ref
              .read(productDetailControllerProvider.notifier)
              .applyUpdatedProduct(
                Product.fromJson(failure.currentProductJson),
              );
        } else {
          await ref
              .read(productDetailControllerProvider.notifier)
              .loadDetail(widget.productId);
        }
      }
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(failure.message),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isUpdatingStatus = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final isAdmin =
        authState is AuthAuthenticated &&
        authState.user.role == UserRole.administrator;
    final detailState = ref.watch(productDetailControllerProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detail Barang'),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            onPressed: () => ref
                .read(productDetailControllerProvider.notifier)
                .loadDetail(widget.productId),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 680,
          child: switch (detailState) {
            ProductDetailLoading() => const Card(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('Memuat detail barang...'),
                    ],
                  ),
                ),
              ),
            ),
            ProductDetailError(:final failure) => Card(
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
                      failure.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.error,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(failure.message, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => ref
                          .read(productDetailControllerProvider.notifier)
                          .loadDetail(widget.productId),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Coba Lagi'),
                    ),
                  ],
                ),
              ),
            ),
            ProductDetailLoaded(:final product) => Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                product.itemCode,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: colorScheme.primary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                product.name,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isAdmin)
                          Chip(
                            label: Text(
                              product.isActive ? 'Aktif' : 'Nonaktif',
                            ),
                            backgroundColor: product.isActive
                                ? colorScheme.primaryContainer
                                : colorScheme.errorContainer,
                            labelStyle: TextStyle(
                              color: product.isActive
                                  ? colorScheme.onPrimaryContainer
                                  : colorScheme.onErrorContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                    const Divider(height: 28),
                    _DetailRow(
                      label: 'Isi per Dus',
                      value: '${product.piecesPerBox} pcs/dus',
                    ),
                    _DetailRow(
                      label: 'Harga Jual Pcs',
                      value: product.formattedPricePiece,
                    ),
                    _DetailRow(
                      label: 'Harga Jual Dus',
                      value: product.formattedPriceBox,
                    ),
                    if (isAdmin)
                      _DetailRow(
                        label: 'Versi Data',
                        value: 'v${product.version}',
                      ),
                    if (isAdmin) ...[
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          FilledButton.icon(
                            onPressed: _isUpdatingStatus
                                ? null
                                : () async {
                                    final updated = await context.push<bool>(
                                      '/admin/products/${product.id}/edit',
                                    );
                                    if (updated == true && mounted) {
                                      ref
                                          .read(
                                            productDetailControllerProvider
                                                .notifier,
                                          )
                                          .loadDetail(widget.productId);
                                    }
                                  },
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('Ubah Barang'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _isUpdatingStatus
                                ? null
                                : () => _confirmToggleStatus(product),
                            icon: Icon(
                              product.isActive
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),
                            label: Text(
                              product.isActive
                                  ? 'Nonaktifkan Barang'
                                  : 'Aktifkan Barang',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          },
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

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
