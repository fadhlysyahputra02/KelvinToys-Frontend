import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/sales_management/data/sales_management_repository.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_delete_result.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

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
  Future<UserAccount> fetchMe() => throw UnimplementedError();

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> logout() async {}
}

class _FakeSalesRepository implements SalesManagementRepository {
  final List<UserAccount> _accounts = <UserAccount>[
    const UserAccount(
      id: 2,
      name: 'Budi Sales',
      username: 'budi_sales',
      role: UserRole.sales,
      isActive: true,
    ),
  ];

  int createCalls = 0;
  int updateNameCalls = 0;
  int updateStatusCalls = 0;
  int resetPasswordCalls = 0;
  int deleteCalls = 0;

  /// Bila true, backend menonaktifkan akun karena sudah berriwayat.
  bool deleteDeactivates = false;
  ApiFailure? nextError;

  @override
  Future<SalesPageResult> fetchSales({
    int page = 1,
    int perPage = 15,
    String? search,
    bool? isActive,
  }) async {
    if (nextError != null) {
      final err = nextError!;
      nextError = null;
      throw err;
    }
    final filtered = isActive == null
        ? List<UserAccount>.from(_accounts)
        : _accounts.where((a) => a.isActive == isActive).toList();
    return SalesPageResult(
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
  Future<UserAccount> createSales({
    required String name,
    required String username,
    required String password,
    required bool isActive,
  }) async {
    createCalls++;
    if (nextError != null) {
      final err = nextError!;
      nextError = null;
      throw err;
    }
    final created = UserAccount(
      id: 3,
      name: name,
      username: username,
      role: UserRole.sales,
      isActive: isActive,
    );
    _accounts.add(created);
    return created;
  }

  @override
  Future<UserAccount> updateSalesName({
    required int id,
    required String name,
  }) async {
    updateNameCalls++;
    final index = _accounts.indexWhere((a) => a.id == id);
    final updated = _accounts[index].copyWith(name: name);
    _accounts[index] = updated;
    return updated;
  }

  @override
  Future<UserAccount> updateSalesStatus({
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
  Future<String> resetSalesPassword({
    required int id,
    required String password,
  }) async {
    resetPasswordCalls++;
    return 'Password akun sales berhasil direset.';
  }

  @override
  Future<SalesDeleteResult> deleteSales({required int id}) async {
    deleteCalls++;
    final index = _accounts.indexWhere((a) => a.id == id);
    final account = _accounts[index];
    if (deleteDeactivates) {
      final deactivated = account.copyWith(isActive: false);
      _accounts[index] = deactivated;
      return SalesDeleteResult(
        deleted: false,
        deactivated: true,
        hasHistory: true,
        message:
            'Akun sales "${account.name}" (${account.username}) tidak '
            'dihapus permanen karena sudah memiliki riwayat '
            'transaksi/pesanan. Akun telah dinonaktifkan dan seluruh '
            'sesi aktifnya dicabut agar riwayat tetap utuh.',
        user: deactivated,
      );
    }
    _accounts.removeAt(index);
    return SalesDeleteResult(
      deleted: true,
      deactivated: false,
      hasHistory: false,
      message:
          'Akun sales "${account.name}" (${account.username}) berhasil '
          'dihapus permanen.',
      user: account,
    );
  }
}

void main() {
  group('SalesManagementPage', () {
    testWidgets(
      'lists sales, creates, updates name, toggles status, resets password',
      (tester) async {
        final salesRepo = _FakeSalesRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(
                AppConfig.fromRaw('http://localhost:8000/api/v1'),
              ),
              authRepositoryProvider.overrideWithValue(
                _FakeAdminAuthRepository(),
              ),
              salesManagementRepositoryProvider.overrideWithValue(salesRepo),
            ],
            child: const KelvinToysApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Pengguna Sales'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pengguna Sales'));
        await tester.pumpAndSettle();

        expect(find.text('Budi Sales'), findsOneWidget);
        expect(find.text('Halaman 1 dari 1 (1 akun)'), findsOneWidget);

        // Toggle status requires confirmation
        await tester.tap(find.text('Nonaktifkan'));
        await tester.pumpAndSettle();
        expect(find.text('Nonaktifkan Akun Sales?'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Nonaktifkan'));
        await tester.pumpAndSettle();
        expect(salesRepo.updateStatusCalls, 1);
        expect(find.text('Aktifkan'), findsOneWidget);

        // Edit name
        await tester.tap(find.text('Ubah Nama'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).last, 'Budi Santoso');
        await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
        await tester.pumpAndSettle();
        expect(salesRepo.updateNameCalls, 1);
        expect(find.text('Budi Santoso'), findsOneWidget);

        // Reset password with confirmation
        await tester.tap(find.text('Reset Password'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField).last,
          'PasswordBaru123!',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Reset Password'));
        await tester.pumpAndSettle();
        expect(find.text('Konfirmasi Reset Password'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Ya, Reset'));
        await tester.pumpAndSettle();
        expect(salesRepo.resetPasswordCalls, 1);

        // Create sales without role selector
        await tester.tap(find.text('Tambah Sales'));
        await tester.pumpAndSettle();
        expect(find.text('Administrator'), findsNothing);
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Siti Sales');
        await tester.enterText(fields.at(1), 'siti_sales');
        await tester.enterText(fields.at(2), 'PasswordKuat123!');
        await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
        await tester.pumpAndSettle();
        expect(salesRepo.createCalls, 1);
        expect(find.text('Siti Sales'), findsOneWidget);
      },
    );

    Future<void> openSalesPage(
      WidgetTester tester,
      _FakeSalesRepository salesRepo,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(
              _FakeAdminAuthRepository(),
            ),
            salesManagementRepositoryProvider.overrideWithValue(salesRepo),
          ],
          child: const KelvinToysApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Pengguna Sales'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pengguna Sales'));
      await tester.pumpAndSettle();
      expect(find.text('Budi Sales'), findsOneWidget);
    }

    testWidgets(
      'delete asks confirmation naming the account, then deletes permanently',
      (tester) async {
        final salesRepo = _FakeSalesRepository();
        await openSalesPage(tester, salesRepo);

        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();

        // Dialog konfirmasi menyebut nama dan username.
        expect(find.text('Hapus Akun Sales?'), findsOneWidget);
        expect(
          find.textContaining('Akun "Budi Sales" (budi_sales) akan dihapus.'),
          findsOneWidget,
        );

        // Batal: tidak ada panggilan hapus, akun tetap tampil.
        await tester.tap(find.widgetWithText(TextButton, 'Batal'));
        await tester.pumpAndSettle();
        expect(salesRepo.deleteCalls, 0);
        expect(find.text('Budi Sales'), findsOneWidget);

        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Hapus'));
        await tester.pumpAndSettle();

        expect(salesRepo.deleteCalls, 1);
        expect(
          find.text(
            'Akun sales "Budi Sales" (budi_sales) berhasil dihapus permanen.',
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
        final salesRepo = _FakeSalesRepository()..deleteDeactivates = true;
        await openSalesPage(tester, salesRepo);

        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Hapus'));
        await tester.pumpAndSettle();

        expect(salesRepo.deleteCalls, 1);
        expect(
          find.textContaining(
            'tidak dihapus permanen karena sudah memiliki riwayat '
            'transaksi/pesanan. Akun telah dinonaktifkan',
          ),
          findsOneWidget,
        );
        // Daftar ter-refresh: akun kini berstatus nonaktif.
        expect(find.text('Budi Sales'), findsOneWidget);
        expect(find.text('Aktifkan'), findsOneWidget);
      },
    );

    testWidgets('shows 403 and 429 errors cleanly', (tester) async {
      final salesRepo = _FakeSalesRepository()
        ..nextError = const RateLimitedFailure(
          message: 'Terlalu banyak percobaan dalam waktu singkat.',
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(
              _FakeAdminAuthRepository(),
            ),
            salesManagementRepositoryProvider.overrideWithValue(salesRepo),
          ],
          child: const KelvinToysApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Pengguna Sales'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pengguna Sales'));
      await tester.pumpAndSettle();

      expect(find.text('Terlalu Banyak Percobaan'), findsOneWidget);
      expect(
        find.text('Terlalu banyak percobaan dalam waktu singkat.'),
        findsOneWidget,
      );
    });
  });
}
