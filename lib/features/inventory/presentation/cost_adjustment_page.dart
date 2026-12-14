import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../data/inventory_repository.dart';
import '../domain/inventory_product.dart';

class CostAdjustmentPage extends ConsumerStatefulWidget {
  const CostAdjustmentPage({required this.productId, super.key});

  final int productId;

  @override
  ConsumerState<CostAdjustmentPage> createState() => _CostAdjustmentPageState();
}

class _CostAdjustmentPageState extends ConsumerState<CostAdjustmentPage> {
  final _formKey = GlobalKey<FormState>();
  final _costController = TextEditingController();
  final _reasonController = TextEditingController();

  bool _isLoading = true;
  ApiFailure? _loadError;
  InventoryProduct? _product;
  bool _isSubmitting = false;
  String? _errorMessage;
  Map<String, List<String>> _fieldErrors = const <String, List<String>>{};

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadProduct);
  }

  @override
  void dispose() {
    _costController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _loadProduct() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final product = await ref
          .read(inventoryRepositoryProvider)
          .fetchInventoryProductDetail(widget.productId);
      if (!mounted) return;
      _applyProduct(product);
      setState(() => _isLoading = false);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = failure;
      });
    }
  }

  void _applyProduct(InventoryProduct product) {
    _product = product;
    if (product.latestCostPiece != null) {
      _costController.text = DecimalPrice.formatForInput(
        product.latestCostPiece!,
      );
    }
    _errorMessage = null;
    _fieldErrors = const <String, List<String>>{};
  }

  Future<void> _submit({
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  }) async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final normalizedCost = DecimalPrice.normalizeInput(_costController.text);
    final currentVersion = _product?.version;
    if (normalizedCost == null || currentVersion == null) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _fieldErrors = const <String, List<String>>{};
    });

    try {
      await ref
          .read(inventoryRepositoryProvider)
          .updateProductCost(
            productId: widget.productId,
            version: currentVersion,
            latestCostPiece: normalizedCost,
            reason: _reasonController.text,
            acknowledgeZeroCost: acknowledgeZeroCost,
            acknowledgeBelowCost: acknowledgeBelowCost,
          );
      if (!mounted) return;
      context.pop(true);
    } on ZeroCostConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final ok = await _showConfirmDialog(
        title: 'Konfirmasi Modal Nol',
        message: failure.message,
      );
      if (ok == true && mounted) {
        await _submit(
          acknowledgeZeroCost: true,
          acknowledgeBelowCost: acknowledgeBelowCost,
        );
      }
    } on BelowCostConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final ok = await _showBelowCostDialog(failure);
      if (ok == true && mounted) {
        await _submit(
          acknowledgeZeroCost: acknowledgeZeroCost,
          acknowledgeBelowCost: true,
        );
      }
    } on VersionConflictFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      await _showVersionConflictDialog(failure);
    } on ValidationFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _errorMessage = failure.message;
        _fieldErrors = failure.fieldErrors;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() => _errorMessage = failure.message);
    } finally {
      if (mounted && _isSubmitting) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<bool?> _showConfirmDialog({
    required String title,
    required String message,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Kembali Periksa'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Tetap Lanjut'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _showBelowCostDialog(BelowCostConfirmationFailure failure) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Peringatan Harga Jual di Bawah Modal'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(failure.message),
                const SizedBox(height: 12),
                ...failure.warnings.map(
                  (w) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (w.pieceBelowCost)
                        Text(
                          'Harga Pcs (${DecimalPrice.formatIdr(w.sellingPricePiece)}) '
                          '< Modal Pcs (${DecimalPrice.formatIdr(w.latestCostPiece)})',
                        ),
                      if (w.boxBelowCost)
                        Text(
                          'Harga Dus (${DecimalPrice.formatIdr(w.sellingPriceBox)}) '
                          '< Modal Dus (${DecimalPrice.formatIdr(w.expectedBoxCost)})',
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Kembali Periksa'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Tetap Lanjut'),
          ),
        ],
      ),
    );
  }

  Future<void> _showVersionConflictDialog(
    VersionConflictFailure failure,
  ) async {
    final reload = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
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
    if (reload != true || !mounted) return;
    if (failure.currentProductJson != null) {
      setState(() {
        _applyProduct(InventoryProduct.fromJson(failure.currentProductJson));
      });
    } else {
      await _loadProduct();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Ubah Modal Terbaru')),
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 620,
          child: _isLoading
              ? const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              : _loadError != null
              ? Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_loadError!.message),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _loadProduct,
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              : Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '${_product!.itemCode} — ${_product!.name}',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Modal Terbaru Saat Ini: '
                            '${_product!.formattedLatestCost}',
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colorScheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'Modal baru berlaku pada penjualan yang '
                              'difinalisasi setelah perubahan. Transaksi '
                              'yang sudah selesai tidak dihitung ulang. '
                              'Perubahan ini tidak mengubah stok atau '
                              'harga jual.',
                              style: TextStyle(
                                color: colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (_errorMessage != null) ...[
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: colorScheme.errorContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                _errorMessage!,
                                style: TextStyle(
                                  color: colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                          TextFormField(
                            controller: _costController,
                            enabled: !_isSubmitting,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Modal Terbaru per Pcs',
                              prefixText: 'Rp ',
                              border: const OutlineInputBorder(),
                              errorText: _fieldErrors['latest_cost_piece']
                                  ?.firstOrNull,
                            ),
                            validator: (value) {
                              if (DecimalPrice.normalizeInput(value ?? '') ==
                                  null) {
                                return 'Nominal modal tidak valid.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _reasonController,
                            enabled: !_isSubmitting,
                            maxLines: 2,
                            decoration: InputDecoration(
                              labelText: 'Alasan Perubahan Modal',
                              hintText: 'Contoh: Kenaikan harga supplier Q4',
                              border: const OutlineInputBorder(),
                              errorText: _fieldErrors['reason']?.firstOrNull,
                            ),
                            validator: (value) {
                              final trimmed = value?.trim() ?? '';
                              if (trimmed.length < 3) {
                                return 'Alasan wajib diisi minimal 3 karakter.';
                              }
                              if (trimmed.length > 500) {
                                return 'Alasan maksimal 500 karakter.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: _isSubmitting ? null : _submit,
                            child: _isSubmitting
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text('Simpan Modal Terbaru'),
                          ),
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
