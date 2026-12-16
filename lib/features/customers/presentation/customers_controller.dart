import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../data/customers_repository.dart';
import '../domain/customer.dart';

class CustomersState {
  const CustomersState({
    this.items = const <Customer>[],
    this.pagination,
    this.isLoading = false,
    this.hasLoaded = false,
    this.isSubmitting = false,
    this.error,
    this.searchQuery = '',
    this.statusFilter,
    this.currentPage = 1,
    this.perPage = 25,
  });

  final List<Customer> items;
  final PaginationMeta? pagination;
  final bool isLoading;
  final bool hasLoaded;
  final bool isSubmitting;
  final ApiFailure? error;
  final String searchQuery;
  final bool? statusFilter;
  final int currentPage;
  final int perPage;

  CustomersState copyWith({
    List<Customer>? items,
    PaginationMeta? pagination,
    bool clearPagination = false,
    bool? isLoading,
    bool? hasLoaded,
    bool? isSubmitting,
    ApiFailure? error,
    bool clearError = false,
    String? searchQuery,
    bool? statusFilter,
    bool clearStatusFilter = false,
    int? currentPage,
    int? perPage,
  }) {
    return CustomersState(
      items: items ?? this.items,
      pagination: clearPagination ? null : (pagination ?? this.pagination),
      isLoading: isLoading ?? this.isLoading,
      hasLoaded: hasLoaded ?? this.hasLoaded,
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

class CustomersController extends Notifier<CustomersState> {
  static const Duration searchDebounceDuration = Duration(milliseconds: 400);

  Timer? _searchDebounce;
  int _requestSequence = 0;

  @override
  CustomersState build() {
    ref.onDispose(() {
      _searchDebounce?.cancel();
      _requestSequence++;
    });

    // Only rebuild/reset when authenticated user identity or role changes.
    ref.watch(
      authControllerProvider.select(
        (s) => s is AuthAuthenticated ? (s.user.id, s.user.role) : null,
      ),
    );
    _searchDebounce?.cancel();
    _requestSequence++;
    return const CustomersState();
  }

  void onSearchChanged(String query) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(searchDebounceDuration, () {
      loadCustomers(page: 1, searchQuery: query);
    });
  }

  Future<void> loadCustomers({
    int? page,
    String? searchQuery,
    bool? statusFilter,
    bool updateStatusFilter = false,
  }) async {
    final authState = ref.read(authControllerProvider);
    if (authState is! AuthAuthenticated) return;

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
      items: queryChanged ? const <Customer>[] : state.items,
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
          .read(customersRepositoryProvider)
          .fetchCustomers(
            page: nextPage,
            perPage: state.perPage,
            search: nextSearch,
            isActive: nextStatus,
          );

      if (_isStaleRequest(requestId, requestedUserId)) return;

      state = state.copyWith(
        isLoading: false,
        hasLoaded: true,
        items: result.items,
        pagination: result.pagination,
        currentPage: result.pagination.currentPage,
      );
    } on ApiFailure catch (failure) {
      if (_isStaleRequest(requestId, requestedUserId)) return;
      state = state.copyWith(isLoading: false, error: failure);
    } catch (_) {
      if (_isStaleRequest(requestId, requestedUserId)) return;
      state = state.copyWith(
        isLoading: false,
        error: const InvalidResponseFormatFailure(
          message: 'Gagal memuat daftar pelanggan langganan.',
        ),
      );
    }
  }

  Future<Customer?> updateCustomerStatus({
    required Customer customer,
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
          .read(customersRepositoryProvider)
          .updateCustomerStatus(
            id: customer.id,
            isActive: isActive,
            version: customer.version,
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

final customersControllerProvider =
    NotifierProvider<CustomersController, CustomersState>(
      CustomersController.new,
    );
