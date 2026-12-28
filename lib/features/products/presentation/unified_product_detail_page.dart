import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/drafts/form_draft_coordinator.dart';
import '../../../core/drafts/local_draft_record.dart';
import '../../../core/drafts/widgets/form_draft_banner.dart';
import '../../../core/navigation/navigation_guard.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/realtime/reverb_client.dart';
import '../../../core/recovery/recovery_repository.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/utils/idr_input_formatter.dart';
import '../../../core/utils/idempotency_key.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/status_badge.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../inventory/data/inventory_repository.dart';
import '../../inventory/domain/cost_history.dart';
import '../../inventory/domain/inventory_product.dart';
import '../../inventory/domain/stock_movement.dart';
import '../../inventory/domain/stock_operation.dart';
import '../../inventory/domain/stock_receipt.dart';
import '../../orders/data/orders_repository.dart';
import '../../orders/domain/order.dart';
import '../../orders/presentation/orders_controller.dart';
import '../../stock_locations/presentation/stock_location_widgets.dart';
import '../data/products_repository.dart';
import 'widgets/stock_condition_section.dart';

enum _HistoryTab { receipts, movements, operations, costHistory }

class UnifiedProductDetailPage extends ConsumerStatefulWidget {
  const UnifiedProductDetailPage({
    required this.productId,
    this.focusEdit = false,
    this.initialTabParam,
    this.preferredDraftId,
    super.key,
  });

  final int productId;
  final bool focusEdit;
  final String? initialTabParam;
  final String? preferredDraftId;

  @override
  ConsumerState<UnifiedProductDetailPage> createState() =>
      _UnifiedProductDetailPageState();
}

