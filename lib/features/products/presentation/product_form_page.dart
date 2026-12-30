import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/drafts/widgets/form_draft_banner.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/utils/idr_input_formatter.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/products_repository.dart';
import '../domain/product.dart';

class ProductFormPage extends ConsumerStatefulWidget {
  const ProductFormPage({this.productId, super.key});

  final int? productId;

  bool get isEditing => productId != null;

  @override
  ConsumerState<ProductFormPage> createState() => _ProductFormPageState();
}

class _ProductFormPageState extends ConsumerState<ProductFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _itemCodeController = TextEditingController();
  final _nameController = TextEditingController();
  final _piecesPerBoxController = TextEditingController();
  final _pricePieceController = TextEditingController();
  final _priceBoxController = TextEditingController();

  bool _isActive = true;
  int? _version;
  bool _isLoadingInitial = false;
  ApiFailure? _loadError;
  bool _isSubmitting = false;
  String? _loadedSnapshot;
  String? _errorMessage;
  Map<String, List<String>> _fieldErrors = const <String, List<String>>{};

  @override
  void initState() {
    super.initState();
    if (widget.isEditing) {
      _loadProductForEdit();
    }
  }

  @override
  void dispose() {
    _itemCodeController.dispose();
    _nameController.dispose();
    _piecesPerBoxController.dispose();
    _pricePieceController.dispose();
    _priceBoxController.dispose();
    super.dispose();
  }

  Future<void> _loadProductForEdit() async {
    setState(() {
      _isLoadingInitial = true;
      _loadError = null;
    });

    try {
      final product = await ref
          .read(productsRepositoryProvider)
          .fetchProductDetail(widget.productId!);
      if (!mounted) return;
      _applyProductToForm(product);
      setState(() => _isLoadingInitial = false);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isLoadingInitial = false;
        _loadError = failure;
      });
    }
  }

  void _applyProductToForm(Product product) {
    _itemCodeController.text = product.itemCode;
    _nameController.text = product.name;
    _piecesPerBoxController.text = product.piecesPerBox.toString();
    _pricePieceController.text = DecimalPrice.formatForInput(
      product.sellingPricePiece,
    );
    _priceBoxController.text = DecimalPrice.formatForInput(
      product.sellingPriceBox,
    );
    _isActive = product.isActive;
    _version = product.version;
    _loadedSnapshot = _formSnapshot();
    _errorMessage = null;
    _fieldErrors = const <String, List<String>>{};
  }

  String _formSnapshot() => <String>[
    _itemCodeController.text,
    _nameController.text,
    _piecesPerBoxController.text,
    _pricePieceController.text,
    _priceBoxController.text,
    '$_isActive',
  ].join('|');

  /// Pull-to-refresh / ikon refresh app bar: muat ulang hanya bila
  /// isian belum diubah dari data server terakhir.
  Future<void> _refreshPage() async {
    if (_isSubmitting || _isLoadingInitial) return;
    if (widget.isEditing && _formSnapshot() == _loadedSnapshot) {
      await _loadProductForEdit();
    } else {
      await ref.read(authControllerProvider.notifier).checkActiveSession();
    }
  }

  Future<void> _submit({
    bool acknowledgeSimilarName = false,
    bool acknowledgeBelowCost = false,
  }) async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final piecesPerBox = int.tryParse(_piecesPerBoxController.text.trim());
    final pricePiece = DecimalPrice.normalizeInput(_pricePieceController.text);
    final priceBox = DecimalPrice.normalizeInput(_priceBoxController.text);

    if (piecesPerBox == null || pricePiece == null || priceBox == null) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _fieldErrors = const <String, List<String>>{};
    });

    try {
      final repo = ref.read(productsRepositoryProvider);
      if (widget.isEditing) {
        final currentVersion = _version;
        if (currentVersion == null) {
          setState(() {
            _errorMessage =
                'Versi data barang tidak tersedia. Muat ulang halaman.';
          });
          return;
        }
        await repo.updateProduct(
          id: widget.productId!,
          itemCode: _itemCodeController.text,
          name: _nameController.text,
          piecesPerBox: piecesPerBox,
          sellingPricePiece: pricePiece,
          sellingPriceBox: priceBox,
          isActive: _isActive,
          version: currentVersion,
          acknowledgeSimilarName: acknowledgeSimilarName,
          acknowledgeBelowCost: acknowledgeBelowCost,
        );
      } else {
        await repo.createProduct(
          itemCode: _itemCodeController.text,
          name: _nameController.text,
          piecesPerBox: piecesPerBox,
          sellingPricePiece: pricePiece,
          sellingPriceBox: priceBox,
          isActive: _isActive,
          acknowledgeSimilarName: acknowledgeSimilarName,
        );
      }

      if (!mounted) return;
      context.pop(true);
    } on SimilarNameConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final proceed = await _showSimilarNameDialog(failure);
      if (proceed == true && mounted) {
        await _submit(
          acknowledgeSimilarName: true,
          acknowledgeBelowCost: acknowledgeBelowCost,
        );
      }
      return;
    } on BelowCostConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final proceed = await _showBelowCostDialog(failure);
      if (proceed == true && mounted) {
        await _submit(
          acknowledgeSimilarName: acknowledgeSimilarName,
          acknowledgeBelowCost: true,
        );
      }
      return;
    } on VersionConflictFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      await _showVersionConflictDialog(failure);
      return;
    } on ValidationFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _errorMessage = failure.message;
        _fieldErrors = failure.fieldErrors;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _errorMessage = failure.message;
      });
    } finally {
      if (mounted && _isSubmitting) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<bool?> _showSimilarNameDialog(SimilarNameConfirmationFailure failure) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Nama Barang Mirip Ditemukan'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(failure.message),
                const SizedBox(height: 12),
                ...failure.candidates.map(
                  (candidate) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(candidate.name),
                    subtitle: Text('Kode: ${candidate.itemCode}'),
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
            child: const Text('Tetap Simpan'),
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
        title: const Text('Peringatan Harga di Bawah Modal'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(failure.message),
                const SizedBox(height: 12),
                ...failure.warnings.map(
                  (w) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${w.itemCode} — ${w.name}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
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
        title: const Text('Data Sudah Diubah Pengguna Lain'),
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
        _applyProductToForm(Product.fromJson(failure.currentProductJson));
      });
    } else {
      await _loadProductForEdit();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isEditing ? 'Ubah Barang' : 'Tambah Barang'),
      ),
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 640,
          onRefresh: _refreshPage,
          child: _isLoadingInitial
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
                        Text(
                          _loadError!.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colorScheme.error,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(_loadError!.message),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _loadProductForEdit,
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
                            controller: _itemCodeController,
                            enabled: !_isSubmitting,
                            textCapitalization: TextCapitalization.characters,
                            decoration: InputDecoration(
                              labelText: 'Kode Item',
                              hintText: 'Contoh: KT-001',
                              border: const OutlineInputBorder(),
                              errorText: _fieldErrors['item_code']?.firstOrNull,
                            ),
                            validator: (value) {
                              final trimmed = value?.trim() ?? '';
                              if (trimmed.isEmpty) {
                                return 'Kode item wajib diisi.';
                              }
                              if (trimmed.length > 64) {
                                return 'Kode item maksimal 64 karakter.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _nameController,
                            enabled: !_isSubmitting,
                            decoration: InputDecoration(
                              labelText: 'Nama Barang',
                              border: const OutlineInputBorder(),
                              errorText: _fieldErrors['name']?.firstOrNull,
                            ),
                            validator: (value) {
                              final trimmed = value?.trim() ?? '';
                              if (trimmed.isEmpty) {
                                return 'Nama barang wajib diisi.';
                              }
                              if (trimmed.length > 255) {
                                return 'Nama barang maksimal 255 karakter.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _piecesPerBoxController,
                            enabled: !_isSubmitting,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Isi Pcs per Dus',
                              hintText: 'Contoh: 12',
                              border: const OutlineInputBorder(),
                              errorText:
                                  _fieldErrors['pieces_per_box']?.firstOrNull,
                            ),
                            validator: (value) {
                              final parsed = int.tryParse(value?.trim() ?? '');
                              if (parsed == null || parsed < 1) {
                                return 'Isi per dus harus bilangan bulat minimal 1.';
                              }
                              if (parsed > 1000000) {
                                return 'Isi per dus maksimal 1.000.000.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _pricePieceController,
                            inputFormatters: const [IdrInputFormatter()],
                            enabled: !_isSubmitting,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Harga Jual per Pcs',
                              prefixText: 'Rp ',
                              suffixIcon: const FieldHelpIcon(
                                message:
                                    'Contoh: 45000 atau 45.000,50 (maksimal 2 desimal).',
                              ),
                              border: const OutlineInputBorder(),
                              errorText: _fieldErrors['selling_price_piece']
                                  ?.firstOrNull,
                            ),
                            validator: (value) {
                              if (DecimalPrice.normalizeInput(value ?? '') ==
                                  null) {
                                return 'Nominal harga pcs tidak valid.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _priceBoxController,
                            inputFormatters: const [IdrInputFormatter()],
                            enabled: !_isSubmitting,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Harga Jual per Dus (Total 1 Dus)',
                              prefixText: 'Rp ',
                              suffixIcon: const FieldHelpIcon(
                                message:
                                    'Harga jual total untuk satu dus utuh; diatur terpisah dari harga per pcs.',
                              ),
                              border: const OutlineInputBorder(),
                              errorText: _fieldErrors['selling_price_box']
                                  ?.firstOrNull,
                            ),
                            validator: (value) {
                              if (DecimalPrice.normalizeInput(value ?? '') ==
                                  null) {
                                return 'Nominal harga dus tidak valid.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Barang Aktif'),
                            value: _isActive,
                            onChanged: _isSubmitting
                                ? null
                                : (value) => setState(() => _isActive = value),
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
                                : Text(
                                    widget.isEditing
                                        ? 'Simpan Perubahan'
                                        : 'Simpan Barang',
                                  ),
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
