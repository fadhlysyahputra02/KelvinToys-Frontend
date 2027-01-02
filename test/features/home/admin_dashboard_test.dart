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
  @override
  AuthState build() => const AuthAuthenticated(
    UserAccount(
      id: 1,
      name: 'kelvintoys testing',
      username: 'kelvintoystesting',
      role: UserRole.administrator,
      isActive: true,
      storeId: 1,
      storeName: 'Kelvin Toys Dev',
    ),
  );
}

class _EmptyDraftManager extends LocalDraftManager {
  @override
  LocalDraftIndexState build() =>
      const LocalDraftIndexState(envNamespace: 'test');
}

class _FakeDashboardRepository implements AdminDashboardRepository {
  _FakeDashboardRepository(this.data);

  final AdminDashboardData data;
  int calls = 0;

  @override
  Future<AdminDashboardData> fetchDashboard() async {
    calls++;
    return data;
  }
}

class _FailingDashboardRepository implements AdminDashboardRepository {
  int calls = 0;

  @override
  Future<AdminDashboardData> fetchDashboard() async {
    calls++;
    throw Exception('server mati');
  }
}

AdminDashboardData _sampleData() {
  return AdminDashboardData.fromJson(<String, dynamic>{
    'today': <String, dynamic>{
      'date': '2026-12-25',
      'net_sales': '1250000.00',
      'gross_profit': 400000,
      'transactions': 9,
      'pcs_sold': 42,
    },
    'last_7_days': <String, dynamic>{
      'date_from': '2026-12-19',
      'date_to': '2026-12-25',
      'net_sales': 7300000.5,
      'gross_profit': '2100000',
      'transactions': 55,
      'pcs_sold': 300,
      'daily': <Map<String, dynamic>>[
        for (var i = 0; i < 7; i++)
          <String, dynamic>{
            'date': '2026-12-${19 + i}',
            'net_sales': '${(i + 1) * 200000}',
            'gross_profit': '50000',
            'transactions': i + 2,
            'recent_sales': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 100 + i,
                'invoice_number': 'SL-202612${19 + i}-1',
                'order_number': 'ORD-202612${19 + i}-1',
                'status': 'finalized',
                'finalized_at': '2026-12-${19 + i}T10:30:00+07:00',
                'customer_name': 'Pelanggan ${19 + i} Des',
                'sales_name': 'eddy',
                'net_total': '${(i + 1) * 100000}',
              },
            ],
          },
      ],
    },
    'low_stock': <String, dynamic>{
      'threshold': 12,
      'count': 13,
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 7,
          'item_code': 'DUMMY-007',
          'name': 'Robot Transformasi',
          'sellable_stock': 0,
          'available_stock': 0,
        },
        <String, dynamic>{
          'id': 8,
          'item_code': 'DUMMY-008',
          'name': 'Kereta Api Kayu',
          'sellable_stock': 9,
          'available_stock': 3,
        },
        <String, dynamic>{
          'id': 9,
          'item_code': 'DUMMY-009',
          'name': 'Pistol Air',
          'sellable_stock': 11,
          'available_stock': 11,
        },
      ],
    },
    'pending': <String, dynamic>{
      'orders_confirmed': 4,
      'returns_pending_inspection': 2,
      'warehouse_checklists_unfinished': 6,
    },
    'top_products': <Map<String, dynamic>>[
      <String, dynamic>{
        'product_id': 7,
        'item_code': 'DUMMY-007',
        'name': 'Robot Transformasi',
        'pcs_sold': 30,
        'net_sales': '1500000',
      },
    ],
    'recent_sales': <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 99,
        'invoice_number': 'SL-20261225-1',
        'finalized_at': '2026-12-25T10:30:00+07:00',
        'customer_name': 'Li yin PIK',
        'sales_name': 'eddy',
        'net_total': '350000',
      },
    ],
  });
}

AdminDashboardData _emptyData() {
  return AdminDashboardData.fromJson(<String, dynamic>{
    'today': <String, dynamic>{
      'date': '2026-12-25',
      'net_sales': '0',
      'gross_profit': '0',
      'transactions': 0,
      'pcs_sold': 0,
    },
    'last_7_days': <String, dynamic>{
      'date_from': '2026-12-19',
      'date_to': '2026-12-25',
      'net_sales': '0',
      'gross_profit': '0',
      'transactions': 0,
      'pcs_sold': 0,
      'daily': <Map<String, dynamic>>[
        for (var i = 0; i < 7; i++)
          <String, dynamic>{
            'date': '2026-12-${19 + i}',
            'net_sales': '0',
            'gross_profit': '0',
            'transactions': 0,
          },
      ],
    },
    'low_stock': <String, dynamic>{
      'threshold': 12,
      'count': 0,
      'items': <dynamic>[],
    },
    'pending': <String, dynamic>{
      'orders_confirmed': 0,
      'returns_pending_inspection': 0,
      'warehouse_checklists_unfinished': 0,
    },
    'top_products': <dynamic>[],
    'recent_sales': <dynamic>[],
  });
}

