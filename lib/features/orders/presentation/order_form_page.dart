import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/drafts/form_draft_coordinator.dart';
import '../../../core/drafts/local_draft_record.dart';
import '../../../core/drafts/widgets/form_draft_banner.dart';
import '../../../core/navigation/navigation_guard.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/network/connection_status.dart';
import '../../../core/realtime/reverb_client.dart';
import '../../../core/recovery/recovery_repository.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/utils/idempotency_key.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../customers/data/customers_repository.dart';
import '../../customers/domain/customer.dart';
import '../../inventory/data/inventory_repository.dart';
import '../../inventory/domain/inventory_product.dart';
import '../../inventory/domain/stock_receipt.dart';
import '../data/orders_repository.dart';
import '../domain/order.dart';
import 'widgets/order_confirm_dialog.dart';

/// Debounce duration after last valid qty/unit edit before requesting hold.
final holdDebounceDurationProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 500),
);

/// Heartbeat interval while draft editor is active and foreground.
final holdHeartbeatIntervalProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 45),
);

enum LineHoldStatus {
  idle,
  requesting,
  active,
  rejected,
  expired,
  disconnected;

  String get displayLabel => switch (this) {
    LineHoldStatus.idle => 'Belum ditahan',
    LineHoldStatus.requesting => 'Mengecek ketersediaan...',
    LineHoldStatus.active => 'Ditahan sementara',
    LineHoldStatus.rejected => 'Gagal menahan stok',
    LineHoldStatus.expired => 'Hold kedaluwarsa',
    LineHoldStatus.disconnected =>
      'Koneksi terputus / status belum terverifikasi',
  };
}

class _DraftLine {
  _DraftLine({
    required this.productId,
    required this.itemCode,
    required this.productName,
    required this.piecesPerBox,
    required this.sellingPricePiece,
    required this.sellingPriceBox,
    required this.inputQuantity,
    required this.inputUnit,
    this.sellableStock,
    this.reservedStock,
    this.tempReservedStock,
    this.availableStock,
    this.inventoryRevision = 0,
    this.originalInputUnit,
    this.originalUnitPriceSnapshot,
    this.originalPiecesPerBox,
    this.existingReservedPieces = 0,
    this.holdStatus = LineHoldStatus.idle,
    this.heldPieces = 0,
    this.acceptedQuantity,
  });

  final int productId;
  final String itemCode;
  final String productName;
  int piecesPerBox;
  String sellingPricePiece;
  String sellingPriceBox;
  int inputQuantity;
  StockInputUnit inputUnit;

  int? sellableStock;
  int? reservedStock;
  int? tempReservedStock;
  int? availableStock;
  int inventoryRevision;

  // Live Hold state
  LineHoldStatus holdStatus;
  int heldPieces;
  int? acceptedQuantity;
  int? maxAvailablePieces;
  String? holdError;

  // Preserved for admin revision on confirmed orders
  final StockInputUnit? originalInputUnit;
  final String? originalUnitPriceSnapshot;
  final int? originalPiecesPerBox;
  final int existingReservedPieces;

  bool get keepsOriginalSnapshot =>
      originalInputUnit == inputUnit &&
      originalUnitPriceSnapshot != null &&
      originalPiecesPerBox != null;

  int get effectivePiecesPerBox =>
      keepsOriginalSnapshot ? originalPiecesPerBox! : piecesPerBox;

  int get totalPieces => inputUnit == StockInputUnit.box
      ? inputQuantity * effectivePiecesPerBox
      : inputQuantity;

  String get effectiveUnitPrice {
    if (keepsOriginalSnapshot) return originalUnitPriceSnapshot!;
    return inputUnit == StockInputUnit.box
        ? sellingPriceBox
        : sellingPricePiece;
  }

  String get subtotal =>
      DecimalPrice.multiplyByInt(effectiveUnitPrice, inputQuantity) ?? '0.00';
}

class OrderFormPage extends ConsumerStatefulWidget {
  const OrderFormPage({
    this.orderId,
    this.isAdminRevise = false,
    this.preferredDraftId,
    super.key,
  });

  final int? orderId;
  final bool isAdminRevise;
  final String? preferredDraftId;

  @override
  ConsumerState<OrderFormPage> createState() => _OrderFormPageState();
}

