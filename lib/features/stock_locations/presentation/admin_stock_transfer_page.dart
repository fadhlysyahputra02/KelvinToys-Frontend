import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/indonesian_date.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../products/data/products_repository.dart';
import '../../products/domain/product.dart';
import '../data/stock_locations_repository.dart';
import '../domain/stock_location.dart';
import '../domain/stock_transfer.dart';

/// Admin Utama: transfer item dua arah antara Store dan gudang.
///
/// Arah dipilih eksplisit di form: Store ke gudang, atau menarik/
/// menurunkan dari gudang kembali ke Store. Pilih barang, gudang
/// yang terlibat, qty, dan alasan. Qty divalidasi tidak melebihi
/// stok tersedia di lokasi asal (fisik dikurangi reservasi) bila
/// payload produk memuat rincian per lokasi; backend menegakkan
/// batas yang sama dan errornya ditampilkan apa adanya di form.
/// Label lokasi gudang tampil `Gudang [nama]` tanpa kata "Luar".
class AdminStockTransferPage extends ConsumerStatefulWidget {
  const AdminStockTransferPage({super.key});

  @override
  ConsumerState<AdminStockTransferPage> createState() =>
      _AdminStockTransferPageState();
}

class _AdminStockTransferPageState
    extends ConsumerState<AdminStockTransferPage> {
  final _formKey = GlobalKey<FormState>();
  final _qtyController = TextEditingController();
  final _reasonController = TextEditingController();

  bool _isLoading = true;
  bool _isSubmitting = false;
  ApiFailure? _error;
  List<Product> _products = const <Product>[];
  List<StockLocation> _warehouses = const <StockLocation>[];
  StockTransferDirection _direction = StockTransferDirection.storeToWarehouse;
  int? _productId;
  int? _warehouseId;
  String? _formError;
  List<StockTransferRecord> _recentTransfers = const <StockTransferRecord>[];

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _qtyController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Product? get _selectedProduct {
    for (final product in _products) {
      if (product.id == _productId) return product;
    }
    return null;
  }

  StockLocation? get _selectedWarehouse {
    for (final location in _warehouses) {
      if (location.id == _warehouseId) return location;
    }
    return null;
  }

  /// Label lokasi asal sesuai arah terpilih.
  String get _sourceLabel => _direction.isStoreToWarehouse
      ? 'Store'
      : (_selectedWarehouse?.transferLabel ?? 'Gudang');

  /// Label lokasi tujuan sesuai arah terpilih.
  String get _destinationLabel => _direction.isStoreToWarehouse
      ? (_selectedWarehouse?.transferLabel ?? 'Gudang')
      : 'Store';

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final locations = await ref
          .read(stockLocationsRepositoryProvider)
          .fetchStockLocations();
      final products = await ref
          .read(productsRepositoryProvider)
          .fetchProducts(page: 1, perPage: 100, isActive: true);
      // Riwayat transfer bersifat pelengkap; gagal memuatnya tidak
      // menghalangi form transfer.
      var recentTransfers = _recentTransfers;
      try {
        recentTransfers = await ref
            .read(stockLocationsRepositoryProvider)
            .fetchStockTransfers(perPage: 10);
      } on ApiFailure {
        // Abaikan: daftar transfer terakhir disembunyikan.
      }
      if (!mounted) return;
      final warehouses = locations
          .where((location) => location.isExternal && location.isActive)
          .toList();
      setState(() {
        _warehouses = warehouses;
        _products = products.items;
        _warehouseId = warehouses.any((location) => location.id == _warehouseId)
            ? _warehouseId
            : (warehouses.isEmpty ? null : warehouses.first.id);
        _productId = _products.any((product) => product.id == _productId)
            ? _productId
            : (_products.isEmpty ? null : _products.first.id);
        _recentTransfers = recentTransfers;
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

  Future<void> _submit() async {
    final product = _selectedProduct;
    final warehouse = _selectedWarehouse;
    if (product == null || warehouse == null) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final quantity = int.tryParse(_qtyController.text.trim());
    final quantityError = validateTransferQuantity(
      quantityPieces: quantity,
      availablePieces: transferSourceAvailablePieces(
        product,
        direction: _direction,
        warehouseStockLocationId: warehouse.id,
      ),
      sourceLabel: _sourceLabel,
    );
    if (quantityError != null) {
      setState(() => _formError = quantityError);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          _direction.isStoreToWarehouse
              ? 'Transfer stok ke ${warehouse.transferLabel}?'
              : 'Tarik stok dari ${warehouse.transferLabel} ke Store?',
        ),
        content: Text(
          '${product.itemCode} — ${product.name}\n'
          'Dari: $_sourceLabel\n'
          'Ke: $_destinationLabel\n'
          'Qty: $quantity pcs\n'
          'Alasan: ${_reasonController.text.trim()}\n\n'
          'Stok $_sourceLabel berkurang dan stok $_destinationLabel '
          'bertambah sebesar qty ini, tercatat di riwayat pergerakan '
          'stok.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Ya, transfer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isSubmitting = true;
      _formError = null;
    });
    try {
      final result = await ref
          .read(stockLocationsRepositoryProvider)
          .transferStock(
            productId: product.id,
            warehouseStockLocationId: warehouse.id,
            quantityPieces: quantity!,
            reason: _reasonController.text,
            direction: _direction,
          );
      if (!mounted) return;
      AppSnackBar.showSuccess(result.message);
      _qtyController.clear();
      _reasonController.clear();
      await _load();
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      // Error backend ditampilkan jelas di form, termasuk rincian
      // per field bila backend mengirimnya (mis. qty melebihi stok
      // tersedia lokasi asal menurut data server terbaru).
      final fieldMessages = failure is ValidationFailure
          ? failure.fieldErrors.values.expand((messages) => messages).toList()
          : const <String>[];
      setState(
        () => _formError = fieldMessages.isEmpty
            ? failure.message
            : <String>[failure.message, ...fieldMessages].join('\n'),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final product = _selectedProduct;
    final warehouse = _selectedWarehouse;
    final available = product == null
        ? null
        : transferSourceAvailablePieces(
            product,
            direction: _direction,
            warehouseStockLocationId: warehouse?.id,
          );
    final physical = product == null
        ? null
        : transferSourcePhysicalPieces(
            product,
            direction: _direction,
            warehouseStockLocationId: warehouse?.id,
          );
    final canSubmit =
        !_isSubmitting &&
        product != null &&
        warehouse != null &&
        available != 0;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: _load,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Transfer Stok',
                subtitle:
                    'Pindahkan item antara Store dan gudang, dua arah. '
                    'Qty tidak boleh melebihi stok tersedia di lokasi '
                    'asal.',
                onBack: () => context.go(AppRoutes.adminStockLocations),
                backTooltip: 'Kembali ke Gudang Luar',
                actions: [
                  FilledButton.icon(
                    onPressed: () =>
                        context.push(AppRoutes.adminTransferRequests),
                    icon: const Icon(Icons.fact_check_outlined, size: 18),
                    label: const Text('Persetujuan Perpindahan'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => context.push(AppRoutes.adminMovements),
                    icon: const Icon(Icons.history_outlined, size: 18),
                    label: const Text('Riwayat Pergerakan'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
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
                      children: [
                        Text(
                          _error!.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.error,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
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
              else if (_warehouses.isEmpty)
                const AppEmptyState(
                  icon: Icons.warehouse_outlined,
                  title: 'Belum ada gudang aktif',
                  message:
                      'Tambah atau aktifkan gudang dulu di menu '
                      'Gudang Luar sebelum transfer stok.',
                )
              else if (_products.isEmpty)
                const AppEmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: 'Belum ada barang aktif',
                  message: 'Tambah barang dulu di menu Barang & Stok.',
                )
              else
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppSearchableDropdown<int>(
                            label: 'Barang',
                            value: _productId,
                            searchHint: 'Cari kode atau nama barang',
                            emptyMessage:
                                'Barang tidak ditemukan. Coba kata kunci lain.',
                            options: [
                              for (final item in _products)
                                AppFilterOption<int>(
                                  value: item.id,
                                  label: '${item.itemCode} — ${item.name}',
                                ),
                            ],
                            onChanged: (value) => setState(() {
                              _productId = value;
                              _formError = null;
                            }),
                          ),
                          if (product != null) ...[
                            const SizedBox(height: 12),
                            _StockSummary(
                              product: product,
                              sourceLabel: _sourceLabel,
                              physical: physical,
                              available: available,
                            ),
                          ],
                          const SizedBox(height: 16),
                          Text(
                            'Arah Transfer',
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SegmentedButton<StockTransferDirection>(
                            key: const ValueKey('transfer-direction'),
                            showSelectedIcon: false,
                            segments: const [
                              ButtonSegment<StockTransferDirection>(
                                value: StockTransferDirection.storeToWarehouse,
                                icon: Icon(
                                  Icons.arrow_forward_outlined,
                                  size: 18,
                                ),
                                label: Text('Store ke Gudang'),
                              ),
                              ButtonSegment<StockTransferDirection>(
                                value: StockTransferDirection.warehouseToStore,
                                icon: Icon(Icons.arrow_back_outlined, size: 18),
                                label: Text('Gudang ke Store'),
                              ),
                            ],
                            selected: <StockTransferDirection>{_direction},
                            onSelectionChanged: (selection) => setState(() {
                              _direction = selection.first;
                              _formError = null;
                            }),
                          ),
                          const SizedBox(height: 16),
                          _RouteSummary(
                            sourceLabel: _sourceLabel,
                            destinationLabel: _destinationLabel,
                            sourceAvailable: available,
                          ),
                          const SizedBox(height: 16),
                          AppFilterDropdown<int>(
                            label: _direction.isStoreToWarehouse
                                ? 'Gudang Tujuan'
                                : 'Gudang Asal',
                            value: _warehouseId ?? _warehouses.first.id,
                            options: [
                              for (final location in _warehouses)
                                AppFilterOption<int>(
                                  value: location.id,
                                  label: location.transferLabel,
                                ),
                            ],
                            onChanged: (value) => setState(() {
                              _warehouseId = value;
                              _formError = null;
                            }),
                          ),
                          const SizedBox(height: 16),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final qtyField = TextFormField(
                                key: const ValueKey('transfer-qty'),
                                controller: _qtyController,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                decoration: InputDecoration(
                                  labelText: 'Qty Transfer (pcs)',
                                  hintText: available == null
                                      ? 'Contoh: 10'
                                      : 'Maksimal $available pcs',
                                  border: const OutlineInputBorder(),
                                ),
                                validator: (value) => validateTransferQuantity(
                                  quantityPieces: int.tryParse(
                                    (value ?? '').trim(),
                                  ),
                                  availablePieces: available,
                                  sourceLabel: _sourceLabel,
                                ),
                              );
                              final reasonField = TextFormField(
                                key: const ValueKey('transfer-reason'),
                                controller: _reasonController,
                                maxLines: 2,
                                decoration: InputDecoration(
                                  labelText: 'Alasan Transfer',
                                  hintText: _direction.isStoreToWarehouse
                                      ? 'Contoh: stok gudang menipis'
                                      : 'Contoh: stok Store menipis, '
                                            'tarik dari gudang',
                                  border: const OutlineInputBorder(),
                                ),
                                validator: (value) =>
                                    value == null || value.trim().isEmpty
                                    ? 'Alasan transfer wajib diisi.'
                                    : null,
                              );
                              if (constraints.maxWidth < 720) {
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    qtyField,
                                    const SizedBox(height: 16),
                                    reasonField,
                                  ],
                                );
                              }
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: qtyField),
                                  const SizedBox(width: 16),
                                  Expanded(flex: 2, child: reasonField),
                                ],
                              );
                            },
                          ),
                          if (_formError != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              _formError!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.error,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            key: const ValueKey('transfer-submit'),
                            onPressed: canSubmit ? _submit : null,
                            icon: const Icon(Icons.swap_horiz_outlined),
                            label: Text(
                              _isSubmitting
                                  ? 'Mentransfer...'
                                  : available == 0
                                  ? 'Stok tersedia di $_sourceLabel kosong'
                                  : _direction.isStoreToWarehouse
                                  ? 'Transfer Store ke $_destinationLabel'
                                  : 'Tarik dari $_sourceLabel ke Store',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (!_isLoading && _recentTransfers.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  'Transfer Terakhir',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                for (final transfer in _recentTransfers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: ListTile(
                        leading: const Icon(Icons.swap_horiz_outlined),
                        title: Text(
                          '${transfer.productLabel} • '
                          '${transfer.quantityPieces} pcs',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          [
                            transfer.routeLabel,
                            if (transfer.reason != null) transfer.reason!,
                            if (transfer.actorName != null)
                              'oleh ${transfer.actorName}',
                            if (transfer.createdAt != null)
                              formatIndonesianDateTime(transfer.createdAt!),
                          ].join(' • '),
                        ),
                      ),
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

/// Ringkasan rute asal -> tujuan yang simetris: dua kotak sama lebar
/// (web) / sama penuh bertumpuk (mobile) dengan panah di tengah, plus
/// stok tersedia lokasi asal.
class _RouteSummary extends StatelessWidget {
  const _RouteSummary({
    required this.sourceLabel,
    required this.destinationLabel,
    required this.sourceAvailable,
  });

  final String sourceLabel;
  final String destinationLabel;
  final int? sourceAvailable;

  @override
  Widget build(BuildContext context) {
    final source = _RouteBox(
      caption: 'Lokasi Asal',
      label: sourceLabel,
      detail: sourceAvailable == null
          ? 'Stok tersedia belum dikirim server'
          : 'Stok tersedia: $sourceAvailable pcs',
    );
    final destination = _RouteBox(
      caption: 'Lokasi Tujuan',
      label: destinationLabel,
      detail: 'Stok bertambah sebesar qty transfer',
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 720) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              source,
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Icon(Icons.arrow_downward_outlined, size: 20),
              ),
              destination,
            ],
          );
        }
        // IntrinsicHeight: dua kotak sama tinggi tanpa stretch
        // terhadap tinggi tak terbatas kolom scroll.
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: source),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Center(
                  child: Icon(Icons.arrow_forward_outlined, size: 22),
                ),
              ),
              Expanded(child: destination),
            ],
          ),
        );
      },
    );
  }
}

