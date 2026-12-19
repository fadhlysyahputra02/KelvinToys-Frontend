import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/app/router.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/customers/data/customers_repository.dart';
import 'package:kelvin_toys/features/customers/domain/customer.dart';
import 'package:kelvin_toys/features/customers/presentation/customers_controller.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository(this.currentUser);

  UserAccount? currentUser;

  @override
  Future<UserAccount?> restoreSession() async => currentUser;

  @override
  Future<UserAccount> fetchMe() async => currentUser!;

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> logout() async {
    currentUser = null;
  }
}

class _FakeCustomersRepository implements CustomersRepository {
  Future<CustomerPageResult> Function({
    int page,
    int perPage,
    String? search,
    bool? isActive,
  })?
  onFetchCustomers;

  Future<Customer> Function(int id)? onFetchDetail;

  Future<Customer> Function({
    required String name,
    required bool isActive,
    required bool acknowledgeSimilarName,
  })?
  onCreateCustomer;

  Future<Customer> Function({
    required int id,
    required String name,
    required int version,
    required bool acknowledgeSimilarName,
  })?
  onUpdateName;

  int statusCalls = 0;

  final List<Customer> stored = <Customer>[
    const Customer(id: 1, name: 'Bintang Mainan', isActive: true, version: 1),
  ];

