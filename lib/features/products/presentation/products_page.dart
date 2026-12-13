import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/product.dart';
import 'products_controller.dart';

class ProductsPage extends ConsumerStatefulWidget {
  const ProductsPage({super.key});

  @override
  ConsumerState<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends ConsumerState<ProductsPage> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref.read(productsControllerProvider.notifier).loadProducts(page: 1);
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _confirmToggleStatus(Product product) async {
    final nextActive = !product.isActive;
    final actionLabel = nextActive ? 'Aktifkan' : 'Nonaktifkan';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$actionLabel Barang?'),
        content: Text(
          nextActive
              ? 'Barang "${product.name}" (${product.itemCode}) akan diaktifkan '
                    'kembali.'
              : 'Barang "${product.name}" (${product.itemCode}) akan '
                    'dinonaktifkan dan tidak tampil untuk sales.',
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

    try {
      final updated = await ref
          .read(productsControllerProvider.notifier)
          .updateProductStatus(product: product, isActive: nextActive);
      if (updated == null || !mounted) return;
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
      await _showVersionConflictDialog(failure.message);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(failure.message),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<void> _showVersionConflictDialog(String message) async {
    final reload = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Data Barang Sudah Diubah'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Tutup'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Muat Ulang Data'),
          ),
        ],
      ),
    );
    if (reload == true && mounted) {
      await ref.read(productsControllerProvider.notifier).loadProducts();
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final isAdmin =
        authState is AuthAuthenticated &&
        authState.user.role == UserRole.administrator;
    final state = ref.watch(productsControllerProvider);
    final controller = ref.read(productsControllerProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final homePath = isAdmin ? '/admin' : '/sales';

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Kembali ke Beranda',
          onPressed: () => context.go(homePath),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('Master Barang'),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            onPressed: state.isLoading ? null : () => controller.loadProducts(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: isAdmin
          ? FloatingActionButton.extended(
              onPressed: state.isSubmitting
                  ? null
                  : () async {
                      final changed = await context.push<bool>(
                        '/admin/products/new',
                      );
                      if (changed == true && mounted) {
                        controller.loadProducts(page: 1);
                      }
                    },
              icon: const Icon(Icons.add),
              label: const Text('Tambah Barang'),
            )
          : null,
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 960,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 340,
                        child: TextField(
                          controller: _searchController,
                          textInputAction: TextInputAction.search,
                          onChanged: controller.onSearchChanged,
                          onSubmitted: (value) => controller.loadProducts(
                            page: 1,
                            searchQuery: value,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Cari kode atau nama barang...',
                            prefixIcon: const Icon(Icons.search),
                            border: const OutlineInputBorder(),
                            isDense: true,
                            suffixIcon: IconButton(
                              tooltip: 'Cari',
                              onPressed: () => controller.loadProducts(
                                page: 1,
                                searchQuery: _searchController.text,
                              ),
                              icon: const Icon(Icons.arrow_forward),
                            ),
                          ),
                        ),
                      ),
                      if (isAdmin)
                        SegmentedButton<bool?>(
                          segments: const [
                            ButtonSegment<bool?>(
                              value: null,
                              label: Text('Semua'),
                            ),
                            ButtonSegment<bool?>(
                              value: true,
                              label: Text('Aktif'),
                            ),
                            ButtonSegment<bool?>(
                              value: false,
                              label: Text('Nonaktif'),
                            ),
                          ],
                          selected: <bool?>{state.statusFilter},
                          onSelectionChanged: (selection) {
                            controller.loadProducts(
                              page: 1,
                              statusFilter: selection.first,
                              updateStatusFilter: true,
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (state.isLoading)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Memuat daftar barang...'),
                        ],
                      ),
                    ),
                  ),
                )
              else if (state.error != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 40,
                          color: colorScheme.error,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          state.error!.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.error,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(state.error!.message, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => controller.loadProducts(),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Coba Lagi'),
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
                      child: Text('Belum ada barang yang sesuai pencarian.'),
                    ),
                  ),
                )
              else ...[
                ...state.items.map(
                  (product) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _ProductListCard(
                      product: product,
                      isAdmin: isAdmin,
                      isBusy: state.isSubmitting,
                      onTap: () async {
                        final changed = await context.push<bool>(
                          '/products/${product.id}',
                        );
                        if (changed == true && mounted) {
                          controller.loadProducts();
                        }
                      },
                      onEdit: isAdmin
                          ? () async {
                              final changed = await context.push<bool>(
                                '/admin/products/${product.id}/edit',
                              );
                              if (changed == true && mounted) {
                                controller.loadProducts();
                              }
                            }
                          : null,
                      onToggleStatus: isAdmin
                          ? () => _confirmToggleStatus(product)
                          : null,
                    ),
                  ),
                ),
                if (state.pagination != null)
                  _ProductsPaginationBar(
                    currentPage: state.pagination!.currentPage,
                    lastPage: state.pagination!.lastPage,
                    total: state.pagination!.total,
                    hasPreviousPage: state.pagination!.hasPreviousPage,
                    hasNextPage: state.pagination!.hasNextPage,
                    isLoading: state.isLoading,
                    onPrevious: () => controller.loadProducts(
                      page: state.pagination!.currentPage - 1,
                    ),
                    onNext: () => controller.loadProducts(
                      page: state.pagination!.currentPage + 1,
                    ),
                  ),
              ],
              const SizedBox(height: 72),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductListCard extends StatelessWidget {
  const _ProductListCard({
    required this.product,
    required this.isAdmin,
    required this.isBusy,
    required this.onTap,
    this.onEdit,
    this.onToggleStatus,
  });

  final Product product;
  final bool isAdmin;
  final bool isBusy;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onToggleStatus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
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
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          product.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isAdmin)
                    Chip(
                      label: Text(product.isActive ? 'Aktif' : 'Nonaktif'),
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
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  Text('Isi Dus: ${product.piecesPerBox} pcs/dus'),
                  Text('Harga Pcs: ${product.formattedPricePiece}'),
                  Text('Harga Dus: ${product.formattedPriceBox}'),
                ],
              ),
              if (isAdmin) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: isBusy ? null : onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Ubah'),
                    ),
                    OutlinedButton.icon(
                      onPressed: isBusy ? null : onToggleStatus,
                      icon: Icon(
                        product.isActive
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 18,
                      ),
                      label: Text(
                        product.isActive ? 'Nonaktifkan' : 'Aktifkan',
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductsPaginationBar extends StatelessWidget {
  const _ProductsPaginationBar({
    required this.currentPage,
    required this.lastPage,
    required this.total,
    required this.hasPreviousPage,
    required this.hasNextPage,
    required this.isLoading,
    required this.onPrevious,
    required this.onNext,
  });

  final int currentPage;
  final int lastPage;
  final int total;
  final bool hasPreviousPage;
  final bool hasNextPage;
  final bool isLoading;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Halaman $currentPage dari $lastPage ($total barang)'),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  onPressed: !isLoading && hasPreviousPage ? onPrevious : null,
                  child: const Text('Sebelumnya'),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: !isLoading && hasNextPage ? onNext : null,
                  child: const Text('Berikutnya'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
