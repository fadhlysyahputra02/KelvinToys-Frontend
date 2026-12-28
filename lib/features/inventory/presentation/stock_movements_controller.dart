import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../data/inventory_repository.dart';
import '../domain/stock_movement.dart';

class StockMovementsState {
  const StockMovementsState({
    this.items = const <StockMovement>[],
    this.pagination,
    this.isLoading = false,
    this.error,
    this.movementTypeFilter,
    this.dateFrom,
    this.dateTo,
    this.stockLocationIdFilter,
    this.searchQuery = '',
    this.productIdFilter,
    this.currentPage = 1,
    this.perPage = 25,
  });

  final List<StockMovement> items;
  final PaginationMeta? pagination;
  final bool isLoading;
  final ApiFailure? error;

  /// Filter `movement_type` persis; `null` berarti semua jenis.
  final String? movementTypeFilter;

  /// Filter tanggal `yyyy-MM-dd` (`date_from`/`date_to`).
  final String? dateFrom;
  final String? dateTo;

  /// Filter lokasi stok; `null` berarti semua lokasi.
  final int? stockLocationIdFilter;

  /// Pencarian barang (kode/nama).
  final String searchQuery;

  /// Filter satu barang dari deep-link `?product_id=`.
  final int? productIdFilter;
  final int currentPage;
  final int perPage;

  StockMovementsState copyWith({
    List<StockMovement>? items,
    PaginationMeta? pagination,
    bool? isLoading,
    ApiFailure? error,
    bool clearError = false,
    String? movementTypeFilter,
    bool clearMovementTypeFilter = false,
    String? dateFrom,
    bool clearDateFrom = false,
    String? dateTo,
    bool clearDateTo = false,
    int? stockLocationIdFilter,
    bool clearStockLocationIdFilter = false,
    String? searchQuery,
    int? productIdFilter,
    bool clearProductIdFilter = false,
    int? currentPage,
  }) {
    return StockMovementsState(
      items: items ?? this.items,
      pagination: pagination ?? this.pagination,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      movementTypeFilter: clearMovementTypeFilter
          ? null
          : (movementTypeFilter ?? this.movementTypeFilter),
      dateFrom: clearDateFrom ? null : (dateFrom ?? this.dateFrom),
      dateTo: clearDateTo ? null : (dateTo ?? this.dateTo),
      stockLocationIdFilter: clearStockLocationIdFilter
          ? null
          : (stockLocationIdFilter ?? this.stockLocationIdFilter),
      searchQuery: searchQuery ?? this.searchQuery,
      productIdFilter: clearProductIdFilter
          ? null
          : (productIdFilter ?? this.productIdFilter),
      currentPage: currentPage ?? this.currentPage,
      perPage: perPage,
    );
  }
}

class StockMovementsController extends Notifier<StockMovementsState> {
  int _requestSequence = 0;

  @override
  StockMovementsState build() {
    ref.watch(
      authControllerProvider.select(
        (s) => s is AuthAuthenticated ? (s.user.id, s.user.role) : null,
      ),
    );
    _requestSequence++;
    return const StockMovementsState();
  }

