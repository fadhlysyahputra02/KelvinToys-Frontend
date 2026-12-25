import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/drafts/local_draft_manager.dart';
import 'package:kelvin_toys/core/theme/app_theme.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/home/data/admin_dashboard_repository.dart';
import 'package:kelvin_toys/features/home/domain/admin_dashboard.dart';
import 'package:kelvin_toys/features/home/presentation/admin_home_page.dart';

class _FakeAuthController extends AuthController {
  _FakeAuthController(this.user);

  final UserAccount user;

  @override
  AuthState build() => AuthAuthenticated(user);
}

class _EmptyDashboardRepository implements AdminDashboardRepository {
  @override
  Future<AdminDashboardData> fetchDashboard() async =>
      AdminDashboardData.fromJson(const <String, dynamic>{});
}

class _EmptyDraftManager extends LocalDraftManager {
  @override
  LocalDraftIndexState build() =>
      const LocalDraftIndexState(envNamespace: 'test');
}

Future<void> _pumpHome(
  WidgetTester tester, {
  required Size size,
  required UserAccount user,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(() => _FakeAuthController(user)),
        localDraftManagerProvider.overrideWith(_EmptyDraftManager.new),
        adminDashboardRepositoryProvider.overrideWithValue(
          _EmptyDashboardRepository(),
        ),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: const AdminHomePage()),
    ),
  );
  await tester.pump();
}

void main() {
  const user = UserAccount(
    id: 1,
    name: 'kelvintoys testing',
    username: 'kelvintoystesting',
    role: UserRole.administrator,
    isActive: true,
    storeId: 1,
    storeName: 'Kelvin Toys Dev',
  );

  testWidgets('hero menampilkan sapaan, nama toko, identitas, dan badge', (
    tester,
  ) async {
    await _pumpHome(tester, size: const Size(1280, 900), user: user);

    expect(find.text('Selamat datang kembali'), findsOneWidget);
    expect(find.text('Kelvin Toys Dev'), findsOneWidget);
    expect(
      find.text('kelvintoys testing • Username: kelvintoystesting'),
      findsOneWidget,
    );
    expect(find.text('Administrator'), findsOneWidget);
    expect(find.text('Penjualan 7 Hari Terakhir'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hero tidak overflow di lebar sempit dengan nama panjang', (
    tester,
  ) async {
    const longUser = UserAccount(
      id: 2,
      name: 'Administrator Toko Mainan Dengan Nama Sangat Panjang Sekali',
      username: 'administrator.toko.mainan.dengan.username.sangat.panjang',
      role: UserRole.administrator,
      isActive: true,
      storeId: 2,
      storeName: 'Kelvin Toys Cabang Dengan Nama Toko Yang Sangat Panjang',
    );

    await _pumpHome(tester, size: const Size(360, 740), user: longUser);

    expect(find.text('Selamat datang kembali'), findsOneWidget);
    expect(find.text('Administrator'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hero memakai nama Kelvin Toys bila nama toko kosong', (
    tester,
  ) async {
    const noStoreUser = UserAccount(
      id: 3,
      name: 'Admin Toko',
      username: 'admin',
      role: UserRole.administrator,
      isActive: true,
    );

    await _pumpHome(tester, size: const Size(800, 700), user: noStoreUser);

    expect(find.text('Kelvin Toys'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
