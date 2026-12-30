import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/drafts/form_draft_coordinator.dart';
import '../../../core/drafts/local_draft_record.dart';
import '../../../core/drafts/widgets/form_draft_banner.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/recovery/recovery_repository.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/utils/idr_input_formatter.dart';
import '../../../core/utils/idempotency_key.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/inventory_repository.dart';
import '../domain/inventory_product.dart';
import '../domain/stock_receipt.dart';

class _ReceiptRowDraft {
  _ReceiptRowDraft()
    : quantityController = TextEditingController(text: '1'),
      costController = TextEditingController();

  InventoryProduct? product;
  StockInputUnit unit = StockInputUnit.pcs;
  final TextEditingController quantityController;
  final TextEditingController costController;
  bool setAsLatestCost = false;

  int? get parsedQuantity {
    final q = int.tryParse(quantityController.text.trim());
    if (q == null || q < 1 || q > 1000000) return null;
    return q;
  }

  int? get previewTotalPieces {
    final q = parsedQuantity;
    final p = product;
    if (q == null || p == null) return null;
    return unit == StockInputUnit.box ? q * p.piecesPerBox : q;
  }

  String? get normalizedCost =>
      DecimalPrice.normalizeInput(costController.text);

  String? get previewLineTotal {
    final totalPcs = previewTotalPieces;
    final cost = normalizedCost;
    if (totalPcs == null || cost == null) return null;
    return DecimalPrice.multiplyByInt(cost, totalPcs);
  }

  bool get effectiveSetLatestCost {
    final p = product;
    if (p != null && p.latestCostPiece == null) return true;
    return setAsLatestCost;
  }

  void dispose() {
    quantityController.dispose();
    costController.dispose();
  }
}

class StockReceiptFormPage extends ConsumerStatefulWidget {
  const StockReceiptFormPage({
    required this.type,
    this.preferredDraftId,
    super.key,
  });

  final StockReceiptType type;
  final String? preferredDraftId;

  @override
  ConsumerState<StockReceiptFormPage> createState() =>
      _StockReceiptFormPageState();
}

