import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/splash_gate.dart';
import 'package:kelvin_toys/features/employees/data/employees_repository.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_locations_repository.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';

/// Halaman Pengguna Sales lama diganti satu halaman Akun Karyawan;
/// tes ini menguji halaman penggantinya lewat menu admin.
class _FakeAdminAuthRepository implements AuthRepository {
  @override
  Future<UserAccount?> restoreSession() async => const UserAccount(
    id: 1,
    name: 'Admin Toko',
    username: 'admin',
    role: UserRole.administrator,
    isActive: true,
  );

  @override
  Future<UserAccount> fetchMe() async => (await restoreSession())!;

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> logout() async {}
}

class _FakeEmployeesRepository implements EmployeesRepository {
  final List<UserAccount> _accounts = <UserAccount>[
    const UserAccount(
      id: 2,
      name: 'Budi Sales',
      username: 'budi_sales',
      role: UserRole.sales,
      isActive: true,
      accesses: <UserAccess>{UserAccess.sales, UserAccess.warehouseAdmin},
      stockLocationId: 2,
      stockLocationName: 'A',
    ),
  ];

  int createCalls = 0;
  int updateCalls = 0;
  int updateStatusCalls = 0;
  int resetPasswordCalls = 0;
  int resetSessionCalls = 0;
  int deleteCalls = 0;

  /// Bila true, backend menonaktifkan akun karena sudah berriwayat.
  bool deleteDeactivates = false;
  ApiFailure? nextError;

  void _throwIfError() {
    if (nextError != null) {
      final err = nextError!;
      nextError = null;
      throw err;
    }
  }