class _RouteBox extends StatelessWidget {
  const _RouteBox({
    required this.caption,
    required this.label,
    required this.detail,
  });

  final String caption;
  final String label;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.orangeSoftTint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.orangeBorderTint),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            caption,
            style: theme.textTheme.labelMedium?.copyWith(
              color: AppTheme.mutedText,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppTheme.deepOrange,
            ),
          ),
          const SizedBox(height: 4),
          Text(detail, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}

class _StockSummary extends StatelessWidget {
  const _StockSummary({
    required this.product,
    required this.sourceLabel,
    required this.physical,
    required this.available,
  });

  final Product product;
  final String sourceLabel;
  final int? physical;
  final int? available;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = <String>[
      if (product.stockLocations.isNotEmpty)
        for (final location in product.stockLocations) _locationLine(location),
      if (product.stockLocations.isEmpty && available != null)
        'Stok tersedia (total semua lokasi): $available pcs. '
            'Rincian per lokasi belum dikirim server; batas qty '
            'ditegakkan backend terhadap stok $sourceLabel.',
      if (product.stockLocations.isEmpty && available == null)
        'Stok tersedia $sourceLabel belum dikirim server; qty tetap '
            'divalidasi backend saat transfer.',
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.orangeSoftTint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.orangeBorderTint),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Stok ${product.itemCode} per lokasi',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppTheme.deepOrange,
            ),
          ),
          const SizedBox(height: 6),
          for (final line in lines)
            Text(line, style: theme.textTheme.bodyMedium),
          if (physical != null && available != null && physical! > available!)
            Text(
              'Reservasi di $sourceLabel: ${physical! - available!} pcs '
              '(fisik dikurangi tersedia).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppTheme.mutedText,
              ),
            ),
        ],
      ),
    );
  }

  /// `Store: fisik 10 pcs • tersedia 7 pcs • reservasi 3 pcs` /
  /// `Gudang A: 4 pcs`, label gudang tanpa kata "Luar".
  String _locationLine(ProductStockLocation location) {
    final reserved = location.totalReservedPieces;
    if (reserved > 0 || location.availablePieces != location.physicalPieces) {
      return '${location.transferLabel}: fisik '
          '${location.physicalPieces} pcs • tersedia '
          '${location.availablePieces} pcs • reservasi $reserved pcs';
    }
    return '${location.transferLabel}: ${location.physicalPieces} pcs';
  }
}
