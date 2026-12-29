import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/idempotency_key.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/detail_label_value_row.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../inventory/data/inventory_repository.dart';
import '../../inventory/domain/inventory_product.dart';
import '../../inventory/domain/stock_receipt.dart';
import '../../stock_locations/presentation/stock_location_widgets.dart';
import '../data/orders_repository.dart';
import '../domain/order.dart';
import 'orders_controller.dart';
import 'widgets/delete_draft_order_dialog.dart';
import 'widgets/order_confirm_dialog.dart';

class OrderDetailPage extends ConsumerStatefulWidget {
  const OrderDetailPage({required this.orderId, super.key});

  final int orderId;

  @override
  ConsumerState<OrderDetailPage> createState() => _OrderDetailPageState();
}

class _OrderDetailPageState extends ConsumerState<OrderDetailPage>
    with WidgetsBindingObserver {
  bool _isLoading = true;
  bool _isBackgroundRefreshing = false;
  bool _isSubmitting = false;
  bool _isDeleting = false;
  ApiFailure? _loadError;
  Order? _order;
  bool _didMutate = false;
  String? _actionError;
  final Map<int, InventoryProduct> _resolvedProducts =
      <int, InventoryProduct>{};

  String? _confirmIdempotencyKey;
  String? _confirmSignature;
  String? _cancelIdempotencyKey;
  String? _cancelSignature;

  Timer? _pollingTimer;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(_loadOrder);
    _startPolling();
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    final interval = ref.read(orderPollingIntervalProvider);
    if (interval <= Duration.zero) return;
    _pollingTimer = Timer.periodic(interval, (_) {
      if (!mounted) return;
      if (_lifecycleState != AppLifecycleState.resumed) return;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      if (ref.read(authControllerProvider) is! AuthAuthenticated) {
        _pollingTimer?.cancel();
        return;
      }
      _backgroundRefresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollingTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadOrder() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
      _actionError = null;
    });
    try {
      final order = await ref
          .read(ordersRepositoryProvider)
          .fetchOrderDetail(widget.orderId);
      await _resolveMissingProductNames(order);
      if (!mounted) return;
      setState(() {
        _order = order;
        _isLoading = false;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = failure;
      });
    }
  }

  Future<void> _backgroundRefresh() async {
    if (_isLoading ||
        _isBackgroundRefreshing ||
        _isSubmitting ||
        _order == null) {
      return;
    }
    _isBackgroundRefreshing = true;
    try {
      final order = await ref
          .read(ordersRepositoryProvider)
          .fetchOrderDetail(widget.orderId);
      await _resolveMissingProductNames(order);
      if (!mounted) return;
      setState(() => _order = order);
    } on ApiFailure {
      // Preserve last loaded order on background refresh failure.
    } finally {
      _isBackgroundRefreshing = false;
    }
  }

  Future<void> _resolveMissingProductNames(Order order) async {
    for (final item in order.items) {
      final missingName =
          item.productName == 'Produk #${item.productId}' ||
          item.itemCode == '#${item.productId}';
      if (missingName && !_resolvedProducts.containsKey(item.productId)) {
        try {
          final product = await ref
              .read(inventoryRepositoryProvider)
              .fetchInventoryProductDetail(item.productId);
          _resolvedProducts[item.productId] = product;
        } on ApiFailure {
          // Keep fallback if product detail cannot be fetched.
        }
      }
    }
  }

  Future<void> _confirmDraft() async {
    final o = _order;
    if (o == null || _isSubmitting || o.status != OrderStatus.draft) return;

    final totalPcs = o.items.fold<int>(0, (sum, i) => sum + i.totalPieces);
    final ok = await showOrderConfirmDialog(
      context,
      orderNumber: o.orderNumber,
      customerName: o.displayCustomerName,
      items: o.items.map((item) {
        final resolved = _resolvedProducts[item.productId];
        final pricePerPcs =
            resolved?.formattedPricePiece ??
            (item.inputUnit == StockInputUnit.pcs
                ? item.formattedUnitPrice
                : '${item.formattedUnitPrice}/dus');
        return OrderConfirmLinePreview(
          itemCode: resolved?.itemCode ?? item.itemCode,
          productName: resolved?.name ?? item.productName,
          pricePerPieceFormatted: pricePerPcs,
          qtyLabel: item.inputUnit == StockInputUnit.box
              ? '${item.inputQuantity} Dus (${item.totalPieces} pcs)'
              : '${item.inputQuantity} Pcs',
          lineTotalFormatted: item.formattedLineTotal,
        );
      }).toList(),
      totalPieces: totalPcs,
      totalAmountFormatted: o.formattedTotalAmount,
      warningText:
          'Setelah dikonfirmasi, stok akan dibooking dan pesanan tidak dapat diedit atau dibatalkan oleh sales.',
    );
    if (ok != true || !mounted) return;

    final sig = '${o.id}|${o.version}';
    if (_confirmIdempotencyKey == null || _confirmSignature != sig) {
      _confirmIdempotencyKey = IdempotencyKey.generateUuidV4();
      _confirmSignature = sig;
    }

    setState(() {
      _isSubmitting = true;
      _actionError = null;
    });

    try {
      final res = await ref
          .read(ordersRepositoryProvider)
          .confirmOrder(
            orderId: o.id,
            idempotencyKey: _confirmIdempotencyKey!,
            version: o.version,
          );
      if (!mounted) return;
      _confirmIdempotencyKey = null;
      _confirmSignature = null;
      setState(() {
        _order = res.order;
        _didMutate = true;
        _isSubmitting = false;
      });
      AppSnackBar.showSuccess(
        'Pesanan ${res.order.orderNumber} berhasil dikonfirmasi dan stok dibooking.',
        context: context,
      );
    } on OrderSnapshotConflictFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _actionError =
            '${failure.message} Buka Edit Draft untuk memeriksa perubahan harga/isi dus sebelum mengonfirmasi ulang.';
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _actionError = failure.message;
      });
    }
  }

  Future<void> _deleteDraft(UserRole role, {required bool isAdmin}) async {
    final o = _order;
    if (o == null || _isSubmitting || o.status != OrderStatus.draft) return;

    final confirmed = await showDeleteDraftOrderDialog(context, order: o);
    if (!confirmed || !mounted) return;

    setState(() {
      _isSubmitting = true;
      _isDeleting = true;
      _actionError = null;
    });

    try {
      await ref
          .read(ordersRepositoryProvider)
          .deleteDraftOrder(orderId: o.id, asAdmin: isAdmin);
      if (!mounted) return;
      _didMutate = true;
      AppSnackBar.showSuccess(
        'Draft ${o.orderNumber} berhasil dihapus.',
        context: context,
      );
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go(AppRoutes.ordersFor(role));
      }
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _isDeleting = false;
        _actionError =
            'Draft ${o.orderNumber} gagal dihapus: ${failure.message}';
      });
      AppSnackBar.showError(_actionError!, context: context);
    }
  }

  Future<void> _adminCancelOrder() async {
    final o = _order;
    if (o == null || _isSubmitting || o.status == OrderStatus.cancelled) return;

    final reason = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _CancelOrderDialog(order: o),
    );

    if (reason == null || !mounted) return;

    final sig = '${o.id}|${o.version}|$reason';
    if (_cancelIdempotencyKey == null || _cancelSignature != sig) {
      _cancelIdempotencyKey = IdempotencyKey.generateUuidV4();
      _cancelSignature = sig;
    }

    setState(() {
      _isSubmitting = true;
      _actionError = null;
    });

    try {
      final res = await ref
          .read(ordersRepositoryProvider)
          .adminCancelOrder(
            orderId: o.id,
            idempotencyKey: _cancelIdempotencyKey!,
            version: o.version,
            reason: reason,
          );
      if (!mounted) return;
      _cancelIdempotencyKey = null;
      _cancelSignature = null;
      setState(() {
        _order = res.order;
        _didMutate = true;
        _isSubmitting = false;
      });
      AppSnackBar.showSuccess(
        'Pesanan ${res.order.orderNumber} telah dibatalkan.',
        context: context,
      );
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _actionError = failure.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final currentUser = authState is AuthAuthenticated ? authState.user : null;
    final role = currentUser?.role ?? UserRole.sales;
    final isAdmin = role == UserRole.administrator;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 960,
          onRefresh: _loadOrder,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: _order?.orderNumber ?? 'Detail Pesanan',
                onBack: () => context.canPop()
                    ? context.pop(_didMutate)
                    : context.go(AppRoutes.ordersFor(role)),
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
                          onPressed: _loadOrder,
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                _buildBody(theme, colorScheme, isAdmin, role, currentUser),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    ThemeData theme,
    ColorScheme colorScheme,
    bool isAdmin,
    UserRole role,
    UserAccount? currentUser,
  ) {
    final o = _order!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_actionError != null) ...[
          Card(
            color: colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                _actionError!,
                style: TextStyle(color: colorScheme.onErrorContainer),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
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
                        o.orderNumber,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Chip(label: Text(o.status.displayLabel)),
                  ],
                ),
                const SizedBox(height: 8),
                DetailLabelValueRow(
                  label: 'Pelanggan',
                  value:
                      '${o.displayCustomerName}'
                      '${o.customerType == OrderCustomerType.master
                          ? ' (Langganan)'
                          : o.customerType == OrderCustomerType.manual
                          ? ' (Manual)'
                          : ''}',
                ),
                if (o.owner != null)
                  DetailLabelValueRow(
                    label: 'Pemilik pesanan (Sales)',
                    value: o.owner!.name,
                  ),
                if (o.updatedBy != null)
                  DetailLabelValueRow(
                    label: 'Terakhir diubah admin',
                    value: o.updatedBy!.name,
                  ),
                if (o.lastRevisionReason != null)
                  DetailLabelValueRow(
                    label: 'Alasan revisi',
                    value: o.lastRevisionReason!,
                  ),
                if (o.cancelledBy != null)
                  DetailLabelValueRow(
                    label: 'Dibatalkan admin',
                    value: o.cancelledBy!.name,
                  ),
                if (o.cancellationReason != null)
                  DetailLabelValueRow(
                    label: 'Alasan pembatalan',
                    value: o.cancellationReason!,
                  ),
                if (o.notes != null)
                  DetailLabelValueRow(
                    label: 'Catatan',
                    value: o.notes!,
                    bottomPadding: 0,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Rincian Barang (${o.items.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                ...o.items.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${_resolvedProducts[item.productId]?.itemCode ?? item.itemCode} — '
                                '${_resolvedProducts[item.productId]?.name ?? item.productName}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${item.inputQuantity} ${item.inputUnit.displayLabel} '
                                '(${item.totalPieces} pcs • ${item.snapshotPiecesPerBox} pcs/dus) '
                                '@ ${item.formattedUnitPrice}',
                                style: theme.textTheme.bodySmall,
                              ),
                              if (item.allocations.isNotEmpty)
                                StockAllocationLabel(
                                  allocations: item.allocations,
                                ),
                            ],
                          ),
                        ),
                        Text(
                          item.formattedLineTotal,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Total Pesanan',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        o.formattedTotalAmount,
                        textAlign: TextAlign.end,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            if (o.status == OrderStatus.draft) ...[
              OutlinedButton.icon(
                onPressed: _isSubmitting
                    ? null
                    : () async {
                        final updated = await context.push<bool>(
                          AppRoutes.orderEditFor(role, o.id),
                        );
                        if (updated == true && mounted) {
                          _didMutate = true;
                          await _loadOrder();
                        }
                      },
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit Draft'),
              ),
              FilledButton.icon(
                onPressed: _isSubmitting ? null : _confirmDraft,
                icon: const Icon(Icons.check_circle_outline),
                label: Text(
                  _isSubmitting ? 'Memproses...' : 'Konfirmasi Pesanan',
                ),
              ),
              if (canDeleteDraftOrder(order: o, user: currentUser))
                DeleteDraftOrderButton(
                  onPressed: _isSubmitting
                      ? null
                      : () => _deleteDraft(role, isAdmin: isAdmin),
                  isDeleting: _isDeleting,
                ),
            ],
            if (isAdmin && o.status == OrderStatus.confirmed) ...[
              FilledButton.icon(
                onPressed: _isSubmitting
                    ? null
                    : () => context.push(AppRoutes.adminOrderFinalize(o.id)),
                icon: const Icon(Icons.point_of_sale),
                label: const Text('Proses Pembayaran'),
              ),
              FilledButton.tonalIcon(
                onPressed: _isSubmitting
                    ? null
                    : () async {
                        final revised = await context.push<bool>(
                          AppRoutes.adminOrderRevise(o.id),
                        );
                        if (revised == true && mounted) {
                          _didMutate = true;
                          await _loadOrder();
                        }
                      },
                icon: const Icon(Icons.edit_note),
                label: const Text('Revisi Pesanan'),
              ),
            ],
            if (isAdmin &&
                o.status != OrderStatus.cancelled &&
                o.status != OrderStatus.finalized)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: colorScheme.error,
                ),
                onPressed: _isSubmitting ? null : _adminCancelOrder,
                icon: const Icon(Icons.cancel_outlined),
                label: const Text('Batalkan Pesanan'),
              ),
            if (isAdmin &&
                (o.status == OrderStatus.confirmed ||
                    o.status == OrderStatus.finalized))
              FilledButton.tonalIcon(
                onPressed: () =>
                    context.push(AppRoutes.adminWarehouseChecklistDetail(o.id)),
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Checklist Gudang'),
              ),
            if (o.status == OrderStatus.finalized && o.saleId != null)
              FilledButton.tonalIcon(
                onPressed: () =>
                    context.push(AppRoutes.saleDetailFor(role, o.saleId!)),
                icon: const Icon(Icons.receipt_outlined),
                label: const Text('Lihat Detail Penjualan'),
              ),
          ],
        ),
      ],
    );
  }
}

class _CancelOrderDialog extends StatefulWidget {
  const _CancelOrderDialog({required this.order});

  final Order order;

  @override
  State<_CancelOrderDialog> createState() => _CancelOrderDialogState();
}

class _CancelOrderDialogState extends State<_CancelOrderDialog> {
  final _reasonController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    return AlertDialog(
      title: const Text('Batalkan Pesanan?'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              o.status == OrderStatus.confirmed
                  ? 'Pesanan ${o.orderNumber} berstatus confirmed. Pembatalan akan melepaskan seluruh booking stok aktif.'
                  : 'Pesanan draft ${o.orderNumber} akan dibatalkan.',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _reasonController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Alasan Pembatalan *',
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.length < 3 || t.length > 500) {
                  return 'Alasan wajib diisi (3–500 karakter).';
                }
                return null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Kembali'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: () {
            if (_formKey.currentState?.validate() ?? false) {
              Navigator.of(context).pop(_reasonController.text.trim());
            }
          },
          child: const Text('Batalkan Pesanan'),
        ),
      ],
    );
  }
}