class _OrderFormPageState extends ConsumerState<OrderFormPage>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _manualCustomerController = TextEditingController();
  final _notesController = TextEditingController();
  final _reasonController = TextEditingController();

  bool _isLoading = false;
  ApiFailure? _loadError;

  int? _orderId;
  int? _version;
  int _holdRevision = 1;
  OrderStatus? _loadedStatus;

  bool _useMasterCustomer = true;
  int? _selectedMasterCustomerId;
  String? _selectedMasterCustomerName;

  final List<_DraftLine> _lines = <_DraftLine>[];
  bool _hasUnsavedChanges = false;
  bool _isSubmitting = false;
  String? _submitError;
  List<String> _conflictDetails = const <String>[];

  // Live hold orchestration
  final Map<int, Timer> _debounceTimers = <int, Timer>{};
  final Set<int> _dirtyHoldProductIds = <int>{};
  final Map<int, StockInputUnit> _pendingRemovals = <int, StockInputUnit>{};
  final Map<int, String> _lineIdempotencyKeys = <int, String>{};
  final Map<int, String> _linePayloadSignatures = <int, String>{};
  bool _isHoldSyncInFlight = false;
  Future<int?>? _ensureDraftFuture;
  Completer<void>? _syncIdleCompleter;

  // Heartbeat & lifecycle
  Timer? _heartbeatTimer;
  bool _isHeartbeatInFlight = false;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  StreamSubscription<InventoryAvailabilityEvent>? _realtimeSub;
  StreamSubscription<ReverbConnectionState>? _reverbStateSub;
  bool _bypassLeaveGuard = false;
  VoidCallback? _unregisterGuard;

  // Idempotency keys per logical action
  String? _createDraftIdempotencyKey;
  String? _confirmIdempotencyKey;
  String? _confirmSignature;
  String? _reviseIdempotencyKey;
  String? _reviseSignature;
  String? _reacquireIdempotencyKey;
  late final FormDraftCoordinator _draftCoordinator;

  bool get _isLiveHoldEnabled =>
      !widget.isAdminRevise &&
      (_loadedStatus == null || _loadedStatus == OrderStatus.draft);

  bool get _hasAnyActiveHold => _lines.any(
    (l) => l.holdStatus == LineHoldStatus.active && l.heldPieces > 0,
  );

  bool get _hasAnyExpiredHold =>
      _lines.any((l) => l.holdStatus == LineHoldStatus.expired);

  bool get _allHoldsValidAndSynced {
    if (widget.isAdminRevise) return _lines.isNotEmpty;
    if (_lines.isEmpty) return false;
    if (_isHoldSyncInFlight ||
        _dirtyHoldProductIds.isNotEmpty ||
        _pendingRemovals.isNotEmpty ||
        _debounceTimers.isNotEmpty) {
      return false;
    }
    return _lines.every(
      (l) => l.holdStatus == LineHoldStatus.active && l.heldPieces > 0,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _draftCoordinator = FormDraftCoordinator.of(
      context,
      formType: DraftFormType.orderForm,
      resourceId: widget.orderId,
      preferredDraftId: widget.preferredDraftId,
      variantKey: widget.isAdminRevise ? 'revise' : 'draft',
    )..attachPayloadBuilder(_buildDraftPayload);
    _unregisterGuard = ref
        .read(navigationGuardRegistryProvider)
        .register(_confirmLeaveEditor);
    _orderId = widget.orderId;
    if (_orderId != null) {
      Future.microtask(_loadExistingOrder);
    } else {
      Future.microtask(_checkRecoverableDraft);
    }
    _listenRealtime();
  }

  ({
    Map<String, dynamic> fields,
    Map<String, dynamic>? versionSnapshot,
    String? summaryTitle,
  })
  _buildDraftPayload() {
    final customerLabel = _useMasterCustomer
        ? (_selectedMasterCustomerName ?? 'Pelanggan Langganan')
        : _manualCustomerController.text.trim();
    return (
      fields: <String, dynamic>{
        'is_admin_revise': widget.isAdminRevise,
        'order_id': _orderId,
        'use_master_customer': _useMasterCustomer,
        'customer_id': _selectedMasterCustomerId,
        'customer_name': _selectedMasterCustomerName,
        'manual_customer_name': _manualCustomerController.text,
        'notes': _notesController.text,
        if (widget.isAdminRevise) 'reason': _reasonController.text,
        'lines': _lines
            .map(
              (l) => <String, dynamic>{
                'product_id': l.productId,
                'item_code': l.itemCode,
                'product_name': l.productName,
                'pieces_per_box': l.piecesPerBox,
                'selling_price_piece': l.sellingPricePiece,
                'selling_price_box': l.sellingPriceBox,
                'input_quantity': l.inputQuantity,
                'input_unit': l.inputUnit.apiValue,
              },
            )
            .toList(growable: false),
      },
      versionSnapshot: _version != null
          ? <String, dynamic>{'version': _version}
          : null,
      summaryTitle: customerLabel.isEmpty
          ? 'Pesanan (${_lines.length} barang)'
          : '$customerLabel (${_lines.length} barang)',
    );
  }

  Future<void> _checkRecoverableDraft() async {
    final rec = await _draftCoordinator.checkForRecoverableDraft();
    if (!mounted || rec == null) return;
    final op = rec.pendingOperation;
    if (op != null &&
        op.idempotencyKey != null &&
        op.supportsSafeIdempotentReplay) {
      if (op.operationName == RecoveryOperationType.ordersConfirm.apiValue) {
        _confirmIdempotencyKey = op.idempotencyKey;
      } else if (op.operationName ==
          RecoveryOperationType.ordersRevise.apiValue) {
        _reviseIdempotencyKey = op.idempotencyKey;
      } else if (op.operationName ==
          RecoveryOperationType.ordersCreate.apiValue) {
        _createDraftIdempotencyKey = op.idempotencyKey;
      }
    }
  }

  Future<void> _applyRecoveredDraft(LocalDraftRecord record) async {
    final f = record.fields;
    final useMaster = f['use_master_customer'] != false;
    final customerId = f['customer_id'] is int
        ? f['customer_id'] as int
        : int.tryParse('${f['customer_id'] ?? ''}');
    final savedCustomerName = f['customer_name'] as String?;

    final serverDrift = <String>[];
    if (_version != null) {
      final oldVer = record.versionSnapshot?['version'];
      if (oldVer != null && '$oldVer' != '$_version') {
        serverDrift.add(
          'Versi pesanan berubah di server (v$oldVer → v$_version).',
        );
      }
    }

    if (useMaster && customerId != null) {
      try {
        final latestCustomer = await ref
            .read(customersRepositoryProvider)
            .fetchCustomerDetail(customerId);
        if (!latestCustomer.isActive) {
          serverDrift.add('Customer ${latestCustomer.name} saat ini NONAKTIF.');
        }
      } on ApiFailure {
        // Revalidate later when API reachable.
      }
    }

    final restoredLines = <_DraftLine>[];
    final rawLines = f['lines'];
    if (rawLines is List) {
      for (final raw in rawLines) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final productId = m['product_id'] is int
            ? m['product_id'] as int
            : int.tryParse('${m['product_id'] ?? ''}');
        if (productId == null) continue;
        final qty = m['input_quantity'] is int
            ? m['input_quantity'] as int
            : (int.tryParse('${m['input_quantity'] ?? 1}') ?? 1);
        final unit = m['input_unit'] == 'box'
            ? StockInputUnit.box
            : StockInputUnit.pcs;
        final oldPiecePrice = (m['selling_price_piece'] as String?) ?? '0.00';
        final oldBoxPrice = (m['selling_price_box'] as String?) ?? '0.00';
        final oldPpb = m['pieces_per_box'] is int
            ? m['pieces_per_box'] as int
            : 1;

        InventoryProduct? latestProduct;
        try {
          latestProduct = await ref
              .read(inventoryRepositoryProvider)
              .fetchInventoryProductDetail(productId);
          if (!latestProduct.isActive) {
            serverDrift.add('${latestProduct.itemCode} saat ini NONAKTIF.');
          }
          if (latestProduct.sellingPricePiece != oldPiecePrice ||
              latestProduct.sellingPriceBox != oldBoxPrice) {
            serverDrift.add(
              'Harga ${latestProduct.itemCode} berubah di server.',
            );
          }
          if (latestProduct.piecesPerBox != oldPpb) {
            serverDrift.add(
              'Isi dus ${latestProduct.itemCode} berubah ($oldPpb → ${latestProduct.piecesPerBox}).',
            );
          }
        } on ApiFailure {
          latestProduct = null;
        }

        // Restored/offline lines MUST start as "Belum ditahan" (idle, heldPieces=0);
        // never claim temporary hold is active from local storage alone.
        restoredLines.add(
          _DraftLine(
            productId: productId,
            itemCode:
                latestProduct?.itemCode ??
                ((m['item_code'] as String?) ?? '#$productId'),
            productName:
                latestProduct?.name ??
                ((m['product_name'] as String?) ?? 'Produk #$productId'),
            piecesPerBox: latestProduct?.piecesPerBox ?? oldPpb,
            sellingPricePiece:
                latestProduct?.sellingPricePiece ?? oldPiecePrice,
            sellingPriceBox: latestProduct?.sellingPriceBox ?? oldBoxPrice,
            inputQuantity: qty < 1 ? 1 : qty,
            inputUnit: unit,
            sellableStock: latestProduct?.sellableStock,
            reservedStock: latestProduct?.reservedStock,
            tempReservedStock: latestProduct?.tempReservedStock,
            availableStock: latestProduct?.effectiveAvailableStock,
            inventoryRevision: latestProduct?.inventoryRevision ?? 0,
            holdStatus: LineHoldStatus.idle,
            heldPieces: 0,
          ),
        );
      }
    }

    if (!mounted) return;
    setState(() {
      _useMasterCustomer = useMaster;
      _selectedMasterCustomerId = useMaster ? customerId : null;
      _selectedMasterCustomerName = useMaster ? savedCustomerName : null;
      _manualCustomerController.text =
          (f['manual_customer_name'] as String?) ?? '';
      _notesController.text = (f['notes'] as String?) ?? '';
      if (widget.isAdminRevise) {
        _reasonController.text = (f['reason'] as String?) ?? '';
      }
      if (restoredLines.isNotEmpty) {
        _lines
          ..clear()
          ..addAll(restoredLines);
      }
      _hasUnsavedChanges = true;
      _conflictDetails = serverDrift;
      _submitError = serverDrift.isEmpty
          ? null
          : 'Data server berubah sejak draft dibuat. Tinjau sebelum melanjutkan:';
    });
  }

  void _listenRealtime() {
    final reverb = ref.read(reverbClientProvider);
    _realtimeSub = reverb.availabilityEvents.listen((event) {
      if (!mounted) return;
      final line = _lines
          .where((l) => l.productId == event.productId)
          .firstOrNull;
      if (line == null || event.inventoryRevision <= line.inventoryRevision) {
        return;
      }
      _refreshSingleLineAvailability(line.productId);
    });
    _reverbStateSub = reverb.connectionStateStream.listen((state) {
      if (!mounted) return;
      if (state == ReverbConnectionState.connected && _lines.isNotEmpty) {
        _refreshLineAvailability();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state != AppLifecycleState.resumed) {
      _stopHeartbeat();
    } else if (_hasAnyActiveHold && _isLiveHoldEnabled) {
      _startHeartbeat();
    }
  }

  @override
  void dispose() {
    _draftCoordinator.dispose();
    _unregisterGuard?.call();
    WidgetsBinding.instance.removeObserver(this);
    _stopHeartbeat();
    _realtimeSub?.cancel();
    _reverbStateSub?.cancel();
    for (final timer in _debounceTimers.values) {
      timer.cancel();
    }
    _debounceTimers.clear();
    _manualCustomerController.dispose();
    _notesController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  void _startHeartbeat() {
    if (!_isLiveHoldEnabled || _orderId == null || !_hasAnyActiveHold) return;
    if (_heartbeatTimer != null && _heartbeatTimer!.isActive) return;
    final interval = ref.read(holdHeartbeatIntervalProvider);
    if (interval <= Duration.zero) return;

    _heartbeatTimer = Timer.periodic(interval, (_) async {
      if (!mounted || !_isLiveHoldEnabled || _orderId == null) {
        _stopHeartbeat();
        return;
      }
      if (_lifecycleState != AppLifecycleState.resumed) {
        _stopHeartbeat();
        return;
      }
      if (ModalRoute.of(context)?.isCurrent == false) {
        _stopHeartbeat();
        return;
      }
      if (ref.read(authControllerProvider) is! AuthAuthenticated) {
        _stopHeartbeat();
        return;
      }
      if (!_hasAnyActiveHold || _isHeartbeatInFlight) return;

      _isHeartbeatInFlight = true;
      try {
        await ref.read(ordersRepositoryProvider).sendHoldHeartbeat(_orderId!);
      } on HoldExpiredFailure catch (failure) {
        if (!mounted) return;
        _stopHeartbeat();
        setState(() {
          for (final l in _lines) {
            if (failure.expiredProductIds.isEmpty ||
                failure.expiredProductIds.contains(l.productId)) {
              l.holdStatus = LineHoldStatus.expired;
              l.heldPieces = 0;
              l.holdError = failure.message;
            }
          }
          _submitError = failure.message;
        });
      } on ApiFailure catch (failure) {
        if (failure is SessionReplacedFailure ||
            failure is UnauthenticatedFailure ||
            failure is AccountDisabledFailure) {
          _stopHeartbeat();
        }
      } finally {
        _isHeartbeatInFlight = false;
      }
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  Future<void> _loadExistingOrder() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final order = await ref
          .read(ordersRepositoryProvider)
          .fetchOrderDetail(_orderId!);
      if (!mounted) return;

      _version = order.version;
      _holdRevision = order.holdRevision;
      _loadedStatus = order.status;
      _notesController.text = order.notes ?? '';

      if (order.customerType == OrderCustomerType.master &&
          order.customerId != null) {
        _useMasterCustomer = true;
        _selectedMasterCustomerId = order.customerId;
        _selectedMasterCustomerName = order.customerNameSnapshot;
        _manualCustomerController.clear();
      } else if (order.customerNameSnapshot != null) {
        _useMasterCustomer = false;
        _selectedMasterCustomerId = null;
        _selectedMasterCustomerName = null;
        _manualCustomerController.text = order.customerNameSnapshot!;
      } else {
        _useMasterCustomer = true;
        _selectedMasterCustomerId = null;
        _selectedMasterCustomerName = null;
        _manualCustomerController.clear();
      }

      _lines.clear();
      for (final item in order.items) {
        InventoryProduct? latestProduct;
        try {
          latestProduct = await ref
              .read(inventoryRepositoryProvider)
              .fetchInventoryProductDetail(item.productId);
        } on ApiFailure {
          latestProduct = null;
        }
        if (!mounted) return;
        // When returning to an existing draft, do not assume holds are still active.
        _lines.add(
          _DraftLine(
            productId: item.productId,
            itemCode:
                item.itemCode == '#${item.productId}' && latestProduct != null
                ? latestProduct.itemCode
                : item.itemCode,
            productName:
                item.productName == 'Produk #${item.productId}' &&
                    latestProduct != null
                ? latestProduct.name
                : item.productName,
            piecesPerBox:
                latestProduct?.piecesPerBox ?? item.snapshotPiecesPerBox,
            sellingPricePiece:
                latestProduct?.sellingPricePiece ?? item.unitPriceSnapshot,
            sellingPriceBox:
                latestProduct?.sellingPriceBox ?? item.unitPriceSnapshot,
            inputQuantity: item.inputQuantity,
            inputUnit: item.inputUnit,
            sellableStock: latestProduct?.sellableStock,
            reservedStock: latestProduct?.reservedStock,
            tempReservedStock: latestProduct?.tempReservedStock,
            availableStock: latestProduct?.effectiveAvailableStock,
            inventoryRevision: latestProduct?.inventoryRevision ?? 0,
            originalInputUnit: item.inputUnit,
            originalUnitPriceSnapshot: item.unitPriceSnapshot,
            originalPiecesPerBox: item.snapshotPiecesPerBox,
            existingReservedPieces: item.reservedPieces,
            holdStatus:
                widget.isAdminRevise || order.status != OrderStatus.draft
                ? LineHoldStatus.idle
                : LineHoldStatus.expired,
            heldPieces: 0,
            acceptedQuantity: item.inputQuantity,
          ),
        );
      }

      setState(() {
        _isLoading = false;
        _hasUnsavedChanges = false;
      });
      await _checkRecoverableDraft();
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = failure;
      });
    }
  }

  /// Pull-to-refresh / ikon refresh app bar. Pesanan tersimpan yang
  /// belum diubah dimuat ulang penuh dari server; bila ada isian
  /// belum tersimpan (atau pesanan baru), hanya ketersediaan/harga
  /// tiap baris yang diperbarui supaya isian tidak tertimpa.
  Future<void> _refreshPage() async {
    if (_isSubmitting || _isLoading) return;
    if (_orderId != null && !_hasUnsavedChanges) {
      await _loadExistingOrder();
    } else if (_lines.isNotEmpty) {
      await _refreshLineAvailability();
    } else {
      await ref.read(authControllerProvider.notifier).checkActiveSession();
    }
  }

  Future<void> _refreshSingleLineAvailability(int productId) async {
    final line = _lines.where((l) => l.productId == productId).firstOrNull;
    if (line == null) return;
    try {
      final p = await ref
          .read(inventoryRepositoryProvider)
          .fetchInventoryProductDetail(productId);
      if (!mounted) return;
      setState(() {
        line.piecesPerBox = p.piecesPerBox;
        line.sellingPricePiece = p.sellingPricePiece;
        line.sellingPriceBox = p.sellingPriceBox;
        line.sellableStock = p.sellableStock;
        line.reservedStock = p.reservedStock;
        line.tempReservedStock = p.tempReservedStock;
        line.availableStock = p.effectiveAvailableStock;
        line.inventoryRevision = p.inventoryRevision;
      });
    } on ApiFailure {
      // Keep last known availability on transient failure.
    }
  }

  Future<void> _refreshLineAvailability() async {
    for (final line in _lines.toList()) {
      await _refreshSingleLineAvailability(line.productId);
    }
  }

  Future<int?> _ensureDraftShell() async {
    if (_orderId != null) return _orderId;
    if (_ensureDraftFuture != null) return _ensureDraftFuture;

    _createDraftIdempotencyKey ??= IdempotencyKey.generateUuidV4();
    final future = () async {
      final created = await ref
          .read(ordersRepositoryProvider)
          .createDraft(
            idempotencyKey: _createDraftIdempotencyKey!,
            items: const <OrderItemInput>[],
          );
      if (!mounted) return null;
      _orderId = created.order.id;
      _version = created.order.version;
      _holdRevision = created.order.holdRevision;
      _loadedStatus = created.order.status;
      _createDraftIdempotencyKey = null;
      return _orderId;
    }();

    _ensureDraftFuture = future;
    try {
      return await future;
    } finally {
      _ensureDraftFuture = null;
    }
  }

  void _scheduleHoldSync(int productId) {
    _draftCoordinator.scheduleAutosave();
    if (!_isLiveHoldEnabled) return;
    if (ref.read(connectionStatusProvider).isApiOffline) {
      final line = _lines.where((l) => l.productId == productId).firstOrNull;
      if (line != null && mounted) {
        setState(() {
          line.holdStatus = LineHoldStatus.idle;
          line.heldPieces = 0;
        });
      }
      return;
    }
    _debounceTimers[productId]?.cancel();
    final debounce = ref.read(holdDebounceDurationProvider);
    _debounceTimers[productId] = Timer(debounce, () {
      _debounceTimers.remove(productId);
      if (!mounted) return;
      _dirtyHoldProductIds.add(productId);
      _processHoldQueue();
    });
  }

  Future<void> _flushPendingHolds() async {
    if (!_isLiveHoldEnabled) return;
    final pendingIds = _debounceTimers.keys.toList();
    for (final id in pendingIds) {
      _debounceTimers[id]?.cancel();
      _debounceTimers.remove(id);
      _dirtyHoldProductIds.add(id);
    }
    if (_dirtyHoldProductIds.isNotEmpty || _pendingRemovals.isNotEmpty) {
      await _processHoldQueue();
    }
    if (_isHoldSyncInFlight && _syncIdleCompleter != null) {
      await _syncIdleCompleter!.future;
    }
  }

  /// Explicit availability check for every line.
  ///
  /// Restored local drafts intentionally start idle because local storage
  /// cannot prove a server hold. This gives Sales a direct action to request
  /// holds for the quantities already shown, without first changing qty.
  Future<void> _checkAvailability() async {
    if (!_isLiveHoldEnabled || _lines.isEmpty || _isSubmitting) return;
    // Expired holds recover through the reacquire endpoint, now driven by
    // this same button instead of a separate banner action.
    if (_hasAnyExpiredHold && _orderId != null) {
      await _reacquireExpiredHolds();
      if (!mounted || _isSubmitting) return;
      if (_lines.every((line) => line.holdStatus == LineHoldStatus.active)) {
        return;
      }
    }
    if (ref.read(connectionStatusProvider).isApiOffline) {
      setState(() {
        for (final line in _lines) {
          line.holdStatus = LineHoldStatus.idle;
          line.heldPieces = 0;
          line.holdError =
              'Koneksi ke server terputus. Sambungkan kembali lalu tekan Cek Ketersediaan.';
        }
        _submitError =
            'Ketersediaan belum bisa dicek karena koneksi ke server terputus.';
      });
      return;
    }

    setState(() {
      _submitError = null;
      for (final line in _lines) {
        _debounceTimers[line.productId]?.cancel();
        _debounceTimers.remove(line.productId);
        _dirtyHoldProductIds.add(line.productId);
        line.holdStatus = LineHoldStatus.requesting;
        line.holdError = null;
      }
    });

    while (mounted &&
        (_dirtyHoldProductIds.isNotEmpty ||
            _pendingRemovals.isNotEmpty ||
            _isHoldSyncInFlight)) {
      if (_isHoldSyncInFlight && _syncIdleCompleter != null) {
        await _syncIdleCompleter!.future;
      } else {
        await _processHoldQueue();
      }
    }
  }

  Future<void> _processHoldQueue() async {
    if (_isHoldSyncInFlight || !_isLiveHoldEnabled) return;
    _isHoldSyncInFlight = true;
    _syncIdleCompleter = Completer<void>();

    try {
      while (mounted &&
          (_dirtyHoldProductIds.isNotEmpty || _pendingRemovals.isNotEmpty)) {
        final int productId;
        final bool isRemoval;
        if (_pendingRemovals.isNotEmpty) {
          productId = _pendingRemovals.keys.first;
          isRemoval = true;
        } else {
          productId = _dirtyHoldProductIds.first;
          _dirtyHoldProductIds.remove(productId);
          isRemoval = false;
        }

        final line = _lines.where((l) => l.productId == productId).firstOrNull;
        final StockInputUnit? removedUnit = isRemoval
            ? _pendingRemovals.remove(productId)
            : null;

        if (!isRemoval && line == null) continue;

        final int sentQty = isRemoval ? 0 : line!.inputQuantity;
        final StockInputUnit sentUnit = isRemoval
            ? removedUnit!
            : line!.inputUnit;
        final int? sentPpb = isRemoval ? null : line!.effectivePiecesPerBox;
        final String? sentPrice = isRemoval ? null : line!.effectiveUnitPrice;

        if (!isRemoval) {
          setState(() {
            line!.holdStatus = LineHoldStatus.requesting;
            line.holdError = null;
          });
        }

        try {
          final orderId = await _ensureDraftShell();
          if (orderId == null || !mounted) break;

          final sig =
              '$orderId|$productId|$sentQty|${sentUnit.apiValue}|$sentPpb|$sentPrice';
          if (_lineIdempotencyKeys[productId] == null ||
              _linePayloadSignatures[productId] != sig) {
            _lineIdempotencyKeys[productId] = IdempotencyKey.generateUuidV4();
            _linePayloadSignatures[productId] = sig;
          }

          final result = await ref
              .read(ordersRepositoryProvider)
              .putHoldLine(
                orderId: orderId,
                idempotencyKey: _lineIdempotencyKeys[productId]!,
                version: _version ?? 1,
                productId: productId,
                inputQuantity: sentQty,
                inputUnit: sentUnit,
                expectedPiecesPerBox: sentPpb,
                expectedUnitPrice: sentPrice,
              );
          if (!mounted) break;

          _version = result.order.version;
          _holdRevision = result.order.holdRevision;
          _lineIdempotencyKeys.remove(productId);
          _linePayloadSignatures.remove(productId);

          if (!isRemoval && line != null) {
            final changedWhileInFlight =
                line.inputQuantity != sentQty || line.inputUnit != sentUnit;
            setState(() {
              line.maxAvailablePieces = result.maxAvailablePieces;
              if (changedWhileInFlight) {
                line.holdStatus = LineHoldStatus.requesting;
                _dirtyHoldProductIds.add(productId);
              } else {
                line.acceptedQuantity = sentQty;
                line.heldPieces = result.hold?.heldPieces ?? 0;
                line.holdStatus = (result.hold?.isActive ?? false)
                    ? LineHoldStatus.active
                    : LineHoldStatus.idle;
                line.holdError = null;
              }
            });
            if (_hasAnyActiveHold) {
              _startHeartbeat();
            }
          }
        } on InsufficientAvailableStockFailure catch (failure) {
          if (!mounted) break;
          if (failure.acceptedOrderJson != null) {
            try {
              final acceptedOrder = Order.fromJson(failure.acceptedOrderJson);
              _version = acceptedOrder.version;
              _holdRevision = acceptedOrder.holdRevision;
            } catch (_) {}
          }
          final acceptedHold = StockHold.tryFromJson(failure.acceptedHoldJson);
          String errorText = failure.message;
          final currentUserName = switch (ref.read(authControllerProvider)) {
            AuthAuthenticated(:final user) => user.name.trim().toLowerCase(),
            _ => null,
          };
          try {
            final summary = await ref
                .read(ordersRepositoryProvider)
                .fetchProductBookings(productId);
            final otherHolders = summary.bookings
                .where(
                  (b) =>
                      b.reservedPieces > 0 &&
                      (currentUserName == null ||
                          b.salesName.trim().toLowerCase() != currentUserName),
                )
                .toList();
            if (otherHolders.isNotEmpty) {
              final joined = otherHolders
                  .map(
                    (b) => '${b.salesName} sebanyak: ${b.reservedPieces} pcs',
                  )
                  .join(', ');
              errorText = 'stok tidak mencukupi karena ditahan $joined';
            } else if (line?.sellableStock != null &&
                failure.maxAvailablePieces != null) {
              final otherQty =
                  (line!.sellableStock! - failure.maxAvailablePieces!).clamp(
                    0,
                    100000000,
                  );
              if (otherQty > 0) {
                errorText =
                    'stok tidak mencukupi karena ditahan sales lain sebanyak: $otherQty pcs';
              }
            }
          } catch (_) {
            if (line?.sellableStock != null &&
                failure.maxAvailablePieces != null) {
              final otherQty =
                  (line!.sellableStock! - failure.maxAvailablePieces!).clamp(
                    0,
                    100000000,
                  );
              if (otherQty > 0) {
                errorText =
                    'stok tidak mencukupi karena ditahan sales lain sebanyak: $otherQty pcs';
              }
            }
          }
          if (!mounted) break;
          if (line != null) {
            setState(() {
              line.holdStatus = LineHoldStatus.rejected;
              line.holdError = errorText;
              line.maxAvailablePieces = failure.maxAvailablePieces;
              if (acceptedHold != null) {
                line.heldPieces = acceptedHold.heldPieces;
              }
            });
          }
        } on OrderSnapshotConflictFailure catch (failure) {
          if (!mounted) break;
          await _refreshSingleLineAvailability(productId);
          if (!mounted) break;
          if (line != null) {
            setState(() {
              line.holdStatus = LineHoldStatus.rejected;
              line.holdError = failure.message;
            });
          }
        } on NetworkConnectionFailure catch (failure) {
          if (!mounted) break;
          if (line != null) {
            setState(() {
              line.holdStatus = LineHoldStatus.disconnected;
              line.holdError = failure.message;
            });
          }
        } on ApiFailure catch (failure) {
          if (!mounted) break;
          if (line != null) {
            setState(() {
              line.holdStatus = LineHoldStatus.rejected;
              line.holdError = failure.message;
            });
          }
        }
      }
    } finally {
      _isHoldSyncInFlight = false;
      _syncIdleCompleter?.complete();
      _syncIdleCompleter = null;
    }
  }

  Future<void> _reacquireExpiredHolds() async {
    if (_orderId == null || _isSubmitting) return;
    _reacquireIdempotencyKey ??= IdempotencyKey.generateUuidV4();
    setState(() {
      _isSubmitting = true;
      _submitError = null;
      _conflictDetails = const <String>[];
    });
    try {
      final res = await ref
          .read(ordersRepositoryProvider)
          .reacquireHolds(
            orderId: _orderId!,
            idempotencyKey: _reacquireIdempotencyKey!,
            version: _version ?? 1,
          );
      if (!mounted) return;
      _reacquireIdempotencyKey = null;
      _version = res.order.version;
      _holdRevision = res.order.holdRevision;
      setState(() {
        for (final line in _lines) {
          final updatedItem = res.order.items
              .where((i) => i.productId == line.productId)
              .firstOrNull;
          if (updatedItem != null) {
            line.heldPieces = updatedItem.totalPieces;
            line.acceptedQuantity = updatedItem.inputQuantity;
            line.holdStatus = LineHoldStatus.active;
            line.holdError = null;
          }
        }
        _isSubmitting = false;
      });
      _startHeartbeat();
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _handleMutationFailure(failure);
    }
  }

  Future<void> _releaseActiveHoldsBestEffort() async {
    _stopHeartbeat();
    if (!_isLiveHoldEnabled || _orderId == null || !_hasAnyActiveHold) return;
    if (ref.read(authControllerProvider) is! AuthAuthenticated) return;
    try {
      await ref
          .read(ordersRepositoryProvider)
          .releaseHolds(orderId: _orderId!, holdRevision: _holdRevision)
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      // Best-effort release; backend TTL (180s) acts as fallback.
    }
  }

  Future<void> _pickMasterCustomer() async {
    final picked = await showDialog<Customer>(
      context: context,
      builder: (context) => _CustomerLookupDialog(
        repository: ref.read(customersRepositoryProvider),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _useMasterCustomer = true;
      _selectedMasterCustomerId = picked.id;
      _selectedMasterCustomerName = picked.name;
      _manualCustomerController.clear();
      _hasUnsavedChanges = true;
      _submitError = null;
    });
    _draftCoordinator.scheduleAutosave();
  }

  Future<void> _pickProductToAdd() async {
    final picked = await showDialog<InventoryProduct>(
      context: context,
      builder: (context) => _ProductLookupDialog(
        repository: ref.read(inventoryRepositoryProvider),
        existingProductIds: _lines.map((l) => l.productId).toSet(),
      ),
    );
    if (picked == null || !mounted) return;
    if (_lines.any((l) => l.productId == picked.id)) {
      setState(() {
        _submitError =
            'Barang ${picked.itemCode} sudah ada di daftar pesanan. Ubah jumlah pada baris yang ada.';
      });
      return;
    }
    final isApiOffline = ref.read(connectionStatusProvider).isApiOffline;
    setState(() {
      _lines.add(
        _DraftLine(
          productId: picked.id,
          itemCode: picked.itemCode,
          productName: picked.name,
          piecesPerBox: picked.piecesPerBox,
          sellingPricePiece: picked.sellingPricePiece,
          sellingPriceBox: picked.sellingPriceBox,
          inputQuantity: 1,
          inputUnit: StockInputUnit.pcs,
          sellableStock: picked.sellableStock,
          reservedStock: picked.reservedStock,
          tempReservedStock: picked.tempReservedStock,
          availableStock: picked.effectiveAvailableStock,
          inventoryRevision: picked.inventoryRevision,
          holdStatus: (_isLiveHoldEnabled && !isApiOffline)
              ? LineHoldStatus.requesting
              : LineHoldStatus.idle,
        ),
      );
      _hasUnsavedChanges = true;
      _submitError = null;
    });
    _draftCoordinator.scheduleAutosave();
    if (_isLiveHoldEnabled && !isApiOffline) {
      _scheduleHoldSync(picked.id);
    }
  }

  String _computeTotalAmount() {
    if (_lines.isEmpty) return '0.00';
    return DecimalPrice.sumDecimals(_lines.map((l) => l.subtotal));
  }

  List<OrderItemInput> _buildDraftInputs() => _lines
      .map(
        (l) => OrderItemInput(
          productId: l.productId,
          inputQuantity: l.inputQuantity,
          inputUnit: l.inputUnit,
        ),
      )
      .toList();

  List<OrderItemInput> _buildAdminReviseInputs() => _lines
      .map(
        (l) => OrderItemInput(
          productId: l.productId,
          inputQuantity: l.inputQuantity,
          inputUnit: l.inputUnit,
          expectedPiecesPerBox: l.effectivePiecesPerBox,
          expectedUnitPrice: l.effectiveUnitPrice,
        ),
      )
      .toList();

  String _payloadSignature() {
    final custPart = _useMasterCustomer
        ? 'M:${_selectedMasterCustomerId ?? ''}'
        : 'N:${_manualCustomerController.text.trim()}';
    final itemsPart = _lines
        .map((l) => '${l.productId}:${l.inputQuantity}:${l.inputUnit.apiValue}')
        .join(',');
    return '$custPart|${_notesController.text.trim()}|$itemsPart';
  }

  bool _validateBeforeSubmit({required bool requireCustomer}) {
    if (!(_formKey.currentState?.validate() ?? false)) return false;
    if (_lines.isEmpty) {
      setState(() => _submitError = 'Tambahkan minimal 1 barang ke pesanan.');
      return false;
    }
    if (requireCustomer) {
      final hasMaster = _useMasterCustomer && _selectedMasterCustomerId != null;
      final hasManual =
          !_useMasterCustomer &&
          _manualCustomerController.text.trim().isNotEmpty;
      if (!hasMaster && !hasManual) {
        setState(
          () => _submitError =
              'Pilih customer langganan atau isi nama customer manual sebelum konfirmasi.',
        );
        return false;
      }
    }
    return true;
  }

  Future<void> _saveDraftOnly() async {
    if (_isSubmitting) return;
    if (!_validateBeforeSubmit(requireCustomer: false)) return;

    final isCreate = _orderId == null;
    if (isCreate) {
      _createDraftIdempotencyKey ??= IdempotencyKey.generateUuidV4();
    }
    final prep = await _draftCoordinator.prepareMutation(
      operationName: isCreate
          ? RecoveryOperationType.ordersCreate.apiValue
          : 'orders.update_draft',
      supportsRecoveryLookup: isCreate,
      supportsSafeIdempotentReplay: isCreate,
      idempotencyKey: isCreate ? _createDraftIdempotencyKey : null,
      canonicalPayload: <String, dynamic>{
        if (_orderId != null) 'order_id': _orderId,
        'customer_id': _useMasterCustomer ? _selectedMasterCustomerId : null,
        'customer_name': !_useMasterCustomer
            ? _manualCustomerController.text.trim()
            : null,
        'notes': _notesController.text.trim(),
        'items': _buildDraftInputs().map((i) => i.toDraftJson()).toList(),
      },
      resourceVersionAtAttempt: _version,
    );
    if (!mounted) return;
    if (!prep.canProceed) {
      setState(() => _submitError = prep.blockedMessage);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submitError = null;
      _conflictDetails = const <String>[];
    });

    try {
      await _flushPendingHolds();
      if (!mounted) return;
      final repo = ref.read(ordersRepositoryProvider);
      final OrderMutationResult res;
      if (_orderId == null) {
        _createDraftIdempotencyKey ??= IdempotencyKey.generateUuidV4();
        res = await repo.createDraft(
          idempotencyKey: _createDraftIdempotencyKey!,
          customerId: _useMasterCustomer ? _selectedMasterCustomerId : null,
          customerName: !_useMasterCustomer
              ? _manualCustomerController.text
              : null,
          notes: _notesController.text,
          items: _buildDraftInputs(),
        );
      } else {
        res = await repo.updateDraft(
          orderId: _orderId!,
          version: _version ?? 1,
          customerId: _useMasterCustomer ? _selectedMasterCustomerId : null,
          customerName: !_useMasterCustomer
              ? _manualCustomerController.text
              : null,
          notes: _notesController.text,
          items: _buildDraftInputs(),
        );
      }

      if (!mounted) return;
      _orderId = res.order.id;
      _version = res.order.version;
      _holdRevision = res.order.holdRevision;
      _loadedStatus = res.order.status;
      _createDraftIdempotencyKey = null;
      _hasUnsavedChanges = false;

      // Release temporary holds when saving draft for later.
      await _releaseActiveHoldsBestEffort();
      await _draftCoordinator.markSubmitSucceededAndClearDraft();
      if (!mounted) return;

      _bypassLeaveGuard = true;
      setState(() => _isSubmitting = false);
      AppSnackBar.showSuccess(
        'Draft ${res.order.orderNumber} tersimpan. Hold stok sementara dilepas.',
        context: context,
      );
      _exitEditor(didMutate: true);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _handleMutationFailure(failure);
    }
  }

  Future<void> _confirmDraftOrder({bool skipDialog = false}) async {
    if (_isSubmitting) return;
    if (ref.read(connectionStatusProvider).isApiOffline) {
      await _draftCoordinator.flushSaveNow();
      if (!mounted) return;
      setState(() {
        _submitError =
            'API tidak dapat dijangkau. Pesanan tidak dapat dikonfirmasi saat offline; isian disimpan sementara di perangkat.';
      });
      return;
    }
    if (!_validateBeforeSubmit(requireCustomer: true)) return;

    await _flushPendingHolds();
    if (!mounted) return;
    if (!_allHoldsValidAndSynced) {
      // Restored drafts start as "Belum ditahan". Confirming must check the
      // quantities already entered instead of forcing Sales to edit qty.
      await _checkAvailability();
      if (!mounted) return;
    }
    if (!_allHoldsValidAndSynced) {
      setState(() {
        _submitError =
            'Stok belum tersedia untuk seluruh barang. Periksa keterangan pada barang yang gagal ditahan, lalu tekan Cek Ketersediaan lagi.';
      });
      return;
    }

    if (!skipDialog) {
      final customerDisplay = _useMasterCustomer
          ? (_selectedMasterCustomerName ?? 'Pelanggan Langganan')
          : _manualCustomerController.text.trim();
      final totalPcs = _lines.fold<int>(0, (sum, l) => sum + l.totalPieces);
      final totalFormatted = DecimalPrice.formatIdr(_computeTotalAmount());

      final confirmed = await showOrderConfirmDialog(
        context,
        customerName: customerDisplay,
        items: _lines
            .map(
              (l) => OrderConfirmLinePreview(
                itemCode: l.itemCode,
                productName: l.productName,
                pricePerPieceFormatted: DecimalPrice.formatIdr(
                  l.sellingPricePiece,
                ),
                qtyLabel: l.inputUnit == StockInputUnit.box
                    ? '${l.inputQuantity} Dus (${l.totalPieces} pcs)'
                    : '${l.inputQuantity} Pcs',
                lineTotalFormatted: DecimalPrice.formatIdr(l.subtotal),
              ),
            )
            .toList(),
        totalPieces: totalPcs,
        totalAmountFormatted: totalFormatted,
        warningText:
            'Setelah dikonfirmasi, hold sementara menjadi booking permanen dan pesanan tidak dapat diedit atau dibatalkan oleh sales.',
      );
      if (confirmed != true || !mounted) return;
    }

    final cSig = '${_orderId ?? 'new'}|${_version ?? 1}|${_payloadSignature()}';
    if (_confirmIdempotencyKey == null || _confirmSignature != cSig) {
      _confirmIdempotencyKey = IdempotencyKey.generateUuidV4();
      _confirmSignature = cSig;
    }
    final prep = await _draftCoordinator.prepareMutation(
      operationName: RecoveryOperationType.ordersConfirm.apiValue,
      supportsRecoveryLookup: true,
      supportsSafeIdempotentReplay: true,
      idempotencyKey: _confirmIdempotencyKey,
      canonicalPayload: <String, dynamic>{
        'order_id': _orderId,
        'version': _version,
        'items': _buildDraftInputs().map((i) => i.toDraftJson()).toList(),
      },
      resourceVersionAtAttempt: _version,
    );
    if (!mounted) return;
    if (!prep.canProceed) {
      setState(() => _submitError = prep.blockedMessage);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submitError = null;
      _conflictDetails = const <String>[];
    });

    try {
      final repo = ref.read(ordersRepositoryProvider);
      if (_orderId == null) {
        await _ensureDraftShell();
      }
      if (!mounted || _orderId == null) return;

      // Sync customer/notes onto draft before confirming if needed.
      final updated = await repo.updateDraft(
        orderId: _orderId!,
        version: _version ?? 1,
        customerId: _useMasterCustomer ? _selectedMasterCustomerId : null,
        customerName: !_useMasterCustomer
            ? _manualCustomerController.text
            : null,
        notes: _notesController.text,
        items: _buildDraftInputs(),
      );
      if (!mounted) return;
      _version = updated.order.version;
      _holdRevision = updated.order.holdRevision;
      _hasUnsavedChanges = false;

      // Confirm atomically without releasing temporary hold first.
      final cSig = '${_orderId!}|${_version ?? 1}';
      if (_confirmIdempotencyKey == null || _confirmSignature != cSig) {
        _confirmIdempotencyKey = IdempotencyKey.generateUuidV4();
        _confirmSignature = cSig;
      }
      final res = await repo.confirmOrder(
        orderId: _orderId!,
        idempotencyKey: _confirmIdempotencyKey!,
        version: _version ?? 1,
      );
      if (!mounted) return;
      _confirmIdempotencyKey = null;
      _confirmSignature = null;
      _stopHeartbeat();
      _bypassLeaveGuard = true;
      await _draftCoordinator.markSubmitSucceededAndClearDraft();
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      AppSnackBar.showSuccess(
        'Pesanan ${res.order.orderNumber} berhasil dikonfirmasi dan stok dibooking.',
        context: context,
      );
      _exitEditor(didMutate: true);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _handleMutationFailure(failure);
    }
  }

  Future<void> _submitAdminRevise({bool skipDialog = false}) async {
    if (_isSubmitting || _orderId == null) return;
    if (!_validateBeforeSubmit(requireCustomer: true)) return;

    final reason = _reasonController.text.trim();
    if (reason.length < 3 || reason.length > 500) {
      setState(
        () => _submitError = 'Alasan revisi wajib diisi (3–500 karakter).',
      );
      return;
    }

    if (!skipDialog) {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Simpan Revisi Pesanan?'),
          content: Text(
            'Revisi pesanan confirmed akan menyesuaikan booking stok secara otomatis.\n'
            'Alasan: $reason',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Simpan Revisi'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    final sig = '${_payloadSignature()}|$reason|${_version ?? 1}';
    if (_reviseIdempotencyKey == null || _reviseSignature != sig) {
      _reviseIdempotencyKey = IdempotencyKey.generateUuidV4();
      _reviseSignature = sig;
    }
    final prep = await _draftCoordinator.prepareMutation(
      operationName: RecoveryOperationType.ordersRevise.apiValue,
      supportsRecoveryLookup: true,
      supportsSafeIdempotentReplay: true,
      idempotencyKey: _reviseIdempotencyKey,
      canonicalPayload: <String, dynamic>{
        'order_id': _orderId,
        'version': _version,
        'reason': reason,
        'items': _buildAdminReviseInputs()
            .map((i) => i.toAdminReviseJson())
            .toList(),
      },
      resourceVersionAtAttempt: _version,
    );
    if (!mounted) return;
    if (!prep.canProceed) {
      setState(() => _submitError = prep.blockedMessage);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submitError = null;
      _conflictDetails = const <String>[];
    });

    try {
      final res = await ref
          .read(ordersRepositoryProvider)
          .adminReviseOrder(
            orderId: _orderId!,
            idempotencyKey: _reviseIdempotencyKey!,
            version: _version ?? 1,
            reason: reason,
            customerId: _useMasterCustomer ? _selectedMasterCustomerId : null,
            customerName: !_useMasterCustomer
                ? _manualCustomerController.text
                : null,
            notes: _notesController.text,
            items: _buildAdminReviseInputs(),
          );
      if (!mounted) return;
      _reviseIdempotencyKey = null;
      _reviseSignature = null;
      _hasUnsavedChanges = false;
      _bypassLeaveGuard = true;
      await _draftCoordinator.markSubmitSucceededAndClearDraft();
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      AppSnackBar.showSuccess(
        'Revisi pesanan ${res.order.orderNumber} berhasil disimpan.',
        context: context,
      );
      _exitEditor(didMutate: true);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _handleMutationFailure(failure);
    }
  }

  Future<void> _handleMutationFailure(ApiFailure failure) async {
    if (failure is HoldExpiredFailure) {
      _stopHeartbeat();
      setState(() {
        _isSubmitting = false;
        _submitError = failure.message;
        for (final l in _lines) {
          if (failure.expiredProductIds.isEmpty ||
              failure.expiredProductIds.contains(l.productId)) {
            l.holdStatus = LineHoldStatus.expired;
            l.heldPieces = 0;
          }
        }
      });
      return;
    }

    if (failure is OrderSnapshotConflictFailure) {
      final details = failure.changes.map((c) {
        final code = c['item_code'] ?? c['product_id'] ?? '';
        final oldPrice = c['old_unit_price'];
        final newPrice = c['current_unit_price'];
        final oldBox = c['old_pieces_per_box'];
        final newBox = c['current_pieces_per_box'];
        return '• $code: harga $oldPrice -> $newPrice, isi dus $oldBox -> $newBox';
      }).toList();
      await _refreshLineAvailability();
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitError =
            '${failure.message} Periksa harga/isi dus terbaru lalu simpan ulang sebelum mencoba lagi.';
        _conflictDetails = details;
        _hasUnsavedChanges = true;
      });
      return;
    }

    if (failure is InsufficientAvailableStockFailure) {
      await _refreshLineAvailability();
      if (!mounted) return;
      final itemMsgs = failure.itemDetails.map((d) {
        final name = d['product_name'] ?? d['item_code'] ?? d['product_id'];
        final avail = d['available_stock'];
        final req = d['requested_pieces'];
        return '• $name: tersedia $avail pcs, diminta $req pcs';
      }).toList();
      if (itemMsgs.isEmpty &&
          failure.availableStock != null &&
          failure.requestedPieces != null) {
        itemMsgs.add(
          '• Tersedia ${failure.availableStock} pcs (layak jual ${failure.sellableStock ?? '-'}, dibooking ${failure.reservedStock ?? '-'}), diminta ${failure.requestedPieces} pcs.',
        );
      }
      setState(() {
        _isSubmitting = false;
        _submitError = failure.message;
        _conflictDetails = itemMsgs;
      });
      return;
    }

    if (failure is VersionConflictFailure) {
      setState(() {
        _isSubmitting = false;
        _submitError =
            '${failure.message} Muat ulang data pesanan terbaru sebelum mencoba lagi.';
      });
      return;
    }

    final isAmbiguous = failure is NetworkConnectionFailure;
    if (isAmbiguous) {
      await _draftCoordinator.markMutationAmbiguous(
        errorMessage:
            'Hasil operasi pesanan belum dapat dipastikan karena koneksi terputus/timeout. '
            'Periksa hasil di server sebelum mengirim ulang.',
      );
    } else {
      await _draftCoordinator.markMutationRejected(failure.message);
    }
    if (!mounted) return;
    setState(() {
      _isSubmitting = false;
      _submitError = isAmbiguous
          ? 'Hasil belum dapat dipastikan. Periksa daftar/status pesanan terlebih dahulu atau kirim ulang dengan data yang sama.'
          : failure.message;
    });
  }

  void _exitEditor({required bool didMutate}) {
    if (!mounted) return;
    if (context.canPop()) {
      context.pop(didMutate);
      return;
    }
    final auth = ref.read(authControllerProvider);
    final role = auth is AuthAuthenticated ? auth.user.role : UserRole.sales;
    context.go(AppRoutes.ordersFor(role));
  }

  Future<bool> _confirmLeaveEditor() async {
    if (_bypassLeaveGuard) return true;
    if (!_hasUnsavedChanges && !_hasAnyActiveHold) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Keluar dari Editor Draft?'),
        content: const Text(
          'Draft tetap tersimpan, tetapi stok sementara akan dilepas.',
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
      _bypassLeaveGuard = true;
      await _releaseActiveHoldsBestEffort();
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final title = widget.isAdminRevise
        ? 'Revisi Pesanan (Admin)'
        : (_orderId == null ? 'Buat Pesanan' : 'Edit Draft Pesanan');

    return PopScope(
      canPop: _bypassLeaveGuard || (!_hasUnsavedChanges && !_hasAnyActiveHold),
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirmLeaveEditor();
        if (leave && context.mounted) {
          _exitEditor(didMutate: _orderId != null);
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: ResponsiveCenterContainer(
            maxWidth: 960,
            onRefresh: _refreshPage,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeader(
                  title: title,
                  onBack: () async {
                    if (await _confirmLeaveEditor() && context.mounted) {
                      _exitEditor(didMutate: _orderId != null);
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
                        children: [
                          Text(_loadError!.message),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _loadExistingOrder,
                            child: const Text('Coba Lagi'),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FormDraftBanner(
                          coordinator: _draftCoordinator,
                          onRestoreDraft: _applyRecoveredDraft,
                          onOpenVerifiedResult: (lookup) async {
                            await _draftCoordinator
                                .markSubmitSucceededAndClearDraft();
                            if (!context.mounted) return;
                            final role =
                                ref.read(authControllerProvider)
                                    is AuthAuthenticated
                                ? (ref.read(authControllerProvider)
                                          as AuthAuthenticated)
                                      .user
                                      .role
                                : UserRole.sales;
                            _bypassLeaveGuard = true;
                            if (lookup.resourceId != null) {
                              context.go(
                                AppRoutes.orderDetailFor(
                                  role,
                                  lookup.resourceId!,
                                ),
                              );
                            } else if (_orderId != null) {
                              context.go(
                                AppRoutes.orderDetailFor(role, _orderId!),
                              );
                            }
                          },
                          onRetryWithSameKey: _isSubmitting
                              ? null
                              : () {
                                  final opName = _draftCoordinator
                                      .pendingOperation
                                      ?.operationName;
                                  if (opName ==
                                      RecoveryOperationType
                                          .ordersConfirm
                                          .apiValue) {
                                    _confirmDraftOrder(skipDialog: true);
                                  } else if (opName ==
                                      RecoveryOperationType
                                          .ordersRevise
                                          .apiValue) {
                                    _submitAdminRevise(skipDialog: true);
                                  } else {
                                    _saveDraftOnly();
                                  }
                                },
                        ),
                        Card(
                          color: colorScheme.secondaryContainer,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Text(
                              widget.isAdminRevise
                                  ? 'Revisi pesanan confirmed akan menyesuaikan booking stok secara otomatis.'
                                  : 'Tekan Cek Ketersediaan untuk menahan stok sesuai qty yang sudah diisi, tanpa perlu mengubah qty. Qty juga otomatis ditahan sementara saat diketik selama editor aktif. Simpan Draft atau keluar akan melepas hold sementara.',
                              style: TextStyle(
                                color: colorScheme.onSecondaryContainer,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                        if (_hasAnyExpiredHold) ...[
                          const SizedBox(height: 12),
                          Card(
                            color: colorScheme.errorContainer,
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                'Hold stok sementara telah kedaluwarsa. Tekan Cek Ketersediaan di Daftar Barang untuk mengambil ulang hold sebelum konfirmasi.',
                                style: TextStyle(
                                  color: colorScheme.onErrorContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (_loadedStatus == OrderStatus.confirmed &&
                            !widget.isAdminRevise) ...[
                          const SizedBox(height: 12),
                          Card(
                            color: colorScheme.errorContainer,
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                'Pesanan sudah dikonfirmasi dan bersifat read-only bagi sales.',
                                style: TextStyle(
                                  color: colorScheme.onErrorContainer,
                                ),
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
                                  if (_conflictDetails.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    ..._conflictDetails.map(
                                      (d) => Text(
                                        d,
                                        style: TextStyle(
                                          color: colorScheme.onErrorContainer,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        _buildCustomerSection(theme, colorScheme),
                        const SizedBox(height: 12),
                        _buildItemsSection(theme, colorScheme),
                        const SizedBox(height: 12),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextFormField(
                                  controller: _notesController,
                                  enabled: !_isSubmitting,
                                  maxLines: 2,
                                  onChanged: (_) {
                                    setState(() => _hasUnsavedChanges = true);
                                    _draftCoordinator.scheduleAutosave();
                                  },
                                  decoration: const InputDecoration(
                                    labelText: 'Catatan Pesanan (Opsional)',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                                if (widget.isAdminRevise) ...[
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    controller: _reasonController,
                                    enabled: !_isSubmitting,
                                    onChanged: (_) =>
                                        _draftCoordinator.scheduleAutosave(),
                                    maxLines: 2,
                                    decoration: const InputDecoration(
                                      labelText: 'Alasan Revisi Admin *',
                                      hintText:
                                          'Contoh: Penyesuaian jumlah atas permintaan toko',
                                      border: OutlineInputBorder(),
                                    ),
                                    validator: (v) {
                                      final text = v?.trim() ?? '';
                                      if (text.length < 3 ||
                                          text.length > 500) {
                                        return 'Alasan wajib diisi (3–500 karakter).';
                                      }
                                      return null;
                                    },
                                  ),
                                ],
                                const SizedBox(height: 16),
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      'Total Estimasi',
                                      style: theme.textTheme.titleMedium,
                                    ),
                                    Text(
                                      DecimalPrice.formatIdr(
                                        _computeTotalAmount(),
                                      ),
                                      style: theme.textTheme.titleLarge
                                          ?.copyWith(
                                            fontWeight: FontWeight.bold,
                                            color: colorScheme.primary,
                                          ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                const FormOfflineSubmitHint(),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  children: [
                                    if (widget.isAdminRevise)
                                      FilledButton.icon(
                                        onPressed: _isSubmitting
                                            ? null
                                            : _submitAdminRevise,
                                        icon: const Icon(Icons.save),
                                        label: Text(
                                          _isSubmitting
                                              ? 'Menyimpan...'
                                              : 'Simpan Revisi Pesanan',
                                        ),
                                      )
                                    else if (_loadedStatus == null ||
                                        _loadedStatus == OrderStatus.draft) ...[
                                      OutlinedButton.icon(
                                        onPressed: _isSubmitting
                                            ? null
                                            : _saveDraftOnly,
                                        icon: const Icon(Icons.save_outlined),
                                        label: Text(
                                          _isSubmitting
                                              ? 'Menyimpan...'
                                              : 'Simpan Draft',
                                        ),
                                      ),
                                      FilledButton.icon(
                                        onPressed:
                                            (_isSubmitting || _lines.isEmpty)
                                            ? null
                                            : _confirmDraftOrder,
                                        icon: const Icon(
                                          Icons.check_circle_outline,
                                        ),
                                        label: Text(
                                          _isSubmitting
                                              ? 'Memproses...'
                                              : 'Konfirmasi Pesanan',
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCustomerSection(ThemeData theme, ColorScheme colorScheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Pelanggan',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment<bool>(
                  value: true,
                  label: Text('Pelanggan Langganan'),
                ),
                ButtonSegment<bool>(value: false, label: Text('Nama Manual')),
              ],
              selected: <bool>{_useMasterCustomer},
              onSelectionChanged: _isSubmitting
                  ? null
                  : (s) {
                      setState(() {
                        _useMasterCustomer = s.first;
                        _hasUnsavedChanges = true;
                      });
                      _draftCoordinator.scheduleAutosave();
                    },
            ),
            const SizedBox(height: 12),
            if (_useMasterCustomer)
              LayoutBuilder(
                builder: (context, constraints) {
                  final customerDisplay = InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Pelanggan Langganan Terpilih',
                      border: OutlineInputBorder(),
                    ),
                    child: Text(
                      _selectedMasterCustomerId != null
                          ? (_selectedMasterCustomerName ??
                                'Pelanggan terpilih')
                          : 'Belum dipilih (opsional saat draft, wajib saat konfirmasi)',
                    ),
                  );
                  final pickButton = FilledButton.tonal(
                    onPressed: _isSubmitting ? null : _pickMasterCustomer,
                    child: const Text('Pilih Pelanggan'),
                  );

                  if (constraints.maxWidth >= 480) {
                    return Row(
                      children: [
                        Expanded(child: customerDisplay),
                        const SizedBox(width: 12),
                        pickButton,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      customerDisplay,
                      const SizedBox(height: 10),
                      pickButton,
                    ],
                  );
                },
              )
            else
              TextFormField(
                controller: _manualCustomerController,
                enabled: !_isSubmitting,
                onChanged: (_) {
                  setState(() => _hasUnsavedChanges = true);
                  _draftCoordinator.scheduleAutosave();
                },
                decoration: const InputDecoration(
                  labelText: 'Nama Pelanggan Manual',
                  hintText: 'Contoh: Toko Berkah',
                  border: OutlineInputBorder(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemsSection(ThemeData theme, ColorScheme colorScheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text(
                  'Daftar Barang (${_lines.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (_isLiveHoldEnabled)
                      OutlinedButton.icon(
                        onPressed: (_isSubmitting || _lines.isEmpty)
                            ? null
                            : _checkAvailability,
                        icon: const Icon(Icons.inventory_2_outlined),
                        label: const Text('Cek Ketersediaan'),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: _isSubmitting ? null : _pickProductToAdd,
                      icon: const Icon(Icons.add),
                      label: const Text('Tambah Barang'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_lines.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('Belum ada barang dipilih.'),
              )
            else
              ...List.generate(
                _lines.length,
                (index) => _buildOrderLineCard(theme, colorScheme, index),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrderLineCard(
    ThemeData theme,
    ColorScheme colorScheme,
    int index,
  ) {
    final line = _lines[index];
    final otherHoldAndBooking =
        (line.sellableStock != null && line.maxAvailablePieces != null)
        ? (line.sellableStock! - line.maxAvailablePieces!).clamp(0, 100000000)
        : (line.reservedStock ?? 0) +
              ((line.tempReservedStock ?? 0) - line.heldPieces).clamp(
                0,
                100000000,
              );
    final additionalAvail = line.maxAvailablePieces != null
        ? (line.maxAvailablePieces! - line.heldPieces).clamp(0, 100000000)
        : line.availableStock;

    final hasHoldIssue =
        _isLiveHoldEnabled &&
        (line.holdStatus == LineHoldStatus.rejected ||
            line.holdStatus == LineHoldStatus.expired ||
            line.holdError != null);

    final Color cardBg;
    final Color borderColor;
    final Color accentColor;
    final Color badgeBg;
    final Color badgeFg;
    final Color badgeBorder;
    final IconData badgeIcon;

    if (hasHoldIssue) {
      cardBg = const Color(0xFFFFF5F5);
      borderColor = const Color(0xFFFECACA);
      accentColor = colorScheme.error;
      badgeBg = colorScheme.errorContainer;
      badgeFg = colorScheme.onErrorContainer;
      badgeBorder = colorScheme.error.withValues(alpha: 0.25);
      badgeIcon = Icons.warning_amber_rounded;
    } else if (_isLiveHoldEnabled && line.holdStatus == LineHoldStatus.active) {
      cardBg = const Color(0xFFFFF8F2);
      borderColor = AppTheme.orangeBorderTint;
      accentColor = AppTheme.primaryOrange;
      badgeBg = const Color(0xFFCCFBF1);
      badgeFg = const Color(0xFF0F3D38);
      badgeBorder = const Color(0xFF99F6E4);
      badgeIcon = Icons.check_circle_outline_rounded;
    } else if (_isLiveHoldEnabled &&
        line.holdStatus == LineHoldStatus.requesting) {
      cardBg = const Color(0xFFFFF8F2);
      borderColor = AppTheme.orangeBorderTint;
      accentColor = AppTheme.accentOrange;
      badgeBg = AppTheme.orangeSoftPill;
      badgeFg = AppTheme.deepOrange;
      badgeBorder = AppTheme.orangeBorderTint;
      badgeIcon = Icons.sync_rounded;
    } else if (_isLiveHoldEnabled &&
        line.holdStatus == LineHoldStatus.disconnected) {
      cardBg = AppTheme.subtleSurface;
      borderColor = const Color(0xFFFDE68A);
      accentColor = const Color(0xFFD97706);
      badgeBg = const Color(0xFFFEF3C7);
      badgeFg = const Color(0xFF92400E);
      badgeBorder = const Color(0xFFFDE68A);
      badgeIcon = Icons.cloud_off_outlined;
    } else if (_isLiveHoldEnabled) {
      cardBg = AppTheme.subtleSurface;
      borderColor = AppTheme.orangeBorderTint;
      accentColor = AppTheme.mutedText;
      badgeBg = colorScheme.surfaceContainerHighest;
      badgeFg = AppTheme.mutedText;
      badgeBorder = colorScheme.outlineVariant;
      badgeIcon = Icons.hourglass_empty_rounded;
    } else {
      cardBg = const Color(0xFFFFF8F2);
      borderColor = AppTheme.orangeBorderTint;
      accentColor = AppTheme.primaryOrange;
      badgeBg = const Color(0xFFCCFBF1);
      badgeFg = const Color(0xFF0F3D38);
      badgeBorder = const Color(0xFF99F6E4);
      badgeIcon = Icons.check_circle_outline_rounded;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1.2),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 4.5,
            child: ColoredBox(color: accentColor),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 11, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '${line.itemCode} — ${line.productName}',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppTheme.inkText,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_isLiveHoldEnabled)
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: badgeBorder),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(badgeIcon, size: 13.5, color: badgeFg),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  line.holdStatus.displayLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: badgeFg,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Hapus Baris',
                      visualDensity: VisualDensity.compact,
                      color: colorScheme.error,
                      onPressed: _isSubmitting
                          ? null
                          : () {
                              final removed = _lines.removeAt(index);
                              _debounceTimers[removed.productId]?.cancel();
                              _debounceTimers.remove(removed.productId);
                              _dirtyHoldProductIds.remove(removed.productId);
                              if (_isLiveHoldEnabled &&
                                  _orderId != null &&
                                  (removed.heldPieces > 0 ||
                                      removed.acceptedQuantity != null)) {
                                _pendingRemovals[removed.productId] =
                                    removed.inputUnit;
                                _processHoldQueue();
                              }
                              setState(() => _hasUnsavedChanges = true);
                              _draftCoordinator.scheduleAutosave();
                            },
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    ),
                  ],
                ),
                if (line.sellableStock != null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _OrderLineStockChip(
                        text: 'Stok layak jual: ${line.sellableStock} pcs',
                        borderColor: borderColor,
                      ),
                      _OrderLineStockChip(
                        text: 'Hold draft ini: ${line.heldPieces} pcs',
                        borderColor: borderColor,
                      ),
                      _OrderLineStockChip(
                        text: 'Hold/booking lain: $otherHoldAndBooking pcs',
                        borderColor: borderColor,
                      ),
                      if (additionalAvail != null)
                        _OrderLineStockChip(
                          text: 'Tersedia untuk tambahan: $additionalAvail pcs',
                          borderColor: borderColor,
                          highlight: additionalAvail > 0,
                        ),
                    ],
                  ),
                ],
                if (line.holdError != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.errorContainer.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: colorScheme.error.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            Icons.info_outline_rounded,
                            size: 15,
                            color: colorScheme.onErrorContainer,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            line.holdError!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onErrorContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 120,
                      child: DropdownButtonFormField<StockInputUnit>(
                        initialValue: line.inputUnit,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Satuan',
                          fillColor: Colors.white,
                          border: OutlineInputBorder(),
                          isDense: true,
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
                                if (v != null && v != line.inputUnit) {
                                  final isOffline = ref
                                      .read(connectionStatusProvider)
                                      .isApiOffline;
                                  setState(() {
                                    line.inputUnit = v;
                                    _hasUnsavedChanges = true;
                                    if (_isLiveHoldEnabled) {
                                      if (isOffline) {
                                        line.holdStatus = LineHoldStatus.idle;
                                        line.heldPieces = 0;
                                      } else {
                                        line.holdStatus =
                                            LineHoldStatus.requesting;
                                      }
                                    }
                                  });
                                  _scheduleHoldSync(line.productId);
                                }
                              },
                      ),
                    ),
                    SizedBox(
                      width: 104,
                      child: TextFormField(
                        initialValue: '${line.inputQuantity}',
                        enabled: !_isSubmitting,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Qty',
                          fillColor: Colors.white,
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (v) {
                          final parsed = int.tryParse(v.trim());
                          if (parsed != null && parsed >= 1) {
                            final isOffline = ref
                                .read(connectionStatusProvider)
                                .isApiOffline;
                            setState(() {
                              line.inputQuantity = parsed;
                              _hasUnsavedChanges = true;
                              if (_isLiveHoldEnabled) {
                                if (isOffline) {
                                  line.holdStatus = LineHoldStatus.idle;
                                  line.heldPieces = 0;
                                } else {
                                  line.holdStatus = LineHoldStatus.requesting;
                                }
                              }
                            });
                            _scheduleHoldSync(line.productId);
                          }
                        },
                        validator: (v) {
                          final parsed = int.tryParse(v?.trim() ?? '');
                          if (parsed == null || parsed < 1) {
                            return 'Min 1';
                          }
                          return null;
                        },
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: borderColor.withValues(alpha: 0.75),
                        ),
                      ),
                      child: Text(
                        'Isi dus: ${line.effectivePiecesPerBox} pcs/dus • '
                        'Total: ${line.totalPieces} pcs',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppTheme.inkText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _PriceTagPill(
                        label: 'Harga (${line.inputUnit.displayLabel})',
                        price: DecimalPrice.formatIdr(line.effectiveUnitPrice),
                        backgroundColor: AppTheme.orangeSoftPill,
                        borderColor: AppTheme.orangeBorderTint,
                        labelColor: AppTheme.deepOrange,
                        priceColor: AppTheme.deepOrange,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _PriceTagPill(
                        label: 'Subtotal',
                        price: DecimalPrice.formatIdr(line.subtotal),
                        backgroundColor: const Color(0xFFE0F2FE),
                        borderColor: const Color(0xFFBAE6FD),
                        labelColor: const Color(0xFF0369A1),
                        priceColor: const Color(0xFF0C4A6E),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderLineStockChip extends StatelessWidget {
  const _OrderLineStockChip({
    required this.text,
    required this.borderColor,
    this.highlight = false,
  });

  final String text;
  final Color borderColor;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: highlight
            ? const Color(0xFFCCFBF1).withValues(alpha: 0.7)
            : Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: highlight
              ? const Color(0xFF99F6E4)
              : borderColor.withValues(alpha: 0.7),
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
          color: highlight ? const Color(0xFF0F3D38) : AppTheme.inkText,
        ),
      ),
    );
  }
}

class _CustomerLookupDialog extends StatefulWidget {
  const _CustomerLookupDialog({required this.repository});

  final CustomersRepository repository;

  @override
  State<_CustomerLookupDialog> createState() => _CustomerLookupDialogState();
}

class _CustomerLookupDialogState extends State<_CustomerLookupDialog> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  bool _loading = true;
  String? _error;
  List<Customer> _items = const <Customer>[];
  int _page = 1;
  int _lastPage = 1;
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    _load(page: 1);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({required int page}) async {
    final epoch = ++_epoch;
    setState(() {
      _loading = true;
      _error = null;
      _page = page;
    });
    try {
      final res = await widget.repository.fetchCustomers(
        page: page,
        perPage: 15,
        search: _searchController.text,
        isActive: true,
      );
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _items = res.items;
        _lastPage = res.pagination.lastPage;
        _loading = false;
      });
    } on ApiFailure catch (f) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _loading = false;
        _error = f.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Pilih Pelanggan Langganan'),
      content: SizedBox(
        width: 460,
        height: 400,
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                labelText: 'Cari nama pelanggan',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(
                  const Duration(milliseconds: 350),
                  () => _load(page: 1),
                );
              },
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(child: Text(_error!))
                  : _items.isEmpty
                  ? const Center(
                      child: Text('Tidak ada pelanggan aktif ditemukan.'),
                    )
                  : ListView.builder(
                      itemCount: _items.length,
                      itemBuilder: (context, i) {
                        final c = _items[i];
                        return ListTile(
                          title: Text(c.name),
                          onTap: () => Navigator.of(context).pop(c),
                        );
                      },
                    ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Hal $_page / $_lastPage'),
                Row(
                  children: [
                    TextButton(
                      onPressed: _page > 1 && !_loading
                          ? () => _load(page: _page - 1)
                          : null,
                      child: const Text('Prev'),
                    ),
                    TextButton(
                      onPressed: _page < _lastPage && !_loading
                          ? () => _load(page: _page + 1)
                          : null,
                      child: const Text('Next'),
                    ),
                  ],
                ),
              ],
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

class _ProductLookupDialog extends StatefulWidget {
  const _ProductLookupDialog({
    required this.repository,
    required this.existingProductIds,
  });

  final InventoryRepository repository;
  final Set<int> existingProductIds;

  @override
  State<_ProductLookupDialog> createState() => _ProductLookupDialogState();
}

class _ProductLookupDialogState extends State<_ProductLookupDialog> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  bool _loading = true;
  String? _error;
  List<InventoryProduct> _items = const <InventoryProduct>[];
  int _page = 1;
  int _lastPage = 1;
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    _load(page: 1);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({required int page}) async {
    final epoch = ++_epoch;
    setState(() {
      _loading = true;
      _error = null;
      _page = page;
    });
    try {
      final res = await widget.repository.fetchInventoryProducts(
        page: page,
        perPage: 15,
        search: _searchController.text,
        isActive: true,
      );
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _items = res.items;
        _lastPage = res.pagination.lastPage;
        _loading = false;
      });
    } on ApiFailure catch (f) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _loading = false;
        _error = f.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final media = MediaQuery.of(context);
    final availableHeight = media.size.height - media.viewInsets.bottom - 180;
    final dialogHeight = math.max(240.0, math.min(480.0, availableHeight));

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      titlePadding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
      contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: AppTheme.brandGradient,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.inventory_2_rounded,
              size: 19,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Tambah Barang ke Pesanan',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 540,
        height: dialogHeight,
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                labelText: 'Cari kode atau nama barang',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Hapus pencarian',
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                          _load(page: 1);
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      )
                    : null,
                isDense: true,
              ),
              onChanged: (_) {
                setState(() {});
                _debounce?.cancel();
                _debounce = Timer(
                  const Duration(milliseconds: 350),
                  () => _load(page: 1),
                );
              },
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colorScheme.error),
                      ),
                    )
                  : _items.isEmpty
                  ? const Center(
                      child: Text('Tidak ada barang aktif ditemukan.'),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: 6),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, i) {
                        final p = _items[i];
                        final alreadyAdded = widget.existingProductIds.contains(
                          p.id,
                        );
                        return _ProductLookupCard(
                          product: p,
                          alreadyAdded: alreadyAdded,
                          onTap: alreadyAdded
                              ? null
                              : () => Navigator.of(context).pop(p),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.subtleSurface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppTheme.subtleBorder),
                  ),
                  child: Text(
                    'Hal $_page / $_lastPage',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppTheme.mutedText,
                    ),
                  ),
                ),
                Row(
                  children: [
                    TextButton(
                      onPressed: _page > 1 && !_loading
                          ? () => _load(page: _page - 1)
                          : null,
                      child: const Text('Prev'),
                    ),
                    TextButton(
                      onPressed: _page < _lastPage && !_loading
                          ? () => _load(page: _page + 1)
                          : null,
                      child: const Text('Next'),
                    ),
                  ],
                ),
              ],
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

class _ProductLookupCard extends StatelessWidget {
  const _ProductLookupCard({
    required this.product,
    required this.alreadyAdded,
    required this.onTap,
  });

  final InventoryProduct product;
  final bool alreadyAdded;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final available = product.effectiveAvailableStock;
    final isOutOfStock = available <= 0;

    final Color cardBg;
    final Color borderColor;
    final Color accentColor;
    final Color badgeBg;
    final Color badgeFg;
    final Color badgeBorder;
    final IconData badgeIcon;
    final String badgeText;

    if (alreadyAdded) {
      cardBg = colorScheme.surfaceContainer;
      borderColor = colorScheme.outlineVariant;
      accentColor = colorScheme.outline;
      badgeBg = colorScheme.surfaceContainerHighest;
      badgeFg = colorScheme.onSurfaceVariant;
      badgeBorder = colorScheme.outlineVariant;
      badgeIcon = Icons.playlist_add_check_rounded;
      badgeText = 'Sudah di pesanan';
    } else if (isOutOfStock) {
      cardBg = const Color(0xFFFFF5F5);
      borderColor = const Color(0xFFFECACA);
      accentColor = colorScheme.error;
      badgeBg = colorScheme.errorContainer;
      badgeFg = colorScheme.onErrorContainer;
      badgeBorder = colorScheme.error.withValues(alpha: 0.25);
      badgeIcon = Icons.warning_amber_rounded;
      badgeText = 'Tersedia: 0 pcs';
    } else {
      cardBg = const Color(0xFFFFF8F2);
      borderColor = AppTheme.orangeBorderTint;
      accentColor = AppTheme.primaryOrange;
      badgeBg = const Color(0xFFCCFBF1);
      badgeFg = const Color(0xFF0F3D38);
      badgeBorder = const Color(0xFF99F6E4);
      badgeIcon = Icons.check_circle_outline_rounded;
      badgeText = product.stockLocations.length > 1
          ? 'Tersedia total: $available pcs'
          : 'Tersedia: $available pcs';
    }

    return Material(
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 4.5, color: accentColor),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              '${product.itemCode} — ${product.name}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: alreadyAdded
                                    ? colorScheme.onSurfaceVariant
                                    : AppTheme.inkText,
                                height: 1.25,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: badgeBg,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: badgeBorder),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(badgeIcon, size: 13, color: badgeFg),
                                const SizedBox(width: 4),
                                Text(
                                  badgeText,
                                  style: TextStyle(
                                    color: badgeFg,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: borderColor.withValues(alpha: 0.7),
                          ),
                        ),
                        child: Row(
                          children: [
                            _StockMetricCell(
                              label: 'Layak jual',
                              value: '${product.sellableStock}',
                              muted: alreadyAdded,
                            ),
                            _metricDivider(borderColor),
                            _StockMetricCell(
                              label: 'Dibooking',
                              value: '${product.reservedStock}',
                              muted: alreadyAdded,
                            ),
                            _metricDivider(borderColor),
                            _StockMetricCell(
                              label: 'Ditahan',
                              value: '${product.tempReservedStock}',
                              muted: alreadyAdded,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _PriceTagPill(
                              label: 'Harga Pcs',
                              price: product.formattedPricePiece,
                              backgroundColor: alreadyAdded
                                  ? colorScheme.surfaceContainerHighest
                                  : AppTheme.orangeSoftPill,
                              borderColor: alreadyAdded
                                  ? colorScheme.outlineVariant
                                  : AppTheme.orangeBorderTint,
                              labelColor: alreadyAdded
                                  ? colorScheme.onSurfaceVariant
                                  : AppTheme.deepOrange,
                              priceColor: alreadyAdded
                                  ? colorScheme.onSurfaceVariant
                                  : AppTheme.deepOrange,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _PriceTagPill(
                              label: 'Dus (${product.piecesPerBox} pcs)',
                              price: product.formattedPriceBox,
                              backgroundColor: alreadyAdded
                                  ? colorScheme.surfaceContainerHighest
                                  : const Color(0xFFE0F2FE),
                              borderColor: alreadyAdded
                                  ? colorScheme.outlineVariant
                                  : const Color(0xFFBAE6FD),
                              labelColor: alreadyAdded
                                  ? colorScheme.onSurfaceVariant
                                  : const Color(0xFF0369A1),
                              priceColor: alreadyAdded
                                  ? colorScheme.onSurfaceVariant
                                  : const Color(0xFF0C4A6E),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metricDivider(Color color) {
    return Container(width: 1, height: 24, color: color.withValues(alpha: 0.7));
  }
}

class _StockMetricCell extends StatelessWidget {
  const _StockMetricCell({
    required this.label,
    required this.value,
    required this.muted,
  });

  final String label;
  final String value;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppTheme.mutedText,
              fontSize: 10.5,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: muted ? AppTheme.mutedText : AppTheme.inkText,
            ),
          ),
        ],
      ),
    );
  }
}

class _PriceTagPill extends StatelessWidget {
  const _PriceTagPill({
    required this.label,
    required this.price,
    required this.backgroundColor,
    required this.borderColor,
    required this.labelColor,
    required this.priceColor,
  });

  final String label;
  final String price;
  final Color backgroundColor;
  final Color borderColor;
  final Color labelColor;
  final Color priceColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: labelColor,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            price,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: priceColor,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
