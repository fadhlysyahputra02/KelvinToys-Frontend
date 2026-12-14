import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_failure.dart';
import '../../../../core/utils/idempotency_key.dart';
import '../../../inventory/data/inventory_repository.dart';
import '../../../inventory/domain/inventory_product.dart';
import '../../../inventory/domain/stock_operation.dart';
import '../../../inventory/domain/stock_receipt.dart';

class StockConditionOperationsPanel extends ConsumerStatefulWidget {
  const StockConditionOperationsPanel({
    required this.product,
    required this.onBeforeOpenAction,
    required this.onOperationSuccess,
    required this.onReloadLatestProduct,
    super.key,
  });

  final InventoryProduct product;
  final Future<bool> Function() onBeforeOpenAction;
  final Future<void> Function(StockOperationSubmitResult result)
  onOperationSuccess;
  final Future<void> Function() onReloadLatestProduct;

  @override
  ConsumerState<StockConditionOperationsPanel> createState() =>
      _StockConditionOperationsPanelState();
}

class _StockConditionOperationsPanelState
    extends ConsumerState<StockConditionOperationsPanel> {
  StockOperationType? _activeOperation;

  // Operations 1-4 form
  final _condFormKey = GlobalKey<FormState>();
  final _condQtyController = TextEditingController(text: '1');
  StockInputUnit _condUnit = StockInputUnit.pcs;
  final _condReasonController = TextEditingController();
  final _condExtRefController = TextEditingController();

  // Operation 5 (adjust) form
  final _adjustFormKey = GlobalKey<FormState>();
  StockBucket _adjustBucket = StockBucket.sellable;
  final _adjustCountController = TextEditingController();
  final _adjustReasonController = TextEditingController();
  final _adjustExtRefController = TextEditingController();

  bool _isSubmitting = false;
  String? _errorMessage;
  bool _ambiguousNetworkError = false;
  String? _idempotencyKey;
  String? _payloadSignature;

  @override
  void dispose() {
    _condQtyController.dispose();
    _condReasonController.dispose();
    _condExtRefController.dispose();
    _adjustCountController.dispose();
    _adjustReasonController.dispose();
    _adjustExtRefController.dispose();
    super.dispose();
  }

  Future<void> _selectOperation(StockOperationType type) async {
    if (_isSubmitting) return;
    final canProceed = await widget.onBeforeOpenAction();
    if (!canProceed || !mounted) return;
    setState(() {
      _activeOperation = type;
      _errorMessage = null;
      _ambiguousNetworkError = false;
    });
  }

  void _resetFormAfterSuccess() {
    _idempotencyKey = null;
    _payloadSignature = null;
    _errorMessage = null;
    _ambiguousNetworkError = false;
    _condQtyController.text = '1';
    _condUnit = StockInputUnit.pcs;
    _condReasonController.clear();
    _condExtRefController.clear();
    _adjustCountController.clear();
    _adjustReasonController.clear();
    _adjustExtRefController.clear();
    _activeOperation = null;
  }

  int _bucketBalance(InventoryProduct p, StockBucket bucket) {
    return switch (bucket) {
      StockBucket.sellable => p.sellableStock,
      StockBucket.unsellable => p.unsellableStock ?? 0,
    };
  }

  String _buildConditionImpactMessage(
    InventoryProduct p,
    StockOperationType op,
    int totalPcs,
  ) {
    final sellable = p.sellableStock;
    final unsellable = p.unsellableStock ?? 0;

    return switch (op) {
      StockOperationType.markUnsellable =>
        'Tandai $totalPcs pcs tidak layak jual:\n'
            'Stok layak jual $sellable -> ${sellable - totalPcs} pcs.\n'
            'Stok tidak layak jual $unsellable -> ${unsellable + totalPcs} pcs.',
      StockOperationType.receiveUnsellable =>
        'Terima $totalPcs pcs barang tidak layak jual:\n'
            'Stok layak jual tetap $sellable pcs.\n'
            'Stok tidak layak jual $unsellable -> ${unsellable + totalPcs} pcs.',
      StockOperationType.restoreSellable =>
        'Kembalikan $totalPcs pcs ke layak jual:\n'
            'Stok layak jual $sellable -> ${sellable + totalPcs} pcs.\n'
            'Stok tidak layak jual $unsellable -> ${unsellable - totalPcs} pcs.',
      StockOperationType.writeOffUnsellable =>
        'Keluarkan $totalPcs pcs barang tidak layak jual:\n'
            'Stok layak jual tetap $sellable pcs.\n'
            'Stok tidak layak jual $unsellable -> ${unsellable - totalPcs} pcs.',
      StockOperationType.stockAdjustment => '',
    };
  }

  Future<bool> _showConfirmDialog({
    required String title,
    required String message,
    String confirmLabel = 'Konfirmasi',
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _submitConditionOperation() async {
    final op = _activeOperation;
    if (_isSubmitting ||
        op == null ||
        op == StockOperationType.stockAdjustment) {
      return;
    }
    if (!(_condFormKey.currentState?.validate() ?? false)) return;

    final p = widget.product;
    final qty = int.tryParse(_condQtyController.text.trim());
    if (qty == null || qty < 1) return;

    final totalPcs = _condUnit == StockInputUnit.box
        ? qty * p.piecesPerBox
        : qty;
    final reason = _condReasonController.text.trim();
    final extRef = _condExtRefController.text.trim();
    final expectedPiecesPerBox = _condUnit == StockInputUnit.box
        ? p.piecesPerBox
        : null;

    final sig =
        '${op.apiValue}|${p.id}|$qty|${_condUnit.apiValue}|'
        '$expectedPiecesPerBox|$reason|$extRef';
    if (_idempotencyKey == null || _payloadSignature != sig) {
      _idempotencyKey = IdempotencyKey.generateUuidV4();
      _payloadSignature = sig;
    }

    final impact = _buildConditionImpactMessage(p, op, totalPcs);
    final confirmed = await _showConfirmDialog(
      title: 'Konfirmasi ${op.displayLabel}',
      message:
          '$impact\n\n'
          'Alasan: $reason\n\n'
          'Catatan: Preview ini bukan jaminan saldo final. '
          'Backend memvalidasi ketersediaan stok dan concurrency saat disimpan.',
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _ambiguousNetworkError = false;
    });

    try {
      final result = await ref
          .read(inventoryRepositoryProvider)
          .submitStockConditionOperation(
            operationType: op,
            idempotencyKey: _idempotencyKey!,
            productId: p.id,
            inputQuantity: qty,
            inputUnit: _condUnit,
            expectedPiecesPerBox: expectedPiecesPerBox,
            reason: reason,
            externalReference: extRef.isEmpty ? null : extRef,
          );
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _resetFormAfterSuccess();
      });
      await widget.onOperationSuccess(result);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${op.displayLabel} berhasil (${result.operation.operationNumber}).',
          ),
        ),
      );
    } on PiecesPerBoxConflictFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = failure.message;
      });
      await widget.onReloadLatestProduct();
    } on AdjustmentBelowReservedStockFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage =
            '${failure.message} Revisi atau batalkan booking pesanan terkait '
            'terlebih dahulu melalui menu Semua Pesanan.';
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      final isAmbiguous =
          failure is NetworkConnectionFailure && failure.isTimeout;
      setState(() {
        _isSubmitting = false;
        _errorMessage = isAmbiguous
            ? 'Status penyimpanan belum dapat dipastikan karena waktu tunggu habis. '
                  'Periksa riwayat operasi terlebih dahulu atau coba kirim ulang dengan data yang sama.'
            : failure.message;
        _ambiguousNetworkError = isAmbiguous;
      });
    }
  }

  Future<void> _submitAdjustment() async {
    if (_isSubmitting ||
        _activeOperation != StockOperationType.stockAdjustment) {
      return;
    }
    if (!(_adjustFormKey.currentState?.validate() ?? false)) return;

    final p = widget.product;
    final version = p.version;
    if (version == null) return;

    final counted = int.tryParse(_adjustCountController.text.trim());
    if (counted == null || counted < 0) return;

    final systemBalance = _bucketBalance(p, _adjustBucket);
    final delta = counted - systemBalance;
    final reason = _adjustReasonController.text.trim();
    final extRef = _adjustExtRefController.text.trim();

    final sig =
        'adjust|${p.id}|${_adjustBucket.apiValue}|$counted|'
        '$version|$systemBalance|$reason|$extRef';
    if (_idempotencyKey == null || _payloadSignature != sig) {
      _idempotencyKey = IdempotencyKey.generateUuidV4();
      _payloadSignature = sig;
    }

    final deltaDesc = delta == 0
        ? 'Selisih 0 pcs (tidak ada barang masuk/keluar; dicatat sebagai pemeriksaan tanpa pergerakan stok).'
        : 'Saldo sistem $systemBalance -> $counted pcs (selisih ${delta > 0 ? '+$delta' : '$delta'} pcs).';

    final confirmed = await _showConfirmDialog(
      title: 'Konfirmasi Koreksi Stok Fisik',
      message:
          'Kelompok: ${_adjustBucket.displayLabel}\n'
          'Hasil hitung fisik: $counted pcs\n'
          '$deltaDesc\n'
          'Alasan: $reason\n\n'
          'Catatan: Backend tetap memvalidasi versi dan saldo sistem terbaru.',
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _ambiguousNetworkError = false;
    });

    try {
      final result = await ref
          .read(inventoryRepositoryProvider)
          .submitStockAdjustment(
            idempotencyKey: _idempotencyKey!,
            productId: p.id,
            stockBucket: _adjustBucket,
            countedPhysicalQty: counted,
            expectedVersion: version,
            expectedSystemBalance: systemBalance,
            reason: reason,
            externalReference: extRef.isEmpty ? null : extRef,
          );
      if (!mounted) return;
      final isNoOp = result.operation.noOp;
      setState(() {
        _isSubmitting = false;
        _resetFormAfterSuccess();
      });
      await widget.onOperationSuccess(result);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isNoOp
                ? 'Pemeriksaan tercatat tanpa selisih (${result.operation.operationNumber}).'
                : 'Koreksi stok fisik berhasil (${result.operation.operationNumber}).',
          ),
        ),
      );
    } on StockSnapshotConflictFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage =
            '${failure.message} Saldo terbaru dimuat ulang; silakan tinjau dan masukkan ulang hasil hitung fisik.';
        // Reset physical count & idempotency key so admin does not reuse stale count.
        _adjustCountController.clear();
        _idempotencyKey = null;
        _payloadSignature = null;
      });
      await widget.onReloadLatestProduct();
    } on AdjustmentBelowReservedStockFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage =
            '${failure.message} Revisi atau batalkan booking pesanan terkait '
            'terlebih dahulu melalui menu Semua Pesanan.';
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      final isAmbiguous =
          failure is NetworkConnectionFailure && failure.isTimeout;
      setState(() {
        _isSubmitting = false;
        _errorMessage = isAmbiguous
            ? 'Status koreksi stok belum dapat dipastikan karena waktu tunggu habis. '
                  'Periksa riwayat operasi terlebih dahulu atau kirim ulang dengan data yang sama.'
            : failure.message;
        _ambiguousNetworkError = isAmbiguous;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final p = widget.product;

    return Card.outlined(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: _activeOperation != null,
        title: const Text(
          'Kondisi Barang & Penyesuaian Stok',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: const Text(
          'Tandai rusak, terima/keluarkan tidak layak jual, kembalikan ke layak jual, atau koreksi stok fisik.',
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: StockOperationType.values.map((op) {
                    final selected = _activeOperation == op;
                    return FilterChip(
                      selected: selected,
                      label: Text(op.displayLabel),
                      onSelected: _isSubmitting
                          ? null
                          : (_) => _selectOperation(op),
                    );
                  }).toList(),
                ),
                if (_activeOperation != null) ...[
                  const Divider(height: 24),
                  if (_activeOperation == StockOperationType.stockAdjustment)
                    _buildAdjustmentForm(theme, colorScheme, p)
                  else
                    _buildConditionForm(
                      theme,
                      colorScheme,
                      p,
                      _activeOperation!,
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(ColorScheme colorScheme) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _ambiguousNetworkError
            ? colorScheme.secondaryContainer
            : colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        _errorMessage!,
        style: TextStyle(
          color: _ambiguousNetworkError
              ? colorScheme.onSecondaryContainer
              : colorScheme.onErrorContainer,
        ),
      ),
    );
  }

  Widget _buildConditionForm(
    ThemeData theme,
    ColorScheme colorScheme,
    InventoryProduct p,
    StockOperationType op,
  ) {
    final qty = int.tryParse(_condQtyController.text.trim());
    final totalPcs = qty != null && qty >= 1
        ? (_condUnit == StockInputUnit.box ? qty * p.piecesPerBox : qty)
        : null;

    return Form(
      key: _condFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            op.displayLabel,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          if (_errorMessage != null) _buildErrorBanner(colorScheme),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 150,
                child: DropdownButtonFormField<StockInputUnit>(
                  initialValue: _condUnit,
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
                          if (v != null) setState(() => _condUnit = v);
                        },
                ),
              ),
              SizedBox(
                width: 170,
                child: TextFormField(
                  controller: _condQtyController,
                  enabled: !_isSubmitting,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Jumlah (${_condUnit.displayLabel})',
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final parsed = int.tryParse(v?.trim() ?? '');
                    if (parsed == null || parsed < 1 || parsed > 1000000) {
                      return 'Masukkan integer 1..1.000.000.';
                    }
                    return null;
                  },
                ),
              ),
            ],
          ),
          if (totalPcs != null) ...[
            const SizedBox(height: 8),
            Text(
              'Konversi: $totalPcs pcs (${p.piecesPerBox} pcs/dus) — '
              '${_buildConditionImpactMessage(p, op, totalPcs).replaceAll('\n', ' ')}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: _condReasonController,
            enabled: !_isSubmitting,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Alasan *',
              hintText: 'Contoh: Dus penyok di gudang',
              border: OutlineInputBorder(),
            ),
            validator: (v) {
              final text = v?.trim() ?? '';
              if (text.length < 3 || text.length > 500) {
                return 'Alasan wajib diisi (3–500 karakter).';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _condExtRefController,
            enabled: !_isSubmitting,
            decoration: const InputDecoration(
              labelText: 'Referensi Eksternal (Opsional)',
              border: OutlineInputBorder(),
            ),
            validator: (v) {
              if ((v?.trim().length ?? 0) > 120) {
                return 'Maksimal 120 karakter.';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: _isSubmitting ? null : _submitConditionOperation,
                child: Text(
                  _isSubmitting
                      ? 'Menyimpan...'
                      : 'Konfirmasi ${op.displayLabel}',
                ),
              ),
              TextButton(
                onPressed: _isSubmitting
                    ? null
                    : () => setState(() {
                        _activeOperation = null;
                        _errorMessage = null;
                      }),
                child: const Text('Batal'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAdjustmentForm(
    ThemeData theme,
    ColorScheme colorScheme,
    InventoryProduct p,
  ) {
    final systemBalance = _bucketBalance(p, _adjustBucket);
    final counted = int.tryParse(_adjustCountController.text.trim());
    final delta = (counted != null && counted >= 0)
        ? counted - systemBalance
        : null;

    return Form(
      key: _adjustFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Koreksi Stok Fisik',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          if (_errorMessage != null) _buildErrorBanner(colorScheme),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 210,
                child: DropdownButtonFormField<StockBucket>(
                  initialValue: _adjustBucket,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Kelompok Stok',
                    border: OutlineInputBorder(),
                  ),
                  items: StockBucket.values
                      .map(
                        (b) => DropdownMenuItem(
                          value: b,
                          child: Text(b.displayLabel),
                        ),
                      )
                      .toList(),
                  onChanged: _isSubmitting
                      ? null
                      : (v) {
                          if (v != null) setState(() => _adjustBucket = v);
                        },
                ),
              ),
              SizedBox(
                width: 210,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Saldo Sistem Saat Ini',
                    border: OutlineInputBorder(),
                  ),
                  child: Text('$systemBalance pcs'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _adjustCountController,
            enabled: !_isSubmitting,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Jumlah Fisik Hasil Hitung (pcs) *',
              border: OutlineInputBorder(),
            ),
            validator: (v) {
              final parsed = int.tryParse(v?.trim() ?? '');
              if (parsed == null || parsed < 0 || parsed > 100000000) {
                return 'Masukkan integer >= 0.';
              }
              return null;
            },
          ),
          if (delta != null) ...[
            const SizedBox(height: 8),
            Text(
              delta == 0
                  ? 'Selisih: 0 pcs (pemeriksaan tanpa pergerakan stok masuk/keluar)'
                  : 'Selisih: ${delta > 0 ? '+$delta' : '$delta'} pcs '
                        '($systemBalance -> $counted pcs)',
              style: theme.textTheme.bodySmall?.copyWith(
                color: delta == 0
                    ? colorScheme.onSurfaceVariant
                    : colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: _adjustReasonController,
            enabled: !_isSubmitting,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Alasan Koreksi *',
              hintText: 'Contoh: Stock opname rak A',
              border: OutlineInputBorder(),
            ),
            validator: (v) {
              final text = v?.trim() ?? '';
              if (text.length < 3 || text.length > 500) {
                return 'Alasan wajib diisi (3–500 karakter).';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _adjustExtRefController,
            enabled: !_isSubmitting,
            decoration: const InputDecoration(
              labelText: 'Referensi Eksternal (Opsional)',
              border: OutlineInputBorder(),
            ),
            validator: (v) {
              if ((v?.trim().length ?? 0) > 120) {
                return 'Maksimal 120 karakter.';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: _isSubmitting ? null : _submitAdjustment,
                child: Text(
                  _isSubmitting ? 'Menyimpan...' : 'Simpan Koreksi Stok',
                ),
              ),
              TextButton(
                onPressed: _isSubmitting
                    ? null
                    : () => setState(() {
                        _activeOperation = null;
                        _errorMessage = null;
                      }),
                child: const Text('Batal'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class StockOperationCard extends StatelessWidget {
  const StockOperationCard({required this.operation, super.key});

  final StockOperation operation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final op = operation;

    final bucketText = op.operationType.isTransfer
        ? 'Transfer Kondisi (Total fisik tetap)'
        : (op.stockBucket?.displayLabel ?? '-');

    final qtySummary = op.operationType == StockOperationType.stockAdjustment
        ? (op.noOp
              ? 'Selisih 0 pcs (tanpa pergerakan)'
              : 'Selisih ${(op.deltaPieces ?? 0) > 0 ? '+${op.deltaPieces}' : '${op.deltaPieces}'} pcs')
        : '${op.totalPieces ?? 0} pcs';

    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${op.operationType.displayLabel} • $qtySummary',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  op.operationNumber,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text('Kelompok: $bucketText'),
            if (op.operationType == StockOperationType.stockAdjustment &&
                op.systemBalanceBefore != null &&
                op.systemBalanceAfter != null)
              Text(
                'Saldo sistem: ${op.systemBalanceBefore} → ${op.systemBalanceAfter} pcs',
              ),
            if (op.movements.isNotEmpty) ...[
              const SizedBox(height: 6),
              ...op.movements.map(
                (m) => Padding(
                  padding: const EdgeInsets.only(left: 8, bottom: 2),
                  child: Text(
                    '• ${m.stockBucket.displayLabel}: '
                    '${m.quantityDelta >= 0 ? '+${m.quantityDelta}' : '${m.quantityDelta}'} pcs '
                    '(${m.balanceBefore} → ${m.balanceAfter} pcs)',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 4),
            Text('Alasan: ${op.reason}', style: theme.textTheme.bodySmall),
            Text(
              'Oleh ${op.actorName}'
              '${op.postedAt != null ? ' • ${op.postedAt!.toLocal()}' : ''}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
