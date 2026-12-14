import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../data/inventory_repository.dart';
import '../domain/stock_movement.dart';
import '../domain/stock_receipt.dart';

class StockMovementsState {
  const StockMovementsState({
    this.items = const <StockMovement>[],
    this.pagination,
    this.isLoading = false,
    this.error,
    this.typeFilter,
    this.currentPage = 1,
    this.perPage = 25,
  });

  final List<StockMovement> items;
  final PaginationMeta? pagination;
  final bool isLoading;
  final ApiFailure? error;
  final StockReceiptType? typeFilter;
  final int currentPage;
  final int perPage;

  StockMovementsState copyWith({
    List<StockMovement>? items,
    PaginationMeta? pagination,
    bool? isLoading,
    ApiFailure? error,
    bool clearError = false,
    StockReceiptType? typeFilter,
    bool clearTypeFilter = false,
    int? currentPage,
  }) {
    return StockMovementsState(
      items: items ?? this.items,
      pagination: pagination ?? this.pagination,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      typeFilter: clearTypeFilter ? null : (typeFilter ?? this.typeFilter),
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
    StockReceiptType? typeFilter,
    bool updateTypeFilter = false,
  }) async {
    final authState = ref.read(authControllerProvider);
    if (authState is! AuthAuthenticated ||
        authState.user.role != UserRole.administrator) {
      return;
    }

    final nextType = updateTypeFilter ? typeFilter : state.typeFilter;
    final nextPage = page ?? state.currentPage;
    final requestId = ++_requestSequence;
    final requestedUserId = authState.user.id;

    state = state.copyWith(
      isLoading: true,
      clearError: true,
      currentPage: nextPage,
      typeFilter: nextType,
      clearTypeFilter: updateTypeFilter && typeFilter == null,
    );

    try {
      final result = await ref
          .read(inventoryRepositoryProvider)
          .fetchMovements(
            page: nextPage,
            perPage: state.perPage,
            movementType: nextType,
          );
      if (_isStale(requestId, requestedUserId)) return;

      state = state.copyWith(
        isLoading: false,
        items: result.items,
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
