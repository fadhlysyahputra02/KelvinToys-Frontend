import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/drafts/form_draft_coordinator.dart';
import '../../../core/drafts/local_draft_record.dart';
import '../../../core/drafts/widgets/form_draft_banner.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/recovery/recovery_repository.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/utils/idempotency_key.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/detail_label_value_row.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/returns_repository.dart';
import '../domain/sales_return.dart';

class ReturnCreatePage extends ConsumerStatefulWidget {
  const ReturnCreatePage({
    required this.saleId,
    this.preferredDraftId,
    super.key,
  });

  final int saleId;
  final String? preferredDraftId;

  @override
  ConsumerState<ReturnCreatePage> createState() => _ReturnCreatePageState();
}

class _ReturnCreatePageState extends ConsumerState<ReturnCreatePage> {
  final _formKey = GlobalKey<FormState>();
  final _reasonController = TextEditingController();
  final _notesController = TextEditingController();
  final Map<int, TextEditingController> _qtyControllers =
      <int, TextEditingController>{};

  ReturnableSaleSummary? _sale;
  ReturnPreview? _preview;
  bool _isLoading = true;
  bool _isPreviewing = false;
  bool _isSubmitting = false;
  bool _goodsReceivedConfirmed = false;
  bool _isAmbiguousTimeout = false;
  ApiFailure? _loadError;
  ApiFailure? _previewError;
  ApiFailure? _submitError;

  Timer? _previewDebounce;
  int _previewEpoch = 0;
  int? _activeUserId;

  String? _idempotencyKey;
  String? _idempotencySignature;
  late final FormDraftCoordinator _draftCoordinator;

  @override
  void initState() {
    super.initState();
    final auth = ref.read(authControllerProvider);
    _activeUserId = auth is AuthAuthenticated ? auth.user.id : null;
    _draftCoordinator = FormDraftCoordinator.of(
      context,
      formType: DraftFormType.returnCreate,
      resourceId: widget.saleId,
      preferredDraftId: widget.preferredDraftId,
    )..attachPayloadBuilder(_buildDraftPayload);
    Future.microtask(_loadReturnable);
  }

  ({
    Map<String, dynamic> fields,
    Map<String, dynamic>? versionSnapshot,
    String? summaryTitle,
  })
  _buildDraftPayload() {
    final qtyMap = <String, String>{
      for (final entry in _qtyControllers.entries)
        '${entry.key}': entry.value.text,
    };
    return (
      fields: <String, dynamic>{
        'reason': _reasonController.text,
        'notes': _notesController.text,
        'goods_received_confirmed': _goodsReceivedConfirmed,
        'qtys': qtyMap,
      },
      versionSnapshot: _preview == null
          ? null
          : <String, dynamic>{
              'preview_fingerprint': _preview!.previewFingerprint,
            },
      summaryTitle: _sale?.saleNumber ?? 'Penjualan #${widget.saleId}',
    );
  }

  Future<void> _applyRecoveredDraft(LocalDraftRecord record) async {
    final f = record.fields;
    setState(() {
      _reasonController.text = (f['reason'] as String?) ?? '';
      _notesController.text = (f['notes'] as String?) ?? '';
      _goodsReceivedConfirmed = f['goods_received_confirmed'] == true;
      final rawQtys = f['qtys'];
      if (rawQtys is Map) {
        for (final entry in rawQtys.entries) {
          final id = int.tryParse(entry.key.toString());
          if (id != null && _qtyControllers.containsKey(id)) {
            _qtyControllers[id]!.text = entry.value?.toString() ?? '0';
          }
        }
      }
      _submitError = null;
    });
    if (record.pendingOperation?.idempotencyKey != null) {
      _idempotencyKey = record.pendingOperation!.idempotencyKey;
      _idempotencySignature = null;
    }
    await _fetchPreview();
    if (_preview != null) {
      _draftCoordinator.evaluateServerSnapshotDrift(
        savedSnapshot: record.versionSnapshot,
        latestServerSnapshot: <String, dynamic>{
          'preview_fingerprint': _preview!.previewFingerprint,
        },
      );
    }
  }

