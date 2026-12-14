import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../data/inventory_repository.dart';
import '../domain/inventory_product.dart';

class InventoryProductsState {
  const InventoryProductsState({
    this.items = const <InventoryProduct>[],
    this.pagination,
    this.isLoading = false,
    this.hasLoaded = false,
    this.error,
    this.searchQuery = '',
    this.statusFilter,
    this.currentPage = 1,
    this.perPage = 25,
  });

  final List<InventoryProduct> items;
  final PaginationMeta? pagination;
  final bool isLoading;
  final bool hasLoaded;
  final ApiFailure? error;
  final String searchQuery;
  final bool? statusFilter;
  final int currentPage;
  final int perPage;

  InventoryProductsState copyWith({
    List<InventoryProduct>? items,
    PaginationMeta? pagination,
    bool clearPagination = false,
    bool? isLoading,
    bool? hasLoaded,
    ApiFailure? error,
    bool clearError = false,
    String? searchQuery,
    bool? statusFilter,
    bool clearStatusFilter = false,
    int? currentPage,
  }) {
    return InventoryProductsState(
      items: items ?? this.items,
      pagination: clearPagination ? null : (pagination ?? this.pagination),
      isLoading: isLoading ?? this.isLoading,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      error: clearError ? null : (error ?? this.error),
      searchQuery: searchQuery ?? this.searchQuery,
      statusFilter: clearStatusFilter
          ? null
          : (statusFilter ?? this.statusFilter),
      currentPage: currentPage ?? this.currentPage,
      perPage: perPage,
    );
  }
}

class InventoryProductsController extends Notifier<InventoryProductsState> {
  static const Duration searchDebounceDuration = Duration(milliseconds: 400);

  Timer? _searchDebounce;
  int _requestSequence = 0;

  @override
  InventoryProductsState build() {
    ref.onDispose(() {
      _searchDebounce?.cancel();
      _requestSequence++;
    });

    // Only rebuild/reset when the authenticated user identity or role changes,
    // not on periodic auth/me checks returning the same user.
    ref.watch(
      authControllerProvider.select(
        (s) => s is AuthAuthenticated ? (s.user.id, s.user.role) : null,
      ),
    );
    _searchDebounce?.cancel();
    _requestSequence++;
    return const InventoryProductsState();
  }

  void onSearchChanged(String query) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(searchDebounceDuration, () {
      loadProducts(page: 1, searchQuery: query);
    });
  }

  Future<void> loadProducts({
    int? page,
    String? searchQuery,
    bool? statusFilter,
    bool updateStatusFilter = false,
    bool background = false,
  }) async {
    final authState = ref.read(authControllerProvider);
    if (authState is! AuthAuthenticated) return;
    if (background && state.isLoading) return;

    final isAdmin = authState.user.role == UserRole.administrator;
    final nextSearch = searchQuery ?? state.searchQuery;
    final nextStatus = isAdmin
        ? (updateStatusFilter ? statusFilter : state.statusFilter)
        : null;
    final nextPage = page ?? state.currentPage;

    final queryChanged =
        nextSearch != state.searchQuery ||
        nextStatus != state.statusFilter ||
        nextPage != state.currentPage;

    final requestId = ++_requestSequence;
    final requestedUserId = authState.user.id;

    state = state.copyWith(
      items: queryChanged ? const <InventoryProduct>[] : state.items,
      clearPagination: queryChanged,
      hasLoaded: queryChanged ? false : state.hasLoaded,
      isLoading: true,
      clearError: true,
      currentPage: nextPage,
      searchQuery: nextSearch,
      statusFilter: nextStatus,
      clearStatusFilter:
          !isAdmin || (updateStatusFilter && statusFilter == null),
    );

    try {
      final result = await ref
          .read(inventoryRepositoryProvider)
          .fetchInventoryProducts(
            page: nextPage,
            perPage: state.perPage,
            search: nextSearch,
            isActive: nextStatus,
          );
      if (_isStale(requestId, requestedUserId)) return;

      // If the last item on a later page was deleted, step back cleanly.
      if (result.items.isEmpty &&
          result.pagination.lastPage >= 1 &&
          nextPage > result.pagination.lastPage) {
        final targetPage = result.pagination.lastPage;
        final prevResult = await ref
            .read(inventoryRepositoryProvider)
            .fetchInventoryProducts(
              page: targetPage,
              perPage: state.perPage,
              search: nextSearch,
              isActive: nextStatus,
            );
        if (_isStale(requestId, requestedUserId)) return;

        state = state.copyWith(
          isLoading: false,
          hasLoaded: true,
          items: prevResult.items,
          pagination: prevResult.pagination,
          currentPage: prevResult.pagination.currentPage,
        );
        return;
      }

      state = state.copyWith(
        isLoading: false,
        hasLoaded: true,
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
          message: 'Gagal memuat daftar barang & stok.',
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

final inventoryProductsControllerProvider =
    NotifierProvider<InventoryProductsController, InventoryProductsState>(
      InventoryProductsController.new,
    );
