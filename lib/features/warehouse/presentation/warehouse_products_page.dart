import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../stock_locations/data/stock_locations_repository.dart';
import '../domain/warehouse_models.dart';

/// Daftar barang gudang luar yang ditugaskan ke Admin Gudang:
/// tambah barang katalog dan edit qty saja.
/// Nama/kode/harga/modal/status tidak bisa diubah dari sini.
///
/// Koreksi qty naik/turun dan hapus baris ber-qty berlaku langsung
/// sebagai koreksi stok gudang ini saja (hapus = koreksi ke 0),
/// tidak menarik/mengembalikan Store, dan Admin Utama ternotifikasi.
class WarehouseProductsPage extends ConsumerStatefulWidget {
  const WarehouseProductsPage({super.key});

  @override
  ConsumerState<WarehouseProductsPage> createState() =>
      _WarehouseProductsPageState();
}

class _WarehouseProductsPageState extends ConsumerState<WarehouseProductsPage> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  bool _isLoading = true;
  ApiFailure? _error;
  List<WarehouseProduct> _items = const <WarehouseProduct>[];

  /// Barang katalog yang belum ada di gudang luar ini (admin_gudang).
  List<WarehouseProduct> _catalogNotInLocation = const <WarehouseProduct>[];
  int _page = 1;
  int _lastPage = 1;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({int page = 1}) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      // Kontrak admin_gudang: /admin-gudang/products qty lokasi ini.
      final result = await ref
          .read(stockLocationsRepositoryProvider)
          .fetchExternalWarehouseProducts(
            search: _searchController.text,
            page: page,
            perPage: 100,
          );
      if (!mounted) return;
      setState(() {
        _items = result.items.where((i) => i.inStockLocation).toList();
        _catalogNotInLocation = result.items
            .where((i) => !i.inStockLocation)
            .toList();
        _page = result.pagination.currentPage;
        _lastPage = result.pagination.lastPage;
        _total = result.pagination.total;
        _isLoading = false;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _error = failure;
        _isLoading = false;
      });
    }
  }

  Future<void> _editQty(WarehouseProduct product) async {
    final result = await showDialog<_EditQtyResult>(
      context: context,
      builder: (context) => _SetExternalQtyDialog(product: product),
    );
    if (result == null || !mounted) return;
    final updated = result.updatedProduct;
    if (updated == null) return;
    setState(() {
      _items = _items
          .map((item) => item.id == updated.id ? updated : item)
          .toList();
    });
    AppSnackBar.showSuccess(
      'Qty ${updated.name} diperbarui dan tercatat untuk admin.',
    );
  }

  Future<void> _addProduct() async {
    if (_catalogNotInLocation.isEmpty) {
      AppSnackBar.showWarning(
        'Semua barang katalog sudah ada di gudang luar ini. '
        'Barang baru dibuat admin utama dulu.',
      );
      return;
    }
    final created = await showDialog<bool>(
      context: context,
      builder: (context) =>
          _AddExternalProductDialog(catalog: _catalogNotInLocation),
    );
    if (created == true && mounted) {
      AppSnackBar.showSuccess(
        'Barang ditambahkan ke gudang luar ini; Admin Utama ternotifikasi.',
      );
      await _load();
    }
  }

  /// Hapus baris = koreksi qty ke 0 langsung, Admin Utama ternotifikasi.
  Future<void> _deleteProductRow(WarehouseProduct product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus Baris dari Gudang Luar?'),
        content: Text(
          'Baris ${product.itemCode} — ${product.name} akan dikoreksi '
          'menjadi 0 pcs dan dihapus dari gudang ini. Store tidak '
          'bertambah; Admin Utama menerima notifikasi koreksi ini.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('Hapus Baris'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final message = await ref
          .read(stockLocationsRepositoryProvider)
          .deleteExternalWarehouseProduct(id: product.id);
      if (!mounted) return;
      AppSnackBar.showSuccess(message);
      await _load(page: _page);
    } on ApiFailure catch (failure) {
      AppSnackBar.showError(failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final authState = ref.watch(authControllerProvider);
    final user = authState is AuthAuthenticated ? authState.user : null;
    final isUnbound = user?.isUnboundWarehouseAdmin ?? false;
    return ResponsiveCenterContainer(
      maxWidth: 1440,
      onRefresh: () => _load(page: _page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Barang & Qty Gudang Luar'
            '${user?.stockLocationName != null ? ' ${user!.stockLocationName}' : ''}',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isUnbound
                ? 'Akun Admin Gudang ini belum terikat gudang luar. '
                      'Hubungi Admin Utama agar diikat ke satu gudang '
                      'luar; sebelum itu stok dan checklist lokasi '
                      'mana pun belum bisa dikelola.'
                : 'Koreksi qty naik/turun dan hapus baris berlaku '
                      'langsung sebagai koreksi stok gudang ini saja, '
                      'tidak menarik/mengembalikan Store. Admin Utama '
                      'ternotifikasi. Tanpa harga/modal.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: isUnbound ? theme.colorScheme.error : AppTheme.mutedText,
              fontWeight: isUnbound ? FontWeight.w600 : null,
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final addButton = FilledButton.icon(
                onPressed: isUnbound ? null : _addProduct,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Tambah Barang'),
              );
              final requestButton = OutlinedButton.icon(
                onPressed: isUnbound
                    ? null
                    : () => context.go(AppRoutes.warehouseTransferRequests),
                icon: const Icon(Icons.swap_horiz_outlined, size: 18),
                label: const Text('Riwayat Transfer'),
              );
              if (constraints.maxWidth < 720) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    addButton,
                    const SizedBox(height: 12),
                    requestButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: addButton),
                  const SizedBox(width: 12),
                  Expanded(child: requestButton),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          AppFilterBar(
            search: AppSearchField(
              controller: _searchController,
              hintText: 'Cari kode atau nama barang...',
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(
                  const Duration(milliseconds: 400),
                  () => _load(),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(child: Text(_error!.message)),
                    TextButton(
                      onPressed: _load,
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            )
          else if (_items.isEmpty)
            const AppEmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'Barang tidak ditemukan',
              message: 'Coba kata kunci pencarian lain.',
            )
          else ...[
            for (final product in _items) ...[
              _WarehouseProductCard(
                product: product,
                onEditQty: isUnbound ? null : () => _editQty(product),
                onDeleteRow: isUnbound
                    ? null
                    : () => _deleteProductRow(product),
              ),
              const SizedBox(height: 12),
            ],
            if (_lastPage > 1)
              _WarehousePagination(
                page: _page,
                lastPage: _lastPage,
                total: _total,
                onPrevious: _page > 1 ? () => _load(page: _page - 1) : null,
                onNext: _page < _lastPage ? () => _load(page: _page + 1) : null,
              ),
          ],
        ],
      ),
    );
  }
}

/// Pagination simetris penuh lebar: tombol Sebelumnya dan Berikutnya
/// sama lebar di kiri-kanan, info halaman tepat di tengah, tidak ada
/// yang terpotong di layar mobile sempit.
class _WarehousePagination extends StatelessWidget {
  const _WarehousePagination({
    required this.page,
    required this.lastPage,
    required this.total,
    required this.onPrevious,
    required this.onNext,
  });

  final int page;
  final int lastPage;
  final int total;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final buttonStyle = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      side: const BorderSide(color: AppTheme.orangeBorderTint),
      foregroundColor: AppTheme.deepOrange,
      backgroundColor: AppTheme.cardSurface,
      textStyle: theme.textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w700,
      ),
    );
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppTheme.cardSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.subtleBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A7C2D12),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey('warehouse-pagination-previous'),
              style: buttonStyle,
              onPressed: onPrevious,
              icon: const Icon(Icons.chevron_left_rounded, size: 20),
              label: const Text(
                'Sebelumnya',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Halaman $page dari $lastPage',
                  key: const ValueKey('warehouse-pagination-info'),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppTheme.inkText,
                  ),
                ),
                Text(
                  '$total barang',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppTheme.mutedText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey('warehouse-pagination-next'),
              style: buttonStyle,
              onPressed: onNext,
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.chevron_right_rounded, size: 20),
              label: const Text(
                'Berikutnya',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WarehouseProductCard extends StatelessWidget {
  const _WarehouseProductCard({
    required this.product,
    required this.onEditQty,
    this.onDeleteRow,
  });

  final WarehouseProduct product;

  /// `null` bila akun belum terikat gudang luar.
  final VoidCallback? onEditQty;

  /// Hapus baris = koreksi ke 0 langsung + notifikasi Admin Utama.
  final VoidCallback? onDeleteRow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reservedTotal = product.totalReservedStock;
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xFFFFFBF7)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.subtleBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D7C2D12),
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    gradient: AppTheme.brandGradient,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x33EA580C),
                        blurRadius: 12,
                        offset: Offset(0, 5),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.inventory_2_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${product.itemCode} — ${product.name}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppTheme.inkText,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.orangeSoftTint,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: AppTheme.orangeBorderTint),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.widgets_outlined,
                              size: 14,
                              color: AppTheme.deepOrange,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'Isi dus: ${product.piecesPerBox} pcs',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: AppTheme.deepOrange,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final tiles = <Widget>[
                  _StockTile(
                    icon: Icons.inventory_2_outlined,
                    label: 'Stok fisik',
                    value:
                        '${product.formatQty(product.physicalStock)} '
                        '(${product.physicalStock} pcs)',
                    highlight: true,
                  ),
                  _StockTile(
                    icon: Icons.check_circle_outline_rounded,
                    label: 'Tersedia',
                    value: '${product.availableStock} pcs',
                  ),
                  _StockTile(
                    icon: Icons.bookmark_border_rounded,
                    label: 'Reservasi',
                    value: '$reservedTotal pcs',
                  ),
                  _StockTile(
                    icon: Icons.block_outlined,
                    label: 'Tidak layak jual',
                    value:
                        '${product.formatQty(product.unsellableStock)} '
                        '(${product.unsellableStock} pcs)',
                  ),
                ];
                // Grid sejajar: 2 kolom di mobile, 4 kolom di layar lebar.
                // Semua tile sama lebar dan sama tinggi per baris.
                final columns = constraints.maxWidth >= 640 ? 4 : 2;
                const spacing = 10.0;
                final tileWidth =
                    (constraints.maxWidth - spacing * (columns - 1)) / columns;
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (final tile in tiles)
                      SizedBox(width: tileWidth, child: tile),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: AppTheme.brandGradient,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33EA580C),
                    blurRadius: 14,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: FilledButton.icon(
                onPressed: onEditQty,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  textStyle: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                icon: const Icon(Icons.edit_outlined, size: 19),
                label: const Text('Edit Qty'),
              ),
            ),
            if (onDeleteRow != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: onDeleteRow,
                icon: const Icon(Icons.delete_outline, size: 19),
                label: const Text('Hapus Baris (Koreksi ke 0)'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  foregroundColor: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StockTile extends StatelessWidget {
  const _StockTile({
    required this.icon,
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 76),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: highlight ? AppTheme.orangeSoftTint : AppTheme.subtleSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: highlight ? AppTheme.orangeBorderTint : AppTheme.subtleBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 15,
                color: highlight ? AppTheme.deepOrange : AppTheme.mutedText,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: highlight ? AppTheme.deepOrange : AppTheme.mutedText,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppTheme.inkText,
            ),
          ),
        ],
      ),
    );
  }
}

