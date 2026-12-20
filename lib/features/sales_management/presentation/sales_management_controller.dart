import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/sales_management_repository.dart';
import '../domain/sales_delete_result.dart';
import '../domain/sales_page_result.dart';

class SalesManagementState {
  const SalesManagementState({
    this.items = const <UserAccount>[],
    this.pagination,
    this.isLoading = false,
    this.isSubmitting = false,
    this.error,
    this.searchQuery = '',
    this.statusFilter,
    this.currentPage = 1,
    this.perPage = 15,
  });

  final List<UserAccount> items;
  final PaginationMeta? pagination;
  final bool isLoading;
  final bool isSubmitting;
  final ApiFailure? error;
  final String searchQuery;
  final bool? statusFilter;
  final int currentPage;
  final int perPage;

  SalesManagementState copyWith({
    List<UserAccount>? items,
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
    return SalesManagementState(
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

class SalesManagementController extends Notifier<SalesManagementState> {
  @override
  SalesManagementState build() {
    ref.watch(
      authControllerProvider.select(
        (s) => s is AuthAuthenticated ? (s.user.id, s.user.role) : null,
      ),
    );
    return const SalesManagementState();
  }

  Future<void> loadSales({
    int? page,
    String? searchQuery,
    bool? statusFilter,
    bool updateStatusFilter = false,
  }) async {
    if (state.isLoading) return;

    final nextPage = page ?? state.currentPage;
    final nextSearch = searchQuery ?? state.searchQuery;
    final nextStatus = updateStatusFilter ? statusFilter : state.statusFilter;

    state = state.copyWith(
      isLoading: true,
      clearError: true,
      currentPage: nextPage,
      searchQuery: nextSearch,
      statusFilter: nextStatus,
      clearStatusFilter: updateStatusFilter && statusFilter == null,
    );

    try {
      final result = await ref
          .read(salesManagementRepositoryProvider)
          .fetchSales(
            page: nextPage,
            perPage: state.perPage,
            search: nextSearch,
            isActive: nextStatus,
          );
      state = state.copyWith(
        isLoading: false,
        items: result.items,
        pagination: result.pagination,
        currentPage: result.pagination.currentPage,
      );
    } on ApiFailure catch (failure) {
      state = state.copyWith(isLoading: false, error: failure);
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        error: const InvalidResponseFormatFailure(
          message: 'Gagal memuat daftar akun sales.',
        ),
      );
    }
  }

  Future<void> createSales({
    required String name,
    required String username,
    required String password,
    required bool isActive,
  }) async {
    if (state.isSubmitting) return;
    state = state.copyWith(isSubmitting: true);
    try {
      await ref
          .read(salesManagementRepositoryProvider)
          .createSales(
            name: name,
            username: username,
            password: password,
            isActive: isActive,
          );
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
    await loadSales(page: 1);
  }

  Future<void> updateSalesName({required int id, required String name}) async {
    if (state.isSubmitting) return;
    state = state.copyWith(isSubmitting: true);
    try {
      final updated = await ref
          .read(salesManagementRepositoryProvider)
          .updateSalesName(id: id, name: name);
      state = state.copyWith(
        items: state.items
            .map((item) => item.id == updated.id ? updated : item)
            .toList(),
      );
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
  }

  Future<void> updateSalesStatus({
    required int id,
    required bool isActive,
  }) async {
    if (state.isSubmitting) return;
    state = state.copyWith(isSubmitting: true);
    try {
      final updated = await ref
          .read(salesManagementRepositoryProvider)
          .updateSalesStatus(id: id, isActive: isActive);
      state = state.copyWith(
        items: state.items
            .map((item) => item.id == updated.id ? updated : item)
            .toList(),
      );
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
  }

  Future<String> resetSalesPassword({
    required int id,
    required String password,
  }) async {
    if (state.isSubmitting) return '';
    state = state.copyWith(isSubmitting: true);
    try {
      return await ref
          .read(salesManagementRepositoryProvider)
          .resetSalesPassword(id: id, password: password);
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
  }

  /// Hapus akun sales lalu muat ulang daftar sesuai filter saat ini.
  ///
  /// Akun terhapus permanen hilang dari daftar; akun berriwayat yang
  /// dinonaktifkan backend hilang dari daftar aktif (filter Aktif) dan
  /// tampil sebagai Nonaktif pada filter Semua/Nonaktif.
  Future<SalesDeleteResult?> deleteSales({required int id}) async {
    if (state.isSubmitting) return null;
    state = state.copyWith(isSubmitting: true);
    final SalesDeleteResult result;
    try {
      result = await ref
          .read(salesManagementRepositoryProvider)
          .deleteSales(id: id);
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
    await loadSales();
    // Halaman terakhir bisa kosong setelah penghapusan; mundur satu halaman.
    if (state.items.isEmpty && state.currentPage > 1 && state.error == null) {
      await loadSales(page: state.currentPage - 1);
    }
    return result;
  }
}

final salesManagementControllerProvider =
    NotifierProvider<SalesManagementController, SalesManagementState>(
      SalesManagementController.new,
    );
