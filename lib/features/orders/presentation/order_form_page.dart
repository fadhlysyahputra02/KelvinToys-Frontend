import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/realtime/reverb_client.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/utils/idempotency_key.dart';
import '../../../core/widgets/responsive_center_container.dart';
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
    LineHoldStatus.requesting => 'Meminta hold...',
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
  const OrderFormPage({this.orderId, this.isAdminRevise = false, super.key});

  final int? orderId;
  final bool isAdminRevise;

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

  // Idempotency keys per logical action
  String? _createDraftIdempotencyKey;
  String? _confirmIdempotencyKey;
  String? _confirmSignature;
  String? _reviseIdempotencyKey;
  String? _reviseSignature;
  String? _reacquireIdempotencyKey;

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
    _orderId = widget.orderId;
    if (_orderId != null) {
      Future.microtask(_loadExistingOrder);
    }
    _listenRealtime();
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
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = failure;
      });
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
    if (!_isLiveHoldEnabled) return;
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
          holdStatus: _isLiveHoldEnabled
              ? LineHoldStatus.requesting
              : LineHoldStatus.idle,
        ),
      );
      _hasUnsavedChanges = true;
      _submitError = null;
    });
    if (_isLiveHoldEnabled) {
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
      if (!mounted) return;

      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Draft ${res.order.orderNumber} tersimpan. Hold stok sementara dilepas.',
          ),
        ),
      );
      context.pop(true);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _handleMutationFailure(failure);
    }
  }

  Future<void> _confirmDraftOrder() async {
    if (_isSubmitting) return;
    if (!_validateBeforeSubmit(requireCustomer: true)) return;

    await _flushPendingHolds();
    if (!mounted) return;
    if (!_allHoldsValidAndSynced) {
      setState(() {
        _submitError =
            'Pastikan seluruh barang memiliki hold stok aktif sebelum konfirmasi.';
      });
      return;
    }

    final customerDisplay = _useMasterCustomer
        ? (_selectedMasterCustomerName ?? 'Customer Langganan')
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
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Pesanan ${res.order.orderNumber} berhasil dikonfirmasi dan stok dibooking.',
          ),
        ),
      );
      context.pop(true);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _handleMutationFailure(failure);
    }
  }

  Future<void> _submitAdminRevise() async {
    if (_isSubmitting || _orderId == null) return;
    if (!_validateBeforeSubmit(requireCustomer: true)) return;

    final reason = _reasonController.text.trim();
    if (reason.length < 3 || reason.length > 500) {
      setState(
        () => _submitError = 'Alasan revisi wajib diisi (3–500 karakter).',
      );
      return;
    }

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

    final sig = '${_payloadSignature()}|$reason|${_version ?? 1}';
    if (_reviseIdempotencyKey == null || _reviseSignature != sig) {
      _reviseIdempotencyKey = IdempotencyKey.generateUuidV4();
      _reviseSignature = sig;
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
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Revisi pesanan ${res.order.orderNumber} berhasil disimpan.',
          ),
        ),
      );
      context.pop(true);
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

    final isAmbiguous =
        failure is NetworkConnectionFailure && failure.isTimeout;
    setState(() {
      _isSubmitting = false;
      _submitError = isAmbiguous
          ? 'Waktu tunggu habis dan status pesanan belum pasti. Periksa daftar pesanan sebelum membuat pesanan baru atau coba kirim ulang dengan data yang sama.'
          : failure.message;
    });
  }

  Future<bool> _confirmLeaveEditor() async {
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
      canPop: !_hasUnsavedChanges && !_hasAnyActiveHold,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirmLeaveEditor();
        if (leave && context.mounted) {
          context.pop(_orderId != null);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: () async {
              if (await _confirmLeaveEditor() && context.mounted) {
                context.pop(_orderId != null);
              }
            },
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(title),
        ),
        body: SafeArea(
          child: ResponsiveCenterContainer(
            maxWidth: 920,
            child: _isLoading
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
                : Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Card(
                          color: colorScheme.secondaryContainer,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Text(
                              widget.isAdminRevise
                                  ? 'Revisi pesanan confirmed akan menyesuaikan booking stok secara otomatis.'
                                  : 'Qty barang otomatis ditahan sementara (temporary hold) saat diketik selama editor aktif. Simpan Draft atau keluar akan melepas hold sementara.',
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
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Hold stok sementara telah kedaluwarsa. Ambil ulang hold sebelum konfirmasi.',
                                      style: TextStyle(
                                        color: colorScheme.onErrorContainer,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  FilledButton(
                                    onPressed: _isSubmitting
                                        ? null
                                        : _reacquireExpiredHolds,
                                    child: const Text('Ambil Ulang Hold'),
                                  ),
                                ],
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
                                  onChanged: (_) =>
                                      setState(() => _hasUnsavedChanges = true),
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
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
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
                                            (_isSubmitting ||
                                                !_allHoldsValidAndSynced)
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
              'Customer',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment<bool>(
                  value: true,
                  label: Text('Customer Langganan'),
                ),
                ButtonSegment<bool>(value: false, label: Text('Nama Manual')),
              ],
              selected: <bool>{_useMasterCustomer},
              onSelectionChanged: _isSubmitting
                  ? null
                  : (s) => setState(() {
                      _useMasterCustomer = s.first;
                      _hasUnsavedChanges = true;
                    }),
            ),
            const SizedBox(height: 12),
            if (_useMasterCustomer)
              Row(
                children: [
                  Expanded(
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Customer Langganan Terpilih',
                        border: OutlineInputBorder(),
                      ),
                      child: Text(
                        _selectedMasterCustomerId != null
                            ? 'ID #$_selectedMasterCustomerId — $_selectedMasterCustomerName'
                            : 'Belum dipilih (opsional saat draft, wajib saat konfirmasi)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.tonal(
                    onPressed: _isSubmitting ? null : _pickMasterCustomer,
                    child: const Text('Pilih Customer'),
                  ),
                ],
              )
            else
              TextFormField(
                controller: _manualCustomerController,
                enabled: !_isSubmitting,
                onChanged: (_) => setState(() => _hasUnsavedChanges = true),
                decoration: const InputDecoration(
                  labelText: 'Nama Customer Manual',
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
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Daftar Barang (${_lines.length})',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: _isSubmitting ? null : _pickProductToAdd,
                  icon: const Icon(Icons.add),
                  label: const Text('Tambah Barang'),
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
              ...List.generate(_lines.length, (index) {
                final line = _lines[index];
                final otherHoldAndBooking =
                    (line.sellableStock != null &&
                        line.maxAvailablePieces != null)
                    ? (line.sellableStock! - line.maxAvailablePieces!).clamp(
                        0,
                        100000000,
                      )
                    : (line.reservedStock ?? 0) +
                          ((line.tempReservedStock ?? 0) - line.heldPieces)
                              .clamp(0, 100000000);
                final additionalAvail = line.maxAvailablePieces != null
                    ? (line.maxAvailablePieces! - line.heldPieces).clamp(
                        0,
                        100000000,
                      )
                    : line.availableStock;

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
                                '${line.itemCode} — ${line.productName}',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (_isLiveHoldEnabled)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Chip(
                                  label: Text(line.holdStatus.displayLabel),
                                ),
                              ),
                            IconButton(
                              tooltip: 'Hapus Baris',
                              onPressed: _isSubmitting
                                  ? null
                                  : () {
                                      final removed = _lines.removeAt(index);
                                      _debounceTimers[removed.productId]
                                          ?.cancel();
                                      _debounceTimers.remove(removed.productId);
                                      _dirtyHoldProductIds.remove(
                                        removed.productId,
                                      );
                                      if (_isLiveHoldEnabled &&
                                          _orderId != null &&
                                          (removed.heldPieces > 0 ||
                                              removed.acceptedQuantity !=
                                                  null)) {
                                        _pendingRemovals[removed.productId] =
                                            removed.inputUnit;
                                        _processHoldQueue();
                                      }
                                      setState(() => _hasUnsavedChanges = true);
                                    },
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                        if (line.sellableStock != null)
                          Text(
                            'Stok layak jual: ${line.sellableStock} pcs • '
                            'Hold draft ini: ${line.heldPieces} pcs • '
                            'Hold/booking lain: $otherHoldAndBooking pcs'
                            '${additionalAvail != null ? ' • Tersedia untuk tambahan: $additionalAvail pcs' : ''}',
                            style: theme.textTheme.bodySmall,
                          ),
                        if (line.holdError != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            line.holdError!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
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
                                          setState(() {
                                            line.inputUnit = v;
                                            _hasUnsavedChanges = true;
                                            if (_isLiveHoldEnabled) {
                                              line.holdStatus =
                                                  LineHoldStatus.requesting;
                                            }
                                          });
                                          _scheduleHoldSync(line.productId);
                                        }
                                      },
                              ),
                            ),
                            SizedBox(
                              width: 110,
                              child: TextFormField(
                                initialValue: '${line.inputQuantity}',
                                enabled: !_isSubmitting,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Qty',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                onChanged: (v) {
                                  final parsed = int.tryParse(v.trim());
                                  if (parsed != null && parsed >= 1) {
                                    setState(() {
                                      line.inputQuantity = parsed;
                                      _hasUnsavedChanges = true;
                                      if (_isLiveHoldEnabled) {
                                        line.holdStatus =
                                            LineHoldStatus.requesting;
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
                            Text(
                              'Isi dus: ${line.effectivePiecesPerBox} pcs/dus • '
                              'Total: ${line.totalPieces} pcs',
                            ),
                            Text(
                              'Harga: ${DecimalPrice.formatIdr(line.effectiveUnitPrice)} • '
                              'Subtotal: ${DecimalPrice.formatIdr(line.subtotal)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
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
      title: const Text('Pilih Customer Langganan'),
      content: SizedBox(
        width: 460,
        height: 400,
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                labelText: 'Cari nama customer',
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
                      child: Text('Tidak ada customer aktif ditemukan.'),
                    )
                  : ListView.builder(
                      itemCount: _items.length,
                      itemBuilder: (context, i) {
                        final c = _items[i];
                        return ListTile(
                          title: Text(c.name),
                          subtitle: Text('ID #${c.id}'),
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
    return AlertDialog(
      title: const Text('Tambah Barang ke Pesanan'),
      content: SizedBox(
        width: 520,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                labelText: 'Cari kode atau nama barang',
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
                      child: Text('Tidak ada barang aktif ditemukan.'),
                    )
                  : ListView.builder(
                      itemCount: _items.length,
                      itemBuilder: (context, i) {
                        final p = _items[i];
                        final alreadyAdded = widget.existingProductIds.contains(
                          p.id,
                        );
                        return ListTile(
                          enabled: !alreadyAdded,
                          title: Text('${p.itemCode} — ${p.name}'),
                          subtitle: Text(
                            'Layak jual: ${p.sellableStock} • '
                            'Dibooking: ${p.reservedStock} • '
                            'Ditahan: ${p.tempReservedStock} • '
                            'Tersedia: ${p.effectiveAvailableStock} pcs\n'
                            'Pcs: ${p.formattedPricePiece} | Dus (${p.piecesPerBox}): ${p.formattedPriceBox}'
                            '${alreadyAdded ? ' (Sudah ada di pesanan)' : ''}',
                          ),
                          onTap: alreadyAdded
                              ? null
                              : () => Navigator.of(context).pop(p),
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
