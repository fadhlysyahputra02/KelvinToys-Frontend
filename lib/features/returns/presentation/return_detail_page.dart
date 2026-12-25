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
import '../../../core/utils/idr_input_formatter.dart';
import '../../../core/utils/idempotency_key.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/detail_label_value_row.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/returns_repository.dart';
import '../domain/sales_return.dart';

class ReturnDetailPage extends ConsumerStatefulWidget {
  const ReturnDetailPage({
    required this.returnId,
    this.preferredDraftId,
    super.key,
  });

  final int returnId;
  final String? preferredDraftId;

  @override
  ConsumerState<ReturnDetailPage> createState() => _ReturnDetailPageState();
}

class _ReturnDetailPageState extends ConsumerState<ReturnDetailPage> {
  SalesReturn? _returnData;
  bool _isLoading = true;
  ApiFailure? _loadError;
  int? _activeUserId;

  // Section A: Refund state
  RefundMethod _refundMethod = RefundMethod.cash;
  final _cashController = TextEditingController();
  final _transferController = TextEditingController();
  final _transferRefController = TextEditingController();
  final _refundNotesController = TextEditingController();
  bool _isSettlingRefund = false;
  bool _refundAmbiguousTimeout = false;
  ApiFailure? _refundError;
  String? _refundIdempotencyKey;
  String? _refundIdempotencySig;

  // Section B: Inspection state
  final Map<int, TextEditingController> _sellableControllers =
      <int, TextEditingController>{};
  final Map<int, TextEditingController> _unsellableControllers =
      <int, TextEditingController>{};
  final Map<int, TextEditingController> _condNotesControllers =
      <int, TextEditingController>{};
  final _inspectNotesController = TextEditingController();
  bool _isInspecting = false;
  bool _inspectAmbiguousTimeout = false;
  ApiFailure? _inspectError;
  String? _inspectIdempotencyKey;
  String? _inspectIdempotencySig;
  late final FormDraftCoordinator _refundCoordinator;
  late final FormDraftCoordinator _inspectCoordinator;

  @override
  void initState() {
    super.initState();
    final auth = ref.read(authControllerProvider);
    _activeUserId = auth is AuthAuthenticated ? auth.user.id : null;
    _refundCoordinator = FormDraftCoordinator.of(
      context,
      formType: DraftFormType.returnRefund,
      resourceId: widget.returnId,
      preferredDraftId: widget.preferredDraftId,
    )..attachPayloadBuilder(_buildRefundDraftPayload);
    _inspectCoordinator = FormDraftCoordinator.of(
      context,
      formType: DraftFormType.returnInspect,
      resourceId: widget.returnId,
      preferredDraftId: widget.preferredDraftId,
    )..attachPayloadBuilder(_buildInspectDraftPayload);
    Future.microtask(_loadDetail);
  }

  ({
    Map<String, dynamic> fields,
    Map<String, dynamic>? versionSnapshot,
    String? summaryTitle,
  })
  _buildRefundDraftPayload() {
    final r = _returnData;
    return (
      fields: <String, dynamic>{
        'refund_method': _refundMethod.name,
        'cash_amount': _cashController.text,
        'transfer_amount': _transferController.text,
        'transfer_reference': _transferRefController.text,
        'notes': _refundNotesController.text,
      },
      versionSnapshot: r == null
          ? null
          : <String, dynamic>{'version': r.version},
      summaryTitle: r?.returnNumber ?? 'Retur #${widget.returnId}',
    );
  }

  ({
    Map<String, dynamic> fields,
    Map<String, dynamic>? versionSnapshot,
    String? summaryTitle,
  })
  _buildInspectDraftPayload() {
    final r = _returnData;
    final itemsMap = <String, Map<String, String>>{
      for (final item in r?.items ?? const <SalesReturnItem>[])
        '${item.id}': <String, String>{
          'sellable': _sellableControllers[item.id]?.text ?? '0',
          'unsellable': _unsellableControllers[item.id]?.text ?? '0',
          'notes': _condNotesControllers[item.id]?.text ?? '',
        },
    };
    return (
      fields: <String, dynamic>{
        'notes': _inspectNotesController.text,
        'items': itemsMap,
      },
      versionSnapshot: r == null
          ? null
          : <String, dynamic>{'version': r.version},
      summaryTitle: r?.returnNumber ?? 'Retur #${widget.returnId}',
    );
  }

