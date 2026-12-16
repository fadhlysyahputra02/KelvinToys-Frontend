import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/inventory_product.dart';
import 'inventory_products_controller.dart';

class InventoryProductsPage extends ConsumerStatefulWidget {
  const InventoryProductsPage({super.key});

  @override
  ConsumerState<InventoryProductsPage> createState() =>
      _InventoryProductsPageState();
}

class _InventoryProductsPageState extends ConsumerState<InventoryProductsPage> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref
            .read(inventoryProductsControllerProvider.notifier)
            .loadProducts(page: 1);
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final isAdmin =
        authState is AuthAuthenticated &&
        authState.user.role == UserRole.administrator;
    final state = ref.watch(inventoryProductsControllerProvider);
    final controller = ref.read(inventoryProductsControllerProvider.notifier);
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
        title: const Text('Stok Layak Jual'),
        actions: [
          if (isAdmin) ...[
            IconButton(
              tooltip: 'Dokumen Penerimaan',
              onPressed: () => context.go('/admin/inventory/receipts'),
              icon: const Icon(Icons.receipt_long_outlined),
            ),
            IconButton(
              tooltip: 'Riwayat Pergerakan Stok',
              onPressed: () => context.go('/admin/inventory/movements'),
              icon: const Icon(Icons.swap_vert_circle_outlined),
            ),
          ],
          IconButton(
            tooltip: 'Muat Ulang',
            onPressed: state.isLoading ? null : () => controller.loadProducts(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 960,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isAdmin) ...[
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: () async {
                        final posted = await context.push<bool>(
                          '/admin/inventory/initial-stock',
                        );
                        if (posted == true && mounted) {
                          controller.loadProducts();
                        }
                      },
                      icon: const Icon(Icons.playlist_add),
                      label: const Text('Input Stok Awal'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final posted = await context.push<bool>(
                          '/admin/inventory/restock',
                        );
                        if (posted == true && mounted) {
                          controller.loadProducts();
                        }
                      },
                      icon: const Icon(Icons.add_box_outlined),
                      label: const Text('Input Tambah Stok'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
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
                          Text('Memuat data stok layak jual...'),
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
                    child: _InventoryProductCard(
                      product: product,
                      isAdmin: isAdmin,
                      onTap: () async {
                        final changed = await context.push<bool>(
                          '/inventory/${product.id}',
                        );
                        if (changed == true && mounted) {
                          controller.loadProducts();
                        }
                      },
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
                            '(${state.pagination!.total} barang)',
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              OutlinedButton(
                                onPressed:
                                    !state.isLoading &&
                                        state.pagination!.hasPreviousPage
                                    ? () => controller.loadProducts(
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
                                    ? () => controller.loadProducts(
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

class _InventoryProductCard extends StatelessWidget {
  const _InventoryProductCard({
    required this.product,
    required this.isAdmin,
    required this.onTap,
  });

  final InventoryProduct product;
  final bool isAdmin;
  final VoidCallback onTap;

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
                  Chip(
                    label: Text(
                      'Stok layak jual: ${product.sellableStock} pcs',
                    ),
                    backgroundColor: colorScheme.secondaryContainer,
                    labelStyle: TextStyle(
                      color: colorScheme.onSecondaryContainer,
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
                  if (isAdmin)
                    Text('Modal Terbaru: ${product.formattedLatestCost}'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
