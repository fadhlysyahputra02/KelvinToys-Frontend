import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/app/router.dart';
import 'package:kelvin_toys/app/routes.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_client.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/auth/presentation/splash_gate.dart';
import 'package:kelvin_toys/features/employees/data/employees_repository.dart';
import 'package:kelvin_toys/features/employees/presentation/employees_page.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_locations_repository.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';
import 'package:kelvin_toys/features/warehouse/data/warehouse_repository.dart';
import 'package:kelvin_toys/features/warehouse/domain/warehouse_models.dart';

UserAccount _userFromJson(Map<String, dynamic> extra) {
  return UserAccount.fromJson(<String, dynamic>{
    'id': 7,
    'name': 'Karyawan Multi',
    'username': 'multi',
    'role': 'sales',
    'is_active': true,
    ...extra,
  });
}

const _adminUser = UserAccount(
  id: 1,
  name: 'Admin Utama',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
);

const _salesWarehouseAdminUser = UserAccount(
  id: 7,
  name: 'Karyawan Multi',
  username: 'multi',
  role: UserRole.sales,
  isActive: true,
  accesses: <UserAccess>{UserAccess.sales, UserAccess.warehouseAdmin},
  stockLocationId: 2,
  stockLocationName: 'A',
);

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository(this.user);

  final UserAccount? user;

  @override
  Future<UserAccount?> restoreSession() async => user;

  @override
  Future<UserAccount> fetchMe() async => user!;

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) async => user!;

  @override
  Future<void> logout() async {}
}

class _FakeAuthController extends AuthController {
  _FakeAuthController(this.user);

  final UserAccount user;

  @override
  AuthState build() => AuthAuthenticated(user);
}

class _FakeEmployeesRepository implements EmployeesRepository {
  List<UserAccount> items = const <UserAccount>[];
  Map<String, dynamic>? lastCreate;
  Map<String, dynamic>? lastUpdate;
  final List<int> resetSessionIds = <int>[];
  ApiFailure? resetSessionFailure;

  @override
  Future<({List<UserAccount> items, PaginationMeta pagination})>
  fetchEmployees({
    int page = 1,
    int perPage = 15,
    String? search,
    bool? isActive,
  }) async => (
    items: items,
    pagination: PaginationMeta(
      currentPage: page,
      perPage: perPage,
      total: items.length,
      lastPage: 1,
    ),
  );

  @override
  Future<UserAccount> createEmployee({
    required String name,
    required String username,
    required String password,
    required Set<UserAccess> accesses,
    required bool isActive,
    int? stockLocationId,
  }) async {
    // Username milik akun yang sudah ada ditolak seperti backend.
    if (items.any((item) => item.username == username)) {
      throw const UsernameTakenFailure();
    }
    lastCreate = <String, dynamic>{
      'name': name,
      'username': username,
      'accesses': accesses,
      'isActive': isActive,
      'stockLocationId': stockLocationId,
    };
    final created = UserAccount(
      id: 99,
      name: name,
      username: username,
      role: UserRole.sales,
      isActive: isActive,
      accesses: accesses,
      stockLocationId: stockLocationId,
      stockLocationName: stockLocationId == null ? null : 'A',
    );
    items = <UserAccount>[created, ...items];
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
    // Username milik akun lain (mis. admin utama) ditolak backend.
    if (username != null &&
        (username == _adminUser.username ||
            items.any((item) => item.id != id && item.username == username))) {
      throw const UsernameTakenFailure();
    }
    lastUpdate = <String, dynamic>{
      'id': id,
      'name': name,
      'username': username,
      'accesses': accesses,
      'isActive': isActive,
      'stockLocationId': stockLocationId,
    };
    final updated = items
        .firstWhere((item) => item.id == id)
        .copyWith(
          name: name,
          username: username,
          accesses: accesses,
          isActive: isActive,
        );
    items = items.map((item) => item.id == id ? updated : item).toList();
    return updated;
  }