/// Kotak keterangan koreksi stok gudang di dialog tambah/edit qty.
class _StoreTransferInfo extends StatelessWidget {
  const _StoreTransferInfo({required this.lines, this.isError = false});

  final List<String> lines;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isError ? theme.colorScheme.error : AppTheme.deepOrange;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isError
            ? theme.colorScheme.errorContainer
            : AppTheme.orangeSoftTint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isError ? theme.colorScheme.error : AppTheme.orangeBorderTint,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.swap_horiz_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < lines.length; i++) ...[
                  if (i > 0) const SizedBox(height: 4),
                  Text(
                    lines[i],
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isError
                          ? theme.colorScheme.onErrorContainer
                          : AppTheme.inkText,
                      fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AddExternalProductDialog extends ConsumerStatefulWidget {
  const _AddExternalProductDialog({required this.catalog});

  final List<WarehouseProduct> catalog;

  @override
  ConsumerState<_AddExternalProductDialog> createState() =>
      _AddExternalProductDialogState();
}

class _AddExternalProductDialogState
    extends ConsumerState<_AddExternalProductDialog> {
  final _formKey = GlobalKey<FormState>();
  final _qtyController = TextEditingController(text: '0');
  final _reasonController = TextEditingController();
  late int? _productId = widget.catalog.first.id;
  bool _isSubmitting = false;
  String? _formError;

  @override
  void dispose() {
    _qtyController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final productId = _productId;
    if (productId == null) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _isSubmitting = true;
      _formError = null;
    });
    try {
      await ref
          .read(stockLocationsRepositoryProvider)
          .addExternalWarehouseProduct(
            productId: productId,
            quantityPieces: int.parse(_qtyController.text.trim()),
            reason: _reasonController.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _formError = failure.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tambah Barang ke Gudang Luar'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Pilih barang katalog yang belum ada di gudang luar '
                  'ini. Qty awal adalah koreksi stok gudang ini saja, '
                  'tidak mengambil dari Store; Admin Utama ternotifikasi. '
                  'Harga jual diatur admin utama.',
                ),
                const SizedBox(height: 16),
                AppSearchableDropdown<int>(
                  label: 'Barang',
                  value: _productId,
                  searchHint: 'Cari kode atau nama barang',
                  emptyMessage: 'Barang tidak ditemukan. Coba kata kunci lain.',
                  options: [
                    for (final item in widget.catalog)
                      AppFilterOption<int>(
                        value: item.id,
                        label: '${item.itemCode} — ${item.name}',
                      ),
                  ],
                  onChanged: (value) => setState(() => _productId = value),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _qtyController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Qty awal gudang ini',
                    suffixText: 'pcs',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (value) {
                    final parsed = int.tryParse(value?.trim() ?? '');
                    if (parsed == null || parsed < 0) {
                      return 'Qty tidak valid.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                const _StoreTransferInfo(
                  lines: [
                    'Koreksi stok gudang saja.',
                    'Store tidak berkurang dan Admin Utama ternotifikasi.',
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _reasonController,
                  decoration: const InputDecoration(
                    labelText: 'Alasan (opsional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_formError != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _formError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _isSubmitting || _productId == null ? null : _submit,
          child: Text(_isSubmitting ? 'Menyimpan...' : 'Simpan Koreksi'),
        ),
      ],
    );
  }
}

class _EditQtyResult {
  const _EditQtyResult.updated(this.updatedProduct);
  final WarehouseProduct? updatedProduct;
}

/// Edit qty absolut admin_gudang: koreksi langsung naik/turun
/// stok gudang ini saja, Store tidak berubah, Admin Utama ternotifikasi.
class _SetExternalQtyDialog extends ConsumerStatefulWidget {
  const _SetExternalQtyDialog({required this.product});

  final WarehouseProduct product;

  @override
  ConsumerState<_SetExternalQtyDialog> createState() =>
      _SetExternalQtyDialogState();
}

class _SetExternalQtyDialogState extends ConsumerState<_SetExternalQtyDialog> {
  late final TextEditingController _boxesController;
  late final TextEditingController _piecesController;
  final TextEditingController _reasonController = TextEditingController();
  bool _isSubmitting = false;
  String? _formError;

  int get _countedQty {
    final boxes = int.tryParse(_boxesController.text.trim()) ?? 0;
    final pieces = int.tryParse(_piecesController.text.trim()) ?? 0;
    return boxes * widget.product.piecesPerBox + pieces;
  }

  int get _delta => _countedQty - widget.product.sellableStock;

  int get _booked => widget.product.reservedStock + widget.product.heldPieces;

  bool get _belowBooked => _countedQty < _booked;

  bool get _canSubmit => !_isSubmitting && !_belowBooked;

  @override
  void initState() {
    super.initState();
    final qty = widget.product.sellableStock;
    final perBox = widget.product.piecesPerBox;
    _boxesController = TextEditingController(
      text: perBox > 1 ? '${qty ~/ perBox}' : '0',
    );
    _piecesController = TextEditingController(
      text: perBox > 1 ? '${qty % perBox}' : '$qty',
    );
  }

  @override
  void dispose() {
    _boxesController.dispose();
    _piecesController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() {
      _isSubmitting = true;
      _formError = null;
    });
    try {
      final updated = await ref
          .read(stockLocationsRepositoryProvider)
          .setExternalWarehouseProductQty(
            productId: widget.product.id,
            quantityPieces: _countedQty,
            reason: _reasonController.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop(_EditQtyResult.updated(updated));
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _formError = failure.message;
      });
    }
  }

  List<String> get _transferLines {
    if (_belowBooked) {
      return [
        'Qty baru tidak boleh di bawah qty yang dibooking/ditahan '
            '($_booked pcs) di gudang luar ini.',
      ];
    }
    if (_delta == 0) return const ['Qty tidak berubah.'];
    return [
      'Koreksi ${_delta > 0 ? 'naik' : 'turun'} ${_delta.abs()} pcs '
          'berlaku langsung di gudang ini saja.',
      'Store tidak berubah; Admin Utama menerima notifikasi.',
    ];
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final booked = _booked;
    return AlertDialog(
      title: const Text('Edit Qty Gudang Luar'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${product.itemCode} — ${product.name}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                'Qty di gudang luar ini saat ini: '
                '${product.sellableStock} pcs'
                '${booked > 0 ? ', dibooking/ditahan $booked pcs (qty tidak boleh di bawah itu)' : ''}. '
                'Koreksi qty naik/turun berlaku langsung di gudang ini '
                'saja, tidak menarik/mengembalikan Store, dan Admin '
                'Utama ternotifikasi.',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppTheme.mutedText),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _boxesController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Dus',
                        suffixText: 'dus',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _piecesController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Pcs (sisa)',
                        suffixText: 'pcs',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Total qty baru: $_countedQty pcs '
                '(${product.formatQty(_countedQty)}).',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              _StoreTransferInfo(lines: _transferLines, isError: _belowBooked),
              const SizedBox(height: 16),
              TextField(
                controller: _reasonController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Alasan (opsional)',
                  hintText: 'Mis. hitung fisik gudang luar...',
                ),
              ),
              if (_formError != null) ...[
                const SizedBox(height: 12),
                Text(
                  _formError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          child: Text(_isSubmitting ? 'Menyimpan...' : 'Simpan Koreksi Qty'),
        ),
      ],
    );
  }
}