  @override
  void dispose() {
    _draftCoordinator.dispose();
    _previewDebounce?.cancel();
    _reasonController.dispose();
    _notesController.dispose();
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadReturnable({bool isRefresh = false}) async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated) return;
    final userId = auth.user.id;

    setState(() {
      // Refresh tidak mengosongkan form menjadi spinner penuh:
      // qty/alasan/catatan yang sudah diisi tetap tampil.
      if (!isRefresh || _sale == null) {
        _isLoading = true;
      }
      _loadError = null;
    });

    try {
      final sale = await ref
          .read(returnsRepositoryProvider)
          .fetchSaleReturnable(widget.saleId);
      final latest = ref.read(authControllerProvider);
      if (!mounted ||
          latest is! AuthAuthenticated ||
          latest.user.id != userId) {
        return;
      }

      for (final item in sale.items) {
        _qtyControllers.putIfAbsent(
          item.saleItemId,
          () => TextEditingController(text: '0'),
        );
      }

      setState(() {
        _sale = sale;
        _isLoading = false;
      });
      if (isRefresh) {
        await _fetchPreview();
      } else {
        await _draftCoordinator.checkForRecoverableDraft();
      }
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _loadError = failure;
        _isLoading = false;
      });
    }
  }

  /// Pull-to-refresh / ikon refresh app bar.
  Future<void> _refreshPage() async {
    if (_isSubmitting || _isPreviewing) return;
    await _loadReturnable(isRefresh: true);
  }

  List<Map<String, dynamic>> _selectedReturnItems() {
    final sale = _sale;
    if (sale == null) return const <Map<String, dynamic>>[];
    final items = <Map<String, dynamic>>[];
    for (final item in sale.items) {
      final raw = _qtyControllers[item.saleItemId]?.text.trim() ?? '0';
      final qty = int.tryParse(raw) ?? 0;
      if (qty > 0) {
        items.add(<String, dynamic>{
          'sale_item_id': item.saleItemId,
          'return_pieces': qty,
        });
      }
    }
    return items;
  }

  void _onQtyChanged() {
    _previewDebounce?.cancel();
    setState(() {
      _preview = null;
      _previewError = null;
      _submitError = null;
      _isAmbiguousTimeout = false;
    });
    final selected = _selectedReturnItems();
    if (selected.isEmpty) return;

    _previewDebounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) {
        _fetchPreview();
        _draftCoordinator.scheduleAutosave();
      }
    });
  }

  Future<void> _fetchPreview() async {
    final sale = _sale;
    if (sale == null) return;
    final items = _selectedReturnItems();
    if (items.isEmpty) {
      setState(() {
        _preview = null;
        _previewError = null;
      });
      return;
    }

    for (final item in sale.items) {
      final qty =
          int.tryParse(_qtyControllers[item.saleItemId]?.text.trim() ?? '0') ??
          0;
      if (qty > item.remainingReturnablePieces) {
        setState(() {
          _preview = null;
          _previewError = ValidationFailure(
            message:
                'Qty retur ${item.productName} melebihi sisa dapat diretur (${item.remainingReturnablePieces} pcs).',
          );
        });
        return;
      }
    }

    final epoch = ++_previewEpoch;
    setState(() {
      _isPreviewing = true;
      _previewError = null;
    });

    try {
      final preview = await ref
          .read(returnsRepositoryProvider)
          .previewReturn(saleId: widget.saleId, items: items);
      if (!mounted || epoch != _previewEpoch) return;
      setState(() {
        _preview = preview;
        _isPreviewing = false;
      });
    } on ApiFailure catch (failure) {
      if (!mounted || epoch != _previewEpoch) return;
      setState(() {
        _preview = null;
        _previewError = failure;
        _isPreviewing = false;
      });
    }
  }

  String _currentPayloadSignature(List<Map<String, dynamic>> items) {
    final itemSig = items
        .map((e) => '${e['sale_item_id']}:${e['return_pieces']}')
        .join(',');
    return '${widget.saleId}|${_preview?.previewFingerprint ?? ''}|'
        '${_reasonController.text.trim()}|${_notesController.text.trim()}|$itemSig';
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_draftCoordinator.hasUnreviewedServerDrift) {
      setState(() {
        _submitError = const ValidationFailure(
          message: 'Preview retur berubah di server sejak draft dibuat. Tandai sudah meninjau perubahan sebelum melanjutkan.',
        );
      });
      return;
    }

    final items = _selectedReturnItems();
    if (items.isEmpty) {
      setState(() {
        _submitError = const ValidationFailure(
          message: 'Masukkan minimal 1 item dengan qty retur lebih dari 0 pcs.',
        );
      });
      return;
    }

    if (_preview == null) {
      await _fetchPreview();
      if (_preview == null) return;
    }

    if (!_goodsReceivedConfirmed) {
      setState(() {
        _submitError = const ValidationFailure(
          message:
              'Centang konfirmasi "Barang sudah diterima" terlebih dahulu.',
        );
      });
      return;
    }

    final preview = _preview!;
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Konfirmasi Penerimaan Retur'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DetailLabelValueRow(
              label: 'Penjualan',
              value: _sale?.saleNumber ?? '-',
            ),
            DetailLabelValueRow(
              label: 'Total barang diretur',
              value: '${preview.totalReturnedPieces} pcs',
            ),
            DetailLabelValueRow(
              label: 'Total pengembalian uang bersih',
              value: DecimalPrice.formatIdr(preview.refundDue),
              valueStyle: const TextStyle(fontWeight: FontWeight.bold),
              bottomPadding: 0,
            ),
            const SizedBox(height: 12),
            const Text(
              'Dokumen retur yang sudah diposting tidak dapat diubah atau dihapus. '
              'Penjualan dan invoice asal tidak berubah.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Posting Retur'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final signature = _currentPayloadSignature(items);
    if (_idempotencyKey == null || _idempotencySignature != signature) {
      _idempotencyKey = 'rtn-${IdempotencyKey.generateUuidV4()}';
      _idempotencySignature = signature;
    }

    final prep = await _draftCoordinator.prepareMutation(
      operationName: RecoveryOperationType.returnsCreate.apiValue,
      supportsRecoveryLookup: true,
      supportsSafeIdempotentReplay: true,
      idempotencyKey: _idempotencyKey,
      canonicalPayload: <String, dynamic>{
        'sale_id': widget.saleId,
        'preview_fingerprint': preview.previewFingerprint,
        'reason': _reasonController.text.trim(),
        'notes': _notesController.text.trim(),
        'items': items,
      },
    );
    if (!mounted) return;
    if (!prep.canProceed) {
      setState(() {
        _submitError = ValidationFailure(message: prep.blockedMessage!);
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submitError = null;
      _isAmbiguousTimeout = false;
    });

    try {
      final created = await ref
          .read(returnsRepositoryProvider)
          .createReturn(
            saleId: widget.saleId,
            idempotencyKey: _idempotencyKey!,
            previewFingerprint: preview.previewFingerprint,
            reason: _reasonController.text.trim(),
            notes: _notesController.text.trim(),
            items: items,
          );
      if (!mounted) return;
      await _draftCoordinator.markSubmitSucceededAndClearDraft();
      if (!mounted) return;
      context.pushReplacement(AppRoutes.adminReturnDetail(created.id));
    } on ReturnPreviewStaleFailure catch (failure) {
      if (!mounted) return;
      ReturnPreview? latestPreview;
      final rawPreview = failure.details?['preview'];
      if (rawPreview is Map<String, dynamic>) {
        try {
          latestPreview = ReturnPreview.fromJson(rawPreview);
        } catch (_) {}
      }
      _idempotencyKey = null;
      _idempotencySignature = null;
      setState(() {
        _isSubmitting = false;
        _submitError = failure;
        if (latestPreview != null) {
          _preview = latestPreview;
        }
      });
      await _loadReturnable();
    } on NetworkConnectionFailure catch (failure) {
      if (!mounted) return;
      const msg =
          'Hasil retur belum dapat dipastikan karena koneksi terputus/timeout. '
          'Periksa status retur terlebih dahulu atau kirim ulang dengan key sama.';
      await _draftCoordinator.markMutationAmbiguous(errorMessage: msg);
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitError = failure;
        _isAmbiguousTimeout = true;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _draftCoordinator.markMutationRejected(failure.message);
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitError = failure;
      });
    }
  }

  Future<void> _checkExistingReturnsAfterTimeout() async {
    try {
      final result = await ref
          .read(returnsRepositoryProvider)
          .fetchReturns(saleId: widget.saleId, includeAdminCostFields: true);
      if (!mounted) return;
      if (result.items.isNotEmpty) {
        final latest = result.items.first;
        AppSnackBar.showInfo(
          'Ditemukan retur terbaru: ${latest.returnNumber}. Membuka detail retur...',
          context: context,
        );
        context.pushReplacement(AppRoutes.adminReturnDetail(latest.id));
      } else {
        AppSnackBar.showInfo(
          'Belum ada retur baru tercatat untuk penjualan ini. Anda dapat mencoba kirim ulang.',
          context: context,
        );
      }
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      AppSnackBar.showError(failure.message, context: context);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      if (next is! AuthAuthenticated || next.user.id != _activeUserId) {
        if (mounted) context.go(AppRoutes.login);
      }
    });

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 960,
          onRefresh: _refreshPage,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Retur Barang Penjualan',
                onBack: () => context.canPop()
                    ? context.pop()
                    : context.go(AppRoutes.adminSaleDetail(widget.saleId)),
              ),
              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_loadError != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(
                          Icons.error_outline,
                          size: 42,
                          color: colorScheme.error,
                        ),
                        const SizedBox(height: 12),
                        Text(_loadError!.message, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _loadReturnable,
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                _buildForm(theme, colorScheme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildForm(ThemeData theme, ColorScheme colorScheme) {
    final sale = _sale!;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormDraftBanner(
            coordinator: _draftCoordinator,
            onRestoreDraft: _applyRecoveredDraft,
            onOpenVerifiedResult: (lookup) async {
              await _draftCoordinator.markSubmitSucceededAndClearDraft();
              if (!mounted) return;
              if (lookup.resourceId != null) {
                context.pushReplacement(
                  AppRoutes.adminReturnDetail(lookup.resourceId!),
                );
              } else {
                await _checkExistingReturnsAfterTimeout();
              }
            },
            onRetryWithSameKey: _isSubmitting ? null : _submit,
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sale.saleNumber,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  DetailLabelValueRow(
                    label: 'Pelanggan',
                    value: sale.customerName,
                  ),
                  if (sale.salesOwnerName != null)
                    DetailLabelValueRow(
                      label: 'Sales Asal',
                      value: sale.salesOwnerName!,
                    ),
                  DetailLabelValueRow(
                    label: 'Net Penjualan',
                    value: DecimalPrice.formatIdr(sale.netSales),
                    labelStyle: theme.textTheme.bodySmall,
                    valueStyle: theme.textTheme.bodySmall,
                  ),
                  DetailLabelValueRow(
                    label: 'Sudah Diretur',
                    value: DecimalPrice.formatIdr(sale.postedReturnValue),
                    labelStyle: theme.textTheme.bodySmall,
                    valueStyle: theme.textTheme.bodySmall,
                    bottomPadding: 0,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Item Penjualan (Input Retur dalam PCS)',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Penjualan dus dapat diretur sebagian dalam satuan pcs. '
                    'Nilai pengembalian uang mengikuti harga net transaksi asal setelah diskon.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (sale.items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Tidak ada item yang tersedia untuk diretur pada penjualan ini.',
                      ),
                    )
                  else
                    ...sale.items.map((item) => _buildItemRow(item, theme)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _reasonController,
                    enabled: !_isSubmitting,
                    onChanged: (_) => _draftCoordinator.scheduleAutosave(),
                    decoration: const InputDecoration(
                      labelText: 'Alasan Retur *',
                      hintText: 'Contoh: Rusak 1 pcs saat pengiriman',
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Alasan retur wajib diisi.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _notesController,
                    enabled: !_isSubmitting,
                    onChanged: (_) => _draftCoordinator.scheduleAutosave(),
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Catatan Gudang (Opsional)',
                    ),
                  ),
                  if (_isPreviewing) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(minHeight: 3),
                  ],
                ],
              ),
            ),
          ),
          if (_previewError != null) ...[
            const SizedBox(height: 12),
            Card(
              color: colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  _previewError!.message,
                  style: TextStyle(color: colorScheme.onErrorContainer),
                ),
              ),
            ),
          ],
          if (_preview != null) ...[
            const SizedBox(height: 12),
            _buildPreviewCard(_preview!, theme, colorScheme),
          ],
          if (_submitError != null) ...[
            const SizedBox(height: 12),
            Card(
              color: colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _submitError!.message,
                      style: TextStyle(color: colorScheme.onErrorContainer),
                    ),
                    if (_isAmbiguousTimeout) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _checkExistingReturnsAfterTimeout,
                        icon: const Icon(Icons.search),
                        label: const Text('Periksa Status Retur'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          CheckboxListTile(
            value: _goodsReceivedConfirmed,
            onChanged: _isSubmitting
                ? null
                : (v) {
                    setState(() => _goodsReceivedConfirmed = v ?? false);
                    _draftCoordinator.scheduleAutosave();
                  },
            title: const Text('Barang sudah diterima di gudang'),
            subtitle: const Text(
              'Barang retur akan masuk ke stok menunggu pemeriksaan (pending inspection).',
            ),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          const SizedBox(height: 12),
          const FormOfflineSubmitHint(),
          FilledButton.icon(
            onPressed: _isSubmitting || _isPreviewing ? null : _submit,
            icon: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.assignment_return),
            label: Text(_isSubmitting ? 'Menyimpan Retur...' : 'Simpan Retur'),
          ),
        ],
      ),
    );
  }

  Widget _buildItemRow(ReturnableSaleItem item, ThemeData theme) {
    final controller = _qtyControllers[item.saleItemId]!;
    final canReturn = item.remainingReturnablePieces > 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${item.itemCode} — ${item.productName}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  'Asal: ${item.originSnapshotLabel} • Net baris: ${DecimalPrice.formatIdr(item.netLineAmount)}',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  'Terjual: ${item.soldPieces} pcs • Sudah diretur: ${item.previouslyReturnedPieces} pcs • '
                  'Sisa dapat diretur: ${item.remainingReturnablePieces} pcs',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 110,
            child: TextFormField(
              controller: controller,
              enabled: canReturn && !_isSubmitting,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => _onQtyChanged(),
              decoration: const InputDecoration(
                labelText: 'Retur (pcs)',
                isDense: true,
              ),
              validator: (value) {
                final qty = int.tryParse(value?.trim() ?? '0') ?? 0;
                if (qty < 0) return 'Minimal 0';
                if (qty > item.remainingReturnablePieces) {
                  return 'Maks ${item.remainingReturnablePieces}';
                }
                return null;
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewCard(
    ReturnPreview preview,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return Card(
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Preview Retur (Backend Authoritative)',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            ...preview.lines.map(
              (line) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${line.itemCode} — ${line.productName} (${line.returnPieces} pcs)',
                      ),
                    ),
                    Text(
                      DecimalPrice.formatIdr(line.netRefundAmount),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(),
            _PreviewRow(
              label: 'Total Barang Diretur',
              value: '${preview.totalReturnedPieces} pcs',
            ),
            _PreviewRow(
              label: 'Gross Retur',
              value: DecimalPrice.formatIdr(preview.grossReturnTotal),
            ),
            _PreviewRow(
              label: 'Alokasi Diskon Asal',
              value:
                  '-${DecimalPrice.formatIdr(preview.discountAllocatedTotal)}',
            ),
            if (preview.costReversalTotal != null)
              _PreviewRow(
                label: 'Pengurang modal karena retur',
                value: DecimalPrice.formatIdr(preview.costReversalTotal!),
              ),
            const SizedBox(height: 4),
            _PreviewRow(
              label: 'Total Pengembalian Uang Bersih',
              value: DecimalPrice.formatIdr(preview.refundDue),
              bold: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({
    required this.label,
    required this.value,
    this.bold = false,
  });

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = bold ? const TextStyle(fontWeight: FontWeight.bold) : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text(value, style: style),
        ],
      ),
    );
  }
}
