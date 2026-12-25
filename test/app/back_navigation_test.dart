import 'package:flutter_test/flutter_test.dart';

import 'package:kelvin_toys/app/back_navigation.dart';
import 'package:kelvin_toys/app/routes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('AppBackHistory.isFrontPage', () {
    test('semua halaman utama shell adalah halaman paling depan', () {
      const frontPages = <String>[
        AppRoutes.adminHome,
        AppRoutes.adminProducts,
        AppRoutes.adminCustomers,
        AppRoutes.adminOrders,
        AppRoutes.adminTransactions,
        AppRoutes.adminReturns,
        AppRoutes.adminReports,
        AppRoutes.adminSalesUsers,
        AppRoutes.adminWarehouseUsers,
        AppRoutes.adminWarehouseChecklists,
        AppRoutes.adminNotifications,
        AppRoutes.adminPrinter,
        AppRoutes.adminSettings,
        AppRoutes.salesHome,
        AppRoutes.salesProducts,
        AppRoutes.salesCustomers,
        AppRoutes.salesOrders,
        AppRoutes.salesTransactions,
        AppRoutes.salesReturns,
        AppRoutes.salesNotifications,
        AppRoutes.warehouseHome,
        AppRoutes.warehouseChecklists,
        AppRoutes.warehouseProducts,
        AppRoutes.warehouseNotifications,
        AppRoutes.login,
      ];
      for (final path in frontPages) {
        expect(AppBackHistory.isFrontPage(path), isTrue, reason: path);
      }
    });

    test('halaman dalam/detail/form bukan halaman paling depan', () {
      const innerPages = <String>[
        AppRoutes.adminProductCreate,
        AppRoutes.adminProductImport,
        '/admin/barang/42',
        '/admin/barang/42/ubah',
        AppRoutes.adminCustomerCreate,
        '/admin/pelanggan/1',
        AppRoutes.adminOrderCreate,
        '/admin/pesanan/7',
        '/admin/riwayat-penjualan/3',
        '/admin/retur/2',
        '/admin/checklist-gudang/9',
        AppRoutes.salesOrderCreate,
        '/sales/barang/5',
        '/gudang/checklist/4',
        AppRoutes.connection,
        AppRoutes.startup,
      ];
      for (final path in innerPages) {
        expect(AppBackHistory.isFrontPage(path), isFalse, reason: path);
      }
    });

    test('semua halaman utama gudang sama persis admin (double-back)', () {
      const warehouseFrontPages = <String>[
        AppRoutes.warehouseHome,
        AppRoutes.warehouseChecklists,
        AppRoutes.warehouseProducts,
        AppRoutes.warehouseNotifications,
      ];
      for (final path in warehouseFrontPages) {
        expect(AppBackHistory.isFrontPage(path), isTrue, reason: path);
      }
      // Detail checklist gudang adalah halaman dalam: back normal.
      expect(AppBackHistory.isFrontPage('/gudang/checklist/4'), isFalse);
    });
  });

  group('DoubleBackExitTracker', () {
    test('back kedua di luar jendela 2 detik tidak keluar', () async {
      final tracker = DoubleBackExitTracker();
      var exitCalls = 0;
      var now = DateTime.utc(2026, 12, 25, 20, 0, 0);

      final first = await tracker.handleRootBack(
        now: () => now,
        onExit: () async => exitCalls++,
      );
      expect(first, isFalse);
      expect(exitCalls, 0);

      now = now.add(const Duration(seconds: 3));
      final second = await tracker.handleRootBack(
        now: () => now,
        onExit: () async => exitCalls++,
      );
      expect(second, isFalse);
      expect(exitCalls, 0);

      now = now.add(const Duration(seconds: 1));
      final third = await tracker.handleRootBack(
        now: () => now,
        onExit: () async => exitCalls++,
      );
      expect(third, isTrue);
      expect(exitCalls, 1);
    });
  });
}