  @override
  Future<String> resetEmployeeSession({required int id}) async {
    resetSessionIds.add(id);
    final failure = resetSessionFailure;
    if (failure != null) throw failure;
    return 'Session login karyawan berhasil direset.';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStockLocationsRepository implements StockLocationsRepository {
  @override
  Future<List<StockLocation>> fetchStockLocations() async =>
      const <StockLocation>[
        StockLocation(id: 1, name: 'Store', type: StockLocationType.store),
        StockLocation(id: 2, name: 'A', type: StockLocationType.external),
        StockLocation(id: 3, name: 'B', type: StockLocationType.external),
      ];

  @override
  Future<
    ({
      List<WarehouseProduct> items,
      PaginationMeta pagination,
      StockLocation? stockLocation,
    })
  >
  fetchExternalWarehouseProducts({
    String? search,
    bool? hasStock,
    int page = 1,
    int perPage = 25,
  }) async => (
    items: const <WarehouseProduct>[],
    pagination: const PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 0,
      lastPage: 1,
    ),
    stockLocation: const StockLocation(
      id: 2,
      name: 'A',
      type: StockLocationType.external,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWarehouseRepository implements WarehouseRepository {
  @override
  Future<WarehousePageResult<WarehouseChecklistSummary>> fetchChecklists({
    String status = 'pending',
    String? search,
    int page = 1,
    int perPage = 25,
  }) async => const WarehousePageResult(
    items: <WarehouseChecklistSummary>[],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CapturingApiClient extends ApiClient {
  _CapturingApiClient()
    : super(config: AppConfig.fromRaw('http://localhost:8000/api/v1'));

  final List<String> calls = <String>[];
  final List<Map<String, dynamic>?> bodies = <Map<String, dynamic>?>[];

  Map<String, dynamic> _envelope(String method, String path, Object? data) {
    calls.add('$method $path');
    bodies.add(data is Map<String, dynamic> ? data : null);
    if (method == 'GET') {
      return <String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 7,
              'name': 'Karyawan Multi',
              'username': 'multi',
              'role': 'sales',
              'accesses': <String>['sales', 'admin_gudang'],
              'stock_location_id': 2,
              'is_active': true,
            },
          ],
          'pagination': <String, dynamic>{
            'current_page': 1,
            'per_page': 15,
            'total': 1,
            'last_page': 1,
          },
        },
      };
    }
    if (path.endsWith('/reset-session')) {
      // Pesan hasil di tingkat atas envelope, seperti kontrak backend.
      return <String, dynamic>{
        'success': true,
        'message': 'Session login karyawan berhasil direset.',
        'data': <String, dynamic>{},
      };
    }
    if (path.endsWith('/reset-password') || method == 'DELETE') {
      return <String, dynamic>{
        'success': true,
        'data': <String, dynamic>{'message': 'Berhasil.'},
      };
    }
    return <String, dynamic>{
      'success': true,
      'data': <String, dynamic>{
        'user': <String, dynamic>{
          'id': 7,
          'name': 'Karyawan Multi',
          'username': 'multi',
          'role': 'sales',
          'accesses': <String>['sales', 'admin_gudang'],
          'stock_location_id': 2,
          'is_active': true,
        },
      },
    };
  }

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    bool notifyAuthFailure = true,
  }) async => _envelope('GET', path, queryParameters);

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    bool notifyAuthFailure = true,
  }) async => _envelope('POST', path, data);

  @override
  Future<dynamic> patch(
    String path, {
    Object? data,
    bool notifyAuthFailure = true,
  }) async => _envelope('PATCH', path, data);

  @override
  Future<dynamic> delete(
    String path, {
    Object? data,
    bool notifyAuthFailure = true,
  }) async => _envelope('DELETE', path, data);
}

Widget _buildApp(UserAccount user) {
  return ProviderScope(
    overrides: [
      splashDurationProvider.overrideWithValue(Duration.zero),
      appConfigProvider.overrideWithValue(
        AppConfig.fromRaw('http://localhost:8000/api/v1'),
      ),
      authRepositoryProvider.overrideWithValue(_FakeAuthRepository(user)),
      warehouseRepositoryProvider.overrideWithValue(_FakeWarehouseRepository()),
      employeesRepositoryProvider.overrideWithValue(_FakeEmployeesRepository()),
      stockLocationsRepositoryProvider.overrideWithValue(
        _FakeStockLocationsRepository(),
      ),
    ],
    child: const KelvinToysApp(),
  );
}