  void _applyRecoveredRefundDraft(LocalDraftRecord record) {
    final f = record.fields;
    final rawMethod = f['refund_method'] as String?;
    final parsedMethod = RefundMethod.values
        .where((m) => m.name == rawMethod)
        .firstOrNull;
    setState(() {
      if (parsedMethod != null) _refundMethod = parsedMethod;
      _cashController.text = formatMoneyDraftForInput(
        (f['cash_amount'] as String?) ?? '',
      );
      _transferController.text = formatMoneyDraftForInput(
        (f['transfer_amount'] as String?) ?? '',
      );
      _transferRefController.text = (f['transfer_reference'] as String?) ?? '';
      _refundNotesController.text = (f['notes'] as String?) ?? '';
      _refundError = null;
    });
    if (record.pendingOperation?.idempotencyKey != null) {
      _refundIdempotencyKey = record.pendingOperation!.idempotencyKey;
      _refundIdempotencySig = null;
    }
    if (_returnData != null) {
      _refundCoordinator.evaluateServerSnapshotDrift(
        savedSnapshot: record.versionSnapshot,
        latestServerSnapshot: <String, dynamic>{
          'version': _returnData!.version,
        },
      );
    }
  }

  void _applyRecoveredInspectDraft(LocalDraftRecord record) {
    final f = record.fields;
    setState(() {
      _inspectNotesController.text = (f['notes'] as String?) ?? '';
      final rawItems = f['items'];
      if (rawItems is Map) {
        for (final entry in rawItems.entries) {
          final id = int.tryParse(entry.key.toString());
          if (id != null && entry.value is Map) {
            final m = Map<String, dynamic>.from(entry.value as Map);
            _sellableControllers[id]?.text = m['sellable']?.toString() ?? '0';
            _unsellableControllers[id]?.text =
                m['unsellable']?.toString() ?? '0';
            _condNotesControllers[id]?.text = m['notes']?.toString() ?? '';
          }
        }
      }
      _inspectError = null;
    });
    if (record.pendingOperation?.idempotencyKey != null) {
      _inspectIdempotencyKey = record.pendingOperation!.idempotencyKey;
      _inspectIdempotencySig = null;
    }
    if (_returnData != null) {
      _inspectCoordinator.evaluateServerSnapshotDrift(
        savedSnapshot: record.versionSnapshot,
        latestServerSnapshot: <String, dynamic>{
          'version': _returnData!.version,
        },
      );
    }
  }

