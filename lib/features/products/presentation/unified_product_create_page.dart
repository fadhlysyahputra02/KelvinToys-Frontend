import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/drafts/form_draft_coordinator.dart';
import '../../../core/drafts/local_draft_record.dart';
import '../../../core/drafts/widgets/form_draft_banner.dart';
import '../../../core/navigation/navigation_guard.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/recovery/recovery_repository.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/utils/idr_input_formatter.dart';
import '../../../core/utils/idempotency_key.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../inventory/domain/stock_receipt.dart';
import '../data/products_repository.dart';

class UnifiedProductCreatePage extends ConsumerStatefulWidget {
  const UnifiedProductCreatePage({this.preferredDraftId, super.key});

  final String? preferredDraftId;

  @override
  ConsumerState<UnifiedProductCreatePage> createState() =>
      _UnifiedProductCreatePageState();
}

class _UnifiedProductCreatePageState
    extends ConsumerState<UnifiedProductCreatePage> {
  final _formKey = GlobalKey<FormState>();

  // Bagian A — Identitas
  final _itemCodeController = TextEditingController();
  final _nameController = TextEditingController();
  final _piecesPerBoxController = TextEditingController();
  bool _isActive = true;

  // Bagian B — Harga
  final _pricePieceController = TextEditingController();
  final _priceBoxController = TextEditingController();
  final _latestCostController = TextEditingController();

  // Bagian C — Stok awal opsional
  bool _includeInitialStock = false;
  final _initialQtyController = TextEditingController(text: '1');
  StockInputUnit _initialUnit = StockInputUnit.pcs;
  final _initialNotesController = TextEditingController();

  bool _isSubmitting = false;
  bool _hasUnsavedChanges = false;
  bool _bypassLeaveGuard = false;
  VoidCallback? _unregisterGuard;
  String? _errorMessage;
  bool _hasAmbiguousNetworkError = false;
  Map<String, List<String>> _fieldErrors = const <String, List<String>>{};

  // Acknowledgements reset whenever related fields change.
  bool _ackSimilarName = false;
  bool _ackZeroCost = false;
  bool _ackBelowCost = false;

  // Idempotency key preserved across retries/warnings for same business payload.
  String? _activeIdempotencyKey;
  String? _activePayloadSignature;
  late final FormDraftCoordinator _draftCoordinator;

  @override
  void initState() {
    super.initState();
    _draftCoordinator = FormDraftCoordinator.of(
      context,
      formType: DraftFormType.productUnifiedCreate,
      preferredDraftId: widget.preferredDraftId,
    )..attachPayloadBuilder(_buildDraftPayload);
    _unregisterGuard = ref
        .read(navigationGuardRegistryProvider)
        .register(_confirmLeave);
    Future.microtask(_checkRecoverableDraft);
  }

  ({
    Map<String, dynamic> fields,
    Map<String, dynamic>? versionSnapshot,
    String? summaryTitle,
  })
  _buildDraftPayload() {
    final name = _nameController.text.trim();
    final code = _itemCodeController.text.trim();
    return (
      fields: <String, dynamic>{
        'item_code': _itemCodeController.text,
        'name': _nameController.text,
        'pieces_per_box': _piecesPerBoxController.text,
        'is_active': _isActive,
        'selling_price_piece': _pricePieceController.text,
        'selling_price_box': _priceBoxController.text,
        'latest_cost_piece': _latestCostController.text,
        'include_initial_stock': _includeInitialStock,
        'initial_qty': _initialQtyController.text,
        'initial_unit': _initialUnit.apiValue,
        'initial_notes': _initialNotesController.text,
      },
      versionSnapshot: null,
      summaryTitle: code.isNotEmpty || name.isNotEmpty
          ? '${code.isEmpty ? '-' : code} — $name'
          : null,
    );
  }

  Future<void> _checkRecoverableDraft() async {
    final rec = await _draftCoordinator.checkForRecoverableDraft();
    if (!mounted || rec == null) return;
    final op = rec.pendingOperation;
    if (op != null &&
        op.idempotencyKey != null &&
        op.supportsSafeIdempotentReplay) {
      _activeIdempotencyKey = op.idempotencyKey;
      _activePayloadSignature = op.payloadFingerprint;
    }
  }

  void _applyRecoveredDraft(LocalDraftRecord record) {
    final f = record.fields;
    setState(() {
      _itemCodeController.text = (f['item_code'] as String?) ?? '';
      _nameController.text = (f['name'] as String?) ?? '';
      _piecesPerBoxController.text = (f['pieces_per_box'] as String?) ?? '';
      _isActive = f['is_active'] != false;
      _pricePieceController.text = formatMoneyDraftForInput(
        (f['selling_price_piece'] as String?) ?? '',
      );
      _priceBoxController.text = formatMoneyDraftForInput(
        (f['selling_price_box'] as String?) ?? '',
      );
      _latestCostController.text = formatMoneyDraftForInput(
        (f['latest_cost_piece'] as String?) ?? '',
      );
      _includeInitialStock = f['include_initial_stock'] == true;
      _initialQtyController.text = (f['initial_qty'] as String?) ?? '1';
      _initialUnit = f['initial_unit'] == 'box'
          ? StockInputUnit.box
          : StockInputUnit.pcs;
      _initialNotesController.text = (f['initial_notes'] as String?) ?? '';
      _ackSimilarName = false;
      _ackZeroCost = false;
      _ackBelowCost = false;
      _hasUnsavedChanges = true;
      _errorMessage = null;
    });
    final op = record.pendingOperation;
    if (op != null && op.idempotencyKey != null) {
      _activeIdempotencyKey = op.idempotencyKey;
      _activePayloadSignature = null;
    }
  }

  @override
  void dispose() {
    _draftCoordinator.dispose();
    _unregisterGuard?.call();
    _itemCodeController.dispose();
    _nameController.dispose();
    _piecesPerBoxController.dispose();
    _pricePieceController.dispose();
    _priceBoxController.dispose();
    _latestCostController.dispose();
    _initialQtyController.dispose();
    _initialNotesController.dispose();
    super.dispose();
  }

  Future<bool> _confirmLeave() async {
    if (_bypassLeaveGuard || !_hasUnsavedChanges) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Keluar dari Form Tambah Barang?'),
        content: const Text(
          'Isian barang yang belum disimpan akan hilang jika Anda keluar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Tetap di Halaman'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (leave == true) {
      await _draftCoordinator.flushSaveNow();
      if (mounted) {
        setState(() {
          _hasUnsavedChanges = false;
          _bypassLeaveGuard = true;
        });
      }
      return true;
    }
    return false;
  }

  int? get _parsedPiecesPerBox =>
      int.tryParse(_piecesPerBoxController.text.trim());

  int? get _parsedInitialQty => int.tryParse(_initialQtyController.text.trim());

  int? get _previewInitialTotalPieces {
    if (!_includeInitialStock) return null;
    final qty = _parsedInitialQty;
    final perBox = _parsedPiecesPerBox;
    if (qty == null || qty < 1) return null;
    if (_initialUnit == StockInputUnit.pcs) return qty;
    if (perBox == null || perBox < 1) return null;
    return qty * perBox;
  }

  String _computePayloadSignature({
    required String itemCode,
    required String name,
    required int piecesPerBox,
    required String pricePiece,
    required String priceBox,
    required String? latestCost,
    required InitialStockInput? initialStock,
  }) {
    final stockPart = initialStock == null
        ? 'none'
        : '${initialStock.inputQuantity}:${initialStock.inputUnit.apiValue}:'
              '${initialStock.notes ?? ''}';
    return '${itemCode.trim().toUpperCase()}|${name.trim()}|$piecesPerBox|'
        '$pricePiece|$priceBox|$_isActive|${latestCost ?? 'null'}|$stockPart';
  }

  String _getOrCreateIdempotencyKey(String signature) {
    if (_activeIdempotencyKey == null || _activePayloadSignature != signature) {
      _activeIdempotencyKey = IdempotencyKey.generateUuidV4();
      _activePayloadSignature = signature;
    }
    return _activeIdempotencyKey!;
  }

  void _onIdentityOrPriceChanged({
    bool nameChanged = false,
    bool priceOrBoxChanged = false,
    bool costChanged = false,
  }) {
    setState(() {
      _hasUnsavedChanges = true;
      _hasAmbiguousNetworkError = false;
      if (nameChanged) _ackSimilarName = false;
      if (costChanged) {
        _ackZeroCost = false;
        _ackBelowCost = false;
      }
      if (priceOrBoxChanged) {
        _ackBelowCost = false;
      }
    });
    _draftCoordinator.scheduleAutosave();
  }

  /// Pull-to-refresh / ikon refresh app bar: form barang baru tidak
  /// punya data server untuk dimuat ulang, jadi cukup periksa sesi
  /// aktif; seluruh isian dipertahankan.
  Future<void> _refreshPage() async {
    if (_isSubmitting) return;
    await ref.read(authControllerProvider.notifier).checkActiveSession();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final piecesPerBox = _parsedPiecesPerBox;
    final pricePiece = DecimalPrice.normalizeInput(_pricePieceController.text);
    final priceBox = DecimalPrice.normalizeInput(_priceBoxController.text);
    final rawCost = _latestCostController.text.trim();
    final latestCost = rawCost.isEmpty
        ? null
        : DecimalPrice.normalizeInput(rawCost);

    if (piecesPerBox == null || pricePiece == null || priceBox == null) return;
    if (rawCost.isNotEmpty && latestCost == null) return;

    InitialStockInput? initialStock;
    if (_includeInitialStock) {
      final qty = _parsedInitialQty;
      if (qty == null || latestCost == null) return;
      initialStock = InitialStockInput(
        inputQuantity: qty,
        inputUnit: _initialUnit,
        notes: _initialNotesController.text,
      );
    }

    final signature = _computePayloadSignature(
      itemCode: _itemCodeController.text,
      name: _nameController.text,
      piecesPerBox: piecesPerBox,
      pricePiece: pricePiece,
      priceBox: priceBox,
      latestCost: latestCost,
      initialStock: initialStock,
    );
    final idempotencyKey = _getOrCreateIdempotencyKey(signature);

    final prep = await _draftCoordinator.prepareMutation(
      operationName: RecoveryOperationType.unifiedProductCreate.apiValue,
      supportsRecoveryLookup: true,
      supportsSafeIdempotentReplay: true,
      idempotencyKey: idempotencyKey,
      canonicalPayload: <String, dynamic>{
        'item_code': _itemCodeController.text.trim(),
        'name': _nameController.text.trim(),
        'pieces_per_box': piecesPerBox,
        'selling_price_piece': pricePiece,
        'selling_price_box': priceBox,
        'is_active': _isActive,
        if (latestCost != null) 'latest_cost_piece': latestCost,
        if (initialStock != null) 'initial_stock': initialStock.toJson(),
      },
    );
    if (!mounted) return;
    if (!prep.canProceed) {
      setState(() {
        _errorMessage = prep.blockedMessage;
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _hasAmbiguousNetworkError = false;
      _fieldErrors = const <String, List<String>>{};
    });

    try {
      final result = await ref
          .read(productsRepositoryProvider)
          .createUnifiedProduct(
            idempotencyKey: idempotencyKey,
            itemCode: _itemCodeController.text,
            name: _nameController.text,
            piecesPerBox: piecesPerBox,
            sellingPricePiece: pricePiece,
            sellingPriceBox: priceBox,
            isActive: _isActive,
            latestCostPiece: latestCost,
            initialStock: initialStock,
            acknowledgeSimilarName: _ackSimilarName,
            acknowledgeZeroCost: _ackZeroCost,
            acknowledgeBelowCost: _ackBelowCost,
          );

      if (!mounted) return;
      _activeIdempotencyKey = null;
      _activePayloadSignature = null;
      _ackSimilarName = false;
      _ackZeroCost = false;
      _ackBelowCost = false;
      _hasUnsavedChanges = false;
      _bypassLeaveGuard = true;
      await _draftCoordinator.markSubmitSucceededAndClearDraft();
      if (!mounted) return;

      AppSnackBar.showSuccess(
        result.idempotentReplay
            ? 'Barang ${result.product.itemCode} sudah tersimpan sebelumnya.'
            : 'Barang ${result.product.itemCode} berhasil disimpan.',
        context: context,
      );
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go(AppRoutes.adminProducts);
      }
    } on SimilarNameConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final proceed = await _showSimilarNameDialog(failure);
      if (proceed == true && mounted) {
        _ackSimilarName = true;
        await _submit();
      }
    } on ZeroCostConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final proceed = await _showWarningDialog(
        title: 'Konfirmasi Modal Nol',
        body: Text(failure.message),
      );
      if (proceed == true && mounted) {
        _ackZeroCost = true;
        await _submit();
      }
    } on BelowCostConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final proceed = await _showBelowCostDialog(failure);
      if (proceed == true && mounted) {
        _ackBelowCost = true;
        await _submit();
      }
    } on ValidationFailure catch (failure) {
      if (!mounted) return;
      await _draftCoordinator.markMutationRejected(failure.message);
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = failure.message;
        _fieldErrors = failure.fieldErrors;
      });
    } on NetworkConnectionFailure catch (failure) {
      if (!mounted) return;
      const msg =
          'Hasil belum dapat dipastikan karena koneksi terputus/timeout. '
          'Periksa hasil operasi terlebih dahulu atau kirim ulang dengan key yang sama.';
      await _draftCoordinator.markMutationAmbiguous(errorMessage: msg);
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = '${failure.message} $msg';
        _hasAmbiguousNetworkError = true;
      });
    } on IdempotencyResourceDeletedFailure catch (failure) {
      if (!mounted) return;
      _activeIdempotencyKey = null;
      _activePayloadSignature = null;
      await _draftCoordinator.markMutationRejected(failure.message);
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = failure.message;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _draftCoordinator.markMutationRejected(failure.message);
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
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
                  (c) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(c.name),
                    subtitle: Text(
                      '${c.itemCode != null ? 'Kode: ${c.itemCode} • ' : ''}'
                      '${c.isActive ? 'Aktif' : 'Nonaktif'}',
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
            child: const Text('Tetap Simpan'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _showWarningDialog({
    required String title,
    required Widget body,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(child: body),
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

  Future<bool?> _showBelowCostDialog(BelowCostConfirmationFailure failure) {
    return _showWarningDialog(
      title: 'Peringatan Harga Jual di Bawah Modal',
      body: Column(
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final previewPcs = _previewInitialTotalPieces;

    return PopScope(
      canPop: _bypassLeaveGuard || !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirmLeave();
        if (leave && context.mounted) {
          if (context.canPop()) {
            context.pop(false);
          } else {
            context.go(AppRoutes.adminProducts);
          }
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: ResponsiveCenterContainer(
            maxWidth: 820,
            onRefresh: _refreshPage,
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHeader(
                    title: 'Tambah Barang',
                    onBack: () async {
                      if (await _confirmLeave() && context.mounted) {
                        if (context.canPop()) {
                          context.pop(false);
                        } else {
                          context.go(AppRoutes.adminProducts);
                        }
                      }
                    },
                  ),
                  FormDraftBanner(
                    coordinator: _draftCoordinator,
                    onRestoreDraft: _applyRecoveredDraft,
                    onOpenVerifiedResult: (lookup) async {
                      await _draftCoordinator
                          .markSubmitSucceededAndClearDraft();
                      if (!context.mounted) return;
                      _bypassLeaveGuard = true;
                      if (lookup.resourceId != null) {
                        context.go(
                          AppRoutes.adminProductDetail(lookup.resourceId!),
                        );
                      } else {
                        context.go(AppRoutes.adminProducts);
                      }
                    },
                    onRetryWithSameKey: _isSubmitting ? null : _submit,
                  ),
                  if (_errorMessage != null) ...[
                    Card(
                      color: colorScheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _errorMessage!,
                              style: TextStyle(
                                color: colorScheme.onErrorContainer,
                              ),
                            ),
                            if (_hasAmbiguousNetworkError) ...[
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton(
                                    onPressed: () {
                                      _bypassLeaveGuard = true;
                                      context.go(AppRoutes.adminProducts);
                                    },
                                    child: const Text('Cek Barang & Stok'),
                                  ),
                                  FilledButton(
                                    onPressed: _isSubmitting ? null : _submit,
                                    child: const Text('Simpan Ulang'),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  // Bagian A — Identitas
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Informasi barang',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _itemCodeController,
                            enabled: !_isSubmitting,
                            textCapitalization: TextCapitalization.characters,
                            onChanged: (_) => _onIdentityOrPriceChanged(),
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
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _nameController,
                            enabled: !_isSubmitting,
                            onChanged: (_) =>
                                _onIdentityOrPriceChanged(nameChanged: true),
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
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _piecesPerBoxController,
                            enabled: !_isSubmitting,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => _onIdentityOrPriceChanged(
                              priceOrBoxChanged: true,
                            ),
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
                          const SizedBox(height: 8),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Barang Aktif'),
                            value: _isActive,
                            onChanged: _isSubmitting
                                ? null
                                : (v) {
                                    setState(() {
                                      _isActive = v;
                                      _hasUnsavedChanges = true;
                                    });
                                    _draftCoordinator.scheduleAutosave();
                                  },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Bagian B — Harga
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Modal dan harga',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 16),
                          // Urutan field: modal paling atas, lalu harga per
                          // pcs, terakhir harga per dus.
                          ResponsiveFormPair(
                            first: TextFormField(
                              controller: _latestCostController,
                              inputFormatters: const [IdrInputFormatter()],
                              enabled: !_isSubmitting,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) =>
                                  _onIdentityOrPriceChanged(costChanged: true),
                              decoration: InputDecoration(
                                labelText: _includeInitialStock
                                    ? 'Modal Acuan per Pcs (Wajib untuk stok awal)'
                                    : 'Modal Acuan per Pcs (Opsional)',
                                prefixText: 'Rp ',
                                suffixIcon: const FieldHelpIcon(
                                  message:
                                      'Biarkan kosong jika modal belum ditetapkan. Nilai Rp 0 berbeda dengan modal kosong.',
                                ),
                                border: const OutlineInputBorder(),
                                errorText: _fieldErrors['latest_cost_piece']
                                    ?.firstOrNull,
                              ),
                              validator: (value) {
                                final trimmed = value?.trim() ?? '';
                                if (trimmed.isEmpty) {
                                  if (_includeInitialStock) {
                                    return 'Modal acuan wajib diisi saat menambahkan stok awal.';
                                  }
                                  return null;
                                }
                                if (DecimalPrice.normalizeInput(trimmed) ==
                                    null) {
                                  return 'Nominal modal tidak valid.';
                                }
                                return null;
                              },
                            ),
                            second: TextFormField(
                              controller: _pricePieceController,
                              inputFormatters: const [IdrInputFormatter()],
                              enabled: !_isSubmitting,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) => _onIdentityOrPriceChanged(
                                priceOrBoxChanged: true,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Harga Jual per Pcs',
                                prefixText: 'Rp ',
                                hintText: 'Contoh: 45.000',
                                suffixIcon: const FieldHelpIcon(
                                  message:
                                      'Titik ribuan terisi otomatis: ketik 45000 tampil 45.000. Desimal pakai koma, contoh 45.000,50.',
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
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _priceBoxController,
                            inputFormatters: const [IdrInputFormatter()],
                            enabled: !_isSubmitting,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) => _onIdentityOrPriceChanged(
                              priceOrBoxChanged: true,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Harga Jual per Dus (Total 1 Dus)',
                              prefixText: 'Rp ',
                              suffixIcon: const FieldHelpIcon(
                                message:
                                    'Merupakan harga jual total untuk satu dus utuh dan diatur terpisah dari harga per pcs.',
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
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Bagian C — Stok awal opsional
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Tambahkan stok awal',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: const Text(
                              'Opsional. Jika diaktifkan, modal acuan di atas '
                              'juga dipakai sebagai modal penerimaan awal.',
                            ),
                            value: _includeInitialStock,
                            onChanged: _isSubmitting
                                ? null
                                : (v) {
                                    setState(() {
                                      _includeInitialStock = v ?? false;
                                      _hasUnsavedChanges = true;
                                    });
                                    _draftCoordinator.scheduleAutosave();
                                  },
                          ),
                          if (_includeInitialStock) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                SizedBox(
                                  width: 180,
                                  child:
                                      DropdownButtonFormField<StockInputUnit>(
                                        initialValue: _initialUnit,
                                        isExpanded: true,
                                        decoration: const InputDecoration(
                                          labelText: 'Satuan',
                                          border: OutlineInputBorder(),
                                        ),
                                        items: StockInputUnit.values
                                            .map(
                                              (u) => DropdownMenuItem(
                                                value: u,
                                                child: Text(u.displayLabel),
                                              ),
                                            )
                                            .toList(),
                                        onChanged: _isSubmitting
                                            ? null
                                            : (v) {
                                                if (v != null) {
                                                  setState(() {
                                                    _initialUnit = v;
                                                    _hasUnsavedChanges = true;
                                                  });
                                                  _draftCoordinator
                                                      .scheduleAutosave();
                                                }
                                              },
                                      ),
                                ),
                                SizedBox(
                                  width: 200,
                                  child: TextFormField(
                                    controller: _initialQtyController,
                                    enabled: !_isSubmitting,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) {
                                      setState(() => _hasUnsavedChanges = true);
                                      _draftCoordinator.scheduleAutosave();
                                    },
                                    decoration: InputDecoration(
                                      labelText:
                                          'Jumlah (${_initialUnit.displayLabel})',
                                      border: const OutlineInputBorder(),
                                      errorText:
                                          _fieldErrors['initial_stock.input_quantity']
                                              ?.firstOrNull,
                                    ),
                                    validator: (value) {
                                      if (!_includeInitialStock) return null;
                                      final parsed = int.tryParse(
                                        value?.trim() ?? '',
                                      );
                                      if (parsed == null || parsed < 1) {
                                        return 'Jumlah minimal 1.';
                                      }
                                      if (parsed > 1000000) {
                                        return 'Jumlah maksimal 1.000.000.';
                                      }
                                      return null;
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            if (previewPcs != null)
                              Text(
                                'Preview total stok awal: $previewPcs pcs',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _initialNotesController,
                              enabled: !_isSubmitting,
                              onChanged: (_) {
                                _hasUnsavedChanges = true;
                                _draftCoordinator.scheduleAutosave();
                              },
                              decoration: const InputDecoration(
                                labelText: 'Catatan Stok Awal (Opsional)',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const FormOfflineSubmitHint(),
                  FilledButton(
                    onPressed: _isSubmitting ? null : _submit,
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Simpan Barang'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
