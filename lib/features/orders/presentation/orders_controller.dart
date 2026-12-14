import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../data/orders_repository.dart';
import '../domain/order.dart';

/// Configurable lightweight polling interval for active inventory/order screens.
final orderPollingIntervalProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 15),
);

class OrdersListState {
  const OrdersListState({
    this.items = const <Order>[],
    this.pagination,
    this.isLoading = false,
    this.isRefreshing = false,
    this.hasLoaded = false,
    this.error,
    this.searchQuery = '',
    this.statusFilter,
    this.ownerIdFilter,
  });

  final List<Order> items;
  final PaginationMeta? pagination;
  final bool isLoading;
  final bool isRefreshing;
  final bool hasLoaded;
  final ApiFailure? error;
  final String searchQuery;
  final OrderStatus? statusFilter;
  final int? ownerIdFilter;

  OrdersListState copyWith({
    List<Order>? items,
    PaginationMeta? pagination,
    bool clearPagination = false,
    bool? isLoading,
    bool? isRefreshing,
    bool? hasLoaded,
    ApiFailure? error,
    bool clearError = false,
    String? searchQuery,
    OrderStatus? statusFilter,
    bool clearStatusFilter = false,
    int? ownerIdFilter,
    bool clearOwnerIdFilter = false,
  }) {
    return OrdersListState(
      items: items ?? this.items,
      pagination: clearPagination ? null : (pagination ?? this.pagination),
      isLoading: isLoading ?? this.isLoading,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      error: clearError ? null : (error ?? this.error),
      searchQuery: searchQuery ?? this.searchQuery,
      statusFilter: clearStatusFilter
          ? null
          : (statusFilter ?? this.statusFilter),
      ownerIdFilter: clearOwnerIdFilter
          ? null
          : (ownerIdFilter ?? this.ownerIdFilter),
    );
  }
}

class OrdersListController extends Notifier<OrdersListState> {
  int _requestEpoch = 0;
  int? _activeUserId;

  @override
  OrdersListState build() {
    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      final prevUser = previous is AuthAuthenticated ? previous.user : null;
      final nextUser = next is AuthAuthenticated ? next.user : null;
      if (nextUser == null) {
        clear();
        return;
      }
      if (prevUser != null &&
          (prevUser.id != nextUser.id || prevUser.role != nextUser.role)) {
        clear();
      }
    });

    final auth = ref.read(authControllerProvider);
    _activeUserId = auth is AuthAuthenticated ? auth.user.id : null;
    return const OrdersListState();
  }

  void clear() {
    _requestEpoch++;
    _activeUserId = null;
    state = const OrdersListState();
  }

  Future<void> load({
    int page = 1,
    String? search,
    OrderStatus? status,
    bool clearStatus = false,
    int? ownerId,
    bool clearOwnerId = false,
    bool background = false,
  }) async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated) {
      clear();
      return;
    }

    // Never start concurrent polling refresh if already loading/refreshing.
    if (background && (state.isLoading || state.isRefreshing)) {
      return;
    }

    final currentUserId = auth.user.id;
    final userChanged = _activeUserId != currentUserId;
    _activeUserId = currentUserId;

    final nextSearch = search ?? state.searchQuery;
    final nextStatus = clearStatus ? null : (status ?? state.statusFilter);
    final nextOwnerId = clearOwnerId ? null : (ownerId ?? state.ownerIdFilter);

    final queryChanged =
        nextSearch != state.searchQuery ||
        nextStatus != state.statusFilter ||
        nextOwnerId != state.ownerIdFilter;
    final targetPage = queryChanged ? 1 : page;
    final hasExisting = !userChanged && !queryChanged && state.hasLoaded;

    final epoch = ++_requestEpoch;

    state = state.copyWith(
      items: (userChanged || queryChanged) ? const <Order>[] : state.items,
      clearPagination: userChanged || queryChanged,
      hasLoaded: (userChanged || queryChanged) ? false : state.hasLoaded,
      isLoading: !hasExisting,
      isRefreshing: hasExisting,
      clearError: true,
      searchQuery: nextSearch,
      statusFilter: nextStatus,
      clearStatusFilter: nextStatus == null,
      ownerIdFilter: nextOwnerId,
      clearOwnerIdFilter: nextOwnerId == null,
    );

    try {
      final result = await ref
          .read(ordersRepositoryProvider)
          .fetchOrders(
            page: targetPage,
            perPage: 25,
            search: nextSearch,
            status: nextStatus,
            ownerId: nextOwnerId,
          );

      final latestAuth = ref.read(authControllerProvider);
      if (epoch != _requestEpoch ||
          latestAuth is! AuthAuthenticated ||
          latestAuth.user.id != currentUserId) {
        return;
      }

      state = state.copyWith(
        items: result.items,
        pagination: result.pagination,
        isLoading: false,
        isRefreshing: false,
        hasLoaded: true,
        clearError: true,
      );
    } on ApiFailure catch (failure) {
      final latestAuth = ref.read(authControllerProvider);
      if (epoch != _requestEpoch ||
          latestAuth is! AuthAuthenticated ||
          latestAuth.user.id != currentUserId) {
        return;
      }

      state = state.copyWith(
        isLoading: false,
        isRefreshing: false,
        error: failure,
      );
    }
  }
}

final ordersListControllerProvider =
    NotifierProvider<OrdersListController, OrdersListState>(
      OrdersListController.new,
    );