  @override
  void dispose() {
    _refundCoordinator.dispose();
    _inspectCoordinator.dispose();
    _cashController.dispose();
    _transferController.dispose();
    _transferRefController.dispose();
    _refundNotesController.dispose();
    _inspectNotesController.dispose();
    for (final c in _sellableControllers.values) {
      c.dispose();
    }
    for (final c in _unsellableControllers.values) {
      c.dispose();
    }
    for (final c in _condNotesControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadDetail({bool preserveInputs = false}) async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated) return;
    final userId = auth.user.id;
    final isAdmin = auth.user.role == UserRole.administrator;

    setState(() {
      _isLoading = _returnData == null;
      _loadError = null;
    });

    try {
      final data = await ref
          .read(returnsRepositoryProvider)
          .fetchReturnDetail(widget.returnId, includeAdminCostFields: isAdmin);
      final latest = ref.read(authControllerProvider);
      if (!mounted ||
          latest is! AuthAuthenticated ||
          latest.user.id != userId) {
        return;
      }
      _syncControllersFromReturn(data, preserveInputs: preserveInputs);
      setState(() {
        _returnData = data;
        _isLoading = false;
      });
      if (isAdmin && !preserveInputs) {
        await _refundCoordinator.checkForRecoverableDraft();
        await _inspectCoordinator.checkForRecoverableDraft();
      }
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _loadError = failure;
        _isLoading = false;
      });
    }
  }

  void _syncControllersFromReturn(
    SalesReturn data, {
    required bool preserveInputs,
  }) {
    if (!preserveInputs) {
      _applyRefundMethodDefaults(data.refundDue, _refundMethod);
    }
    for (final item in data.items) {
      if (!_sellableControllers.containsKey(item.id)) {
        _sellableControllers[item.id] = TextEditingController(text: '0');
        _unsellableControllers[item.id] = TextEditingController(text: '0');
        _condNotesControllers[item.id] = TextEditingController();
      } else if (!preserveInputs) {
        _sellableControllers[item.id]!.text = '0';
        _unsellableControllers[item.id]!.text = '0';
        _condNotesControllers[item.id]!.clear();
      }
    }
  }

  void _applyRefundMethodDefaults(String refundDue, RefundMethod method) {
    final formatted = DecimalPrice.formatForInput(refundDue);
    switch (method) {
      case RefundMethod.cash:
        _cashController.text = formatted;
        _transferController.text = '0';
        break;
      case RefundMethod.transfer:
        _cashController.text = '0';
        _transferController.text = formatted;
        break;
      case RefundMethod.mixed:
        if (_cashController.text.trim().isEmpty) _cashController.text = '0';
        if (_transferController.text.trim().isEmpty) {
          _transferController.text = '0';
        }
        break;
    }
  }

  Future<void> _submitRefund() async {
    final r = _returnData;
    if (r == null || _isSettlingRefund) return;

    final cash = _refundMethod == RefundMethod.transfer
        ? '0.00'
        : DecimalPrice.normalizeInput(_cashController.text);
    final transfer = _refundMethod == RefundMethod.cash
        ? '0.00'
        : DecimalPrice.normalizeInput(_transferController.text);

    if (cash == null || transfer == null) {
      setState(() {
        _refundError = const ValidationFailure(
          message: 'Format nominal tunai atau transfer tidak valid.',
        );
      });
      return;
    }

    final sum = DecimalPrice.sumDecimals([cash, transfer]);
    if (DecimalPrice.compareDecimals(sum, r.refundDue) != 0) {
      setState(() {
        _refundError = ValidationFailure(
          message:
              'Total tunai + transfer (${DecimalPrice.formatIdr(sum)}) harus sama persis dengan nominal pengembalian uang (${DecimalPrice.formatIdr(r.refundDue)}).',
        );
      });
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Konfirmasi Catat Pengembalian Uang'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DetailLabelValueRow(
              label: 'Metode',
              value: _refundMethod.displayLabel,
            ),
            if (!DecimalPrice.isZero(cash))
              DetailLabelValueRow(
                label: 'Tunai',
                value: DecimalPrice.formatIdr(cash),
              ),
            if (!DecimalPrice.isZero(transfer))
              DetailLabelValueRow(
                label: 'Transfer',
                value: DecimalPrice.formatIdr(transfer),
                bottomPadding: 0,
              ),
            const SizedBox(height: 12),
            const Text(
              'Pastikan uang sudah dikembalikan kepada pelanggan. '
              'Aplikasi hanya mencatat pengembalian uang, tidak mengirim uang otomatis.',
              style: TextStyle(fontWeight: FontWeight.w600),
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
            child: const Text('Catat Pengembalian Uang'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final sig =
        '${r.id}|${r.version}|$cash|$transfer|${_transferRefController.text.trim()}|${_refundNotesController.text.trim()}';
    if (_refundIdempotencyKey == null || _refundIdempotencySig != sig) {
      _refundIdempotencyKey = 'rfd-${IdempotencyKey.generateUuidV4()}';
      _refundIdempotencySig = sig;
    }
    if (_refundCoordinator.hasUnreviewedServerDrift) {
      setState(() {
        _refundError = const ValidationFailure(
          message: 'Data retur berubah di server sejak draft dibuat. Tandai sudah meninjau perubahan sebelum menyimpan pengembalian uang.',
        );
      });
      return;
    }

    final prep = await _refundCoordinator.prepareMutation(
      operationName: RecoveryOperationType.returnsRefund.apiValue,
      supportsRecoveryLookup: true,
      supportsSafeIdempotentReplay: true,
      idempotencyKey: _refundIdempotencyKey,
      canonicalPayload: <String, dynamic>{
        'return_id': r.id,
        'expected_version': r.version,
        'cash_amount': cash,
        'transfer_amount': transfer,
        'transfer_reference': _transferRefController.text.trim(),
        'notes': _refundNotesController.text.trim(),
      },
      resourceVersionAtAttempt: r.version,
      cashOrRefundHandedOverFlag: true,
    );
    if (!mounted) return;
    if (!prep.canProceed) {
      setState(() {
        _refundError = ValidationFailure(message: prep.blockedMessage!);
      });
      return;
    }

    setState(() {
      _isSettlingRefund = true;
      _refundError = null;
      _refundAmbiguousTimeout = false;
    });

    try {
      final updated = await ref
          .read(returnsRepositoryProvider)
          .settleRefund(
            returnId: r.id,
            idempotencyKey: _refundIdempotencyKey!,
            expectedVersion: r.version,
            cashAmount: cash,
            transferAmount: transfer,
            transferReference: _transferRefController.text,
            notes: _refundNotesController.text,
          );
      if (!mounted) return;
      _refundIdempotencyKey = null;
      _refundIdempotencySig = null;
      await _refundCoordinator.markSubmitSucceededAndClearDraft();
      if (!mounted) return;
      _syncControllersFromReturn(updated, preserveInputs: true);
      setState(() {
        _returnData = updated;
        _isSettlingRefund = false;
      });
    } on NetworkConnectionFailure catch (failure) {
      if (!mounted) return;
      const msg =
          'Hasil pencatatan pengembalian uang belum dapat dipastikan. Karena Anda sudah mengonfirmasi uang dikembalikan, JANGAN menyerahkan uang lagi sebelum memeriksa status pengembalian uang di server.';
      await _refundCoordinator.markMutationAmbiguous(
        errorMessage: msg,
        cashOrRefundHandedOverFlag: true,
      );
      if (!mounted) return;
      setState(() {
        _isSettlingRefund = false;
        _refundError = failure;
        _refundAmbiguousTimeout = true;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _refundCoordinator.markMutationRejected(failure.message);
      if (!mounted) return;
      setState(() {
        _isSettlingRefund = false;
        _refundError = failure;
      });
    }
  }

  Future<void> _submitInspection() async {
    final r = _returnData;
    if (r == null || _isInspecting) return;

    final payloadItems = <Map<String, dynamic>>[];
    final summaryLines = <String>[];

    for (final item in r.items) {
      if (item.pendingInspectionPieces <= 0) continue;
      final sellable =
          int.tryParse(_sellableControllers[item.id]?.text.trim() ?? '0') ?? 0;
      final unsellable =
          int.tryParse(_unsellableControllers[item.id]?.text.trim() ?? '0') ??
          0;
      if (sellable < 0 || unsellable < 0) {
        setState(() {
          _inspectError = const ValidationFailure(
            message: 'Jumlah pemeriksaan tidak boleh negatif.',
          );
        });
        return;
      }
      if (sellable + unsellable > item.pendingInspectionPieces) {
        setState(() {
          _inspectError = ValidationFailure(
            message:
                '${item.productName}: jumlah layak + tidak layak (${sellable + unsellable}) melebihi sisa pending (${item.pendingInspectionPieces} pcs).',
          );
        });
        return;
      }
      if (sellable + unsellable > 0) {
        final note = _condNotesControllers[item.id]?.text.trim() ?? '';
        payloadItems.add(<String, dynamic>{
          'sales_return_item_id': item.id,
          'sellable_pieces': sellable,
          'unsellable_pieces': unsellable,
          if (note.isNotEmpty) 'condition_notes': note,
        });
        summaryLines.add(
          '${item.itemCode}: Layak jual +$sellable pcs, Tidak layak +$unsellable pcs'
          '${!item.isProductActive ? ' (produk nonaktif tetap nonaktif)' : ''}',
        );
      }
    }

    if (payloadItems.isEmpty) {
      setState(() {
        _inspectError = const ValidationFailure(
          message: 'Masukkan minimal 1 pcs pada kolom Layak Jual atau Tidak Layak Jual.',
        );
      });
      return;
    }

    if (_inspectNotesController.text.trim().isEmpty) {
      setState(() {
        _inspectError = const ValidationFailure(
          message: 'Catatan pemeriksaan umum wajib diisi.',
        );
      });
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Konfirmasi Pemeriksaan Barang'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Efek stok dari pemeriksaan ini:'),
            const SizedBox(height: 8),
            ...summaryLines.map(Text.new),
            const SizedBox(height: 12),
            const Text(
              'Catatan pemeriksaan bersifat final dan tidak dapat diubah setelah disimpan.',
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
            child: const Text('Simpan Pemeriksaan'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final itemSig = payloadItems
        .map(
          (e) =>
              '${e['sales_return_item_id']}:${e['sellable_pieces']}:${e['unsellable_pieces']}:${e['condition_notes'] ?? ''}',
        )
        .join('|');
    final sig =
        '${r.id}|${r.version}|${_inspectNotesController.text.trim()}|$itemSig';
    if (_inspectIdempotencyKey == null || _inspectIdempotencySig != sig) {
      _inspectIdempotencyKey = 'insp-${IdempotencyKey.generateUuidV4()}';
      _inspectIdempotencySig = sig;
    }
    if (_inspectCoordinator.hasUnreviewedServerDrift) {
      setState(() {
        _inspectError = const ValidationFailure(
          message: 'Versi data retur berubah di server sejak draft dibuat. Tandai sudah meninjau perubahan sebelum menyimpan pemeriksaan.',
        );
      });
      return;
    }

    final prep = await _inspectCoordinator.prepareMutation(
      operationName: RecoveryOperationType.returnsInspect.apiValue,
      supportsRecoveryLookup: true,
      supportsSafeIdempotentReplay: true,
      idempotencyKey: _inspectIdempotencyKey,
      canonicalPayload: <String, dynamic>{
        'return_id': r.id,
        'expected_version': r.version,
        'notes': _inspectNotesController.text.trim(),
        'items': payloadItems,
      },
      resourceVersionAtAttempt: r.version,
    );
    if (!mounted) return;
    if (!prep.canProceed) {
      setState(() {
        _inspectError = ValidationFailure(message: prep.blockedMessage!);
      });
      return;
    }

    setState(() {
      _isInspecting = true;
      _inspectError = null;
      _inspectAmbiguousTimeout = false;
    });

    try {
      final updated = await ref
          .read(returnsRepositoryProvider)
          .inspectReturn(
            returnId: r.id,
            idempotencyKey: _inspectIdempotencyKey!,
            expectedVersion: r.version,
            notes: _inspectNotesController.text,
            items: payloadItems,
          );
      if (!mounted) return;
      _inspectIdempotencyKey = null;
      _inspectIdempotencySig = null;
      _inspectNotesController.clear();
      await _inspectCoordinator.markSubmitSucceededAndClearDraft();
      if (!mounted) return;
      _syncControllersFromReturn(updated, preserveInputs: false);
      setState(() {
        _returnData = updated;
        _isInspecting = false;
      });
    } on NetworkConnectionFailure catch (failure) {
      if (!mounted) return;
      const msg =
          'Hasil pemeriksaan barang belum dapat dipastikan. Periksa status retur di server atau kirim ulang dengan key sama.';
      await _inspectCoordinator.markMutationAmbiguous(errorMessage: msg);
      if (!mounted) return;
      setState(() {
        _isInspecting = false;
        _inspectError = failure;
        _inspectAmbiguousTimeout = true;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _inspectCoordinator.markMutationRejected(failure.message);
      if (!mounted) return;
      setState(() {
        _isInspecting = false;
        _inspectError = failure;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      if (next is! AuthAuthenticated || next.user.id != _activeUserId) {
        if (mounted) context.go(AppRoutes.login);
      }
    });

    final auth = ref.watch(authControllerProvider);
    final role = auth is AuthAuthenticated ? auth.user.role : UserRole.sales;
    final isAdmin = role == UserRole.administrator;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 960,
          onRefresh: () => _loadDetail(preserveInputs: true),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: _returnData?.returnNumber ?? 'Detail Retur',
                onBack: () => context.canPop()
                    ? context.pop()
                    : context.go(AppRoutes.returnsFor(role)),
                actions: [
                  if (isAdmin && _returnData != null)
                    FilledButton.tonalIcon(
                      onPressed: () => context.push(
                        AppRoutes.adminReturnReceipt(_returnData!.id),
                      ),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('Bukti Retur'),
                    ),
                ],
              ),
              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_loadError != null && _returnData == null)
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
                          onPressed: _loadDetail,
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                _buildContent(isAdmin, theme, colorScheme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(bool isAdmin, ThemeData theme, ColorScheme colorScheme) {
    final r = _returnData!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        r.returnNumber,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Chip(
                      label: Text(
                        r.overallStatus == ReturnOverallStatus.completed
                            ? 'Retur Selesai'
                            : 'Retur Belum Selesai',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DetailLabelValueRow(label: 'Pelanggan', value: r.customerName),
                DetailLabelValueRow(
                  label: 'Ref. Penjualan Asal',
                  value: r.saleNumber,
                ),
                if (r.salesOwnerName != null)
                  DetailLabelValueRow(
                    label: 'Sales Asal',
                    value: r.salesOwnerName!,
                  ),
                if (r.processedByName != null)
                  DetailLabelValueRow(
                    label: 'Admin Pemroses',
                    value: r.processedByName!,
                  ),
                DetailLabelValueRow(label: 'Alasan', value: r.reason),
                if (r.notes != null)
                  DetailLabelValueRow(label: 'Catatan', value: r.notes!),
                DetailLabelValueRow(
                  label: 'Total Barang Diretur',
                  value: '${r.totalReturnedPieces} pcs',
                ),
                DetailLabelValueRow(
                  label: 'Nominal Pengembalian Uang',
                  value: DecimalPrice.formatIdr(r.refundDue),
                  bottomPadding: isAdmin && r.costReversalTotal != null ? 5 : 0,
                ),
                if (isAdmin && r.costReversalTotal != null)
                  DetailLabelValueRow(
                    label: 'Pengurang modal karena retur',
                    value: DecimalPrice.formatIdr(r.costReversalTotal!),
                    labelStyle: theme.textTheme.bodySmall,
                    valueStyle: theme.textTheme.bodySmall,
                    bottomPadding: 0,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        _buildRefundSection(r, isAdmin, theme, colorScheme),
        const SizedBox(height: 12),
        _buildInspectionSection(r, isAdmin, theme, colorScheme),
      ],
    );
  }

  Widget _buildRefundSection(
    SalesReturn r,
    bool isAdmin,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Pengembalian uang',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Chip(label: Text(r.refundStatus.displayLabel)),
              ],
            ),
            const SizedBox(height: 12),
            if (r.refundStatus == ReturnRefundStatus.notRequired)
              const Text('Tidak diperlukan pengembalian uang.')
            else if (r.refundStatus == ReturnRefundStatus.settled) ...[
              DetailLabelValueRow(
                label: 'Nominal Pengembalian Uang',
                value: DecimalPrice.formatIdr(r.refundPaid),
              ),
              if (r.refundMethod != null)
                DetailLabelValueRow(
                  label: 'Metode',
                  value: r.refundMethod!.displayLabel,
                ),
              if (r.refundCashAmount != null &&
                  !DecimalPrice.isZero(r.refundCashAmount!))
                DetailLabelValueRow(
                  label: 'Tunai',
                  value: DecimalPrice.formatIdr(r.refundCashAmount!),
                ),
              if (r.refundTransferAmount != null &&
                  !DecimalPrice.isZero(r.refundTransferAmount!))
                DetailLabelValueRow(
                  label: 'Transfer',
                  value: DecimalPrice.formatIdr(r.refundTransferAmount!),
                ),
              if (r.refundTransferReference != null)
                DetailLabelValueRow(
                  label: 'Referensi Transfer',
                  value: r.refundTransferReference!,
                ),
              if (r.refundNotes != null)
                DetailLabelValueRow(label: 'Catatan', value: r.refundNotes!),
              DetailLabelValueRow(
                label: 'Dicatat/dikonfirmasi admin',
                value: r.refundedByName ?? '-',
                labelStyle: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                valueStyle: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                bottomPadding: 0,
              ),
            ] else if (!isAdmin)
              Text(
                'Menunggu pencatatan pengembalian uang oleh administrator '
                '(${DecimalPrice.formatIdr(r.refundDue)}).',
              )
            else ...[
              FormDraftBanner(
                coordinator: _refundCoordinator,
                onRestoreDraft: _applyRecoveredRefundDraft,
                onOpenVerifiedResult: (_) async {
                  await _refundCoordinator.markSubmitSucceededAndClearDraft();
                  await _loadDetail(preserveInputs: false);
                },
                onRetryWithSameKey: _isSettlingRefund ? null : _submitRefund,
              ),
              Text(
                'Nominal wajib dikembalikan: ${DecimalPrice.formatIdr(r.refundDue)} (1x penyelesaian penuh)',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              SegmentedButton<RefundMethod>(
                segments: const [
                  ButtonSegment(value: RefundMethod.cash, label: Text('Cash')),
                  ButtonSegment(
                    value: RefundMethod.transfer,
                    label: Text('Transfer'),
                  ),
                  ButtonSegment(
                    value: RefundMethod.mixed,
                    label: Text('Campuran'),
                  ),
                ],
                selected: {_refundMethod},
                onSelectionChanged: _isSettlingRefund
                    ? null
                    : (selection) {
                        setState(() {
                          _refundMethod = selection.first;
                          _refundError = null;
                          _applyRefundMethodDefaults(
                            r.refundDue,
                            _refundMethod,
                          );
                        });
                        _refundCoordinator.scheduleAutosave();
                      },
              ),
              const SizedBox(height: 12),
              if (_refundMethod != RefundMethod.transfer) ...[
                TextField(
                  controller: _cashController,
                  inputFormatters: const [IdrInputFormatter()],
                  enabled: !_isSettlingRefund,
                  onChanged: (_) => _refundCoordinator.scheduleAutosave(),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Nominal Tunai (Rp)',
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (_refundMethod != RefundMethod.cash) ...[
                TextField(
                  controller: _transferController,
                  inputFormatters: const [IdrInputFormatter()],
                  enabled: !_isSettlingRefund,
                  onChanged: (_) => _refundCoordinator.scheduleAutosave(),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Nominal Transfer (Rp)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _transferRefController,
                  enabled: !_isSettlingRefund,
                  onChanged: (_) => _refundCoordinator.scheduleAutosave(),
                  decoration: const InputDecoration(
                    labelText: 'Referensi Transfer (Opsional)',
                    hintText: 'Contoh: BCA-RFD-001',
                  ),
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: _refundNotesController,
                enabled: !_isSettlingRefund,
                onChanged: (_) => _refundCoordinator.scheduleAutosave(),
                decoration: const InputDecoration(
                  labelText: 'Catatan Pengembalian Uang (Opsional)',
                ),
              ),
              if (_refundError != null) ...[
                const SizedBox(height: 10),
                _ErrorDetailsBanner(failure: _refundError!),
                if (_refundAmbiguousTimeout)
                  TextButton(
                    onPressed: () => _loadDetail(preserveInputs: true),
                    child: const Text('Periksa Status Pengembalian Uang'),
                  ),
              ],
              const SizedBox(height: 14),
              const FormOfflineSubmitHint(),
              FilledButton.icon(
                onPressed: _isSettlingRefund ? null : _submitRefund,
                icon: const Icon(Icons.payments_outlined),
                label: Text(
                  _isSettlingRefund
                      ? 'Menyimpan...'
                      : 'Catat Pengembalian Uang',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInspectionSection(
    SalesReturn r,
    bool isAdmin,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final hasPending = r.items.any((i) => i.pendingInspectionPieces > 0);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Pemeriksaan barang',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Chip(label: Text(r.inspectionStatus.displayLabel)),
              ],
            ),
            const SizedBox(height: 12),
            ...r.items.map((item) {
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border.all(color: colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.itemCode} — ${item.productName}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (!item.isProductActive)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Produk Nonaktif — tetap nonaktif meski dipindahkan ke layak jual.',
                          style: TextStyle(
                            color: colorScheme.error,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      'Qty Retur: ${item.returnPieces} pcs • '
                      'Belum Diperiksa: ${item.pendingInspectionPieces} pcs • '
                      'Layak Jual: ${item.sellablePieces} pcs • '
                      'Tidak Layak: ${item.unsellablePieces} pcs',
                      style: theme.textTheme.bodySmall,
                    ),
                    if (isAdmin && item.pendingInspectionPieces > 0) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        children: [
                          SizedBox(
                            width: 140,
                            child: TextField(
                              controller: _sellableControllers[item.id],
                              enabled: !_isInspecting,
                              onChanged: (_) =>
                                  _inspectCoordinator.scheduleAutosave(),
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Layak Jual (pcs)',
                                isDense: true,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 150,
                            child: TextField(
                              controller: _unsellableControllers[item.id],
                              enabled: !_isInspecting,
                              onChanged: (_) =>
                                  _inspectCoordinator.scheduleAutosave(),
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Tidak Layak (pcs)',
                                isDense: true,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 240,
                            child: TextField(
                              controller: _condNotesControllers[item.id],
                              enabled: !_isInspecting,
                              onChanged: (_) =>
                                  _inspectCoordinator.scheduleAutosave(),
                              decoration: const InputDecoration(
                                labelText: 'Catatan Kondisi',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            }),
            if (isAdmin && hasPending) ...[
              FormDraftBanner(
                coordinator: _inspectCoordinator,
                onRestoreDraft: _applyRecoveredInspectDraft,
                onOpenVerifiedResult: (_) async {
                  await _inspectCoordinator.markSubmitSucceededAndClearDraft();
                  await _loadDetail(preserveInputs: false);
                },
                onRetryWithSameKey: _isInspecting ? null : _submitInspection,
              ),
              TextField(
                controller: _inspectNotesController,
                enabled: !_isInspecting,
                onChanged: (_) => _inspectCoordinator.scheduleAutosave(),
                decoration: const InputDecoration(
                  labelText: 'Catatan Pemeriksaan Umum *',
                  hintText: 'Contoh: Cek fisik barang kembali',
                ),
              ),
              if (_inspectError != null) ...[
                const SizedBox(height: 10),
                _ErrorDetailsBanner(failure: _inspectError!),
                if (_inspectAmbiguousTimeout)
                  TextButton(
                    onPressed: () => _loadDetail(preserveInputs: true),
                    child: const Text('Periksa Status Pemeriksaan'),
                  ),
              ],
              const SizedBox(height: 12),
              const FormOfflineSubmitHint(),
              FilledButton.icon(
                onPressed: _isInspecting ? null : _submitInspection,
                icon: const Icon(Icons.fact_check_outlined),
                label: Text(
                  _isInspecting
                      ? 'Menyimpan Pemeriksaan...'
                      : 'Simpan Pemeriksaan Barang',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ErrorDetailsBanner extends StatelessWidget {
  const _ErrorDetailsBanner({required this.failure});

  final ApiFailure failure;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    final fieldErrors = failure is ValidationFailure
        ? (failure as ValidationFailure).fieldErrors
        : const <String, List<String>>{};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(failure.message, style: TextStyle(color: color)),
        for (final entry in fieldErrors.entries)
          for (final msg in entry.value)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '• ${entry.key}: $msg',
                style: TextStyle(color: color, fontSize: 12),
              ),
            ),
      ],
    );
  }
}