  Future<void> loadMovements({
    int? page,
    String? movementTypeFilter,
    bool updateMovementTypeFilter = false,
    String? dateFrom,
    bool updateDateFrom = false,
    String? dateTo,
    bool updateDateTo = false,
    int? stockLocationIdFilter,
    bool updateStockLocationIdFilter = false,
    String? searchQuery,
    int? productIdFilter,
    bool updateProductIdFilter = false,
  }) async {
    final authState = ref.read(authControllerProvider);
    if (authState is! AuthAuthenticated ||
        !(authState.user.isAdministrator ||
            authState.user.hasWarehouseAdminAccess)) {
      return;
    }
    final isAdmin = authState.user.isAdministrator;

    final nextMovementType = updateMovementTypeFilter
        ? movementTypeFilter
        : state.movementTypeFilter;
    final nextDateFrom = updateDateFrom ? dateFrom : state.dateFrom;
    final nextDateTo = updateDateTo ? dateTo : state.dateTo;
    final nextLocationId = updateStockLocationIdFilter
        ? stockLocationIdFilter
        : state.stockLocationIdFilter;
    final nextSearch = searchQuery ?? state.searchQuery;
    final nextProductId = updateProductIdFilter
        ? productIdFilter
        : state.productIdFilter;
    final nextPage = page ?? state.currentPage;
    final requestId = ++_requestSequence;
    final requestedUserId = authState.user.id;

    state = state.copyWith(
      isLoading: true,
      clearError: true,
      currentPage: nextPage,
      movementTypeFilter: nextMovementType,
      clearMovementTypeFilter:
          updateMovementTypeFilter && movementTypeFilter == null,
      dateFrom: nextDateFrom,
      clearDateFrom: updateDateFrom && dateFrom == null,
      dateTo: nextDateTo,
      clearDateTo: updateDateTo && dateTo == null,
      stockLocationIdFilter: nextLocationId,
      clearStockLocationIdFilter:
          updateStockLocationIdFilter && stockLocationIdFilter == null,
      searchQuery: nextSearch,
      productIdFilter: nextProductId,
      clearProductIdFilter: updateProductIdFilter && productIdFilter == null,
    );

    try {
      final repository = ref.read(inventoryRepositoryProvider);
      final result = isAdmin
          ? await repository.fetchMovements(
              page: nextPage,
              perPage: state.perPage,
              productId: nextProductId,
              movementTypeValue: nextMovementType,
              dateFrom: nextDateFrom,
              dateTo: nextDateTo,
              stockLocationId: nextLocationId,
              search: nextSearch,
            )
          : await repository.fetchAdminGudangMovements(
              page: nextPage,
              perPage: state.perPage,
              productId: nextProductId,
              movementTypeValue: nextMovementType,
              dateFrom: nextDateFrom,
              dateTo: nextDateTo,
              stockLocationId: nextLocationId,
              search: nextSearch,
            );
      if (_isStale(requestId, requestedUserId)) return;

      // Saring lagi di klien dari field payload yang ada agar UI
      // tetap sesuai filter yang dipilih walau backend mengabaikan
      // sebagian query. Entri tanpa info lokasi tetap tampil saat
      // filter lokasi aktif (tidak bisa dibuktikan berasal dari
      // lokasi lain).
      final query = nextSearch.trim().toLowerCase();
      // API lama mengirim transfer sebagai pasangan keluar/masuk;
      // gabungkan jadi satu baris sebelum disaring/ditampilkan.
      final mergedItems = StockMovement.mergeLegacyTransferPairs(result.items);
      final items = mergedItems.where((movement) {
        if (nextMovementType != null &&
            !_movementTypeMatches(movement, nextMovementType)) {
          return false;
        }
        if (nextLocationId != null) {
          final locationIds = <int>{
            if (movement.location != null) movement.location!.id,
            if (movement.fromLocation != null) movement.fromLocation!.id,
            if (movement.toLocation != null) movement.toLocation!.id,
          };
          if (locationIds.isNotEmpty && !locationIds.contains(nextLocationId)) {
            return false;
          }
        }
        if (query.isNotEmpty &&
            !movement.productCode.toLowerCase().contains(query) &&
            !movement.productName.toLowerCase().contains(query)) {
          return false;
        }
        return true;
      }).toList();

      state = state.copyWith(
        isLoading: false,
        items: items,
        pagination: result.pagination,
        currentPage: result.pagination.currentPage,
      );
    } on ApiFailure catch (failure) {
      if (_isStale(requestId, requestedUserId)) return;
      state = state.copyWith(isLoading: false, error: failure);
    } catch (_) {
      if (_isStale(requestId, requestedUserId)) return;
      state = state.copyWith(
        isLoading: false,
        error: const InvalidResponseFormatFailure(
          message: 'Gagal memuat riwayat pergerakan stok.',
        ),
      );
    }
  }

  /// Filter `transfer` (kontrak baru) juga cocok dengan baris
  /// `transfer_out`/`transfer_in` lama dan hasil gabungannya, dan
  /// sebaliknya filter lama tetap menampilkan transfer gabungan.
  static bool _movementTypeMatches(
    StockMovement movement,
    String movementTypeFilter,
  ) {
    final filter = movementTypeFilter.trim().toLowerCase();
    if (movement.movementType.toLowerCase() == filter) return true;
    const transferTypes = <String>{
      'transfer',
      'stock_transfer',
      'transfer_out',
      'transfer_in',
    };
    return transferTypes.contains(filter) && movement.isTransfer;
  }

  bool _isStale(int requestId, int requestedUserId) {
    if (requestId != _requestSequence) return true;
    final currentAuth = ref.read(authControllerProvider);
    if (currentAuth is! AuthAuthenticated) return true;
    return currentAuth.user.id != requestedUserId;
  }
}

final stockMovementsControllerProvider =
    NotifierProvider<StockMovementsController, StockMovementsState>(
      StockMovementsController.new,
    );