class _StockReceiptFormPageState extends ConsumerState<StockReceiptFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _notesController = TextEditingController();
  final List<_ReceiptRowDraft> _rows = <_ReceiptRowDraft>[_ReceiptRowDraft()];

  bool _isSubmitting = false;
  String? _errorMessage;
  bool _hasAmbiguousNetworkError = false;

  // Idempotency state: key is preserved across retries & warning
  // acknowledgements for the same business payload, and rotated when payload
  // changes.
  String? _activeIdempotencyKey;
  String? _activePayloadSignature;
  late final FormDraftCoordinator _draftCoordinator;

  @override
  void initState() {
    super.initState();
    _draftCoordinator = FormDraftCoordinator.of(
      context,
      formType: DraftFormType.inventoryReceipt,
      preferredDraftId: widget.preferredDraftId,
      variantKey: widget.type.apiValue,
    )..attachPayloadBuilder(_buildDraftPayload);
    Future.microtask(_checkRecoverableDraft);
  }

  ({
    Map<String, dynamic> fields,
    Map<String, dynamic>? versionSnapshot,
    String? summaryTitle,
  })
  _buildDraftPayload() {
    final serializedRows = _rows
        .map(
          (r) => <String, dynamic>{
            if (r.product != null) 'product_id': r.product!.id,
            if (r.product != null) 'item_code': r.product!.itemCode,
            if (r.product != null) 'product_name': r.product!.name,
            if (r.product != null) 'pieces_per_box': r.product!.piecesPerBox,
            'unit': r.unit.apiValue,
            'quantity': r.quantityController.text,
            'cost': r.costController.text,
            'set_as_latest_cost': r.setAsLatestCost,
          },
        )
        .toList(growable: false);
    return (
      fields: <String, dynamic>{
        'receipt_type': widget.type.apiValue,
        'notes': _notesController.text,
        'rows': serializedRows,
      },
      versionSnapshot: null,
      summaryTitle:
          '${widget.type.displayLabel} (${_rows.where((r) => r.product != null).length} barang)',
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

  Future<void> _applyRecoveredDraft(LocalDraftRecord record) async {
    final f = record.fields;
    _notesController.text = (f['notes'] as String?) ?? '';
    final rawRows = f['rows'];
    for (final row in _rows) {
      row.dispose();
    }
    _rows.clear();

    final serverDrift = <String>[];
    if (rawRows is List && rawRows.isNotEmpty) {
      for (final raw in rawRows) {
        if (raw is! Map) continue;
        final rowMap = Map<String, dynamic>.from(raw);
        final draftRow = _ReceiptRowDraft();
        draftRow.unit = rowMap['unit'] == 'box'
            ? StockInputUnit.box
            : StockInputUnit.pcs;
        draftRow.quantityController.text =
            (rowMap['quantity'] as String?) ?? '1';
        draftRow.costController.text = formatMoneyDraftForInput(
          (rowMap['cost'] as String?) ?? '',
        );
        draftRow.setAsLatestCost = rowMap['set_as_latest_cost'] == true;
        final productId = rowMap['product_id'] is int
            ? rowMap['product_id'] as int
            : int.tryParse('${rowMap['product_id'] ?? ''}');
        if (productId != null) {
          try {
            final latest = await ref
                .read(inventoryRepositoryProvider)
                .fetchInventoryProductDetail(productId);
            draftRow.product = latest;
            final oldBox = rowMap['pieces_per_box'];
            if (oldBox != null && oldBox != latest.piecesPerBox) {
              serverDrift.add(
                '${latest.itemCode}: isi dus berubah ($oldBox → ${latest.piecesPerBox} pcs/dus).',
              );
            }
            if (!latest.isActive) {
              serverDrift.add(
                '${latest.itemCode} berstatus NONAKTIF di server.',
              );
            }
          } on ApiFailure {
            // Keep basic product identity null so admin reloads when online.
          }
        }
        _rows.add(draftRow);
      }
    }
    if (_rows.isEmpty) {
      _rows.add(_ReceiptRowDraft());
    }
    if (!mounted) return;
    final op = record.pendingOperation;
    if (op != null && op.idempotencyKey != null) {
      _activeIdempotencyKey = op.idempotencyKey;
      _activePayloadSignature = null;
    }
    setState(() {
      _errorMessage = serverDrift.isEmpty ? null : serverDrift.join('\n');
    });
  }

  @override
  void dispose() {
    _draftCoordinator.dispose();
    _notesController.dispose();
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  String _computePayloadSignature(List<StockReceiptItemInput> items) {
    final notes = _notesController.text.trim();
    final itemParts = items
        .map(
          (i) =>
              '${i.productId}:${i.inputQuantity}:${i.inputUnit.apiValue}:'
              '${i.expectedPiecesPerBox}:${i.unitCostPiece}:${i.setAsLatestCost}',
        )
        .join('|');
    return '${widget.type.apiValue}|$notes|$itemParts';
  }

  String _getOrCreateIdempotencyKey(List<StockReceiptItemInput> items) {
    final signature = _computePayloadSignature(items);
    if (_activeIdempotencyKey == null || _activePayloadSignature != signature) {
      _activeIdempotencyKey = IdempotencyKey.generateUuidV4();
      _activePayloadSignature = signature;
    }
    return _activeIdempotencyKey!;
  }

  Future<void> _pickProductForRow(int index) async {
    final selected = await showDialog<InventoryProduct>(
      context: context,
      builder: (context) => _ProductLookupDialog(
        repository: ref.read(inventoryRepositoryProvider),
        initialStockOnly: widget.type == StockReceiptType.initialStock,
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _rows[index].product = selected;
      if (selected.latestCostPiece == null) {
        _rows[index].setAsLatestCost = true;
      }
      _errorMessage = null;
      _hasAmbiguousNetworkError = false;
    });
    _draftCoordinator.scheduleAutosave();
  }

  void _addRow() {
    if (_rows.length >= 100) return;
    setState(() {
      _rows.add(_ReceiptRowDraft());
      _hasAmbiguousNetworkError = false;
    });
    _draftCoordinator.scheduleAutosave();
  }

  void _removeRow(int index) {
    if (_rows.length <= 1) return;
    setState(() {
      final removed = _rows.removeAt(index);
      removed.dispose();
      _hasAmbiguousNetworkError = false;
    });
    _draftCoordinator.scheduleAutosave();
  }

  Future<void> _onSubmitPressed() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    for (var i = 0; i < _rows.length; i++) {
      if (_rows[i].product == null) {
        setState(() {
          _errorMessage = 'Baris ${i + 1}: pilih barang terlebih dahulu.';
        });
        return;
      }
    }

    if (widget.type == StockReceiptType.initialStock) {
      final seenIds = <int>{};
      for (final row in _rows) {
        final id = row.product!.id;
        if (!seenIds.add(id)) {
          setState(() {
            _errorMessage =
                'Produk yang sama (${row.product!.itemCode}) tidak boleh muncul '
                'lebih dari satu kali pada dokumen Stok Awal.';
          });
          return;
        }
      }
    }

    final confirmed = await _showFinalConfirmationDialog();
    if (confirmed != true || !mounted) return;

    await _executeSubmit();
  }

  Future<bool?> _showFinalConfirmationDialog() {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text('Konfirmasi ${widget.type.displayLabel}'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Periksa ringkasan sebelum memposting (dokumen tidak dapat '
                  'diubah atau dihapus setelah disimpan):',
                ),
                const SizedBox(height: 12),
                ..._rows.map((row) {
                  final p = row.product!;
                  final totalPcs = row.previewTotalPieces ?? 0;
                  final cost = row.normalizedCost ?? '0.00';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${p.itemCode} — ${p.name}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text('Jumlah: $totalPcs pcs'),
                        Text(
                          'Modal penerimaan per pcs: '
                          '${DecimalPrice.formatIdr(cost)}',
                        ),
                        Text(
                          row.effectiveSetLatestCost
                              ? 'Modal terbaru: Ya (akan diperbarui)'
                              : 'Modal terbaru: Tidak berubah',
                        ),
                      ],
                    ),
                  );
                }),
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
            child: const Text('Posting Dokumen'),
          ),
        ],
      ),
    );
  }

  Future<void> _executeSubmit({
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  }) async {
    if (_isSubmitting) return;

    final items = _rows.map((row) {
      final p = row.product!;
      return StockReceiptItemInput(
        productId: p.id,
        inputQuantity: row.parsedQuantity!,
        inputUnit: row.unit,
        expectedPiecesPerBox: row.unit == StockInputUnit.box
            ? p.piecesPerBox
            : null,
        unitCostPiece: row.normalizedCost!,
        setAsLatestCost: row.setAsLatestCost,
      );
    }).toList();

    final idempotencyKey = _getOrCreateIdempotencyKey(items);
    final opName = widget.type == StockReceiptType.initialStock
        ? RecoveryOperationType.inventoryInitialStock.apiValue
        : RecoveryOperationType.inventoryRestock.apiValue;

    final prep = await _draftCoordinator.prepareMutation(
      operationName: opName,
      supportsRecoveryLookup: true,
      supportsSafeIdempotentReplay: true,
      idempotencyKey: idempotencyKey,
      canonicalPayload: <String, dynamic>{
        'type': widget.type.apiValue,
        'notes': _notesController.text.trim(),
        'items': items.map((e) => e.toJson()).toList(),
      },
    );
    if (!mounted) return;
    if (!prep.canProceed) {
      setState(() => _errorMessage = prep.blockedMessage);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _hasAmbiguousNetworkError = false;
    });

    try {
      final repo = ref.read(inventoryRepositoryProvider);
      final result = widget.type == StockReceiptType.initialStock
          ? await repo.submitInitialStock(
              idempotencyKey: idempotencyKey,
              items: items,
              notes: _notesController.text,
              acknowledgeZeroCost: acknowledgeZeroCost,
              acknowledgeBelowCost: acknowledgeBelowCost,
            )
          : await repo.submitRestock(
              idempotencyKey: idempotencyKey,
              items: items,
              notes: _notesController.text,
              acknowledgeZeroCost: acknowledgeZeroCost,
              acknowledgeBelowCost: acknowledgeBelowCost,
            );

      if (!mounted) return;
      _activeIdempotencyKey = null;
      _activePayloadSignature = null;
      await _draftCoordinator.markSubmitSucceededAndClearDraft();
      if (!mounted) return;

      AppSnackBar.showSuccess(
        result.idempotentReplay
            ? 'Dokumen ${result.receipt.receiptNumber} sudah tercatat sebelumnya.'
            : 'Dokumen ${result.receipt.receiptNumber} berhasil diposting.',
        context: context,
      );
      context.pop(true);
    } on ZeroCostConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final proceed = await _showWarningDialog(
        title: 'Konfirmasi Modal Nol',
        body: Text(failure.message),
      );
      if (proceed == true && mounted) {
        await _executeSubmit(
          acknowledgeZeroCost: true,
          acknowledgeBelowCost: acknowledgeBelowCost,
        );
      }
    } on BelowCostConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final proceed = await _showWarningDialog(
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
      if (proceed == true && mounted) {
        await _executeSubmit(
          acknowledgeZeroCost: acknowledgeZeroCost,
          acknowledgeBelowCost: true,
        );
      }
    } on PiecesPerBoxConflictFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = failure.message;
      });
      await _refreshConflictedProduct(failure.productId);
    } on NetworkConnectionFailure catch (failure) {
      if (!mounted) return;
      const msg =
          'Hasil belum dapat dipastikan karena koneksi terputus/timeout. '
          'Periksa hasil penerimaan terlebih dahulu atau kirim ulang dengan key sama.';
      await _draftCoordinator.markMutationAmbiguous(errorMessage: msg);
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = '${failure.message} $msg';
        _hasAmbiguousNetworkError = true;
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

  Future<void> _refreshConflictedProduct(int? productId) async {
    if (productId == null) return;
    try {
      final latest = await ref
          .read(inventoryRepositoryProvider)
          .fetchInventoryProductDetail(productId);
      if (!mounted) return;
      setState(() {
        for (final row in _rows) {
          if (row.product?.id == productId) {
            row.product = latest;
          }
        }
      });
    } catch (_) {
      // Keep error message visible so admin can reload manually.
    }
  }

  /// Pull-to-refresh / ikon refresh app bar: data barang tiap baris
  /// (isi dus, modal terakhir, status aktif) dimuat ulang dari
  /// server; qty, modal ketikan, dan catatan tidak diubah.
  Future<void> _refreshPage() async {
    if (_isSubmitting) return;
    final productIds = <int>{
      for (final row in _rows)
        if (row.product != null) row.product!.id,
    };
    if (productIds.isEmpty) {
      await ref.read(authControllerProvider.notifier).checkActiveSession();
      return;
    }
    for (final productId in productIds) {
      await _refreshConflictedProduct(productId);
    }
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
          width: 460,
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 880,
          onRefresh: _refreshPage,
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeader(
                  title: 'Input ${widget.type.displayLabel}',
                  onBack: () => context.canPop()
                      ? context.pop(false)
                      : context.go(AppRoutes.adminProducts),
                ),
                FormDraftBanner(
                  coordinator: _draftCoordinator,
                  onRestoreDraft: _applyRecoveredDraft,
                  onOpenVerifiedResult: (lookup) async {
                    await _draftCoordinator.markSubmitSucceededAndClearDraft();
                    if (!context.mounted) return;
                    if (lookup.resourceId != null) {
                      context.go(
                        AppRoutes.adminReceiptDetail(lookup.resourceId!),
                      );
                    } else {
                      context.go(AppRoutes.adminReceipts);
                    }
                  },
                  onRetryWithSameKey: _isSubmitting
                      ? null
                      : () => _executeSubmit(),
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
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      context.push(AppRoutes.adminReceipts),
                                  icon: const Icon(Icons.receipt_long_outlined),
                                  label: const Text('Cek Dokumen Penerimaan'),
                                ),
                                FilledButton(
                                  onPressed: _isSubmitting
                                      ? null
                                      : () => _executeSubmit(),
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
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextFormField(
                      controller: _notesController,
                      enabled: !_isSubmitting,
                      onChanged: (_) => _draftCoordinator.scheduleAutosave(),
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Catatan Dokumen (Opsional)',
                        hintText: 'Contoh: Tambah stok mingguan mainan edukasi',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) {
                        if ((value?.trim().length ?? 0) > 500) {
                          return 'Catatan maksimal 500 karakter.';
                        }
                        return null;
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ...List<Widget>.generate(_rows.length, (index) {
                  final row = _rows[index];
                  final product = row.product;
                  final totalPcs = row.previewTotalPieces;
                  final lineTotal = row.previewLineTotal;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Baris #${index + 1}',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (_rows.length > 1)
                                  IconButton(
                                    tooltip: 'Hapus Baris',
                                    onPressed: _isSubmitting
                                        ? null
                                        : () => _removeRow(index),
                                    icon: const Icon(Icons.close),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _isSubmitting
                                  ? null
                                  : () => _pickProductForRow(index),
                              icon: const Icon(Icons.search),
                              label: Text(
                                product == null
                                    ? 'Pilih Barang (Cari Server-Side)'
                                    : '${product.itemCode} — ${product.name}',
                              ),
                            ),
                            if (product != null) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 16,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    'Isi dus master: ${product.piecesPerBox} pcs/dus',
                                  ),
                                  Text(
                                    'Stok layak jual: ${product.sellableStock} pcs',
                                  ),
                                  Text(
                                    'Modal terbaru: ${product.formattedLatestCost}',
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                SizedBox(
                                  width: 180,
                                  child:
                                      DropdownButtonFormField<StockInputUnit>(
                                        initialValue: row.unit,
                                        isExpanded: true,
                                        decoration: const InputDecoration(
                                          labelText: 'Satuan Input',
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
                                            : (value) {
                                                if (value != null) {
                                                  setState(
                                                    () => row.unit = value,
                                                  );
                                                  _draftCoordinator
                                                      .scheduleAutosave();
                                                }
                                              },
                                      ),
                                ),
                                SizedBox(
                                  width: 180,
                                  child: TextFormField(
                                    controller: row.quantityController,
                                    enabled: !_isSubmitting,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) {
                                      setState(() {});
                                      _draftCoordinator.scheduleAutosave();
                                    },
                                    decoration: InputDecoration(
                                      labelText:
                                          'Jumlah (${row.unit.displayLabel})',
                                      border: const OutlineInputBorder(),
                                    ),
                                    validator: (value) {
                                      final parsed = int.tryParse(
                                        value?.trim() ?? '',
                                      );
                                      if (parsed == null || parsed < 1) {
                                        return 'Minimal 1.';
                                      }
                                      if (parsed > 1000000) {
                                        return 'Maks 1.000.000.';
                                      }
                                      return null;
                                    },
                                  ),
                                ),
                                SizedBox(
                                  width: 240,
                                  child: TextFormField(
                                    controller: row.costController,
                                    inputFormatters: const [
                                      IdrInputFormatter(),
                                    ],
                                    enabled: !_isSubmitting,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    onChanged: (_) {
                                      setState(() {});
                                      _draftCoordinator.scheduleAutosave();
                                    },
                                    decoration: const InputDecoration(
                                      labelText: 'Modal penerimaan per pcs',
                                      prefixText: 'Rp ',
                                      border: OutlineInputBorder(),
                                    ),
                                    validator: (value) {
                                      if (DecimalPrice.normalizeInput(
                                            value ?? '',
                                          ) ==
                                          null) {
                                        return 'Nominal modal tidak valid.';
                                      }
                                      return null;
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            if (totalPcs != null)
                              Text(
                                'Preview konversi: $totalPcs pcs'
                                '${lineTotal != null ? ' • Nilai penerimaan: ${DecimalPrice.formatIdr(lineTotal)}' : ''}',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            const SizedBox(height: 6),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Jadikan modal ini sebagai modal terbaru',
                              ),
                              subtitle:
                                  product != null &&
                                      product.latestCostPiece == null
                                  ? const Text(
                                      'Modal acuan belum ditetapkan; penerimaan '
                                      'pertama otomatis menetapkannya sebagai '
                                      'modal terbaru.',
                                    )
                                  : null,
                              value: row.effectiveSetLatestCost,
                              onChanged:
                                  _isSubmitting ||
                                      (product != null &&
                                          product.latestCostPiece == null)
                                  ? null
                                  : (value) {
                                      setState(
                                        () => row.setAsLatestCost = value,
                                      );
                                      _draftCoordinator.scheduleAutosave();
                                    },
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
                const FormOfflineSubmitHint(),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isSubmitting || _rows.length >= 100
                          ? null
                          : _addRow,
                      icon: const Icon(Icons.add),
                      label: const Text('Tambah Baris Barang'),
                    ),
                    FilledButton.icon(
                      onPressed: _isSubmitting ? null : _onSubmitPressed,
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check),
                      label: Text(
                        _isSubmitting
                            ? 'Menyimpan...'
                            : 'Simpan ${widget.type.displayLabel}',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductLookupDialog extends StatefulWidget {
  const _ProductLookupDialog({
    required this.repository,
    required this.initialStockOnly,
  });

  final InventoryRepository repository;
  final bool initialStockOnly;

  @override
  State<_ProductLookupDialog> createState() => _ProductLookupDialogState();
}

class _ProductLookupDialogState extends State<_ProductLookupDialog> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  bool _isLoading = true;
  ApiFailure? _error;
  List<InventoryProduct> _items = const <InventoryProduct>[];
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onChanged(String query) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _search(query);
    });
  }

  Future<void> _search(String query) async {
    final requestId = ++_seq;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final result = await widget.repository.fetchInventoryProducts(
        page: 1,
        perPage: 25,
        search: query,
      );
      if (!mounted || requestId != _seq) return;
      final filtered = widget.initialStockOnly
          ? result.items.where((p) => p.hasStockHistory != true).toList()
          : result.items;
      setState(() {
        _isLoading = false;
        _items = filtered;
      });
    } on ApiFailure catch (failure) {
      if (!mounted || requestId != _seq) return;
      setState(() {
        _isLoading = false;
        _error = failure;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Pilih Barang'),
      content: SizedBox(
        width: 480,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              onChanged: _onChanged,
              decoration: const InputDecoration(
                hintText: 'Cari kode atau nama barang...',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(child: Text(_error!.message))
                  : _items.isEmpty
                  ? const Center(child: Text('Tidak ada barang yang cocok.'))
                  : ListView.separated(
                      itemCount: _items.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final p = _items[index];
                        return ListTile(
                          title: Text('${p.itemCode} — ${p.name}'),
                          subtitle: Text(
                            'Stok: ${p.sellableStock} pcs • '
                            'Isi dus: ${p.piecesPerBox} pcs • '
                            'Modal: ${p.formattedLatestCost}',
                          ),
                          onTap: () => Navigator.of(context).pop(p),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Tutup'),
        ),
      ],
    );
  }
}
