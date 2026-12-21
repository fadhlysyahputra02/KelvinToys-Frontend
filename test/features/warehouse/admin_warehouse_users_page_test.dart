import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/theme/app_theme.dart';
import 'package:kelvin_toys/core/widgets/user_account_card.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';
import 'package:kelvin_toys/features/warehouse/data/warehouse_repository.dart';
import 'package:kelvin_toys/features/warehouse/presentation/admin_warehouse_users_page.dart';

void main() {
  group('Pengguna Gudang selaras Pengguna Sales', () {
    Future<_FakeWarehouseUsersRepository> pumpPage(
      WidgetTester tester, {
      required Size size,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = _FakeWarehouseUsersRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            warehouseRepositoryProvider.overrideWithValue(repository),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const AdminWarehouseUsersPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return repository;
    }

    testWidgets('mobile 390px: header, FAB, search/filter, card bersama', (
      tester,
    ) async {
      await pumpPage(tester, size: const Size(390, 1400));

      expect(find.text('Pengguna Gudang'), findsOneWidget);
      expect(find.text('Kelola akun dan status akses gudang.'), findsOneWidget);
      // Tombol back seperti Pengguna Sales.
      expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
      // Di layar compact tombol tambah jadi FAB, bukan di header.
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.text('Tambah Gudang'), findsOneWidget);
      // Search + filter dropdown status yang sama dengan sales.
      expect(find.text('Cari nama atau username...'), findsOneWidget);
      expect(find.text('Status Pengguna'), findsOneWidget);
      // Card memakai widget bersama yang sama dengan Pengguna Sales.
      expect(find.byType(UserAccountCard), findsNWidgets(2));
      expect(find.text('Gudang Satu'), findsOneWidget);
      expect(find.text('Username: gudang1'), findsOneWidget);
      expect(find.text('@gudang1'), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      // Tombol aksi tampil langsung seperti sales, bukan popup menu.
      expect(find.text('Ubah Nama'), findsNWidgets(2));
      expect(find.text('Nonaktifkan'), findsOneWidget);
      expect(find.text('Aktifkan'), findsOneWidget);
      expect(find.text('Reset Password'), findsNWidgets(2));
      expect(find.text('Hapus'), findsNWidgets(2));
      // Pagination bar bersama tampil seperti sales.
      expect(find.byType(UserAccountPaginationBar), findsOneWidget);
      expect(find.text('Halaman 1 dari 1 (2 akun)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('web lebar: tombol tambah di header, tanpa FAB/overflow', (
      tester,
    ) async {
      await pumpPage(tester, size: const Size(1440, 1000));

      expect(find.text('Pengguna Gudang'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.text('Tambah Gudang'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('Tambah Gudang'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
        findsOneWidget,
      );
      expect(find.byType(UserAccountCard), findsNWidgets(2));
      expect(find.text('Ubah Nama'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('search submit dan filter status memuat ulang daftar', (
      tester,
    ) async {
      final repository = await pumpPage(tester, size: const Size(1440, 1000));
      expect(repository.fetchCalls, 1);

      await tester.enterText(find.byType(TextField).first, 'gudang1');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(repository.fetchCalls, 2);
      expect(repository.lastSearch, 'gudang1');

      // Buka dropdown status lalu pilih Nonaktif.
      await tester.tap(find.text('Semua'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nonaktif').last);
      await tester.pumpAndSettle();
      expect(repository.lastIsActive, isFalse);
      expect(tester.takeException(), isNull);
    });
  });
}

class _FakeWarehouseUsersRepository implements WarehouseRepository {
  int fetchCalls = 0;
  String? lastSearch;
  bool? lastIsActive;

  @override
  Future<WarehousePageResult<UserAccount>> fetchWarehouseUsers({
    String? search,
    bool? isActive,
    int page = 1,
    int perPage = 15,
  }) async {
    fetchCalls++;
    lastSearch = search;
    lastIsActive = isActive;
    return const WarehousePageResult(
      items: [
        UserAccount(
          id: 1,
          name: 'Gudang Satu',
          username: 'gudang1',
          role: UserRole.warehouse,
          isActive: true,
        ),
        UserAccount(
          id: 2,
          name: 'Gudang Dua',
          username: 'gudang2',
          role: UserRole.warehouse,
          isActive: false,
        ),
      ],
      pagination: PaginationMeta(
        currentPage: 1,
        perPage: 15,
        total: 2,
        lastPage: 1,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
