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
import '../../../core/widgets/detail_label_value_row.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../inventory/presentation/inventory_products_controller.dart';
import '../../orders/data/orders_repository.dart';
import '../../orders/domain/order.dart';
import '../../orders/presentation/orders_controller.dart';
import '../data/sales_repository.dart';
import '../domain/sale.dart';

class OrderFinalizePage extends ConsumerStatefulWidget {
  const OrderFinalizePage({
    required this.orderId,
    this.preferredDraftId,
    super.key,
  });

  final int orderId;
  final String? preferredDraftId;

  @override
  ConsumerState<OrderFinalizePage> createState() => _OrderFinalizePageState();
}

class _OrderFinalizePageState extends ConsumerState<OrderFinalizePage> {
  final _formKey = GlobalKey<FormState>();
  final _cashController = TextEditingController();
  final _transferController = TextEditingController();
  final _transferRefController = TextEditingController();
  final _notesController = TextEditingController();
  final Map<int, TextEditingController> _discountControllers =
      <int, TextEditingController>{};

  bool _isLoading = true;
  bool _isRefreshingPreview = false;
  ApiFailure? _loadError;
  FinalizePreview? _preview;
  int _previewEpoch = 0;
  Timer? _previewDebounce;

  PaymentMethod _paymentMethod = PaymentMethod.cash;
  bool _transferConfirmedManually = false;
  bool _acknowledgeBelowCost = false;

  bool _isSubmitting = false;
  String? _submitError;
  bool _isAmbiguousTimeout = false;
  String? _idempotencyKey;
  String? _payloadSignature;
  late final FormDraftCoordinator _draftCoordinator;

  @override
  void initState() {
    super.initState();
    _draftCoordinator = FormDraftCoordinator.of(
      context,
      formType: DraftFormType.orderFinalize,
      resourceId: widget.orderId,
      preferredDraftId: widget.preferredDraftId,
    )..attachPayloadBuilder(_buildDraftPayload);
    Future.microtask(_loadPreview);
  }

  ({
    Map<String, dynamic> fields,
    Map<String, dynamic>? versionSnapshot,
    String? summaryTitle,
  })
  _buildDraftPayload() {
    final p = _preview;
    final discountsMap = <String, String>{
      for (final entry in _discountControllers.entries)
        '${entry.key}': entry.value.text,
    };
    return (
      fields: <String, dynamic>{
        'payment_method': _paymentMethod.name,
        'cash_tendered': _cashController.text,
        'transfer_amount': _transferController.text,
        'transfer_reference': _transferRefController.text,
        'transfer_confirmed_manually': _transferConfirmedManually,
        'notes': _notesController.text,
        'discounts': discountsMap,
      },
      versionSnapshot: p == null
          ? null
          : <String, dynamic>{
              'version': p.version,
              'preview_fingerprint': p.previewFingerprint,
            },
      summaryTitle: p != null
          ? '${p.orderNumber} (${p.displayCustomerName})'
          : 'Pesanan #${widget.orderId}',
    );
  }

