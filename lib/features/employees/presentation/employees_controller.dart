import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../../stock_locations/data/stock_locations_repository.dart';
import '../../stock_locations/domain/stock_location.dart';
import '../data/employees_repository.dart';

class EmployeesState {
  const EmployeesState({
    this.items = const <UserAccount>[],
    this.pagination,
    this.externalLocations = const <StockLocation>[],
    this.locationsError,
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

  /// Gudang luar untuk pilihan wajib saat akses Admin Gudang dicentang.
  final List<StockLocation> externalLocations;
  final String? locationsError;
  final bool isLoading;
  final bool isSubmitting;
  final ApiFailure? error;
  final String searchQuery;
  final bool? statusFilter;
  final int currentPage;
  final int perPage;

  EmployeesState copyWith({
    List<UserAccount>? items,
    PaginationMeta? pagination,
    bool clearPagination = false,
    List<StockLocation>? externalLocations,
    String? locationsError,
    bool clearLocationsError = false,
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
    return EmployeesState(
      items: items ?? this.items,
      pagination: clearPagination ? null : (pagination ?? this.pagination),
      externalLocations: externalLocations ?? this.externalLocations,
      locationsError: clearLocationsError
          ? null
          : (locationsError ?? this.locationsError),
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

class EmployeesController extends Notifier<EmployeesState> {
  @override
  EmployeesState build() {
    ref.watch(
      authControllerProvider.select(
        (s) => s is AuthAuthenticated ? (s.user.id, s.user.role) : null,
      ),
    );
    return const EmployeesState();
  }

  Future<void> loadEmployees({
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

    // Daftar gudang luar dimuat terpisah: gagalnya tidak memblokir
    // daftar akun, hanya pilihan gudang pada form yang kosong.
    try {
      final locations = await ref
          .read(stockLocationsRepositoryProvider)
          .fetchStockLocations();
      state = state.copyWith(
        externalLocations: locations.where((l) => l.isExternal).toList(),
        clearLocationsError: true,
      );
    } on ApiFailure catch (failure) {
      state = state.copyWith(locationsError: failure.message);
    } catch (_) {
      state = state.copyWith(
        locationsError: 'Gagal memuat daftar gudang luar.',
      );
    }

    try {
      final result = await ref
          .read(employeesRepositoryProvider)
          .fetchEmployees(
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
          message: 'Gagal memuat daftar akun karyawan.',
        ),
      );
    }
  }

  Future<void> createEmployee({
    required String name,
    required String username,
    required String password,
    required Set<UserAccess> accesses,
    required bool isActive,
    int? stockLocationId,
  }) async {
    if (state.isSubmitting) return;
    state = state.copyWith(isSubmitting: true);
    try {
      await ref
          .read(employeesRepositoryProvider)
          .createEmployee(
            name: name,
            username: username,
            password: password,
            accesses: accesses,
            isActive: isActive,
            stockLocationId: stockLocationId,
          );
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
    await loadEmployees(page: 1);
  }

  Future<void> updateEmployee({
    required int id,
    required String name,
    String? username,
    required Set<UserAccess> accesses,
    required bool isActive,
    int? stockLocationId,
  }) async {
    if (state.isSubmitting) return;
    state = state.copyWith(isSubmitting: true);
    try {
      final updated = await ref
          .read(employeesRepositoryProvider)
          .updateEmployee(
            id: id,
            name: name,
            username: username,
            accesses: accesses,
            isActive: isActive,
            stockLocationId: stockLocationId,
          );
      state = state.copyWith(
        items: state.items
            .map((item) => item.id == updated.id ? updated : item)
            .toList(),
      );
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
  }

  Future<void> updateEmployeeStatus({
    required int id,
    required bool isActive,
  }) async {
    if (state.isSubmitting) return;
    state = state.copyWith(isSubmitting: true);
    try {
      final updated = await ref
          .read(employeesRepositoryProvider)
          .updateEmployeeStatus(id: id, isActive: isActive);
      state = state.copyWith(
        items: state.items
            .map((item) => item.id == updated.id ? updated : item)
            .toList(),
      );
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
  }

  Future<String> resetEmployeePassword({
    required int id,
    required String password,
  }) async {
    if (state.isSubmitting) return '';
    state = state.copyWith(isSubmitting: true);
    try {
      return await ref
          .read(employeesRepositoryProvider)
          .resetEmployeePassword(id: id, password: password);
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
  }

  /// Reset session login karyawan (keluar dari semua perangkat,
  /// login ulang dengan username/password yang sama). Mengembalikan
  /// pesan hasil backend, atau `null` bila sedang ada proses lain.
  Future<String?> resetEmployeeSession({required int id}) async {
    if (state.isSubmitting) return null;
    state = state.copyWith(isSubmitting: true);
    try {
      return await ref
          .read(employeesRepositoryProvider)
          .resetEmployeeSession(id: id);
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
  }

  /// Hapus akun lalu muat ulang daftar sesuai filter saat ini.
  Future<String?> deleteEmployee({required int id}) async {
    if (state.isSubmitting) return null;
    state = state.copyWith(isSubmitting: true);
    final String message;
    try {
      message = await ref
          .read(employeesRepositoryProvider)
          .deleteEmployee(id: id);
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
    await loadEmployees();
    // Halaman terakhir bisa kosong setelah penghapusan; mundur satu halaman.
    if (state.items.isEmpty && state.currentPage > 1 && state.error == null) {
      await loadEmployees(page: state.currentPage - 1);
    }
    return message;
  }
}

final employeesControllerProvider =
    NotifierProvider<EmployeesController, EmployeesState>(
      EmployeesController.new,
    );