  @override
  Future<CustomerPageResult> fetchCustomers({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) async {
    if (onFetchCustomers != null) {
      return onFetchCustomers!(
        page: page,
        perPage: perPage,
        search: search,
        isActive: isActive,
      );
    }
    return CustomerPageResult(
      items: List<Customer>.from(stored),
      pagination: PaginationMeta(
        currentPage: page,
        perPage: perPage,
        total: stored.length,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<Customer> fetchCustomerDetail(int id) async {
    if (onFetchDetail != null) return onFetchDetail!(id);
    return stored.firstWhere((c) => c.id == id);
  }

  @override
  Future<Customer> createCustomer({
    required String name,
    required bool isActive,
    bool acknowledgeSimilarName = false,
  }) async {
    if (onCreateCustomer != null) {
      return onCreateCustomer!(
        name: name,
        isActive: isActive,
        acknowledgeSimilarName: acknowledgeSimilarName,
      );
    }
    final created = Customer(id: 2, name: name, isActive: isActive, version: 1);
    stored.add(created);
    return created;
  }

  @override
  Future<Customer> updateCustomerName({
    required int id,
    required String name,
    required int version,
    bool acknowledgeSimilarName = false,
  }) async {
    if (onUpdateName != null) {
      return onUpdateName!(
        id: id,
        name: name,
        version: version,
        acknowledgeSimilarName: acknowledgeSimilarName,
      );
    }
    return Customer(id: id, name: name, isActive: true, version: version + 1);
  }

  @override
  Future<Customer> updateCustomerStatus({
    required int id,
    required bool isActive,
    required int version,
  }) async {
    statusCalls++;
    final existing = stored.firstWhere((c) => c.id == id);
    final updated = Customer(
      id: existing.id,
      name: existing.name,
      isActive: isActive,
      version: version + 1,
    );
    stored[0] = updated;
    return updated;
  }
}

const _adminUser = UserAccount(
  id: 1,
  name: 'Admin Toko',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
);

const _salesUser = UserAccount(
  id: 2,
  name: 'Budi Sales',
  username: 'budi_sales',
  role: UserRole.sales,
  isActive: true,
);

Widget _buildApp({
  required AuthRepository authRepository,
  required CustomersRepository customersRepository,
}) {
  return ProviderScope(
    overrides: [
      appConfigProvider.overrideWithValue(
        AppConfig.fromRaw('http://localhost:8000/api/v1'),
      ),
      authRepositoryProvider.overrideWithValue(authRepository),
      customersRepositoryProvider.overrideWithValue(customersRepository),
    ],
    child: const KelvinToysApp(),
  );
}

void main() {
  group('Tahap 3B Master Customer Langganan', () {
    testWidgets(
      'sales sees active customers read-only, handles 404 detail, and cannot deep-link admin form',
      (tester) async {
        final repo = _FakeCustomersRepository()
          ..onFetchDetail = (id) async {
            throw const NotFoundFailure(message: 'Customer tidak ditemukan.');
          };

        await tester.pumpWidget(
          _buildApp(
            authRepository: _FakeAuthRepository(_salesUser),
            customersRepository: repo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Pelanggan Langganan'));
        await tester.tap(find.text('Pelanggan Langganan'));
        await tester.pumpAndSettle();

        expect(find.text('Bintang Mainan'), findsOneWidget);
        expect(find.text('ID: #1'), findsNothing);
        expect(find.text('Tambah Pelanggan'), findsNothing);
        expect(find.text('Ubah'), findsNothing);
        expect(find.text('Nonaktifkan'), findsNothing);

        // Tapping inactive customer detail returns 404 cleanly
        await tester.tap(find.text('Bintang Mainan'));
        await tester.pumpAndSettle();
        expect(find.text('Data Tidak Ditemukan'), findsOneWidget);
        expect(find.text('Customer tidak ditemukan.'), findsOneWidget);

        // Deep link to admin customer form is blocked for sales
        final element = tester.element(find.byType(KelvinToysApp));
        final container = ProviderScope.containerOf(element);
        container.read(appRouterProvider).go('/admin/customers/new');
        await tester.pumpAndSettle();

        expect(find.text('Kelvin Toys — Sales'), findsOneWidget);
      },
    );

    testWidgets(
      'debounces search, resets page, and ignores out-of-order stale responses',
      (tester) async {
        final firstCompleter = Completer<CustomerPageResult>();
        final secondCompleter = Completer<CustomerPageResult>();
        final requestedPages = <int>[];

        final repo = _FakeCustomersRepository()
          ..onFetchCustomers =
              ({
                int page = 1,
                int perPage = 25,
                String? search,
                bool? isActive,
              }) {
                requestedPages.add(page);
                if (search == 'lama') return firstCompleter.future;
                if (search == 'baru') return secondCompleter.future;
                return Future<CustomerPageResult>.value(
                  const CustomerPageResult(
                    items: <Customer>[],
                    pagination: PaginationMeta(
                      currentPage: 1,
                      perPage: 25,
                      total: 0,
                      lastPage: 1,
                    ),
                  ),
                );
              };

        await tester.pumpWidget(
          _buildApp(
            authRepository: _FakeAuthRepository(_adminUser),
            customersRepository: repo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Pelanggan Langganan'));
        await tester.tap(find.text('Pelanggan Langganan'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'lama');
        await tester.pump(const Duration(milliseconds: 450));

        await tester.enterText(find.byType(TextField), 'baru');
        await tester.pump(const Duration(milliseconds: 450));

        secondCompleter.complete(
          const CustomerPageResult(
            items: <Customer>[
              Customer(
                id: 5,
                name: 'Customer Baru',
                isActive: true,
                version: 1,
              ),
            ],
            pagination: PaginationMeta(
              currentPage: 1,
              perPage: 25,
              total: 1,
              lastPage: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Customer Baru'), findsOneWidget);

        // Slow stale response must be ignored
        firstCompleter.complete(
          const CustomerPageResult(
            items: <Customer>[
              Customer(
                id: 4,
                name: 'Customer Lama',
                isActive: true,
                version: 1,
              ),
            ],
            pagination: PaginationMeta(
              currentPage: 1,
              perPage: 25,
              total: 1,
              lastPage: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Customer Baru'), findsOneWidget);
        expect(find.text('Customer Lama'), findsNothing);
        expect(requestedPages.last, 1);
      },
    );

    testWidgets(
      'validates name, shows similar-name dialog with ID/name/status, acknowledges, and prevents duplicate submit',
      (tester) async {
        final ackFlags = <bool>[];
        final createCompleter = Completer<Customer>();
        var createCalls = 0;

        final repo = _FakeCustomersRepository()
          ..onCreateCustomer =
              ({
                required String name,
                required bool isActive,
                required bool acknowledgeSimilarName,
              }) {
                createCalls++;
                ackFlags.add(acknowledgeSimilarName);
                if (!acknowledgeSimilarName) {
                  return Future<Customer>.error(
                    const SimilarNameConfirmationFailure(
                      message: 'Ditemukan customer dengan nama mirip.',
                      candidates: <SimilarProductCandidate>[
                        SimilarProductCandidate(
                          id: 1,
                          name: 'Bintang Mainan',
                          isActive: true,
                        ),
                      ],
                    ),
                  );
                }
                return createCompleter.future;
              };

        await tester.pumpWidget(
          _buildApp(
            authRepository: _FakeAuthRepository(_adminUser),
            customersRepository: repo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Pelanggan Langganan'));
        await tester.tap(find.text('Pelanggan Langganan'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Tambah Pelanggan'));
        await tester.pumpAndSettle();

        // Empty validation
        await tester.tap(find.text('Simpan Pelanggan'));
        await tester.pumpAndSettle();
        expect(find.text('Nama pelanggan wajib diisi.'), findsOneWidget);

        await tester.enterText(find.byType(TextFormField), 'Bintang Mainan');
        await tester.tap(find.text('Simpan Pelanggan'));
        await tester.pumpAndSettle();

        expect(
          find.text('Nama Pelanggan Sama/Mirip Ditemukan'),
          findsOneWidget,
        );
        expect(find.text('ID: #1 • Aktif'), findsOneWidget);

        await tester.tap(find.text('Tetap Simpan'));
        await tester.pump();
        await tester.tap(find.byType(FilledButton).first, warnIfMissed: false);
        await tester.pump();

        expect(ackFlags, <bool>[false, true]);
        expect(createCalls, 2);

        createCompleter.complete(
          const Customer(
            id: 2,
            name: 'Bintang Mainan',
            isActive: true,
            version: 1,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Pelanggan Langganan'), findsOneWidget);
      },
    );

    testWidgets('handles 409 VERSION_CONFLICT and status toggle confirmation', (
      tester,
    ) async {
      final repo = _FakeCustomersRepository()
        ..onUpdateName =
            ({
              required int id,
              required String name,
              required int version,
              required bool acknowledgeSimilarName,
            }) {
              return Future<Customer>.error(
                const VersionConflictFailure(
                  message: 'Data customer telah diubah oleh admin lain.',
                  currentVersion: 2,
                  currentProductJson: <String, dynamic>{
                    'id': 1,
                    'name': 'Bintang Mainan Jaya',
                    'is_active': true,
                    'version': 2,
                  },
                ),
              );
            };

      await tester.pumpWidget(
        _buildApp(
          authRepository: _FakeAuthRepository(_adminUser),
          customersRepository: repo,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pelanggan Langganan'));
      await tester.pumpAndSettle();

      // Toggle status requires confirmation via overflow action menu
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nonaktifkan'));
      await tester.pumpAndSettle();
      expect(find.text('Nonaktifkan Pelanggan?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Nonaktifkan'));
      await tester.pumpAndSettle();
      expect(repo.statusCalls, 1);

      // Edit triggers 409 VERSION_CONFLICT
      if (find.text('Ubah').evaluate().isEmpty) {
        await tester.tap(find.byType(PopupMenuButton<String>).first);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Ubah'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan Perubahan'));
      await tester.pumpAndSettle();

      expect(find.text('Data Sudah Diubah Pengguna Lain'), findsOneWidget);
      await tester.tap(find.text('Muat Ulang Data Terbaru'));
      await tester.pumpAndSettle();
      expect(find.text('Bintang Mainan Jaya'), findsOneWidget);
    });

    testWidgets('logout clears customer list state', (tester) async {
      final repo = _FakeCustomersRepository();

      await tester.pumpWidget(
        _buildApp(
          authRepository: _FakeAuthRepository(_adminUser),
          customersRepository: repo,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pelanggan Langganan'));
      await tester.pumpAndSettle();
      expect(find.text('Bintang Mainan'), findsOneWidget);

      final element = tester.element(find.byType(KelvinToysApp));
      final container = ProviderScope.containerOf(element);

      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keluar'));
      await tester.pumpAndSettle();

      expect(container.read(customersControllerProvider).items, isEmpty);
    });
  });
}
