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

/// Admin Utama: transfer item dari Store ke gudang luar.
///
/// Pilih barang, gudang luar tujuan, qty, dan alasan. Qty divalidasi
/// tidak melebihi stok tersedia di Store (fisik dikurangi reservasi)
/// bila payload produk memuat rincian per lokasi; backend menegakkan
/// batas yang sama.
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
  List<StockLocation> _destinations = const <StockLocation>[];
  int? _productId;
  int? _destinationId;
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

  StockLocation? get _selectedDestination {
    for (final location in _destinations) {
      if (location.id == _destinationId) return location;
    }
    return null;
  }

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
      final destinations = locations
          .where((location) => location.isExternal && location.isActive)
          .toList();
      setState(() {
        _destinations = destinations;
        _products = products.items;
        _destinationId =
            destinations.any((location) => location.id == _destinationId)
            ? _destinationId
            : (destinations.isEmpty ? null : destinations.first.id);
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
    final destination = _selectedDestination;
    if (product == null || destination == null) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final quantity = int.tryParse(_qtyController.text.trim());
    final quantityError = validateTransferQuantity(
      quantityPieces: quantity,
      availablePieces: storeAvailablePieces(product),
    );
    if (quantityError != null) {
      setState(() => _formError = quantityError);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Transfer stok ke gudang luar?'),
        content: Text(
          '${product.itemCode} — ${product.name}\n'
          'Dari: Stock Gudang Store\n'
          'Ke: ${destination.receiptLabel}\n'
          'Qty: $quantity pcs\n'
          'Alasan: ${_reasonController.text.trim()}\n\n'
          'Stok Store berkurang dan stok gudang luar tujuan bertambah '
          'sebesar qty ini, tercatat di riwayat pergerakan stok.',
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
          .transferStockToExternalWarehouse(
            productId: product.id,
            destinationStockLocationId: destination.id,
            quantityPieces: quantity!,
            reason: _reasonController.text,
          );
      if (!mounted) return;
      AppSnackBar.showSuccess(result.message);
      _qtyController.clear();
      _reasonController.clear();
      await _load();
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() => _formError = failure.message);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final product = _selectedProduct;
    final available = product == null ? null : storeAvailablePieces(product);
    final physical = product == null ? null : storePhysicalPieces(product);
    final canSubmit =
        !_isSubmitting &&
        product != null &&
        _selectedDestination != null &&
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
                    'Pindahkan item dari Store ke gudang luar. Qty tidak '
                    'boleh melebihi stok tersedia di Store.',
                onBack: () => context.go(AppRoutes.adminStockLocations),
                backTooltip: 'Kembali ke Gudang Luar',
                actions: [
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
              else if (_destinations.isEmpty)
                const AppEmptyState(
                  icon: Icons.warehouse_outlined,
                  title: 'Belum ada gudang luar aktif',
                  message:
                      'Tambah atau aktifkan gudang luar dulu di menu '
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
                              physical: physical,
                              available: available,
                            ),
                          ],
                          const SizedBox(height: 16),
                          AppFilterDropdown<int>(
                            label: 'Gudang Luar Tujuan',
                            value: _destinationId ?? _destinations.first.id,
                            options: [
                              for (final location in _destinations)
                                AppFilterOption<int>(
                                  value: location.id,
                                  label: location.receiptLabel,
                                ),
                            ],
                            onChanged: (value) => setState(() {
                              _destinationId = value;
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
                                ),
                              );
                              final reasonField = TextFormField(
                                key: const ValueKey('transfer-reason'),
                                controller: _reasonController,
                                maxLines: 2,
                                decoration: const InputDecoration(
                                  labelText: 'Alasan Transfer',
                                  hintText:
                                      'Contoh: stok display gudang luar menipis',
                                  border: OutlineInputBorder(),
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
                                  ? 'Stok tersedia Store kosong'
                                  : 'Transfer ke Gudang Luar',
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

class _StockSummary extends StatelessWidget {
  const _StockSummary({
    required this.product,
    required this.physical,
    required this.available,
  });

  final Product product;
  final int? physical;
  final int? available;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = <String>[
      if (product.stockLocations.isNotEmpty)
        for (final location in product.stockLocations) location.breakdownLabel,
      if (product.stockLocations.isEmpty && available != null)
        'Stok tersedia (total semua lokasi): $available pcs. '
            'Rincian per lokasi belum dikirim server; batas qty '
            'ditegakkan backend terhadap stok Store.',
      if (product.stockLocations.isEmpty && available == null)
        'Stok tersedia Store belum dikirim server; qty tetap '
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
              'Reservasi di Store: ${physical! - available!} pcs '
              '(fisik dikurangi tersedia).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppTheme.mutedText,
              ),
            ),
        ],
      ),
    );
  }
}