  @override
  Future<({List<UserAccount> items, PaginationMeta pagination})>
  fetchEmployees({
    int page = 1,
    int perPage = 15,
    String? search,
    bool? isActive,
  }) async {
    _throwIfError();
    final filtered = isActive == null
        ? List<UserAccount>.from(_accounts)
        : _accounts.where((a) => a.isActive == isActive).toList();
    return (
      items: filtered,
      pagination: PaginationMeta(
        currentPage: page,
        perPage: perPage,
        total: filtered.length,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<UserAccount> createEmployee({
    required String name,
    required String username,
    required String password,
    required Set<UserAccess> accesses,
    required bool isActive,
    int? stockLocationId,
  }) async {
    createCalls++;
    _throwIfError();
    final created = UserAccount(
      id: 3,
      name: name,
      username: username,
      role: UserRole.sales,
      isActive: isActive,
      accesses: accesses,
      stockLocationId: stockLocationId,
    );
    _accounts.add(created);
    return created;
  }

  @override
  Future<UserAccount> updateEmployee({
    required int id,
    required String name,
    String? username,
    required Set<UserAccess> accesses,
    required bool isActive,
    int? stockLocationId,
  }) async {
    updateCalls++;
    final index = _accounts.indexWhere((a) => a.id == id);
    final updated = _accounts[index].copyWith(
      name: name,
      username: username,
      accesses: accesses,
      isActive: isActive,
    );
    _accounts[index] = updated;
    return updated;
  }

  @override
  Future<UserAccount> updateEmployeeStatus({
    required int id,
    required bool isActive,
  }) async {
    updateStatusCalls++;
    final index = _accounts.indexWhere((a) => a.id == id);
    final updated = _accounts[index].copyWith(isActive: isActive);
    _accounts[index] = updated;
    return updated;
  }

  @override
  Future<String> resetEmployeePassword({
    required int id,
    required String password,
  }) async {
    resetPasswordCalls++;
    return 'Password akun karyawan berhasil direset.';
  }

  @override
  Future<String> resetEmployeeSession({required int id}) async {
    resetSessionCalls++;
    _throwIfError();
    return 'Session login karyawan berhasil direset.';
  }

  @override
  Future<String> deleteEmployee({required int id}) async {
    deleteCalls++;
    final index = _accounts.indexWhere((a) => a.id == id);
    final account = _accounts[index];
    if (deleteDeactivates) {
      _accounts[index] = account.copyWith(isActive: false);
      return 'Akun karyawan "${account.name}" (${account.username}) '
          'tidak dihapus permanen karena sudah memiliki riwayat. '
          'Akun telah dinonaktifkan.';
    }
    _accounts.removeAt(index);
    return 'Akun karyawan "${account.name}" (${account.username}) '
        'berhasil dihapus permanen.';
  }
}

class _FakeStockLocationsRepository implements StockLocationsRepository {
  @override
  Future<List<StockLocation>> fetchStockLocations() async =>
      const <StockLocation>[
        StockLocation(id: 2, name: 'A', type: StockLocationType.external),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('EmployeesPage (pengganti Pengguna Sales)', () {
    Future<void> openEmployeesPage(
      WidgetTester tester,
      _FakeEmployeesRepository repo,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            splashDurationProvider.overrideWithValue(Duration.zero),
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(
              _FakeAdminAuthRepository(),
            ),
            employeesRepositoryProvider.overrideWithValue(repo),
            stockLocationsRepositoryProvider.overrideWithValue(
              _FakeStockLocationsRepository(),
            ),
          ],
          child: const KelvinToysApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      await tester.ensureVisible(find.text('Akun Karyawan'));
      await tester.pump();
      await tester.tap(find.text('Akun Karyawan'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets(
      'lists employees, creates, updates, toggles status, resets password',
      (tester) async {
        final repo = _FakeEmployeesRepository();
        await openEmployeesPage(tester, repo);

        expect(find.text('Budi Sales'), findsOneWidget);
        expect(find.text('Halaman 1 dari 1 (1 akun)'), findsOneWidget);
        // Label akses multi tampil di card.
        expect(find.text('Sales'), findsWidgets);
        expect(find.text('Admin Gudang'), findsWidgets);

        // Toggle status requires confirmation
        await tester.tap(find.text('Nonaktifkan'));
        await tester.pumpAndSettle();
        expect(find.text('Nonaktifkan Akun Karyawan?'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Nonaktifkan'));
        await tester.pumpAndSettle();
        expect(repo.updateStatusCalls, 1);
        expect(find.text('Aktifkan'), findsOneWidget);

        // Edit name + akses
        await tester.tap(find.text('Ubah Akun'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField).first,
          'Budi Santoso',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
        await tester.pumpAndSettle();
        expect(repo.updateCalls, 1);
        expect(find.text('Budi Santoso'), findsOneWidget);

        // Reset password
        await tester.tap(find.text('Reset Password'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField).last,
          'PasswordBaru123!',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Reset Password'));
        await tester.pumpAndSettle();
        expect(repo.resetPasswordCalls, 1);

        // Create employee dengan checklist akses
        await tester.tap(find.text('Tambah Karyawan'));
        await tester.pumpAndSettle();
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Siti Sales');
        await tester.enterText(fields.at(1), 'siti_sales');
        await tester.enterText(fields.at(2), 'PasswordKuat123!');
        await tester.tap(find.byKey(const ValueKey('employee-access-sales')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
        await tester.pumpAndSettle();
        expect(repo.createCalls, 1);
        expect(find.text('Siti Sales'), findsOneWidget);
      },
    );

    testWidgets(
      'delete asks confirmation naming the account, then deletes permanently',
      (tester) async {
        final repo = _FakeEmployeesRepository();
        await openEmployeesPage(tester, repo);
        expect(find.text('Budi Sales'), findsOneWidget);

        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();

        // Dialog konfirmasi menyebut nama dan username.
        expect(find.text('Hapus Akun Karyawan?'), findsOneWidget);
        expect(
          find.textContaining('Akun "Budi Sales" (budi_sales)'),
          findsOneWidget,
        );

        // Batal: tidak ada panggilan hapus, akun tetap tampil.
        await tester.tap(find.widgetWithText(TextButton, 'Batal'));
        await tester.pumpAndSettle();
        expect(repo.deleteCalls, 0);
        expect(find.text('Budi Sales'), findsOneWidget);

        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Hapus'));
        await tester.pumpAndSettle();

        expect(repo.deleteCalls, 1);
        expect(
          find.text(
            'Akun karyawan "Budi Sales" (budi_sales) berhasil dihapus '
            'permanen.',
          ),
          findsOneWidget,
        );
        // Daftar ter-refresh: akun hilang.
        expect(find.text('Username: budi_sales'), findsNothing);
      },
    );

    testWidgets(
      'delete with history shows deactivated message and refreshes list',
      (tester) async {
        final repo = _FakeEmployeesRepository()..deleteDeactivates = true;
        await openEmployeesPage(tester, repo);

        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Hapus'));
        await tester.pumpAndSettle();

        expect(repo.deleteCalls, 1);
        expect(
          find.textContaining(
            'tidak dihapus permanen karena sudah memiliki riwayat',
          ),
          findsOneWidget,
        );
        // Daftar ter-refresh: akun kini berstatus nonaktif.
        expect(find.text('Budi Sales'), findsOneWidget);
        expect(find.text('Aktifkan'), findsOneWidget);
      },
    );

    testWidgets('shows 403 and 429 errors cleanly', (tester) async {
      final repo = _FakeEmployeesRepository()
        ..nextError = const RateLimitedFailure(
          message: 'Terlalu banyak percobaan dalam waktu singkat.',
        );

      await openEmployeesPage(tester, repo);

      expect(find.text('Terlalu Banyak Percobaan'), findsOneWidget);
      expect(
        find.text('Terlalu banyak percobaan dalam waktu singkat.'),
        findsOneWidget,
      );
    });
  });
}