  Future<void> _applyRecoveredDraft(LocalDraftRecord record) async {
    final f = record.fields;
    final rawMethod = f['payment_method'] as String?;
    final parsedMethod = PaymentMethod.values
        .where((m) => m.name == rawMethod)
        .firstOrNull;
    final rawDiscounts = f['discounts'];

    setState(() {
      if (parsedMethod != null) _paymentMethod = parsedMethod;
      _cashController.text = formatMoneyDraftForInput(
        (f['cash_tendered'] as String?) ?? '',
      );
      _transferController.text = formatMoneyDraftForInput(
        (f['transfer_amount'] as String?) ?? '',
      );
      _transferRefController.text = (f['transfer_reference'] as String?) ?? '';
      _transferConfirmedManually = f['transfer_confirmed_manually'] == true;
      _notesController.text = (f['notes'] as String?) ?? '';
      _acknowledgeBelowCost = false;
      _submitError = null;
      if (rawDiscounts is Map) {
        for (final entry in rawDiscounts.entries) {
          final id = int.tryParse(entry.key.toString());
          if (id != null) {
            final ctrl = _discountControllers.putIfAbsent(
              id,
              TextEditingController.new,
            );
            ctrl.text = formatMoneyDraftForInput(entry.value?.toString() ?? '');
          }
        }
      }
    });
    if (record.pendingOperation?.idempotencyKey != null) {
      _idempotencyKey = record.pendingOperation!.idempotencyKey;
      _payloadSignature = null;
    }

    // Revalidate preview & compare version/cost/fingerprint against latest server state.
    final pBefore = _preview;
    if (pBefore != null) {
      _draftCoordinator.evaluateServerSnapshotDrift(
        savedSnapshot: record.versionSnapshot,
        latestServerSnapshot: <String, dynamic>{
          'version': pBefore.version,
          'preview_fingerprint': pBefore.previewFingerprint,
        },
      );
    }
    await _loadPreview(isInitial: false);
    final pAfter = _preview;
    if (pAfter != null) {
      _draftCoordinator.evaluateServerSnapshotDrift(
        savedSnapshot: record.versionSnapshot,
        latestServerSnapshot: <String, dynamic>{
          'version': pAfter.version,
          'preview_fingerprint': pAfter.previewFingerprint,
        },
      );
    }
  }