void main() {
  group('accesses pada UserAccount', () {
    test('multi-akses terbaca dari payload backend', () {
      final user = _userFromJson(<String, dynamic>{
        'accesses': <String>['sales', 'admin_gudang'],
        'stock_location_id': 2,
      });
      expect(user.accesses, <UserAccess>{
        UserAccess.sales,
        UserAccess.warehouseAdmin,
      });
      expect(user.isMultiAccess, isTrue);
      expect(user.accessDisplayLabel, 'Sales + Admin Gudang');
      expect(user.stockLocationId, 2);
    });

    test('legacy tanpa accesses: akses diturunkan dari role', () {
      expect(_userFromJson(const {}).accesses, <UserAccess>{UserAccess.sales});

      final warehouse = UserAccount.fromJson(<String, dynamic>{
        'id': 3,
        'name': 'Gudang',
        'username': 'gudang',
        'role': 'warehouse',
        'is_active': true,
      });
      // Role gudang store lama dipetakan ke Admin Gudang belum terikat.
      expect(warehouse.role, UserRole.warehouseAdmin);
      expect(warehouse.accesses, <UserAccess>{UserAccess.warehouseAdmin});
      expect(warehouse.isUnboundWarehouseAdmin, isTrue);
      expect(AppRoutes.homeForUser(warehouse), '/gudang/home');

      final warehouseAdmin = UserAccount.fromJson(<String, dynamic>{
        'id': 4,
        'name': 'Admin Luar',
        'username': 'luar',
        'role': 'admin_gudang',
        'is_active': true,
        'stock_location_id': 2,
      });
      expect(warehouseAdmin.accesses, <UserAccess>{UserAccess.warehouseAdmin});
      expect(AppRoutes.homeForUser(warehouseAdmin), '/gudang/home');

      expect(_adminUser.accesses, isEmpty);
      expect(AppRoutes.homeForUser(_adminUser), '/admin/home');
    });

    test('accesses kosong/tidak dikenal jatuh ke role lama', () {
      expect(
        _userFromJson(<String, dynamic>{'accesses': <String>[]}).accesses,
        <UserAccess>{UserAccess.sales},
      );
      expect(
        _userFromJson(<String, dynamic>{
          'accesses': <String>['tidak_dikenal', 'warehouse'],
        }).accesses,
        <UserAccess>{UserAccess.warehouseAdmin},
      );
    });
  });

  group('routing multi-akses', () {
    test('beranda dan area mengikuti gabungan akses', () {
      expect(AppRoutes.homeForUser(_salesWarehouseAdminUser), '/beranda');
      expect(AppRoutes.homeForUser(_salesWarehouseAdminUser), '/beranda');

      // Sales + Admin Gudang boleh ke dua area, tidak ke admin.
      expect(
        AppRoutes.sanitizeInternalRedirectForUser(
          '/sales/pesanan',
          user: _salesWarehouseAdminUser,
        ),
        '/sales/pesanan',
      );
      expect(
        AppRoutes.sanitizeInternalRedirectForUser(
          '/gudang/checklist',
          user: _salesWarehouseAdminUser,
        ),
        '/gudang/checklist',
      );
      expect(
        AppRoutes.sanitizeInternalRedirectForUser(
          '/admin/barang',
          user: _salesWarehouseAdminUser,
        ),
        isNull,
      );

      // Sales + Admin Gudang boleh ke area gudang luar.
      expect(
        AppRoutes.sanitizeInternalRedirectForUser(
          '/gudang/barang?area=luar',
          user: _salesWarehouseAdminUser,
        ),
        '/gudang/barang?area=luar',
      );

      // Akun satu akses ditolak area lain.
      final salesOnly = _userFromJson(const {});
      expect(
        AppRoutes.sanitizeInternalRedirectForUser(
          '/gudang/checklist',
          user: salesOnly,
        ),
        isNull,
      );
      expect(AppRoutes.canAccessPath(salesOnly, '/gudang/home'), isFalse);
      expect(AppRoutes.canAccessPath(salesOnly, '/sales/home'), isTrue);
    });

    test('path lama akun terpisah dialihkan ke Akun Karyawan', () {
      expect(
        AppRoutes.mapLegacyPathForUser(
          '/admin/pengguna-sales',
          user: _adminUser,
        ),
        '/admin/akun-karyawan',
      );
      expect(
        AppRoutes.mapLegacyPathForUser(
          '/admin/pengguna-gudang',
          user: _adminUser,
        ),
        '/admin/akun-karyawan',
      );
      expect(
        AppRoutes.sanitizeInternalRedirectForUser(
          '/admin/akun-karyawan',
          user: _adminUser,
        ),
        '/admin/akun-karyawan',
      );
    });
  });

  group('repository Akun Karyawan', () {
    test('endpoint dan body sesuai kontrak backend', () async {
      final client = _CapturingApiClient();
      final repo = ApiEmployeesRepository(apiClient: client);

      final page = await repo.fetchEmployees(search: 'multi');
      expect(page.items.single.accesses, <UserAccess>{
        UserAccess.sales,
        UserAccess.warehouseAdmin,
      });

      final created = await repo.createEmployee(
        name: 'Karyawan Multi',
        username: 'multi',
        password: 'rahasia123',
        accesses: const <UserAccess>{
          UserAccess.sales,
          UserAccess.warehouseAdmin,
        },
        isActive: true,
        stockLocationId: 2,
      );
      expect(created.hasWarehouseAdminAccess, isTrue);
      expect(client.bodies.last?['accesses'], <String>[
        'sales',
        'admin_gudang',
      ]);
      expect(client.bodies.last?['stock_location_id'], 2);

      await repo.updateEmployee(
        id: 7,
        name: 'Karyawan Multi',
        username: 'multi_baru',
        accesses: const <UserAccess>{UserAccess.sales},
        isActive: true,
      );
      expect(client.bodies.last?['username'], 'multi_baru');
      // Akses Admin Gudang dicabut: ikatan gudang luar dilepas (null).
      expect(client.bodies.last?['accesses'], <String>['sales']);
      expect(client.bodies.last?.containsKey('stock_location_id'), isTrue);
      expect(client.bodies.last?['stock_location_id'], isNull);

      await repo.updateEmployeeStatus(id: 7, isActive: false);
      expect(client.bodies.last?['is_active'], isFalse);

      await repo.resetEmployeePassword(id: 7, password: 'baru12345');
      final resetSessionMessage = await repo.resetEmployeeSession(id: 7);
      expect(resetSessionMessage, 'Session login karyawan berhasil direset.');
      await repo.deleteEmployee(id: 7);

      expect(client.calls, <String>[
        'GET /admin/employees',
        'POST /admin/employees',
        'PATCH /admin/employees/7',
        'PATCH /admin/employees/7',
        'POST /admin/employees/7/reset-password',
        'POST /admin/employees/7/reset-session',
        'DELETE /admin/employees/7',
      ]);
    });
  });

  group('halaman Akun Karyawan', () {
    Future<_FakeEmployeesRepository> pumpPage(
      WidgetTester tester, {
      List<UserAccount> items = const <UserAccount>[_salesWarehouseAdminUser],
    }) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _FakeEmployeesRepository()..items = items;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            splashDurationProvider.overrideWithValue(Duration.zero),
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_adminUser),
            ),
            employeesRepositoryProvider.overrideWithValue(repo),
            stockLocationsRepositoryProvider.overrideWithValue(
              _FakeStockLocationsRepository(),
            ),
          ],
          child: const MaterialApp(home: EmployeesPage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      return repo;
    }

    testWidgets('daftar menampilkan label akses tiap akun', (tester) async {
      await pumpPage(tester);

      expect(find.text('Akun Karyawan'), findsOneWidget);
      expect(find.text('Karyawan Multi'), findsOneWidget);
      expect(find.text('Sales'), findsOneWidget);
      expect(find.text('Admin Gudang'), findsOneWidget);
      // Checklist akses gudang store lama sudah tidak ada.
      expect(find.text('Gudang'), findsNothing);
      expect(find.text('Ubah Akun'), findsOneWidget);
      expect(find.text('Reset Login'), findsOneWidget);
    });

    testWidgets(
      'Reset Login: dialog jelas nama+username, sukses snackbar backend',
      (tester) async {
        final repo = await pumpPage(tester);

        await tester.tap(find.text('Reset Login'));
        await tester.pumpAndSettle();

        expect(find.text('Reset Login?'), findsOneWidget);
        expect(
          find.textContaining('Reset session login untuk "Karyawan Multi"'),
          findsOneWidget,
        );
        expect(find.textContaining('(multi)'), findsOneWidget);
        expect(
          find.textContaining('keluar dari semua perangkat'),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'login ulang memakai username dan password yang sama',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('Data akun dan password tidak berubah'),
          findsOneWidget,
        );
        // Belum ada panggilan sebelum konfirmasi.
        expect(repo.resetSessionIds, isEmpty);

        await tester.tap(find.widgetWithText(FilledButton, 'Reset Login'));
        await tester.pumpAndSettle();

        expect(repo.resetSessionIds, <int>[7]);
        expect(
          find.text('Session login karyawan berhasil direset.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('Reset Login batal: tidak memanggil backend', (tester) async {
      final repo = await pumpPage(tester);

      await tester.tap(find.text('Reset Login'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();

      expect(repo.resetSessionIds, isEmpty);
      expect(find.text('Reset Login?'), findsNothing);
    });

    testWidgets('Reset Login gagal: snackbar pesan backend', (tester) async {
      final repo = await pumpPage(tester);
      repo.resetSessionFailure = const ForbiddenFailure(
        message: 'Akun ini tidak dapat direset loginnya.',
      );

      await tester.tap(find.text('Reset Login'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Reset Login'));
      await tester.pumpAndSettle();

      expect(repo.resetSessionIds, <int>[7]);
      expect(
        find.text('Akun ini tidak dapat direset loginnya.'),
        findsOneWidget,
      );
    });

    testWidgets('Reset Login tidak tampil untuk akun admin utama sendiri', (
      tester,
    ) async {
      await pumpPage(
        tester,
        items: const <UserAccount>[_adminUser, _salesWarehouseAdminUser],
      );

      // Hanya karyawan lain yang punya tombol Reset Login.
      expect(find.text('Reset Login'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('user-account-action-reset-login')),
        findsOneWidget,
      );
    });

    testWidgets('form checklist: Admin Gudang wajib pilih gudang luar', (
      tester,
    ) async {
      final repo = await pumpPage(tester);

      await tester.tap(find.text('Tambah Karyawan'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama Lengkap'),
        'Siti Multi',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Username'),
        'siti_multi',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password Awal'),
        'rahasia123',
      );

      // Tanpa akses sama sekali ditolak.
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(find.text('Pilih minimal satu akses.'), findsOneWidget);
      expect(repo.lastCreate, isNull);

      // Centang Admin Gudang: pilihan gudang luar muncul dan wajib.
      await tester.tap(
        find.byKey(const ValueKey('employee-access-admin-gudang')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('employee-stock-location')),
        findsOneWidget,
      );
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(
        find.text('Pilih gudang luar untuk akses Admin Gudang.'),
        findsOneWidget,
      );
      expect(repo.lastCreate, isNull);

      // Tambah akses Sales + pilih gudang luar, lalu simpan.
      await tester.tap(find.byKey(const ValueKey('employee-access-sales')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('employee-stock-location')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gudang Luar A').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();

      expect(repo.lastCreate?['accesses'], <UserAccess>{
        UserAccess.sales,
        UserAccess.warehouseAdmin,
      });
      expect(repo.lastCreate?['stockLocationId'], 2);
    });

    testWidgets('edit akun bisa tambah/kurangi akses', (tester) async {
      final repo = await pumpPage(tester);

      await tester.tap(find.text('Ubah Akun'));
      await tester.pumpAndSettle();

      // Kurangi Sales, pindahkan ikatan Admin Gudang ke gudang luar B.
      await tester.tap(find.byKey(const ValueKey('employee-access-sales')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('employee-stock-location')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gudang Luar B').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();

      expect(repo.lastUpdate?['accesses'], <UserAccess>{
        UserAccess.warehouseAdmin,
      });
      expect(repo.lastUpdate?['stockLocationId'], 3);
      expect(repo.lastUpdate?['username'], 'multi');
    });

    testWidgets('tambah username duplikat: error jelas dekat field, form tetap '
        'terbuka, hilang saat username diedit', (tester) async {
      final repo = await pumpPage(tester);

      await tester.tap(find.text('Tambah Karyawan'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama Lengkap'),
        'Karyawan Duplikat',
      );
      // 'multi' sudah dipakai akun yang ada di daftar.
      await tester.enterText(
        find.byKey(const ValueKey('employee-username')),
        'multi',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password Awal'),
        'rahasia123',
      );
      await tester.tap(find.byKey(const ValueKey('employee-access-sales')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();

      // Keterangan jelas dekat field username, bukan error generik,
      // dan dialog tidak tertutup.
      expect(find.text('Username sudah terpakai.'), findsOneWidget);
      expect(find.text('Tambah Akun Karyawan'), findsOneWidget);
      expect(repo.lastCreate, isNull);
      final usernameField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('employee-username')),
          matching: find.byType(TextField),
        ),
      );
      expect(usernameField.decoration?.errorText, 'Username sudah terpakai.');
      final errorTop = tester.getTopLeft(find.text('Username sudah terpakai.'));
      final usernameTop = tester.getTopLeft(
        find.byKey(const ValueKey('employee-username')),
      );
      final passwordTop = tester.getTopLeft(
        find.widgetWithText(TextFormField, 'Password Awal'),
      );
      expect(errorTop.dy, greaterThan(usernameTop.dy));
      expect(errorTop.dy, lessThan(passwordTop.dy));

      // Mengedit username menghilangkan keterangan error.
      await tester.enterText(
        find.byKey(const ValueKey('employee-username')),
        'multi2',
      );
      await tester.pumpAndSettle();
      expect(find.text('Username sudah terpakai.'), findsNothing);

      // Simpan ulang dengan username baru berhasil dan dialog tutup.
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(find.text('Tambah Akun Karyawan'), findsNothing);
      expect(repo.lastCreate?['username'], 'multi2');
    });

    testWidgets('edit username duplikat: error jelas dekat field, form tetap '
        'terbuka, hilang saat username diedit', (tester) async {
      final repo = await pumpPage(tester);

      await tester.tap(find.text('Ubah Akun'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('employee-username')),
            )
            .controller
            ?.text,
        'multi',
      );

      // 'admin' sudah dipakai akun admin utama.
      await tester.enterText(
        find.byKey(const ValueKey('employee-username')),
        'admin',
      );
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();

      expect(find.text('Username sudah terpakai.'), findsOneWidget);
      expect(find.text('Ubah Akun Karyawan'), findsOneWidget);
      expect(repo.lastUpdate, isNull);
      final usernameField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('employee-username')),
          matching: find.byType(TextField),
        ),
      );
      expect(usernameField.decoration?.errorText, 'Username sudah terpakai.');

      await tester.enterText(
        find.byKey(const ValueKey('employee-username')),
        'multi_baru',
      );
      await tester.pumpAndSettle();
      expect(find.text('Username sudah terpakai.'), findsNothing);

      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(find.text('Ubah Akun Karyawan'), findsNothing);
      expect(repo.lastUpdate?['username'], 'multi_baru');
    });
  });

  group('menu dan routing aplikasi multi-akses', () {
    testWidgets('sales+admin_gudang: menu gabungan dan dua area bisa dibuka', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildApp(_salesWarehouseAdminUser));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // Beranda gabungan + menu sales dan admin gudang sekaligus.
      expect(find.text('Halo, Karyawan Multi'), findsOneWidget);
      expect(find.text('Pesanan'), findsWidgets);
      expect(find.text('Checklist Gudang'), findsWidgets);
      expect(find.text('Barang Gudang Luar'), findsWidgets);

      final router = ProviderScope.containerOf(
        tester.element(find.byType(KelvinToysApp)),
      ).read(appRouterProvider);

      router.go(AppRoutes.salesOrders);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.salesOrders,
      );

      router.go(AppRoutes.warehouseChecklists);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.warehouseChecklists,
      );

      // Area admin ditolak, dialihkan ke beranda gabungan.
      router.go(AppRoutes.adminProducts);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.employeeHome,
      );
    });

    testWidgets('sales+admin_gudang: menu gudang luar, bukan gudang store', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildApp(_salesWarehouseAdminUser));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('Barang Gudang Luar'), findsWidgets);
      expect(find.text('Barang Gudang Store'), findsNothing);
      expect(find.text('Pesanan'), findsWidgets);

      final router = ProviderScope.containerOf(
        tester.element(find.byType(KelvinToysApp)),
      ).read(appRouterProvider);
      router.go(AppRoutes.warehouseProducts);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.warehouseProducts,
      );

      // Path lama area gudang store dialihkan ke barang gudang luar.
      router.go('/gudang/barang?area=store');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final uri = router.routerDelegate.currentConfiguration.uri;
      expect(uri.path, AppRoutes.warehouseProducts);
      expect(uri.queryParameters.containsKey('area'), isFalse);
    });

    testWidgets('akun sales lama satu role tetap ke beranda sales', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildApp(_userFromJson(const {})));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('Kelvin Toys — Sales'), findsOneWidget);
      expect(find.text('Checklist Gudang'), findsNothing);

      final router = ProviderScope.containerOf(
        tester.element(find.byType(KelvinToysApp)),
      ).read(appRouterProvider);
      router.go(AppRoutes.warehouseChecklists);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.salesHome,
      );
    });
  });
}