Future<void> _pump(
  WidgetTester tester, {
  required Size size,
  required AdminDashboardRepository repository,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(_FakeAuthController.new),
        localDraftManagerProvider.overrideWith(_EmptyDraftManager.new),
        adminDashboardRepositoryProvider.overrideWithValue(repository),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: const AdminHomePage()),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('dashboard menampilkan angka, grafik, stok, dan pending', (
    tester,
  ) async {
    await _pump(
      tester,
      size: const Size(1440, 1200),
      repository: _FakeDashboardRepository(_sampleData()),
    );

    expect(find.text('Omzet Hari Ini'), findsOneWidget);
    expect(find.text('Rp 1.250.000'), findsOneWidget);
    expect(find.text('Transaksi Hari Ini'), findsOneWidget);
    expect(find.text('Omzet 7 Hari'), findsOneWidget);
    expect(find.text('Laba Kotor 7 Hari'), findsOneWidget);
    expect(find.text('Penjualan 7 Hari Terakhir'), findsOneWidget);
    // Label hari grafik 19-25 Des 2026: Sab..Jum.
    for (final day in <String>[
      'Sab',
      'Min',
      'Sen',
      'Sel',
      'Rab',
      'Kam',
      'Jum',
    ]) {
      expect(find.text(day), findsOneWidget, reason: 'label $day');
    }
    expect(find.text('Rp 1,4 jt'), findsOneWidget);
    expect(find.textContaining('25 Desember 2026'), findsOneWidget);
    expect(find.text('ORD-20261225-1'), findsOneWidget);
    expect(find.textContaining('Pelanggan 25 Des'), findsOneWidget);

    await tester.tap(find.text('Sen'));
    await tester.pump();
    expect(find.textContaining('21 Desember 2026'), findsOneWidget);
    expect(find.text('ORD-20261221-1'), findsOneWidget);
    expect(find.textContaining('Pelanggan 21 Des'), findsOneWidget);
    expect(find.text('Selesai'), findsOneWidget);

    expect(find.text('Stok Menipis (<12 pcs)'), findsOneWidget);
    expect(find.text('13 barang'), findsOneWidget);
    expect(find.text('Habis'), findsOneWidget);
    expect(find.text('3 pcs'), findsOneWidget);
    expect(find.text('11 pcs'), findsOneWidget);

    expect(find.text('Perlu Ditindaklanjuti'), findsOneWidget);
    expect(find.text('Pesanan menunggu finalisasi'), findsOneWidget);
    expect(find.text('Retur menunggu inspeksi'), findsOneWidget);
    expect(find.text('Checklist gudang belum selesai'), findsOneWidget);

    expect(find.text('Produk Terlaris 7 Hari'), findsOneWidget);
    expect(find.text('30 pcs terjual'), findsOneWidget);
    expect(find.text('Penjualan Terakhir'), findsOneWidget);
    expect(find.text('Li yin PIK'), findsOneWidget);

    // Card fitur lama tidak ada lagi.
    expect(find.text('Semua Pesanan'), findsNothing);
    expect(find.text('Pelanggan Langganan'), findsNothing);
    expect(find.text('Pengguna Sales'), findsNothing);
    expect(find.text('Pengaturan Printer'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard tidak overflow di 390px', (tester) async {
    await _pump(
      tester,
      size: const Size(390, 900),
      repository: _FakeDashboardRepository(_sampleData()),
    );
    expect(find.text('Penjualan 7 Hari Terakhir'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keadaan kosong tetap rapi dengan pesan jelas', (tester) async {
    await _pump(
      tester,
      size: const Size(390, 900),
      repository: _FakeDashboardRepository(_emptyData()),
    );
    expect(
      find.text('Belum ada penjualan dalam 7 hari terakhir.'),
      findsOneWidget,
    );
    expect(find.textContaining('Stok aman'), findsOneWidget);
    expect(find.text('Belum ada penjualan.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('error menampilkan tombol Coba Lagi dan retry memanggil ulang', (
    tester,
  ) async {
    final repository = _FailingDashboardRepository();
    await _pump(tester, size: const Size(390, 900), repository: repository);
    expect(find.text('Data dashboard gagal dimuat.'), findsOneWidget);
    expect(find.text('Coba Lagi'), findsOneWidget);
    final before = repository.calls;
    await tester.tap(find.text('Coba Lagi'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(repository.calls, greaterThan(before));
  });

  test('parsing defensif menerima int, double, dan string', () {
    final data = _sampleData();
    expect(data.today.netSales, '1250000.00');
    expect(data.today.grossProfit, '400000.00');
    expect(data.last7Days.netSales, '7300000.50');
    expect(data.last7Days.daily, hasLength(7));
    expect(data.lowStock.items.first.availableStock, 0);
  });
}