  @override
  void dispose() {
    _draftCoordinator.dispose();
    _previewDebounce?.cancel();
    _cashController.dispose();
    _transferController.dispose();
    _transferRefController.dispose();
    _notesController.dispose();
    for (final c in _discountControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<FinalizeDiscountInput> _collectDiscounts() {
    final p = _preview;
    if (p == null) return const <FinalizeDiscountInput>[];
    final list = <FinalizeDiscountInput>[];
    for (final item in p.items) {
      final ctrl = _discountControllers[item.orderItemId];
      final raw = ctrl?.text.trim() ?? '';
      final normalized = raw.isEmpty
          ? '0.00'
          : DecimalPrice.normalizeInput(raw);
      if (normalized != null && !DecimalPrice.isZero(normalized)) {
        list.add(
          FinalizeDiscountInput(
            orderItemId: item.orderItemId,
            discountAmount: normalized,
          ),
        );
      }
    }
    return list;
  }

  Future<void> _loadPreview({bool isInitial = true}) async {
    final epoch = ++_previewEpoch;
    setState(() {
      if (isInitial) {
        _isLoading = true;
      } else {
        _isRefreshingPreview = true;
      }
      _loadError = null;
      _submitError = null;
      _isAmbiguousTimeout = false;
    });

    try {
      final preview = await ref
          .read(salesRepositoryProvider)
          .previewFinalize(
            orderId: widget.orderId,
            discounts: isInitial ? const [] : _collectDiscounts(),
          );
      if (!mounted || epoch != _previewEpoch) return;
      _syncDiscountControllers(preview);
      setState(() {
        _preview = preview;
        _isLoading = false;
        _isRefreshingPreview = false;
        _acknowledgeBelowCost = false;
      });
      if (isInitial) {
        await _draftCoordinator.checkForRecoverableDraft();
      }
    } on ApiFailure catch (failure) {
      if (!mounted || epoch != _previewEpoch) return;
      setState(() {
        _isLoading = false;
        _isRefreshingPreview = false;
        if (isInitial) {
          _loadError = failure;
        } else {
          _submitError = failure.message;
        }
      });
    }
  }

  void _syncDiscountControllers(FinalizePreview preview) {
    for (final item in preview.items) {
      _discountControllers.putIfAbsent(
        item.orderItemId,
        () => TextEditingController(
          text: DecimalPrice.isZero(item.discountAmount)
              ? ''
              : DecimalPrice.formatForInput(item.discountAmount),
        ),
      );
    }
  }

  void _onDiscountChanged() {
    _acknowledgeBelowCost = false;
    _idempotencyKey = null;
    _payloadSignature = null;
    _previewDebounce?.cancel();
    _previewDebounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) {
        _loadPreview(isInitial: false);
        _draftCoordinator.scheduleAutosave();
      }
    });
  }

  ({
    String transferAmount,
    String cashTendered,
    String cashApplied,
    String changeAmount,
    String? validationError,
  })
  _computePaymentSummary(FinalizePreview p) {
    final netTotal = p.totals.netTotal;
    if (DecimalPrice.compareDecimals(netTotal, '0.00') <= 0) {
      return (
        transferAmount: '0.00',
        cashTendered: '0.00',
        cashApplied: '0.00',
        changeAmount: '0.00',
        validationError: 'Total tagihan harus lebih besar dari Rp 0.',
      );
    }

    switch (_paymentMethod) {
      case PaymentMethod.cash:
        final tendered = DecimalPrice.normalizeInput(_cashController.text);
        if (tendered == null) {
          return (
            transferAmount: '0.00',
            cashTendered: '0.00',
            cashApplied: netTotal,
            changeAmount: '0.00',
            validationError: 'Masukkan uang tunai diterima yang valid.',
          );
        }
        final change = DecimalPrice.subtractDecimals(tendered, netTotal);
        if (change == null) {
          return (
            transferAmount: '0.00',
            cashTendered: tendered,
            cashApplied: netTotal,
            changeAmount: '0.00',
            validationError: 'Uang tunai diterima kurang dari total tagihan.',
          );
        }
        return (
          transferAmount: '0.00',
          cashTendered: tendered,
          cashApplied: netTotal,
          changeAmount: change,
          validationError: null,
        );

      case PaymentMethod.transfer:
        return (
          transferAmount: netTotal,
          cashTendered: '0.00',
          cashApplied: '0.00',
          changeAmount: '0.00',
          validationError: _transferConfirmedManually
              ? null
              : 'Centang konfirmasi pemeriksaan transfer terlebih dahulu.',
        );

      case PaymentMethod.mixed:
        final transfer = DecimalPrice.normalizeInput(_transferController.text);
        final tendered = DecimalPrice.normalizeInput(_cashController.text);
        if (transfer == null || DecimalPrice.isZero(transfer)) {
          return (
            transferAmount: '0.00',
            cashTendered: tendered ?? '0.00',
            cashApplied: netTotal,
            changeAmount: '0.00',
            validationError: 'Masukkan nominal transfer lebih dari Rp 0.',
          );
        }
        if (DecimalPrice.compareDecimals(transfer, netTotal) >= 0) {
          return (
            transferAmount: transfer,
            cashTendered: tendered ?? '0.00',
            cashApplied: '0.00',
            changeAmount: '0.00',
            validationError: 'Nominal transfer melebihi atau sama dengan tagihan. Gunakan metode Transfer penuh atau kurangi nominal transfer.',
          );
        }
        final cashApplied = DecimalPrice.subtractDecimals(netTotal, transfer)!;
        if (tendered == null) {
          return (
            transferAmount: transfer,
            cashTendered: '0.00',
            cashApplied: cashApplied,
            changeAmount: '0.00',
            validationError: 'Masukkan uang tunai diterima.',
          );
        }
        final change = DecimalPrice.subtractDecimals(tendered, cashApplied);
        if (change == null) {
          return (
            transferAmount: transfer,
            cashTendered: tendered,
            cashApplied: cashApplied,
            changeAmount: '0.00',
            validationError:
                'Uang tunai diterima kurang dari sisa cash yang harus dibayar (${DecimalPrice.formatIdr(cashApplied)}).',
          );
        }
        return (
          transferAmount: transfer,
          cashTendered: tendered,
          cashApplied: cashApplied,
          changeAmount: change,
          validationError: _transferConfirmedManually
              ? null
              : 'Centang konfirmasi pemeriksaan transfer terlebih dahulu.',
        );
    }
  }

  Future<void> _submitFinalize({bool skipConfirmDialog = false}) async {
    final p = _preview;
    if (_isSubmitting || _isRefreshingPreview || p == null) return;
    if (_draftCoordinator.hasUnreviewedServerDrift) {
      setState(() {
        _submitError = 'Data/preview pesanan berubah di server sejak draft dibuat. Tandai sudah meninjau perubahan sebelum finalisasi.';
      });
      return;
    }
    if (p.unsetCostItems.isNotEmpty) {
      setState(() {
        _submitError = 'Modal barang belum ditetapkan. Tetapkan modal di menu Barang & Stok lalu muat ulang preview.';
      });
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final pay = _computePaymentSummary(p);
    if (pay.validationError != null) {
      setState(() => _submitError = pay.validationError);
      return;
    }

    if (!skipConfirmDialog) {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Selesaikan Penjualan?'),
          content: Text(
            'Pelanggan: ${p.displayCustomerName}\n'
            'Sales: ${p.owner?.name ?? '-'}\n'
            'Total Tagihan: ${DecimalPrice.formatIdr(p.totals.netTotal)}\n'
            'Transfer: ${DecimalPrice.formatIdr(pay.transferAmount)}\n'
            'Cash Digunakan: ${DecimalPrice.formatIdr(pay.cashApplied)}\n'
            'Kembalian: ${DecimalPrice.formatIdr(pay.changeAmount)}\n\n'
            'Setelah difinalisasi, stok berkurang dan transaksi tidak dapat diedit melalui form pesanan.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Selesaikan Penjualan'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    final discounts = _collectDiscounts();
    final sig =
        '${p.orderId}|${p.version}|${p.previewFingerprint}|'
        '${discounts.map((d) => '${d.orderItemId}:${d.discountAmount}').join(',')}|'
        '${pay.transferAmount}|${pay.cashTendered}|${_transferRefController.text.trim()}|'
        '${_notesController.text.trim()}';
    if (_idempotencyKey == null || _payloadSignature != sig) {
      _idempotencyKey = IdempotencyKey.generateUuidV4();
      _payloadSignature = sig;
    }

    final prep = await _draftCoordinator.prepareMutation(
      operationName: RecoveryOperationType.ordersFinalize.apiValue,
      supportsRecoveryLookup: true,
      supportsSafeIdempotentReplay: true,
      idempotencyKey: _idempotencyKey,
      canonicalPayload: <String, dynamic>{
        'order_id': p.orderId,
        'expected_version': p.version,
        'preview_fingerprint': p.previewFingerprint,
        'discounts': discounts.map((d) => d.toJson()).toList(),
        'transfer_amount': pay.transferAmount,
        'cash_tendered': pay.cashTendered,
        'transfer_reference': _transferRefController.text.trim(),
        'notes': _notesController.text.trim(),
      },
      resourceVersionAtAttempt: p.version,
      cashOrRefundHandedOverFlag: true,
    );
    if (!mounted) return;
    if (!prep.canProceed) {
      setState(() => _submitError = prep.blockedMessage);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submitError = null;
      _isAmbiguousTimeout = false;
    });

    try {
      final res = await ref
          .read(salesRepositoryProvider)
          .submitFinalize(
            orderId: p.orderId,
            idempotencyKey: _idempotencyKey!,
            expectedVersion: p.version,
            previewFingerprint: p.previewFingerprint,
            discounts: discounts,
            acknowledgeBelowCost: _acknowledgeBelowCost,
            transferAmount: pay.transferAmount,
            cashTendered: pay.cashTendered,
            transferReference: _transferRefController.text,
            notes: _notesController.text,
          );
      if (!mounted) return;

      ref.read(ordersListControllerProvider.notifier).load(background: true);
      ref
          .read(inventoryProductsControllerProvider.notifier)
          .loadProducts(background: true);
      await _draftCoordinator.markSubmitSucceededAndClearDraft();
      if (!mounted) return;

      setState(() => _isSubmitting = false);
      AppSnackBar.showSuccess(
        'Penjualan ${res.sale.saleNumber} berhasil difinalisasi.',
        context: context,
      );
      context.pushReplacement(AppRoutes.adminSaleDetail(res.sale.id));
    } on BelowCostConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final ok = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Peringatan Harga di Bawah Modal'),
          content: Text(
            '${failure.message}\n\nTetap lanjutkan finalisasi penjualan?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Kembali Periksa'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Tetap Finalisasi'),
            ),
          ],
        ),
      );
      if (ok == true && mounted) {
        _acknowledgeBelowCost = true;
        await _submitFinalize(skipConfirmDialog: true);
      }
    } on FinalizePreviewStaleFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _acknowledgeBelowCost = false;
        _idempotencyKey = null;
        _payloadSignature = null;
        _submitError =
            '${failure.message} Tinjau ulang preview terbaru sebelum finalisasi.';
        if (failure.latestPreviewJson != null) {
          try {
            _preview = FinalizePreview.fromJson(failure.latestPreviewJson);
          } catch (_) {}
        }
      });
      if (failure.latestPreviewJson == null) {
        await _loadPreview(isInitial: false);
      }
    } on NetworkConnectionFailure catch (failure) {
      if (!mounted) return;
      const msg =
          'Hasil belum dapat dipastikan karena koneksi terputus/timeout. '
          'Karena Anda sudah mengonfirmasi pembayaran, JANGAN menyerahkan atau meminta pembayaran uang lagi sebelum memeriksa hasil di server.';
      await _draftCoordinator.markMutationAmbiguous(
        errorMessage: msg,
        cashOrRefundHandedOverFlag: true,
      );
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _isAmbiguousTimeout = true;
        _submitError = '${failure.message} $msg';
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _draftCoordinator.markMutationRejected(failure.message);
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitError = failure.message;
      });
    }
  }

  Future<void> _reconcileOrderAfterTimeout() async {
    setState(() => _isSubmitting = true);
    try {
      final order = await ref
          .read(ordersRepositoryProvider)
          .fetchOrderDetail(widget.orderId);
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      if (order.status == OrderStatus.finalized && order.saleId != null) {
        await _draftCoordinator.markSubmitSucceededAndClearDraft();
        if (!mounted) return;
        context.pushReplacement(AppRoutes.adminSaleDetail(order.saleId!));
      } else {
        setState(() {
          _submitError =
              'Pesanan masih berstatus "${order.status.displayLabel}". Anda dapat mencoba finalisasi ulang dengan aman.';
          _isAmbiguousTimeout = false;
        });
      }
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitError = failure.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 960,
          onRefresh: () => _isSubmitting
              ? Future<void>.value()
              : _loadPreview(isInitial: false),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Tinjau & Selesaikan Penjualan',
                onBack: () => context.canPop()
                    ? context.pop()
                    : context.go(AppRoutes.adminOrderDetail(widget.orderId)),
              ),
              if (_isLoading)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (_loadError != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Text(_loadError!.message),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () => _loadPreview(),
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                _buildContent(theme, colorScheme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(ThemeData theme, ColorScheme colorScheme) {
    final p = _preview!;
    final pay = _computePaymentSummary(p);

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
                  AppRoutes.adminSaleDetail(lookup.resourceId!),
                );
              } else {
                await _reconcileOrderAfterTimeout();
              }
            },
            onRetryWithSameKey: _isSubmitting
                ? null
                : () => _submitFinalize(skipConfirmDialog: true),
          ),
          if (_isRefreshingPreview) const LinearProgressIndicator(),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          p.orderNumber,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _isSubmitting
                            ? null
                            : () async {
                                final revised = await context.push<bool>(
                                  AppRoutes.adminOrderRevise(p.orderId),
                                );
                                if (revised == true && mounted) {
                                  await _loadPreview(isInitial: false);
                                }
                              },
                        icon: const Icon(Icons.edit_note),
                        label: const Text('Revisi Qty / Item'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  DetailLabelValueRow(
                    label: 'Pelanggan',
                    value: p.displayCustomerName,
                  ),
                  DetailLabelValueRow(
                    label: 'Sales Pemilik',
                    value: p.owner?.name ?? '-',
                    bottomPadding: 0,
                  ),
                ],
              ),
            ),
          ),
          if (p.unsetCostItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card(
              color: colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Modal Belum Ditetapkan — Finalisasi Diblokir',
                      style: TextStyle(
                        color: colorScheme.onErrorContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Tetapkan modal barang berikut melalui menu Barang & Stok terlebih dahulu, lalu tekan Muat Ulang Preview:',
                      style: TextStyle(color: colorScheme.onErrorContainer),
                    ),
                    ...p.unsetCostItems.map(
                      (u) => Text(
                        '• ${u['item_code'] ?? ''} ${u['product_name'] ?? u['product_id']}',
                        style: TextStyle(color: colorScheme.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              ),
            ),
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
                      _submitError!,
                      style: TextStyle(
                        color: colorScheme.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (_isAmbiguousTimeout) ...[
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: _isSubmitting
                            ? null
                            : _reconcileOrderAfterTimeout,
                        child: const Text('Cek Hasil Penjualan'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Item & Diskon Nominal per Baris',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Diskon baris adalah nominal rupiah total untuk satu baris item (bukan per pcs dan bukan persentase).',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...p.items.map((item) {
                    final ctrl = _discountControllers[item.orderItemId];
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
                                    '${item.itemCodeSnapshot} — ${item.productNameSnapshot}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                if (item.belowCost)
                                  Chip(
                                    label: const Text('Di Bawah Modal'),
                                    backgroundColor: colorScheme.errorContainer,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${item.inputQuantity} ${item.inputUnit.displayLabel} '
                              '(${item.totalPieces} pcs) @ ${DecimalPrice.formatIdr(item.unitPriceSnapshot)} • '
                              'Gross: ${DecimalPrice.formatIdr(item.grossLineAmount)}',
                            ),
                            Text(
                              'Modal/pcs: ${item.latestCostPiece == null ? 'Belum ditetapkan' : DecimalPrice.formatIdr(item.latestCostPiece!)} • '
                              'Total modal barang: ${item.lineCostTotal == null ? '-' : DecimalPrice.formatIdr(item.lineCostTotal!)}',
                              style: theme.textTheme.bodySmall,
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 12,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                SizedBox(
                                  width: 220,
                                  child: TextFormField(
                                    controller: ctrl,
                                    inputFormatters: const [
                                      IdrInputFormatter(),
                                    ],
                                    enabled: !_isSubmitting,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    onChanged: (_) => _onDiscountChanged(),
                                    decoration: const InputDecoration(
                                      labelText: 'Potongan total baris (Rp)',
                                      suffixIcon: FieldHelpIcon(
                                        message: 'Potongan ini adalah diskon total untuk baris item tersebut, bukan potongan per pcs.',
                                      ),
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    validator: (v) {
                                      final raw = v?.trim() ?? '';
                                      if (raw.isEmpty) return null;
                                      final norm = DecimalPrice.normalizeInput(
                                        raw,
                                      );
                                      if (norm == null) {
                                        return 'Nominal tidak valid';
                                      }
                                      if (DecimalPrice.compareDecimals(
                                            norm,
                                            item.grossLineAmount,
                                          ) >
                                          0) {
                                        return 'Melebihi gross baris';
                                      }
                                      return null;
                                    },
                                  ),
                                ),
                                Text(
                                  'Net Baris: ${DecimalPrice.formatIdr(item.netLineAmount)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  const Divider(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Gross Total'),
                      Text(DecimalPrice.formatIdr(p.totals.grossTotal)),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Diskon Total'),
                      Text(DecimalPrice.formatIdr(p.totals.discountTotal)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Total Tagihan (Net Payable)',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        DecimalPrice.formatIdr(p.totals.netTotal),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  if (p.totals.costTotal != null)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total Modal Barang Terjual',
                          style: theme.textTheme.bodySmall,
                        ),
                        Text(
                          DecimalPrice.formatIdr(p.totals.costTotal!),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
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
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Pembayaran Lunas',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<PaymentMethod>(
                    segments: PaymentMethod.values
                        .map(
                          (m) => ButtonSegment<PaymentMethod>(
                            value: m,
                            label: Text(m.displayLabel),
                          ),
                        )
                        .toList(),
                    selected: <PaymentMethod>{_paymentMethod},
                    onSelectionChanged: _isSubmitting
                        ? null
                        : (s) {
                            setState(() {
                              _paymentMethod = s.first;
                              _submitError = null;
                            });
                            _draftCoordinator.scheduleAutosave();
                          },
                  ),
                  const SizedBox(height: 12),
                  if (_paymentMethod == PaymentMethod.transfer ||
                      _paymentMethod == PaymentMethod.mixed) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Pembayaran transfer dicatat berdasarkan pemeriksaan administrator. '
                        'Aplikasi tidak memverifikasi rekening secara otomatis.',
                        style: TextStyle(
                          color: colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_paymentMethod == PaymentMethod.mixed) ...[
                    TextFormField(
                      controller: _transferController,
                      inputFormatters: const [IdrInputFormatter()],
                      enabled: !_isSubmitting,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) {
                        setState(() {});
                        _draftCoordinator.scheduleAutosave();
                      },
                      decoration: const InputDecoration(
                        labelText: 'Nominal Transfer (Rp) *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_paymentMethod == PaymentMethod.cash ||
                      _paymentMethod == PaymentMethod.mixed) ...[
                    TextFormField(
                      controller: _cashController,
                      inputFormatters: const [IdrInputFormatter()],
                      enabled: !_isSubmitting,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) {
                        setState(() {});
                        _draftCoordinator.scheduleAutosave();
                      },
                      decoration: const InputDecoration(
                        labelText: 'Uang Tunai Diterima (Rp) *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_paymentMethod == PaymentMethod.transfer ||
                      _paymentMethod == PaymentMethod.mixed) ...[
                    TextFormField(
                      controller: _transferRefController,
                      enabled: !_isSubmitting,
                      onChanged: (_) => _draftCoordinator.scheduleAutosave(),
                      decoration: const InputDecoration(
                        labelText: 'Referensi Transfer (Opsional)',
                        hintText: 'Contoh: BCA-REF-8821',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _transferConfirmedManually,
                      onChanged: _isSubmitting
                          ? null
                          : (v) {
                              setState(
                                () => _transferConfirmedManually = v ?? false,
                              );
                              _draftCoordinator.scheduleAutosave();
                            },
                      title: const Text(
                        'Saya telah memeriksa mutasi/bukti penerimaan transfer secara manual.',
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    'Ringkasan Bayar: Transfer ${DecimalPrice.formatIdr(pay.transferAmount)} • '
                    'Cash Digunakan ${DecimalPrice.formatIdr(pay.cashApplied)} • '
                    'Kembalian ${DecimalPrice.formatIdr(pay.changeAmount)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (pay.validationError != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      pay.validationError!,
                      style: TextStyle(color: colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _notesController,
                    enabled: !_isSubmitting,
                    onChanged: (_) => _draftCoordinator.scheduleAutosave(),
                    decoration: const InputDecoration(
                      labelText: 'Catatan Penjualan (Opsional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const FormOfflineSubmitHint(),
                  FilledButton.icon(
                    onPressed:
                        (_isSubmitting ||
                            _isRefreshingPreview ||
                            p.unsetCostItems.isNotEmpty)
                        ? null
                        : _submitFinalize,
                    icon: const Icon(Icons.point_of_sale),
                    label: Text(
                      _isSubmitting
                          ? 'Memfinalisasi...'
                          : 'Selesaikan Penjualan',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
