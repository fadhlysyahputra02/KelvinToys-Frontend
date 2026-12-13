import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../data/products_repository.dart';
import '../domain/product.dart';

class ProductsState {
  const ProductsState({
    this.items = const <Product>[],
    this.pagination,
    this.isLoading = false,
    this.isSubmitting = false,
    this.error,
    this.searchQuery = '',
    this.statusFilter,
    this.currentPage = 1,
    this.perPage = 25,
  });

  final List<Product> items;
  final PaginationMeta? pagination;
  final bool isLoading;
  final bool isSubmitting;
  final ApiFailure? error;
  final String searchQuery;
  final bool? statusFilter;
  final int currentPage;
  final int perPage;

  ProductsState copyWith({
    List<Product>? items,
    PaginationMeta? pagination,
    bool clearPagination = false,
    bool? isLoading,
    bool? isSubmitting,
    ApiFailure? error,
    bool clearError = false,
    String? searchQuery,
    bool? statusFilter,
    bool clearStatusFilter = false,
    int? currentPage,
    int? perPage,
  }) {
    return ProductsState(
      items: items ?? this.items,
      pagination: clearPagination ? null : (pagination ?? this.pagination),
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      error: clearError ? null : (error ?? this.error),
      searchQuery: searchQuery ?? this.searchQuery,
      statusFilter: clearStatusFilter
          ? null
          : (statusFilter ?? this.statusFilter),
      currentPage: currentPage ?? this.currentPage,
      perPage: perPage ?? this.perPage,
    );
  }
}

class ProductsController extends Notifier<ProductsState> {
  static const Duration searchDebounceDuration = Duration(milliseconds: 400);

  Timer? _searchDebounce;
  int _requestSequence = 0;

  @override
  ProductsState build() {
    ref.onDispose(() {
      _searchDebounce?.cancel();
      _requestSequence++;
    });

    // Watching auth state clears cached product list and invalidates in-flight
    // requests whenever the user logs out or switches accounts.
    final authState = ref.watch(authControllerProvider);
    _searchDebounce?.cancel();
    _requestSequence++;

    if (authState is! AuthAuthenticated) {
      return const ProductsState();
    }
    return const ProductsState();
  }

  /// Debounces search input (~400ms), resets to page 1, and loads products.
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
  }) async {
    final authState = ref.read(authControllerProvider);
    if (authState is! AuthAuthenticated) {
      return;
    }

    final isAdmin = authState.user.role == UserRole.administrator;
    final nextSearch = searchQuery ?? state.searchQuery;
    final nextStatus = isAdmin
        ? (updateStatusFilter ? statusFilter : state.statusFilter)
        : null;
    final nextPage = page ?? state.currentPage;

    final requestId = ++_requestSequence;
    final requestedUserId = authState.user.id;

    state = state.copyWith(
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
          .read(productsRepositoryProvider)
          .fetchProducts(
            page: nextPage,
            perPage: state.perPage,
            search: nextSearch,
            isActive: nextStatus,
          );

      if (_isStaleRequest(requestId, requestedUserId)) {
        return;
      }

      state = state.copyWith(
        isLoading: false,
        items: result.items,
        pagination: result.pagination,
        currentPage: result.pagination.currentPage,
      );
    } on ApiFailure catch (failure) {
      if (_isStaleRequest(requestId, requestedUserId)) {
        return;
      }
      state = state.copyWith(isLoading: false, error: failure);
    } catch (_) {
      if (_isStaleRequest(requestId, requestedUserId)) {
        return;
      }
      state = state.copyWith(
        isLoading: false,
        error: const InvalidResponseFormatFailure(
          message: 'Gagal memuat daftar barang.',
        ),
      );
    }
  }

  Future<Product?> updateProductStatus({
    required Product product,
    required bool isActive,
  }) async {
    if (state.isSubmitting) return null;

    final authState = ref.read(authControllerProvider);
    if (authState is! AuthAuthenticated ||
        authState.user.role != UserRole.administrator) {
      return null;
    }

    final requestedUserId = authState.user.id;
    state = state.copyWith(isSubmitting: true);

    try {
      final updated = await ref
          .read(productsRepositoryProvider)
          .updateProductStatus(
            id: product.id,
            isActive: isActive,
            version: product.version,
          );

      final currentAuth = ref.read(authControllerProvider);
      if (currentAuth is! AuthAuthenticated ||
          currentAuth.user.id != requestedUserId) {
        return null;
      }

      state = state.copyWith(
        items: state.items
            .map((item) => item.id == updated.id ? updated : item)
            .toList(),
      );
      return updated;
    } finally {
      final currentAuth = ref.read(authControllerProvider);
      if (currentAuth is AuthAuthenticated &&
          currentAuth.user.id == requestedUserId) {
        state = state.copyWith(isSubmitting: false);
      }
    }
  }

  bool _isStaleRequest(int requestId, int requestedUserId) {
    if (requestId != _requestSequence) return true;
    final currentAuth = ref.read(authControllerProvider);
    if (currentAuth is! AuthAuthenticated) return true;
    return currentAuth.user.id != requestedUserId;
  }
}

final productsControllerProvider =
    NotifierProvider<ProductsController, ProductsState>(ProductsController.new);
