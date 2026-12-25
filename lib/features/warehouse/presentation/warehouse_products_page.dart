import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../data/warehouse_repository.dart';
import '../domain/warehouse_models.dart';

/// Daftar barang gudang: lihat qty dan sesuaikan qty saja.
/// Nama/kode/harga/modal/status tidak bisa diubah dari sini.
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
      final result = await ref
          .read(warehouseRepositoryProvider)
          .fetchProducts(search: _searchController.text, page: page);
      if (!mounted) return;
      setState(() {
        _items = result.items;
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
    final updated = await showDialog<WarehouseProduct>(
      context: context,
      builder: (context) => _AdjustQtyDialog(product: product),
    );
    if (updated == null || !mounted) return;
    setState(() {
      _items = _items
          .map((item) => item.id == updated.id ? updated : item)
          .toList();
    });
    AppSnackBar.showSuccess(
      'Qty ${updated.name} diperbarui dan tercatat untuk admin.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ResponsiveCenterContainer(
      maxWidth: 1440,
      onRefresh: () => _load(page: _page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Barang & Qty Gudang',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Hanya qty fisik yang bisa diubah, dengan alasan dan tercatat '
            'di riwayat stok untuk admin.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppTheme.mutedText,
            ),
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
                onEditQty: () => _editQty(product),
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
  const _WarehouseProductCard({required this.product, required this.onEditQty});

  final WarehouseProduct product;
  final VoidCallback onEditQty;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reservedTotal = product.reservedStock + product.tempReservedStock;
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
                    icon: Icons.check_circle_outline_rounded,
                    label: 'Layak jual',
                    value:
                        '${product.formatQty(product.sellableStock)} '
                        '(${product.sellableStock} pcs)',
                    highlight: true,
                  ),
                  _StockTile(
                    icon: Icons.bookmark_border_rounded,
                    label: 'Dibooking',
                    value: '$reservedTotal pcs',
                  ),
                  _StockTile(
                    icon: Icons.inventory_outlined,
                    label: 'Tersedia',
                    value: '${product.availableStock} pcs',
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

class _AdjustQtyDialog extends ConsumerStatefulWidget {
  const _AdjustQtyDialog({required this.product});

  final WarehouseProduct product;

  @override
  ConsumerState<_AdjustQtyDialog> createState() => _AdjustQtyDialogState();
}

class _AdjustQtyDialogState extends ConsumerState<_AdjustQtyDialog> {
  String _bucket = 'sellable';
  late final TextEditingController _boxesController;
  late final TextEditingController _piecesController;
  final TextEditingController _reasonController = TextEditingController();
  bool _isSubmitting = false;
  String? _formError;

  int get _currentQty => _bucket == 'unsellable'
      ? widget.product.unsellableStock
      : widget.product.sellableStock;

  int get _countedQty {
    final boxes = int.tryParse(_boxesController.text.trim()) ?? 0;
    final pieces = int.tryParse(_piecesController.text.trim()) ?? 0;
    return boxes * widget.product.piecesPerBox + pieces;
  }

  @override
  void initState() {
    super.initState();
    _boxesController = TextEditingController();
    _piecesController = TextEditingController();
    _prefillFromCurrent();
  }

  void _prefillFromCurrent() {
    final qty = _currentQty;
    final perBox = widget.product.piecesPerBox;
    _boxesController.text = perBox > 1 ? '${qty ~/ perBox}' : '0';
    _piecesController.text = perBox > 1 ? '${qty % perBox}' : '$qty';
  }

  @override
  void dispose() {
    _boxesController.dispose();
    _piecesController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reasonController.text.trim();
    if (reason.length < 3) {
      setState(() => _formError = 'Alasan penyesuaian wajib diisi.');
      return;
    }
    if (_boxesController.text.trim().isEmpty &&
        _piecesController.text.trim().isEmpty) {
      setState(() => _formError = 'Qty hasil hitung fisik wajib diisi.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _formError = null;
    });
    try {
      final updated = await ref
          .read(warehouseRepositoryProvider)
          .adjustQty(
            product: widget.product,
            stockBucket: _bucket,
            countedPhysicalQty: _countedQty,
            reason: reason,
          );
      if (!mounted) return;
      Navigator.of(context).pop(updated);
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
    final product = widget.product;
    final reservedTotal = product.reservedStock + product.tempReservedStock;

    return AlertDialog(
      title: const Text('Edit Qty Barang'),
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
                'Isi dus ${product.piecesPerBox} pcs. Qty di sistem saat ini: '
                'layak jual ${product.sellableStock} pcs, tidak layak jual '
                '${product.unsellableStock} pcs'
                '${reservedTotal > 0 ? ', dibooking $reservedTotal pcs (qty layak jual tidak boleh di bawah itu)' : ''}.',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppTheme.mutedText),
              ),
              const SizedBox(height: 16),
              AppFilterDropdown<String>(
                label: 'Jenis stok',
                value: _bucket,
                options: const [
                  AppFilterOption(value: 'sellable', label: 'Layak jual'),
                  AppFilterOption(
                    value: 'unsellable',
                    label: 'Tidak layak jual',
                  ),
                ],
                onChanged: (value) {
                  setState(() {
                    _bucket = value;
                    _prefillFromCurrent();
                  });
                },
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
                'Total hasil hitung fisik: $_countedQty pcs '
                '(${product.formatQty(_countedQty)}), '
                'selisih ${_countedQty - _currentQty >= 0 ? '+' : ''}'
                '${_countedQty - _currentQty} pcs dari sistem.',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _reasonController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Alasan penyesuaian',
                  hintText: 'Mis. hitung fisik gudang, selisih ditemukan...',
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
          onPressed: _isSubmitting ? null : _submit,
          child: Text(_isSubmitting ? 'Menyimpan...' : 'Simpan Qty'),
        ),
      ],
    );
  }
}