class _UnifiedProductDetailPageState
    extends ConsumerState<UnifiedProductDetailPage>
    with WidgetsBindingObserver {
  bool _isLoading = true;
  bool _isBackgroundRefreshing = false;
  ApiFailure? _loadError;
  InventoryProduct? _product;
  ProductBookingsSummary? _bookingsSummary;
  bool _didMutate = false;
  Timer? _pollingTimer;
  Timer? _realtimeDebounce;
  StreamSubscription<InventoryAvailabilityEvent>? _realtimeSub;
  StreamSubscription<ReverbConnectionState>? _reverbStateSub;
  ReverbClient? _reverbClient;
  String? _productChannel;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  // Bagian A — Identitas & Harga Jual
  final _editFormKey = GlobalKey<FormState>();
  final _itemCodeController = TextEditingController();
  final _nameController = TextEditingController();
  final _piecesPerBoxController = TextEditingController();
  final _pricePieceController = TextEditingController();
  final _priceBoxController = TextEditingController();
  bool _isActive = true;
  bool _hasUnsavedDraft = false;
  bool _bypassLeaveGuard = false;
  VoidCallback? _unregisterGuard;
  bool _isSavingEdit = false;
  bool _isDeleting = false;
  String? _editError;
  Map<String, List<String>> _editFieldErrors = const <String, List<String>>{};
  bool _ackSimilarName = false;
  bool _ackEditBelowCost = false;

  // Bagian C1 — Restock / Stok Awal inline form
  StockReceiptType? _activeStockAction;
  final _stockFormKey = GlobalKey<FormState>();
  final _stockQtyController = TextEditingController(text: '1');
  StockInputUnit _stockUnit = StockInputUnit.pcs;
  final _stockCostController = TextEditingController();
  final _stockNotesController = TextEditingController();
  bool _setAsLatestCost = false;
  bool _isSubmittingStock = false;
  String? _stockError;
  bool _stockAmbiguousNetwork = false;
  String? _stockIdempotencyKey;
  String? _stockPayloadSignature;
  late final FormDraftCoordinator _editCoordinator;
  late final FormDraftCoordinator _stockCoordinator;
  late final FormDraftCoordinator _costCoordinator;

  // Bagian C2 — Ubah Modal inline form
  bool _showCostForm = false;
  final _costFormKey = GlobalKey<FormState>();
  final _newCostController = TextEditingController();
  final _costReasonController = TextEditingController();
  bool _isSavingCost = false;
  String? _costError;

  // Bagian D — Riwayat
  _HistoryTab _historyTab = _HistoryTab.receipts;
  bool _isLoadingHistory = false;
  String? _historyError;
  StockReceiptPageResult? _receiptsPage;
  StockMovementPageResult? _movementsPage;
  StockOperationPageResult? _operationsPage;
  CostHistoryPageResult? _costHistoryPage;
  StockOperationType? _operationsTypeFilter;
  StockBucket? _operationsBucketFilter;
  int _historyPageNum = 1;

  @override
  void initState() {
    super.initState();
    _editCoordinator = FormDraftCoordinator.of(
      context,
      formType: DraftFormType.productEdit,
      resourceId: widget.productId,
      preferredDraftId: widget.preferredDraftId,
    )..attachPayloadBuilder(_buildEditPayload);
    _stockCoordinator = FormDraftCoordinator.of(
      context,
      formType: DraftFormType.productInlineStockReceipt,
      resourceId: widget.productId,
      preferredDraftId: widget.preferredDraftId,
    )..attachPayloadBuilder(_buildInlineStockPayload);
    _costCoordinator = FormDraftCoordinator.of(
      context,
      formType: DraftFormType.productInlineCostAdjust,
      resourceId: widget.productId,
      preferredDraftId: widget.preferredDraftId,
    )..attachPayloadBuilder(_buildInlineCostPayload);
    _historyTab = switch (widget.initialTabParam?.toLowerCase()) {
      'pergerakan' => _HistoryTab.movements,
      'operasi' => _HistoryTab.operations,
      'modal' => _HistoryTab.costHistory,
      _ => _HistoryTab.receipts,
    };
    WidgetsBinding.instance.addObserver(this);
    _unregisterGuard = ref
        .read(navigationGuardRegistryProvider)
        .register(_confirmLeavePage);
    Future.microtask(_loadProduct);
    _listenRealtime();
    _startPolling();
  }

  Future<bool> _confirmLeavePage() async {
    if (_bypassLeaveGuard) return true;
    final canLeave = await _ensureNoUnsavedDraft();
    if (canLeave && mounted) {
      _bypassLeaveGuard = true;
    }
    return canLeave;
  }

  void _listenRealtime() {
    final reverb = ref.read(reverbClientProvider);
    _reverbClient = reverb;
    final auth = ref.read(authControllerProvider);
    final storeId = auth is AuthAuthenticated ? auth.user.storeId : null;
    if (storeId != null) {
      _productChannel = ReverbClient.productChannel(storeId, widget.productId);
      reverb.subscribe(_productChannel!);
    }
    _realtimeSub = reverb.availabilityEvents.listen((event) {
      if (!mounted || event.productId != widget.productId) return;
      final currentRev = _product?.inventoryRevision ?? -1;
      if (event.inventoryRevision <= currentRev) return;
      _realtimeDebounce?.cancel();
      _realtimeDebounce = Timer(const Duration(milliseconds: 250), () {
        if (!mounted || _lifecycleState != AppLifecycleState.resumed) return;
        _backgroundRefresh();
      });
    });
    _reverbStateSub = reverb.connectionStateStream.listen((state) {
      if (!mounted) return;
      if (state == ReverbConnectionState.connected &&
          _lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent != false) {
        _backgroundRefresh();
      }
    });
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
      if (ref.read(reverbClientProvider).currentState ==
          ReverbConnectionState.connected) {
        return;
      }
      _backgroundRefresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
  }

  ({
    Map<String, dynamic> fields,
    Map<String, dynamic>? versionSnapshot,
    String? summaryTitle,
  })
  _buildEditPayload() {
    final p = _product;
    return (
      fields: <String, dynamic>{
        'item_code': _itemCodeController.text,
        'name': _nameController.text,
        'pieces_per_box': _piecesPerBoxController.text,
        'selling_price_piece': _pricePieceController.text,
        'selling_price_box': _priceBoxController.text,
        'is_active': _isActive,
      },
      versionSnapshot: p == null
          ? null
          : <String, dynamic>{
              'version': p.version,
              'pieces_per_box': p.piecesPerBox,
              'selling_price_piece': p.sellingPricePiece,
              'selling_price_box': p.sellingPriceBox,
              'latest_cost_piece': p.latestCostPiece,
              'is_active': p.isActive,
            },
      summaryTitle: p != null ? '${p.itemCode} — ${p.name}' : null,
    );
  }

  ({
    Map<String, dynamic> fields,
    Map<String, dynamic>? versionSnapshot,
    String? summaryTitle,
  })
  _buildInlineStockPayload() {
    final p = _product;
    return (
      fields: <String, dynamic>{
        'receipt_type':
            (_activeStockAction ?? StockReceiptType.restock).apiValue,
        'unit': _stockUnit.apiValue,
        'qty': _stockQtyController.text,
        'cost': _stockCostController.text,
        'set_as_latest_cost': _setAsLatestCost,
        'notes': _stockNotesController.text,
      },
      versionSnapshot: p == null
          ? null
          : <String, dynamic>{
              'version': p.version,
              'pieces_per_box': p.piecesPerBox,
              'latest_cost_piece': p.latestCostPiece,
              'is_active': p.isActive,
            },
      summaryTitle: p != null ? '${p.itemCode} — ${p.name}' : null,
    );
  }

  ({
    Map<String, dynamic> fields,
    Map<String, dynamic>? versionSnapshot,
    String? summaryTitle,
  })
  _buildInlineCostPayload() {
    final p = _product;
    return (
      fields: <String, dynamic>{
        'latest_cost_piece': _newCostController.text,
        'reason': _costReasonController.text,
      },
      versionSnapshot: p == null
          ? null
          : <String, dynamic>{
              'version': p.version,
              'latest_cost_piece': p.latestCostPiece,
              'selling_price_piece': p.sellingPricePiece,
              'selling_price_box': p.sellingPriceBox,
              'is_active': p.isActive,
            },
      summaryTitle: p != null ? '${p.itemCode} — ${p.name}' : null,
    );
  }

  void _applyRecoveredEditDraft(LocalDraftRecord record) {
    final f = record.fields;
    setState(() {
      _itemCodeController.text = (f['item_code'] as String?) ?? '';
      _nameController.text = (f['name'] as String?) ?? '';
      _piecesPerBoxController.text = (f['pieces_per_box'] as String?) ?? '';
      _pricePieceController.text = formatMoneyDraftForInput(
        (f['selling_price_piece'] as String?) ?? '',
      );
      _priceBoxController.text = formatMoneyDraftForInput(
        (f['selling_price_box'] as String?) ?? '',
      );
      if (f['is_active'] is bool) _isActive = f['is_active'] as bool;
      _hasUnsavedDraft = true;
      _ackSimilarName = false;
      _ackEditBelowCost = false;
      _editError = null;
    });
    final p = _product;
    if (p != null) {
      _editCoordinator.evaluateServerSnapshotDrift(
        savedSnapshot: record.versionSnapshot,
        latestServerSnapshot: <String, dynamic>{
          'version': p.version,
          'pieces_per_box': p.piecesPerBox,
          'selling_price_piece': p.sellingPricePiece,
          'selling_price_box': p.sellingPriceBox,
          'latest_cost_piece': p.latestCostPiece,
          'is_active': p.isActive,
        },
      );
    }
  }

  void _applyRecoveredInlineStockDraft(LocalDraftRecord record) {
    final f = record.fields;
    setState(() {
      _activeStockAction = f['receipt_type'] == 'initial_stock'
          ? StockReceiptType.initialStock
          : StockReceiptType.restock;
      _stockUnit = f['unit'] == 'box' ? StockInputUnit.box : StockInputUnit.pcs;
      _stockQtyController.text = (f['qty'] as String?) ?? '1';
      _stockCostController.text = formatMoneyDraftForInput(
        (f['cost'] as String?) ?? '',
      );
      _setAsLatestCost = f['set_as_latest_cost'] == true;
      _stockNotesController.text = (f['notes'] as String?) ?? '';
      _stockError = null;
    });
    if (record.pendingOperation?.idempotencyKey != null) {
      _stockIdempotencyKey = record.pendingOperation!.idempotencyKey;
      _stockPayloadSignature = null;
    }
    final p = _product;
    if (p != null) {
      _stockCoordinator.evaluateServerSnapshotDrift(
        savedSnapshot: record.versionSnapshot,
        latestServerSnapshot: <String, dynamic>{
          'version': p.version,
          'pieces_per_box': p.piecesPerBox,
          'latest_cost_piece': p.latestCostPiece,
          'is_active': p.isActive,
        },
      );
    }
  }

  void _applyRecoveredInlineCostDraft(LocalDraftRecord record) {
    final f = record.fields;
    setState(() {
      _showCostForm = true;
      _newCostController.text = formatMoneyDraftForInput(
        (f['latest_cost_piece'] as String?) ?? '',
      );
      _costReasonController.text = (f['reason'] as String?) ?? '';
      _costError = null;
    });
    final p = _product;
    if (p != null) {
      _costCoordinator.evaluateServerSnapshotDrift(
        savedSnapshot: record.versionSnapshot,
        latestServerSnapshot: <String, dynamic>{
          'version': p.version,
          'latest_cost_piece': p.latestCostPiece,
          'selling_price_piece': p.sellingPricePiece,
          'selling_price_box': p.sellingPriceBox,
          'is_active': p.isActive,
        },
      );
    }
  }

  @override
  void dispose() {
    _editCoordinator.dispose();
    _stockCoordinator.dispose();
    _costCoordinator.dispose();
    _unregisterGuard?.call();
    WidgetsBinding.instance.removeObserver(this);
    _pollingTimer?.cancel();
    _realtimeDebounce?.cancel();
    _realtimeSub?.cancel();
    _reverbStateSub?.cancel();
    if (_productChannel != null) {
      _reverbClient?.unsubscribe(_productChannel!);
    }
    _itemCodeController.dispose();
    _nameController.dispose();
    _piecesPerBoxController.dispose();
    _pricePieceController.dispose();
    _priceBoxController.dispose();
    _stockQtyController.dispose();
    _stockCostController.dispose();
    _stockNotesController.dispose();
    _newCostController.dispose();
    _costReasonController.dispose();
    super.dispose();
  }

  Future<void> _loadProduct({bool preserveDraft = false}) async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final product = await ref
          .read(inventoryRepositoryProvider)
          .fetchInventoryProductDetail(widget.productId);
      ProductBookingsSummary? bookings;
      try {
        bookings = await ref
            .read(ordersRepositoryProvider)
            .fetchProductBookings(widget.productId);
      } on ApiFailure {
        bookings = null;
      }
      if (!mounted) return;
      _product = product;
      _bookingsSummary = bookings;
      if (!preserveDraft) {
        _syncEditControllersFromProduct(product);
      }
      setState(() => _isLoading = false);

      final auth = ref.read(authControllerProvider);
      if (auth is AuthAuthenticated &&
          auth.user.role == UserRole.administrator) {
        await _editCoordinator.checkForRecoverableDraft();
        await _stockCoordinator.checkForRecoverableDraft();
        await _costCoordinator.checkForRecoverableDraft();
        await _loadHistory(page: 1);
      }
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
        _isSavingEdit ||
        _isSubmittingStock ||
        _isSavingCost ||
        _isDeleting ||
        _product == null) {
      return;
    }
    _isBackgroundRefreshing = true;
    try {
      final product = await ref
          .read(inventoryRepositoryProvider)
          .fetchInventoryProductDetail(widget.productId);
      ProductBookingsSummary? bookings;
      try {
        bookings = await ref
            .read(ordersRepositoryProvider)
            .fetchProductBookings(widget.productId);
      } on ApiFailure {
        bookings = _bookingsSummary;
      }
      if (!mounted) return;
      setState(() {
        _product = product;
        _bookingsSummary = bookings;
      });
    } on ApiFailure {
      // Keep last known product state on transient background refresh failures.
    } finally {
      _isBackgroundRefreshing = false;
    }
  }

  void _syncEditControllersFromProduct(InventoryProduct product) {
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
    _hasUnsavedDraft = false;
    _editError = null;
    _editFieldErrors = const <String, List<String>>{};
    _ackSimilarName = false;
    _ackEditBelowCost = false;
  }

  void _markDraftChanged({
    bool nameChanged = false,
    bool priceChanged = false,
  }) {
    setState(() {
      _hasUnsavedDraft = true;
      if (nameChanged) _ackSimilarName = false;
      if (priceChanged) _ackEditBelowCost = false;
    });
    _editCoordinator.scheduleAutosave();
  }

  Future<bool> _ensureNoUnsavedDraft() async {
    if (!_hasUnsavedDraft) return true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Perubahan Belum Disimpan'),
        content: const Text(
          'Anda memiliki perubahan identitas/harga yang belum disimpan. '
          'Simpan perubahan atau batalkan draft terlebih dahulu sebelum '
          'melanjutkan tindakan persediaan/modal.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Batalkan Draft'),
          ),
        ],
      ),
    );
    if (discard == true && _product != null && mounted) {
      await _editCoordinator.discardDraft();
      if (!mounted) return false;
      setState(() => _syncEditControllersFromProduct(_product!));
      return true;
    }
    return false;
  }

  // --- Bagian A: Simpan Perubahan Barang ---
  Future<void> _saveProductChanges() async {
    if (_isSavingEdit || _product == null) return;
    if (!(_editFormKey.currentState?.validate() ?? false)) return;
    if (_editCoordinator.hasUnreviewedServerDrift) {
      setState(() {
        _editError =
            'Data barang di server berubah sejak draft dibuat. Tandai sudah meninjau perubahan sebelum menyimpan.';
      });
      return;
    }

    final piecesPerBox = int.tryParse(_piecesPerBoxController.text.trim());
    final pricePiece = DecimalPrice.normalizeInput(_pricePieceController.text);
    final priceBox = DecimalPrice.normalizeInput(_priceBoxController.text);
    final version = _product!.version;
    if (piecesPerBox == null ||
        pricePiece == null ||
        priceBox == null ||
        version == null) {
      return;
    }

    final prep = await _editCoordinator.prepareMutation(
      operationName: 'admin.products.update',
      supportsRecoveryLookup: false,
      supportsSafeIdempotentReplay: false,
      canonicalPayload: <String, dynamic>{
        'product_id': _product!.id,
        'item_code': _itemCodeController.text.trim(),
        'name': _nameController.text.trim(),
        'pieces_per_box': piecesPerBox,
        'selling_price_piece': pricePiece,
        'selling_price_box': priceBox,
        'is_active': _isActive,
        'version': version,
      },
      resourceVersionAtAttempt: version,
    );
    if (!mounted) return;
    if (!prep.canProceed) {
      setState(() => _editError = prep.blockedMessage);
      return;
    }

    setState(() {
      _isSavingEdit = true;
      _editError = null;
      _editFieldErrors = const <String, List<String>>{};
    });

    try {
      await ref
          .read(productsRepositoryProvider)
          .updateProduct(
            id: _product!.id,
            itemCode: _itemCodeController.text,
            name: _nameController.text,
            piecesPerBox: piecesPerBox,
            sellingPricePiece: pricePiece,
            sellingPriceBox: priceBox,
            isActive: _isActive,
            version: version,
            acknowledgeSimilarName: _ackSimilarName,
            acknowledgeBelowCost: _ackEditBelowCost,
          );
      if (!mounted) return;
      _didMutate = true;
      await _editCoordinator.markSubmitSucceededAndClearDraft();
      if (!mounted) return;
      AppSnackBar.showSuccess(
        'Perubahan barang berhasil disimpan.',
        context: context,
      );
      await _loadProduct(preserveDraft: false);
    } on SimilarNameConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSavingEdit = false);
      final ok = await _showConfirmDialog(
        title: 'Nama Barang Mirip Ditemukan',
        message: failure.message,
        confirmLabel: 'Tetap Simpan',
      );
      if (ok == true && mounted) {
        _ackSimilarName = true;
        await _saveProductChanges();
      }
    } on BelowCostConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSavingEdit = false);
      final ok = await _showBelowCostDialog(failure);
      if (ok == true && mounted) {
        _ackEditBelowCost = true;
        await _saveProductChanges();
      }
    } on VersionConflictFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSavingEdit = false);
      await _handleVersionConflict(failure);
    } on ValidationFailure catch (failure) {
      if (!mounted) return;
      await _editCoordinator.markMutationRejected(failure.message);
      if (!mounted) return;
      setState(() {
        _editError = failure.message;
        _editFieldErrors = failure.fieldErrors;
      });
    } on NetworkConnectionFailure catch (failure) {
      if (!mounted) return;
      const msg =
          'Hasil perubahan barang belum dapat dipastikan karena koneksi terputus/timeout. '
          'Muat ulang detail barang sebelum mengirim ulang.';
      await _editCoordinator.markMutationAmbiguous(errorMessage: msg);
      if (!mounted) return;
      setState(() => _editError = '${failure.message} $msg');
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _editCoordinator.markMutationRejected(failure.message);
      if (!mounted) return;
      setState(() => _editError = failure.message);
    } finally {
      if (mounted && _isSavingEdit) {
        setState(() => _isSavingEdit = false);
      }
    }
  }

  Future<void> _toggleProductStatus() async {
    if (_product == null || _isSavingEdit) return;
    if (!await _ensureNoUnsavedDraft()) return;
    if (!mounted) return;

    final nextActive = !_product!.isActive;
    final label = nextActive ? 'Aktifkan' : 'Nonaktifkan';
    final ok = await _showConfirmDialog(
      title: '$label Barang?',
      message: nextActive
          ? 'Barang "${_product!.name}" akan diaktifkan kembali.'
          : 'Barang "${_product!.name}" akan dinonaktifkan.',
      confirmLabel: label,
    );
    if (ok != true || !mounted) return;

    final version = _product!.version;
    if (version == null) return;

    setState(() => _isSavingEdit = true);
    try {
      await ref
          .read(productsRepositoryProvider)
          .updateProductStatus(
            id: _product!.id,
            isActive: nextActive,
            version: version,
          );
      if (!mounted) return;
      _didMutate = true;
      await _loadProduct(preserveDraft: false);
    } on VersionConflictFailure catch (failure) {
      if (!mounted) return;
      await _handleVersionConflict(failure);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      AppSnackBar.showError(failure.message, context: context);
    } finally {
      if (mounted) setState(() => _isSavingEdit = false);
    }
  }

  Future<void> _deleteProduct() async {
    final p = _product;
    if (p == null || _isSavingEdit || _isDeleting) return;
    if (!await _ensureNoUnsavedDraft()) return;
    if (!mounted) return;

    // Hapus permanen tetap ditawarkan meski barang berriwayat:
    // riwayat transaksi tetap ada dan tampil. Bila masih ada pesanan
    // aktif, backend menolak dan pesannya ditampilkan apa adanya.
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Hapus Barang?'),
        content: Text(
          'Hapus permanen barang ${p.itemCode} — ${p.name}?\n\n'
          'Barang akan benar-benar dihapus dari daftar dan stok semua '
          'lokasi (store dan gudang luar), meski sudah pernah '
          'bertransaksi. Riwayat transaksi yang sudah ada tetap ada '
          'dan tetap tampil.\n\n'
          'Bila barang masih dipakai pesanan aktif, server akan '
          'menolak penghapusan ini. Tindakan ini tidak dapat dibatalkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Hapus Barang'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final version = p.version;
    if (version == null) return;

    setState(() => _isDeleting = true);
    try {
      final result = await ref
          .read(productsRepositoryProvider)
          .deleteProduct(id: p.id, version: version);
      if (!mounted) return;
      _didMutate = true;
      _hasUnsavedDraft = false;
      _bypassLeaveGuard = true;
      AppSnackBar.showSuccess(
        result.itemCode.isEmpty
            ? 'Barang ${p.itemCode} berhasil dihapus permanen. '
                  'Riwayat transaksi tetap tampil.'
            : 'Barang ${result.itemCode} berhasil dihapus permanen. '
                  'Riwayat transaksi tetap tampil.',
        context: context,
      );
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go(AppRoutes.adminProducts);
      }
    } on ProductDeleteBlockedFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      await _showDeleteBlockedDialog(failure.message);
    } on VersionConflictFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      await _handleVersionConflict(failure);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      AppSnackBar.showError(failure.message, context: context);
    } finally {
      if (mounted && _isDeleting) {
        setState(() => _isDeleting = false);
      }
    }
  }

  Future<void> _showDeleteBlockedDialog(String message) async {
    // Tampilkan pesan backend apa adanya (mis. masih ada pesanan aktif).
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Barang Tidak Dapat Dihapus'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  // --- Bagian C1: Tambah Stok / Input Stok Awal ---
  Future<void> _openStockAction(StockReceiptType type) async {
    if (!await _ensureNoUnsavedDraft()) return;
    if (!mounted) return;
    setState(() {
      _activeStockAction = type;
      _stockError = null;
      _stockAmbiguousNetwork = false;
      if (_product?.latestCostPiece == null) {
        _setAsLatestCost = true;
      }
    });
  }

  String _computeStockSignature(StockReceiptItemInput item) {
    return '${_activeStockAction!.apiValue}|${_stockNotesController.text.trim()}|'
        '${item.productId}:${item.inputQuantity}:${item.inputUnit.apiValue}:'
        '${item.expectedPiecesPerBox}:${item.unitCostPiece}:${item.setAsLatestCost}';
  }

  Future<void> _submitStock({
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  }) async {
    if (_isSubmittingStock || _product == null || _activeStockAction == null) {
      return;
    }
    if (!(_stockFormKey.currentState?.validate() ?? false)) return;

    final qty = int.tryParse(_stockQtyController.text.trim());
    final cost = DecimalPrice.normalizeInput(_stockCostController.text);
    if (qty == null || cost == null) return;

    final item = StockReceiptItemInput(
      productId: _product!.id,
      inputQuantity: qty,
      inputUnit: _stockUnit,
      expectedPiecesPerBox: _stockUnit == StockInputUnit.box
          ? _product!.piecesPerBox
          : null,
      unitCostPiece: cost,
      setAsLatestCost: _setAsLatestCost,
    );

    final sig = _computeStockSignature(item);
    if (_stockIdempotencyKey == null || _stockPayloadSignature != sig) {
      _stockIdempotencyKey = IdempotencyKey.generateUuidV4();
      _stockPayloadSignature = sig;
    }
    if (_stockCoordinator.hasUnreviewedServerDrift) {
      setState(() {
        _stockError =
            'Data barang di server berubah sejak draft dibuat. Tinjau ulang perubahan sebelum menyimpan.';
      });
      return;
    }

    if (!acknowledgeZeroCost && !acknowledgeBelowCost) {
      final totalPcs = _stockUnit == StockInputUnit.box
          ? qty * _product!.piecesPerBox
          : qty;
      final confirmed = await _showConfirmDialog(
        title: 'Konfirmasi ${_activeStockAction!.displayLabel}',
        message:
            'Produk: ${_product!.itemCode} — ${_product!.name}\n'
            'Jumlah: $totalPcs pcs\n'
            'Modal penerimaan per pcs: ${DecimalPrice.formatIdr(cost)}\n'
            'Modal terbaru berubah: '
            '${(_product!.latestCostPiece == null || _setAsLatestCost) ? 'Ya' : 'Tidak'}',
        confirmLabel: 'Konfirmasi',
      );
      if (confirmed != true || !mounted) return;
    }

    final prep = await _stockCoordinator.prepareMutation(
      operationName: _activeStockAction == StockReceiptType.initialStock
          ? RecoveryOperationType.inventoryInitialStock.apiValue
          : RecoveryOperationType.inventoryRestock.apiValue,
      supportsRecoveryLookup: true,
      supportsSafeIdempotentReplay: true,
      idempotencyKey: _stockIdempotencyKey,
      canonicalPayload: <String, dynamic>{
        'product_id': _product!.id,
        'input_quantity': item.inputQuantity,
        'input_unit': item.inputUnit.apiValue,
        'unit_cost_piece': item.unitCostPiece,
        'set_as_latest_cost': item.setAsLatestCost,
        'notes': _stockNotesController.text.trim(),
      },
      resourceVersionAtAttempt: _product!.version,
    );
    if (!mounted) return;
    if (!prep.canProceed) {
      setState(() => _stockError = prep.blockedMessage);
      return;
    }

    setState(() {
      _isSubmittingStock = true;
      _stockError = null;
      _stockAmbiguousNetwork = false;
    });

    try {
      final repo = ref.read(inventoryRepositoryProvider);
      final result = _activeStockAction == StockReceiptType.initialStock
          ? await repo.submitInitialStock(
              idempotencyKey: _stockIdempotencyKey!,
              items: <StockReceiptItemInput>[item],
              notes: _stockNotesController.text,
              acknowledgeZeroCost: acknowledgeZeroCost,
              acknowledgeBelowCost: acknowledgeBelowCost,
            )
          : await repo.submitRestock(
              idempotencyKey: _stockIdempotencyKey!,
              items: <StockReceiptItemInput>[item],
              notes: _stockNotesController.text,
              acknowledgeZeroCost: acknowledgeZeroCost,
              acknowledgeBelowCost: acknowledgeBelowCost,
            );

      if (!mounted) return;
      _didMutate = true;
      _stockIdempotencyKey = null;
      _stockPayloadSignature = null;
      _stockQtyController.text = '1';
      _stockCostController.clear();
      _stockNotesController.clear();
      await _stockCoordinator.markSubmitSucceededAndClearDraft();
      if (!mounted) return;
      setState(() {
        _activeStockAction = null;
        _isSubmittingStock = false;
      });
      AppSnackBar.showSuccess(
        'Dokumen ${result.receipt.receiptNumber} berhasil diposting.',
        context: context,
      );
      await _loadProduct(preserveDraft: false);
    } on ZeroCostConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmittingStock = false);
      final ok = await _showConfirmDialog(
        title: 'Konfirmasi Modal Nol',
        message: failure.message,
        confirmLabel: 'Tetap Lanjut',
      );
      if (ok == true && mounted) {
        await _submitStock(
          acknowledgeZeroCost: true,
          acknowledgeBelowCost: acknowledgeBelowCost,
        );
      }
    } on BelowCostConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmittingStock = false);
      final ok = await _showBelowCostDialog(failure);
      if (ok == true && mounted) {
        await _submitStock(
          acknowledgeZeroCost: acknowledgeZeroCost,
          acknowledgeBelowCost: true,
        );
      }
    } on PiecesPerBoxConflictFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSubmittingStock = false;
        _stockError = failure.message;
      });
      await _loadProduct(preserveDraft: false);
    } on NetworkConnectionFailure catch (failure) {
      if (!mounted) return;
      const msg =
          'Hasil belum dapat dipastikan. Periksa riwayat/hasil penerimaan terlebih dahulu atau kirim ulang dengan key yang sama.';
      await _stockCoordinator.markMutationAmbiguous(errorMessage: msg);
      if (!mounted) return;
      setState(() {
        _isSubmittingStock = false;
        _stockError = '${failure.message} $msg';
        _stockAmbiguousNetwork = true;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _stockCoordinator.markMutationRejected(failure.message);
      if (!mounted) return;
      setState(() {
        _isSubmittingStock = false;
        _stockError = failure.message;
      });
    }
  }

  // --- Bagian C2: Ubah Modal Terbaru ---
  Future<void> _openCostForm() async {
    if (!await _ensureNoUnsavedDraft()) return;
    if (!mounted) return;
    setState(() {
      _showCostForm = !_showCostForm;
      _costError = null;
      if (_showCostForm && _product?.latestCostPiece != null) {
        _newCostController.text = DecimalPrice.formatForInput(
          _product!.latestCostPiece!,
        );
      }
    });
  }

  Future<void> _saveCostChange({
    bool acknowledgeZeroCost = false,
    bool acknowledgeBelowCost = false,
  }) async {
    if (_isSavingCost || _product == null) return;
    if (!(_costFormKey.currentState?.validate() ?? false)) return;
    if (_costCoordinator.hasUnreviewedServerDrift) {
      setState(() {
        _costError =
            'Data barang/modal di server berubah sejak draft dibuat. Tinjau ulang sebelum menyimpan.';
      });
      return;
    }

    final cost = DecimalPrice.normalizeInput(_newCostController.text);
    final version = _product!.version;
    if (cost == null || version == null) return;

    final prep = await _costCoordinator.prepareMutation(
      operationName: 'admin.products.cost_update',
      supportsRecoveryLookup: false,
      supportsSafeIdempotentReplay: false,
      canonicalPayload: <String, dynamic>{
        'product_id': _product!.id,
        'version': version,
        'latest_cost_piece': cost,
        'reason': _costReasonController.text.trim(),
      },
      resourceVersionAtAttempt: version,
    );
    if (!mounted) return;
    if (!prep.canProceed) {
      setState(() => _costError = prep.blockedMessage);
      return;
    }

    setState(() {
      _isSavingCost = true;
      _costError = null;
    });

    try {
      await ref
          .read(inventoryRepositoryProvider)
          .updateProductCost(
            productId: _product!.id,
            version: version,
            latestCostPiece: cost,
            reason: _costReasonController.text,
            acknowledgeZeroCost: acknowledgeZeroCost,
            acknowledgeBelowCost: acknowledgeBelowCost,
          );
      if (!mounted) return;
      _didMutate = true;
      _costReasonController.clear();
      await _costCoordinator.markSubmitSucceededAndClearDraft();
      if (!mounted) return;
      setState(() {
        _showCostForm = false;
        _isSavingCost = false;
      });
      AppSnackBar.showSuccess(
        'Modal terbaru berhasil diperbarui.',
        context: context,
      );
      await _loadProduct(preserveDraft: false);
    } on ZeroCostConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSavingCost = false);
      final ok = await _showConfirmDialog(
        title: 'Konfirmasi Modal Nol',
        message: failure.message,
        confirmLabel: 'Tetap Lanjut',
      );
      if (ok == true && mounted) {
        await _saveCostChange(
          acknowledgeZeroCost: true,
          acknowledgeBelowCost: acknowledgeBelowCost,
        );
      }
    } on BelowCostConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSavingCost = false);
      final ok = await _showBelowCostDialog(failure);
      if (ok == true && mounted) {
        await _saveCostChange(
          acknowledgeZeroCost: acknowledgeZeroCost,
          acknowledgeBelowCost: true,
        );
      }
    } on VersionConflictFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSavingCost = false);
      await _handleVersionConflict(failure);
    } on NetworkConnectionFailure catch (failure) {
      if (!mounted) return;
      const msg =
          'Hasil perubahan modal belum dapat dipastikan. Periksa tab Riwayat Modal sebelum mengirim ulang.';
      await _costCoordinator.markMutationAmbiguous(errorMessage: msg);
      if (!mounted) return;
      setState(() {
        _isSavingCost = false;
        _costError = '${failure.message} $msg';
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _costCoordinator.markMutationRejected(failure.message);
      if (!mounted) return;
      setState(() {
        _isSavingCost = false;
        _costError = failure.message;
      });
    }
  }

  // --- Bagian D: Riwayat ---
  Future<void> _loadHistory({required int page}) async {
    setState(() {
      _isLoadingHistory = true;
      _historyError = null;
      _historyPageNum = page;
    });

    try {
      final repo = ref.read(inventoryRepositoryProvider);
      switch (_historyTab) {
        case _HistoryTab.receipts:
          final res = await repo.fetchReceipts(
            page: page,
            perPage: 10,
            productId: widget.productId,
          );
          if (!mounted) return;
          setState(() {
            _receiptsPage = res;
            _isLoadingHistory = false;
          });
        case _HistoryTab.movements:
          final res = await repo.fetchMovements(
            page: page,
            perPage: 10,
            productId: widget.productId,
          );
          if (!mounted) return;
          setState(() {
            _movementsPage = res;
            _isLoadingHistory = false;
          });
        case _HistoryTab.operations:
          final res = await repo.fetchStockOperations(
            page: page,
            perPage: 10,
            productId: widget.productId,
            operationType: _operationsTypeFilter,
            stockBucket: _operationsBucketFilter,
          );
          if (!mounted) return;
          setState(() {
            _operationsPage = res;
            _isLoadingHistory = false;
          });
        case _HistoryTab.costHistory:
          final res = await repo.fetchCostHistory(
            productId: widget.productId,
            page: page,
            perPage: 10,
          );
          if (!mounted) return;
          setState(() {
            _costHistoryPage = res;
            _isLoadingHistory = false;
          });
      }
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isLoadingHistory = false;
        _historyError = failure.message;
      });
    }
  }

  Future<void> _handleVersionConflict(VersionConflictFailure failure) async {
    final reload = await _showConfirmDialog(
      title: 'Konflik Versi Data',
      message: failure.message,
      confirmLabel: 'Muat Ulang Data Terbaru',
      cancelLabel: 'Tutup',
    );
    if (reload == true && mounted) {
      await _loadProduct(preserveDraft: false);
    }
  }

  Future<bool?> _showConfirmDialog({
    required String title,
    required String message,
    required String confirmLabel,
    String cancelLabel = 'Kembali Periksa',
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
            child: Text(cancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirmLabel),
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
          width: 440,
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

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final role = authState is AuthAuthenticated
        ? authState.user.role
        : UserRole.sales;
    final isAdmin = role == UserRole.administrator;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    void navigateBack() {
      if (context.canPop()) {
        context.pop(_didMutate);
      } else {
        context.go(AppRoutes.productsFor(role));
      }
    }

    return PopScope(
      canPop: _bypassLeaveGuard || !_hasUnsavedDraft,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final canLeave = await _confirmLeavePage();
        if (canLeave && context.mounted) {
          navigateBack();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: ResponsiveCenterContainer(
            maxWidth: 960,
            onRefresh: () async {
              if (_isLoading) return;
              if (await _ensureNoUnsavedDraft()) {
                await _loadProduct(preserveDraft: false);
              }
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeader(
                  title: _product?.name ?? 'Detail Barang & Stok',
                  subtitle: _product != null
                      ? 'Kode: ${_product!.itemCode}'
                      : null,
                  onBack: () async {
                    if (await _confirmLeavePage() && context.mounted) {
                      navigateBack();
                    }
                  },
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
                            onPressed: () => _loadProduct(),
                            child: const Text('Coba Lagi'),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (isAdmin)
                  _buildAdminBody(theme, colorScheme)
                else
                  _buildSalesBody(theme, colorScheme),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSalesBody(ThemeData theme, ColorScheme colorScheme) {
    final p = _product!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              p.itemCode,
              style: theme.textTheme.labelLarge?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              p.name,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const Divider(height: 28),
            _InfoRow('Stok Layak Jual', '${p.sellableStock} pcs'),
            _InfoRow('Dibooking', '${p.reservedStock} pcs'),
            _InfoRow('Ditahan Sementara', '${p.tempReservedStock} pcs'),
            _InfoRow(
              p.stockLocations.isNotEmpty
                  ? 'Tersedia (total semua lokasi)'
                  : 'Tersedia',
              '${p.effectiveAvailableStock} pcs',
            ),
            _InfoRow('Isi per Dus', '${p.piecesPerBox} pcs/dus'),
            _InfoRow('Harga Jual Pcs', p.formattedPricePiece),
            _InfoRow('Harga Jual Dus', p.formattedPriceBox),
            _buildBookingsSummaryBlock(theme, colorScheme),
          ],
        ),
      ),
    );
  }

  Widget _buildAdminBody(ThemeData theme, ColorScheme colorScheme) {
    final p = _product!;
    final isWide = MediaQuery.sizeOf(context).width >= 800;

    final sectionA = _buildSectionA(theme, colorScheme, p);
    final sectionB = _buildSectionB(theme, colorScheme, p);
    final sectionC = _buildSectionC(theme, colorScheme, p);
    final sectionD = _buildSectionD(theme, colorScheme);

    if (isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sectionB,
          const SizedBox(height: 16),
          sectionA,
          const SizedBox(height: 16),
          sectionC,
          const SizedBox(height: 16),
          sectionD,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sectionB,
        const SizedBox(height: 12),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            initiallyExpanded: true,
            title: const Text(
              'Informasi barang & harga',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: _buildEditFormContent(colorScheme, p),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            initiallyExpanded: _activeStockAction != null || _showCostForm,
            title: const Text(
              'Tindakan tambah stok & modal',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: _buildSectionCContent(theme, colorScheme, p),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            title: const Text(
              'Riwayat persediaan & modal',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: _buildSectionDContent(theme, colorScheme),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSectionB(
    ThemeData theme,
    ColorScheme colorScheme,
    InventoryProduct p,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Ringkasan Persediaan & Modal',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                p.isActive
                    ? StatusBadge.active(colorScheme)
                    : StatusBadge.inactive(colorScheme),
              ],
            ),
            const SizedBox(height: 14),
            Table(
              columnWidths: const <int, TableColumnWidth>{
                0: IntrinsicColumnWidth(),
                1: FixedColumnWidth(16),
                2: FlexColumnWidth(),
              },
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                _buildSummaryTableRow(
                  theme,
                  colorScheme,
                  label: 'Stok layak jual',
                  value: '${p.sellableStock} pcs',
                ),
                _buildSummaryTableRow(
                  theme,
                  colorScheme,
                  label: 'Dibooking',
                  value: '${p.reservedStock} pcs',
                ),
                _buildSummaryTableRow(
                  theme,
                  colorScheme,
                  label: 'Ditahan sementara',
                  value: '${p.tempReservedStock} pcs',
                ),
                _buildSummaryTableRow(
                  theme,
                  colorScheme,
                  label: 'Tersedia',
                  value: '${p.effectiveAvailableStock} pcs',
                  highlightValue: true,
                ),
                _buildSummaryTableRow(
                  theme,
                  colorScheme,
                  label: 'Stok tidak layak jual',
                  value: '${p.unsellableStock ?? 0} pcs',
                ),
                _buildSummaryTableRow(
                  theme,
                  colorScheme,
                  label: 'Menunggu inspeksi retur',
                  value: '${p.returnPendingInspectionStock ?? 0} pcs',
                ),
                _buildSummaryTableRow(
                  theme,
                  colorScheme,
                  label: 'Modal terbaru',
                  value: p.formattedLatestCost,
                ),
              ],
            ),
            if (p.stockLocations.isNotEmpty) ...[
              const SizedBox(height: 12),
              StockLocationBreakdown(
                locations: p.stockLocations,
                totalAvailablePieces: p.effectiveAvailableStock,
              ),
            ],
            _buildBookingsSummaryBlock(theme, colorScheme),
          ],
        ),
      ),
    );
  }

  TableRow _buildSummaryTableRow(
    ThemeData theme,
    ColorScheme colorScheme, {
    required String label,
    required String value,
    bool highlightValue = false,
  }) {
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w500,
    );
    final valueStyle = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w700,
      color: highlightValue ? colorScheme.primary : colorScheme.onSurface,
    );
    return TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: labelStyle,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Center(child: Text(':', maxLines: 1, style: labelStyle)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Semantics(
            label: '$label: $value',
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: valueStyle,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBookingsSummaryBlock(ThemeData theme, ColorScheme colorScheme) {
    final summary = _bookingsSummary;
    if (summary == null || summary.bookings.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          'Ringkasan booking: Belum ada booking aktif.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Ringkasan Booking (${summary.reservedStock} pcs)',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: summary.bookings
                .map(
                  (b) => Chip(
                    label: Text('${b.salesName}: ${b.reservedPieces} pcs'),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionA(
    ThemeData theme,
    ColorScheme colorScheme,
    InventoryProduct p,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Informasi barang & harga',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            _buildEditFormContent(colorScheme, p),
          ],
        ),
      ),
    );
  }

  Widget _buildEditFormContent(ColorScheme colorScheme, InventoryProduct p) {
    return Form(
      key: _editFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormDraftBanner(
            coordinator: _editCoordinator,
            onRestoreDraft: _applyRecoveredEditDraft,
            onDiscardDraft: () {
              if (_product != null) {
                setState(() => _syncEditControllersFromProduct(_product!));
              }
            },
            onCheckManualResult: () => _loadProduct(preserveDraft: false),
          ),
          if (_editError != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _editError!,
                style: TextStyle(color: colorScheme.onErrorContainer),
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextFormField(
            controller: _itemCodeController,
            enabled: !_isSavingEdit,
            onChanged: (_) => _markDraftChanged(),
            decoration: InputDecoration(
              labelText: 'Kode Item',
              border: const OutlineInputBorder(),
              errorText: _editFieldErrors['item_code']?.firstOrNull,
            ),
            validator: (v) =>
                (v?.trim().isEmpty ?? true) ? 'Kode item wajib diisi.' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _nameController,
            enabled: !_isSavingEdit,
            onChanged: (_) => _markDraftChanged(nameChanged: true),
            decoration: InputDecoration(
              labelText: 'Nama Barang',
              border: const OutlineInputBorder(),
              errorText: _editFieldErrors['name']?.firstOrNull,
            ),
            validator: (v) =>
                (v?.trim().isEmpty ?? true) ? 'Nama barang wajib diisi.' : null,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 200,
                child: TextFormField(
                  controller: _piecesPerBoxController,
                  enabled: !_isSavingEdit,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _markDraftChanged(priceChanged: true),
                  decoration: InputDecoration(
                    labelText: 'Isi Pcs per Dus',
                    border: const OutlineInputBorder(),
                    errorText: _editFieldErrors['pieces_per_box']?.firstOrNull,
                  ),
                  validator: (v) {
                    final n = int.tryParse(v?.trim() ?? '');
                    if (n == null || n < 1) return 'Minimal 1.';
                    return null;
                  },
                ),
              ),
              SizedBox(
                width: 240,
                child: TextFormField(
                  controller: _pricePieceController,
                  inputFormatters: const [IdrInputFormatter()],
                  enabled: !_isSavingEdit,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => _markDraftChanged(priceChanged: true),
                  decoration: InputDecoration(
                    labelText: 'Harga Jual Pcs',
                    prefixText: 'Rp ',
                    border: const OutlineInputBorder(),
                    errorText:
                        _editFieldErrors['selling_price_piece']?.firstOrNull,
                  ),
                  validator: (v) => DecimalPrice.normalizeInput(v ?? '') == null
                      ? 'Nominal tidak valid.'
                      : null,
                ),
              ),
              SizedBox(
                width: 240,
                child: TextFormField(
                  controller: _priceBoxController,
                  inputFormatters: const [IdrInputFormatter()],
                  enabled: !_isSavingEdit,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => _markDraftChanged(priceChanged: true),
                  decoration: InputDecoration(
                    labelText: 'Harga Jual per Dus (Total 1 Dus)',
                    prefixText: 'Rp ',
                    border: const OutlineInputBorder(),
                    errorText:
                        _editFieldErrors['selling_price_box']?.firstOrNull,
                  ),
                  validator: (v) => DecimalPrice.normalizeInput(v ?? '') == null
                      ? 'Nominal tidak valid.'
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const FormOfflineSubmitHint(),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton(
                onPressed: (_isSavingEdit || _isDeleting)
                    ? null
                    : _saveProductChanges,
                child: const Text('Simpan Perubahan Barang'),
              ),
              OutlinedButton(
                onPressed: (_isSavingEdit || _isDeleting)
                    ? null
                    : _toggleProductStatus,
                child: Text(
                  p.isActive ? 'Nonaktifkan Barang' : 'Aktifkan Barang',
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: colorScheme.error,
                  side: BorderSide(color: colorScheme.error),
                ),
                onPressed: (_isSavingEdit || _isDeleting)
                    ? null
                    : _deleteProduct,
                icon: _isDeleting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.delete_outline, size: 18),
                label: const Text('Hapus Barang'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSectionC(
    ThemeData theme,
    ColorScheme colorScheme,
    InventoryProduct p,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Tindakan tambah stok & modal',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            _buildSectionCContent(theme, colorScheme, p),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionCContent(
    ThemeData theme,
    ColorScheme colorScheme,
    InventoryProduct p,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (p.hasStockHistory != true)
              FilledButton.tonalIcon(
                onPressed: () =>
                    _openStockAction(StockReceiptType.initialStock),
                icon: const Icon(Icons.playlist_add),
                label: const Text('Input Stok Awal'),
              ),
            FilledButton.tonalIcon(
              onPressed: () => _openStockAction(StockReceiptType.restock),
              icon: const Icon(Icons.add_box_outlined),
              label: const Text('Tambah Stok'),
            ),
            OutlinedButton.icon(
              onPressed: _openCostForm,
              icon: const Icon(Icons.price_change_outlined),
              label: const Text('Ubah Modal Terbaru'),
            ),
          ],
        ),
        if (_activeStockAction == null) ...[
          const SizedBox(height: 8),
          FormDraftBanner(
            coordinator: _stockCoordinator,
            onRestoreDraft: _applyRecoveredInlineStockDraft,
            onOpenVerifiedResult: (lookup) async {
              await _stockCoordinator.markSubmitSucceededAndClearDraft();
              if (!mounted) return;
              if (lookup.resourceId != null) {
                context.push(AppRoutes.adminReceiptDetail(lookup.resourceId!));
              } else {
                await _loadProduct(preserveDraft: false);
              }
            },
          ),
        ],
        if (!_showCostForm)
          FormDraftBanner(
            coordinator: _costCoordinator,
            onRestoreDraft: _applyRecoveredInlineCostDraft,
            onCheckManualResult: () => _loadProduct(preserveDraft: false),
          ),
        if (_activeStockAction != null) ...[
          const Divider(height: 28),
          _buildInlineStockForm(theme, colorScheme, p),
        ],
        if (_showCostForm) ...[
          const Divider(height: 28),
          _buildInlineCostForm(theme, colorScheme, p),
        ],
        const SizedBox(height: 16),
        StockConditionOperationsPanel(
          product: p,
          onBeforeOpenAction: () async {
            if (!await _ensureNoUnsavedDraft()) return false;
            if (!mounted) return false;
            setState(() {
              _activeStockAction = null;
              _showCostForm = false;
            });
            return true;
          },
          onOperationSuccess: (result) async {
            if (!mounted) return;
            setState(() {
              _product = result.product;
              _didMutate = true;
              _syncEditControllersFromProduct(result.product);
            });
            await _loadHistory(page: 1);
          },
          onReloadLatestProduct: () => _loadProduct(preserveDraft: true),
        ),
      ],
    );
  }

  Widget _buildInlineStockForm(
    ThemeData theme,
    ColorScheme colorScheme,
    InventoryProduct p,
  ) {
    final qty = int.tryParse(_stockQtyController.text.trim());
    final totalPcs = qty != null && qty >= 1
        ? (_stockUnit == StockInputUnit.box ? qty * p.piecesPerBox : qty)
        : null;
    final cost = DecimalPrice.normalizeInput(_stockCostController.text);
    final lineTotal = (totalPcs != null && cost != null)
        ? DecimalPrice.multiplyByInt(cost, totalPcs)
        : null;

    return Form(
      key: _stockFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormDraftBanner(
            coordinator: _stockCoordinator,
            onRestoreDraft: _applyRecoveredInlineStockDraft,
            onOpenVerifiedResult: (lookup) async {
              await _stockCoordinator.markSubmitSucceededAndClearDraft();
              if (!mounted) return;
              if (lookup.resourceId != null) {
                context.push(AppRoutes.adminReceiptDetail(lookup.resourceId!));
              } else {
                await _loadProduct(preserveDraft: false);
              }
            },
            onRetryWithSameKey: _isSubmittingStock
                ? null
                : () => _submitStock(),
          ),
          Text(
            _activeStockAction == StockReceiptType.initialStock
                ? 'Form Input Stok Awal'
                : 'Form Tambah Stok',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          if (_stockError != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _stockError!,
                style: TextStyle(color: colorScheme.onErrorContainer),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 160,
                child: DropdownButtonFormField<StockInputUnit>(
                  initialValue: _stockUnit,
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
                  onChanged: _isSubmittingStock
                      ? null
                      : (v) {
                          if (v != null) {
                            setState(() => _stockUnit = v);
                            _stockCoordinator.scheduleAutosave();
                          }
                        },
                ),
              ),
              SizedBox(
                width: 160,
                child: TextFormField(
                  controller: _stockQtyController,
                  enabled: !_isSubmittingStock,
                  keyboardType: TextInputType.number,
                  onChanged: (_) {
                    setState(() {});
                    _stockCoordinator.scheduleAutosave();
                  },
                  decoration: InputDecoration(
                    labelText: 'Jumlah (${_stockUnit.displayLabel})',
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final n = int.tryParse(v?.trim() ?? '');
                    if (n == null || n < 1) return 'Minimal 1.';
                    return null;
                  },
                ),
              ),
              SizedBox(
                width: 240,
                child: TextFormField(
                  controller: _stockCostController,
                  inputFormatters: const [IdrInputFormatter()],
                  enabled: !_isSubmittingStock,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) {
                    setState(() {});
                    _stockCoordinator.scheduleAutosave();
                  },
                  decoration: const InputDecoration(
                    labelText: 'Modal penerimaan per pcs',
                    prefixText: 'Rp ',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => DecimalPrice.normalizeInput(v ?? '') == null
                      ? 'Nominal tidak valid.'
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (totalPcs != null)
            Text(
              'Preview konversi: $totalPcs pcs'
              '${lineTotal != null ? ' • Nilai: ${DecimalPrice.formatIdr(lineTotal)}' : ''}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Jadikan modal ini sebagai modal terbaru'),
            value: p.latestCostPiece == null ? true : _setAsLatestCost,
            onChanged: _isSubmittingStock || p.latestCostPiece == null
                ? null
                : (v) {
                    setState(() => _setAsLatestCost = v);
                    _stockCoordinator.scheduleAutosave();
                  },
          ),
          TextFormField(
            controller: _stockNotesController,
            enabled: !_isSubmittingStock,
            onChanged: (_) => _stockCoordinator.scheduleAutosave(),
            decoration: const InputDecoration(
              labelText: 'Catatan (Opsional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          const FormOfflineSubmitHint(),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton(
                onPressed: _isSubmittingStock ? null : () => _submitStock(),
                child: Text(
                  _stockAmbiguousNetwork
                      ? 'Simpan Ulang'
                      : _activeStockAction == StockReceiptType.initialStock
                      ? 'Konfirmasi Stok Awal'
                      : 'Konfirmasi Tambah Stok',
                ),
              ),
              TextButton(
                onPressed: _isSubmittingStock
                    ? null
                    : () => setState(() => _activeStockAction = null),
                child: const Text('Tutup'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInlineCostForm(
    ThemeData theme,
    ColorScheme colorScheme,
    InventoryProduct p,
  ) {
    return Form(
      key: _costFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormDraftBanner(
            coordinator: _costCoordinator,
            onRestoreDraft: _applyRecoveredInlineCostDraft,
            onCheckManualResult: () => _loadProduct(preserveDraft: false),
          ),
          Text(
            'Form Ubah Modal Terbaru',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text('Modal lama: ${p.formattedLatestCost}'),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'Modal baru berlaku untuk penjualan yang difinalisasi setelah '
              'perubahan. Transaksi yang sudah selesai tetap memakai modal '
              'sebelumnya.',
              style: TextStyle(color: colorScheme.onSecondaryContainer),
            ),
          ),
          const SizedBox(height: 12),
          if (_costError != null) ...[
            Text(_costError!, style: TextStyle(color: colorScheme.error)),
            const SizedBox(height: 8),
          ],
          TextFormField(
            controller: _newCostController,
            inputFormatters: const [IdrInputFormatter()],
            enabled: !_isSavingCost,
            onChanged: (_) => _costCoordinator.scheduleAutosave(),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Modal Baru per Pcs',
              prefixText: 'Rp ',
              border: OutlineInputBorder(),
            ),
            validator: (v) => DecimalPrice.normalizeInput(v ?? '') == null
                ? 'Nominal tidak valid.'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _costReasonController,
            enabled: !_isSavingCost,
            onChanged: (_) => _costCoordinator.scheduleAutosave(),
            decoration: const InputDecoration(
              labelText: 'Alasan Perubahan Modal',
              border: OutlineInputBorder(),
            ),
            validator: (v) => (v?.trim().length ?? 0) < 3
                ? 'Alasan wajib diisi minimal 3 karakter.'
                : null,
          ),
          const SizedBox(height: 12),
          const FormOfflineSubmitHint(),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton(
                onPressed: _isSavingCost ? null : () => _saveCostChange(),
                child: const Text('Simpan Perubahan Modal'),
              ),
              TextButton(
                onPressed: _isSavingCost
                    ? null
                    : () => setState(() => _showCostForm = false),
                child: const Text('Tutup'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSectionD(ThemeData theme, ColorScheme colorScheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Riwayat persediaan & modal',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            _buildSectionDContent(theme, colorScheme),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionDContent(ThemeData theme, ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<_HistoryTab>(
          segments: const [
            ButtonSegment<_HistoryTab>(
              value: _HistoryTab.receipts,
              label: Text('Penerimaan'),
            ),
            ButtonSegment<_HistoryTab>(
              value: _HistoryTab.movements,
              label: Text('Pergerakan'),
            ),
            ButtonSegment<_HistoryTab>(
              value: _HistoryTab.operations,
              label: Text('Kondisi & Koreksi'),
            ),
            ButtonSegment<_HistoryTab>(
              value: _HistoryTab.costHistory,
              label: Text('Modal'),
            ),
          ],
          selected: <_HistoryTab>{_historyTab},
          onSelectionChanged: (s) {
            setState(() => _historyTab = s.first);
            _loadHistory(page: 1);
          },
        ),
        if (_historyTab == _HistoryTab.operations) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              SizedBox(
                width: 230,
                child: DropdownButtonFormField<StockOperationType?>(
                  initialValue: _operationsTypeFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Filter Jenis Operasi',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem<StockOperationType?>(
                      value: null,
                      child: Text('Semua Operasi'),
                    ),
                    ...StockOperationType.values.map(
                      (t) => DropdownMenuItem<StockOperationType?>(
                        value: t,
                        child: Text(t.displayLabel),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    setState(() => _operationsTypeFilter = v);
                    _loadHistory(page: 1);
                  },
                ),
              ),
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<StockBucket?>(
                  initialValue: _operationsBucketFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Filter Kelompok',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem<StockBucket?>(
                      value: null,
                      child: Text('Semua Kelompok'),
                    ),
                    ...StockBucket.values.map(
                      (b) => DropdownMenuItem<StockBucket?>(
                        value: b,
                        child: Text(b.displayLabel),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    setState(() => _operationsBucketFilter = v);
                    _loadHistory(page: 1);
                  },
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        if (_isLoadingHistory)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_historyError != null)
          Text(_historyError!, style: TextStyle(color: colorScheme.error))
        else
          _buildHistoryList(),
      ],
    );
  }

  Widget _buildHistoryList() {
    switch (_historyTab) {
      case _HistoryTab.receipts:
        final page = _receiptsPage;
        if (page == null || page.items.isEmpty) {
          return const Text('Belum ada dokumen penerimaan.');
        }
        return Column(
          children: [
            ...page.items.map(
              (r) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(r.receiptNumber),
                subtitle: Text('${r.type.displayLabel} • Oleh ${r.actorName}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(AppRoutes.adminReceiptDetail(r.id)),
              ),
            ),
            _HistoryPager(
              currentPage: page.pagination.currentPage,
              lastPage: page.pagination.lastPage,
              hasPrev: page.pagination.hasPreviousPage,
              hasNext: page.pagination.hasNextPage,
              onPrev: () => _loadHistory(page: _historyPageNum - 1),
              onNext: () => _loadHistory(page: _historyPageNum + 1),
            ),
          ],
        );
      case _HistoryTab.movements:
        final page = _movementsPage;
        if (page == null || page.items.isEmpty) {
          return const Text('Belum ada pergerakan stok.');
        }
        return Column(
          children: [
            ...page.items.map(
              (m) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${m.movementTypeLabel}'
                  '${m.stockBucket != null ? ' (${m.stockBucket!.displayLabel})' : ''} '
                  '(${m.quantityDelta >= 0 ? '+${m.quantityDelta}' : '${m.quantityDelta}'} pcs)',
                ),
                subtitle: Text(
                  'Saldo: ${m.balanceBefore} → ${m.balanceAfter} pcs • '
                  'Oleh ${m.actorName}',
                ),
              ),
            ),
            _HistoryPager(
              currentPage: page.pagination.currentPage,
              lastPage: page.pagination.lastPage,
              hasPrev: page.pagination.hasPreviousPage,
              hasNext: page.pagination.hasNextPage,
              onPrev: () => _loadHistory(page: _historyPageNum - 1),
              onNext: () => _loadHistory(page: _historyPageNum + 1),
            ),
          ],
        );
      case _HistoryTab.operations:
        final page = _operationsPage;
        if (page == null || page.items.isEmpty) {
          return const Text('Belum ada riwayat kondisi atau koreksi stok.');
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...page.items.map((op) => StockOperationCard(operation: op)),
            _HistoryPager(
              currentPage: page.pagination.currentPage,
              lastPage: page.pagination.lastPage,
              hasPrev: page.pagination.hasPreviousPage,
              hasNext: page.pagination.hasNextPage,
              onPrev: () => _loadHistory(page: _historyPageNum - 1),
              onNext: () => _loadHistory(page: _historyPageNum + 1),
            ),
          ],
        );
      case _HistoryTab.costHistory:
        final page = _costHistoryPage;
        if (page == null || page.items.isEmpty) {
          return const Text('Belum ada riwayat perubahan modal.');
        }
        return Column(
          children: [
            ...page.items.map(
              (c) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${c.costBefore == null ? 'Belum ditetapkan' : DecimalPrice.formatIdr(c.costBefore!)} '
                  '→ ${DecimalPrice.formatIdr(c.costAfter)}',
                ),
                subtitle: Text(
                  '${c.changeSource.displayLabel} • Oleh ${c.actorName}'
                  '${c.reason != null ? ' • ${c.reason}' : ''}',
                ),
              ),
            ),
            _HistoryPager(
              currentPage: page.pagination.currentPage,
              lastPage: page.pagination.lastPage,
              hasPrev: page.pagination.hasPreviousPage,
              hasNext: page.pagination.hasNextPage,
              onPrev: () => _loadHistory(page: _historyPageNum - 1),
              onNext: () => _loadHistory(page: _historyPageNum + 1),
            ),
          ],
        );
    }
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _HistoryPager extends StatelessWidget {
  const _HistoryPager({
    required this.currentPage,
    required this.lastPage,
    required this.hasPrev,
    required this.hasNext,
    required this.onPrev,
    required this.onNext,
  });

  final int currentPage;
  final int lastPage;
  final bool hasPrev;
  final bool hasNext;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text('Halaman $currentPage / $lastPage'),
        Row(
          children: [
            TextButton(
              onPressed: hasPrev ? onPrev : null,
              child: const Text('Sebelumnya'),
            ),
            TextButton(
              onPressed: hasNext ? onNext : null,
              child: const Text('Berikutnya'),
            ),
          ],
        ),
      ],
    );
  }
}
