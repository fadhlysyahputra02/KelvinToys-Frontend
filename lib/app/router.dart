import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/navigation/navigation_guard.dart';
import '../core/widgets/app_shell.dart';
import '../core/widgets/responsive_layout.dart';
import '../features/auth/domain/user_account.dart';
import '../features/auth/presentation/auth_controller.dart';
import '../features/auth/presentation/login_page.dart';
import '../features/auth/presentation/splash_gate.dart';
import '../features/auth/presentation/startup_page.dart';
import '../features/connection/presentation/connection_page.dart';
import '../features/customers/presentation/customer_detail_page.dart';
import '../features/customers/presentation/customer_form_page.dart';
import '../features/customers/presentation/customers_page.dart';
import '../features/employees/presentation/employees_page.dart';
import '../features/home/presentation/admin_home_page.dart';
import '../features/home/presentation/employee_home_page.dart';
import '../features/home/presentation/sales_home_page.dart';
import '../features/inventory/domain/stock_receipt.dart';
import '../features/inventory/presentation/cost_adjustment_page.dart';
import '../features/inventory/presentation/cost_history_page.dart';
import '../features/inventory/presentation/stock_movements_page.dart';
import '../features/inventory/presentation/stock_receipt_detail_page.dart';
import '../features/inventory/presentation/stock_receipt_form_page.dart';
import '../features/inventory/presentation/stock_receipts_page.dart';
import '../features/notifications/presentation/notifications_page.dart';
import '../features/orders/presentation/order_detail_page.dart';
import '../features/orders/presentation/order_form_page.dart';
import '../features/orders/presentation/orders_page.dart';
import '../features/products/presentation/product_import_page.dart';
import '../features/products/presentation/unified_product_create_page.dart';
import '../features/products/presentation/unified_product_detail_page.dart';
import '../features/products/presentation/unified_products_page.dart';
import '../features/printer/presentation/printer_settings_page.dart';
import '../features/reports/presentation/admin_reports_page.dart';
import '../features/returns/presentation/return_create_page.dart';
import '../features/returns/presentation/return_detail_page.dart';
import '../features/returns/presentation/return_receipt_preview_page.dart';
import '../features/returns/presentation/returns_list_page.dart';
import '../features/sales/presentation/invoice_preview_page.dart';
import '../features/sales/presentation/order_finalize_page.dart';
import '../features/sales/presentation/sale_detail_page.dart';
import '../features/sales/presentation/transactions_page.dart';
import '../features/settings/presentation/admin_settings_page.dart';
import '../features/stock_locations/presentation/admin_stock_locations_page.dart';
import '../features/stock_locations/presentation/qty_approvals_page.dart';
import '../features/stock_locations/presentation/stock_transfer_orders_page.dart';
import '../features/warehouse/presentation/warehouse_checklist_detail_page.dart';
import '../features/warehouse/presentation/warehouse_checklists_page.dart';
import '../features/warehouse/presentation/warehouse_home_page.dart';
import '../features/warehouse/presentation/warehouse_products_page.dart';
import 'routes.dart';

/// Root navigator key, dipakai dialog update in-app yang tampil dari
/// app root di luar halaman mana pun.
final rootNavigatorKey = GlobalKey<NavigatorState>();

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

Object? _authRoutingKey(AuthState? state) {
  return switch (state) {
    null => 'null',
    AuthInitializing() => 'initializing',
    AuthRestoreFailed() => 'restore_failed',
    AuthUnauthenticated() => 'unauthenticated',
    AuthAuthenticated(:final user) => (
      'authenticated',
      user.id,
      user.role,
      user.accessLabels.join(','),
      user.stockLocationId,
    ),
  };
}

int? _parsePositiveId(String? raw) {
  final parsed = int.tryParse(raw ?? '');
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ref.listen<AuthState>(authControllerProvider, (previous, next) {
    if (_authRoutingKey(previous) != _authRoutingKey(next)) {
      refreshNotifier.refresh();
    }
  });
  ref.listen<bool>(splashFinishedProvider, (previous, next) {
    if (previous != next) {
      refreshNotifier.refresh();
    }
  });
  ref.onDispose(refreshNotifier.dispose);

  String? pendingRedirect;

  FutureOr<bool> confirmFormExit(BuildContext context, GoRouterState state) {
    if (ref.read(authControllerProvider) is! AuthAuthenticated) {
      return true;
    }
    return ref.read(navigationGuardRegistryProvider).confirmCanLeave();
  }

  Widget withPositiveId(
    String? rawId,
    UserRole role,
    Widget Function(int id) builder,
  ) {
    final id = _parsePositiveId(rawId);
    if (id == null) {
      return Scaffold(
        body: RouteNotFoundView(
          title: 'Data Tidak Ditemukan',
          message: 'Parameter ID pada URL tidak valid atau tidak ditemukan.',
          homePath: AppRoutes.homeFor(role),
        ),
      );
    }
    return builder(id);
  }

  String appendQuery(String path, Uri uri) {
    return uri.hasQuery ? '$path?${uri.query}' : path;
  }

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: AppRoutes.startup,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final authState = ref.read(authControllerProvider);
      final location = state.matchedLocation.isNotEmpty
          ? state.matchedLocation
          : state.uri.path;
      final isConnectionRoute =
          location == AppRoutes.connection || location == '/connection';
      final isStartupRoute = location == AppRoutes.startup;
      final isLoginRoute = location == AppRoutes.login || location == '/login';

      // Splash animasi logo diputar sekali sampai selesai: tahan di
      // halaman startup walaupun sesi sudah selesai diperiksa, supaya
      // animasi tidak terpotong. Tujuan deep link disimpan sebagai
      // pendingRedirect dan diteruskan setelah animasi selesai.
      // Halaman koneksi tetap boleh dibuka, dan overlay update
      // terpusat tetap tampil di atas splash begitu auth mendarat.
      // Setelah gerbang terbuka sekali, logout tidak memutar splash
      // lagi karena splashFinished tidak pernah kembali false.
      if (!ref.read(splashFinishedProvider) && !isConnectionRoute) {
        if (isLoginRoute && state.uri.queryParameters['next'] != null) {
          pendingRedirect = state.uri.queryParameters['next'];
        } else if (!isStartupRoute && !isLoginRoute && location != '/') {
          pendingRedirect = state.uri.toString();
        }
        return isStartupRoute ? null : AppRoutes.startup;
      }

      if (authState is AuthInitializing || authState is AuthRestoreFailed) {
        if (!isStartupRoute &&
            !isConnectionRoute &&
            !isLoginRoute &&
            location != '/') {
          pendingRedirect = state.uri.toString();
        } else if (isLoginRoute && state.uri.queryParameters['next'] != null) {
          pendingRedirect = state.uri.queryParameters['next'];
        }
        if (isStartupRoute) {
          return null;
        }
        if (isConnectionRoute) {
          return location == '/connection' ? AppRoutes.connection : null;
        }
        return AppRoutes.startup;
      }

      if (authState is AuthUnauthenticated) {
        if (isLoginRoute) {
          final queryNext = state.uri.queryParameters['next'];
          if (queryNext != null && queryNext.isNotEmpty) {
            pendingRedirect = queryNext;
          }
          return location == '/login' ? AppRoutes.login : null;
        }
        if (isConnectionRoute) {
          return location == '/connection' ? AppRoutes.connection : null;
        }
        if (!isStartupRoute && location != '/') {
          pendingRedirect = state.uri.toString();
        }
        return AppRoutes.login;
      }

      if (authState is AuthAuthenticated) {
        final user = authState.user;
        final homePath = AppRoutes.homeForUser(user);

        if (isStartupRoute || isLoginRoute || location == '/') {
          final candidate =
              pendingRedirect ?? state.uri.queryParameters['next'];
          pendingRedirect = null;
          final safeTarget = AppRoutes.sanitizeInternalRedirectForUser(
            candidate,
            user: user,
          );
          return safeTarget ?? homePath;
        }

        // Akun hanya boleh berada di area sesuai aksesnya: admin di
        // /admin, karyawan di gabungan area aksesnya (/sales dan/atau
        // /gudang) plus beranda gabungan. Area tanpa akses dialihkan
        // ke beranda akun.
        final isAreaLocation =
            location.startsWith('/admin') ||
            location.startsWith('/sales') ||
            location.startsWith('/gudang') ||
            location == AppRoutes.employeeHome;
        if (isAreaLocation && !AppRoutes.canAccessPath(user, location)) {
          pendingRedirect = null;
          return homePath;
        }

        // Path barang gudang lama ber-query `area=store`/`area=luar`
        // sudah tidak dipakai (role gudang store dihapus); arahkan ke
        // barang gudang luar Admin Gudang.
        if (location == AppRoutes.warehouseProducts &&
            state.uri.queryParameters.containsKey('area')) {
          pendingRedirect = null;
          return AppRoutes.warehouseProducts;
        }

        final mappedLegacy = AppRoutes.mapLegacyPathForUser(
          location,
          user: user,
        );
        if (mappedLegacy != null) {
          pendingRedirect = null;
          // Tujuan legacy yang tidak sesuai akses tidak diteruskan.
          if (!AppRoutes.canAccessPath(user, mappedLegacy)) {
            return homePath;
          }
          return appendQuery(mappedLegacy, state.uri);
        }

        pendingRedirect = null;
      }

      return null;
    },
    errorBuilder: (context, state) {
      final authState = ref.read(authControllerProvider);
      if (authState is AuthAuthenticated) {
        return AppShell(
          location: state.uri.path,
          child: Scaffold(
            body: RouteNotFoundView(
              title: 'Halaman Tidak Ditemukan',
              message:
                  'URL "${state.uri.path}" tidak tersedia atau sudah dipindahkan.',
              homePath: AppRoutes.homeForUser(authState.user),
            ),
          ),
        );
      }
      return const Scaffold(
        body: RouteNotFoundView(
          title: 'Halaman Tidak Ditemukan',
          message: 'Halaman yang Anda buka tidak tersedia.',
          homePath: AppRoutes.login,
          homeLabel: 'Kembali ke Halaman Masuk',
        ),
      );
    },
    routes: [
      GoRoute(
        path: AppRoutes.startup,
        name: 'startup',
        builder: (context, state) => const StartupPage(),
      ),
      GoRoute(
        path: AppRoutes.login,
        name: 'login',
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: AppRoutes.connection,
        name: 'connection',
        builder: (context, state) => const ConnectionPage(),
      ),
      ShellRoute(
        builder: (context, state, child) =>
            AppShell(location: state.uri.path, uri: state.uri, child: child),
        routes: [
          // Beranda gabungan karyawan multi-akses.
          GoRoute(
            path: AppRoutes.employeeHome,
            name: 'employee_home',
            builder: (context, state) => const EmployeeHomePage(),
          ),

          // --- Admin Canonical Routes ---
          GoRoute(
            path: AppRoutes.adminHome,
            name: 'admin_home',
            builder: (context, state) => const AdminHomePage(),
          ),
          GoRoute(
            path: AppRoutes.adminProducts,
            name: 'admin_products',
            builder: (context, state) =>
                UnifiedProductsPage(queryParameters: state.uri.queryParameters),
          ),
          GoRoute(
            path: AppRoutes.adminProductCreate,
            name: 'admin_product_create',
            onExit: confirmFormExit,
            builder: (context, state) => UnifiedProductCreatePage(
              preferredDraftId: state.uri.queryParameters['draft'],
            ),
          ),
          // Harus sebelum /admin/barang/:id agar "import" tidak dianggap ID.
          GoRoute(
            path: AppRoutes.adminProductImport,
            name: 'admin_product_import',
            builder: (context, state) => const ProductImportPage(),
          ),
          GoRoute(
            path: '/admin/barang/:id',
            name: 'admin_product_detail',
            onExit: confirmFormExit,
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => UnifiedProductDetailPage(
                productId: id,
                initialTabParam: state.uri.queryParameters['tab'],
                preferredDraftId: state.uri.queryParameters['draft'],
              ),
            ),
          ),
          GoRoute(
            path: '/admin/barang/:id/ubah',
            name: 'admin_product_edit',
            onExit: confirmFormExit,
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => UnifiedProductDetailPage(
                productId: id,
                focusEdit: true,
                initialTabParam: state.uri.queryParameters['tab'],
                preferredDraftId: state.uri.queryParameters['draft'],
              ),
            ),
          ),
          GoRoute(
            path: '/admin/barang/:id/modal',
            name: 'admin_product_cost',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => CostAdjustmentPage(
                productId: id,
                preferredDraftId: state.uri.queryParameters['draft'],
              ),
            ),
          ),
          GoRoute(
            path: '/admin/barang/:id/riwayat-modal',
            name: 'admin_product_cost_history',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => CostHistoryPage(productId: id),
            ),
          ),
          GoRoute(
            path: AppRoutes.adminInitialStock,
            name: 'admin_initial_stock',
            onExit: confirmFormExit,
            builder: (context, state) => StockReceiptFormPage(
              type: StockReceiptType.initialStock,
              preferredDraftId: state.uri.queryParameters['draft'],
            ),
          ),
          GoRoute(
            path: AppRoutes.adminRestock,
            name: 'admin_restock',
            onExit: confirmFormExit,
            builder: (context, state) => StockReceiptFormPage(
              type: StockReceiptType.restock,
              preferredDraftId: state.uri.queryParameters['draft'],
            ),
          ),
          GoRoute(
            path: AppRoutes.adminReceipts,
            name: 'admin_receipts',
            builder: (context, state) => const StockReceiptsPage(),
          ),
          GoRoute(
            path: '/admin/inventory/penerimaan/:id',
            name: 'admin_receipt_detail',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => StockReceiptDetailPage(receiptId: id),
            ),
          ),
          GoRoute(
            path: AppRoutes.adminMovements,
            name: 'admin_movements',
            builder: (context, state) =>
                StockMovementsPage(queryParameters: state.uri.queryParameters),
          ),
          GoRoute(
            path: AppRoutes.adminCustomers,
            name: 'admin_customers',
            builder: (context, state) =>
                CustomersPage(queryParameters: state.uri.queryParameters),
          ),
          GoRoute(
            path: AppRoutes.adminCustomerCreate,
            name: 'admin_customer_create',
            onExit: confirmFormExit,
            builder: (context, state) => CustomerFormPage(
              preferredDraftId: state.uri.queryParameters['draft'],
            ),
          ),
          GoRoute(
            path: '/admin/pelanggan/:id',
            name: 'admin_customer_detail',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => CustomerDetailPage(customerId: id),
            ),
          ),
          GoRoute(
            path: '/admin/pelanggan/:id/ubah',
            name: 'admin_customer_edit',
            onExit: confirmFormExit,
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => CustomerFormPage(
                customerId: id,
                preferredDraftId: state.uri.queryParameters['draft'],
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.adminOrders,
            name: 'admin_orders',
            builder: (context, state) =>
                OrdersPage(queryParameters: state.uri.queryParameters),
          ),
          GoRoute(
            path: AppRoutes.adminOrderCreate,
            name: 'admin_order_create',
            onExit: confirmFormExit,
            builder: (context, state) => OrderFormPage(
              preferredDraftId: state.uri.queryParameters['draft'],
            ),
          ),
          GoRoute(
            path: '/admin/pesanan/:id',
            name: 'admin_order_detail',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => OrderDetailPage(orderId: id),
            ),
          ),
          GoRoute(
            path: '/admin/pesanan/:id/ubah',
            name: 'admin_order_edit',
            onExit: confirmFormExit,
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => OrderFormPage(
                orderId: id,
                preferredDraftId: state.uri.queryParameters['draft'],
              ),
            ),
          ),
          GoRoute(
            path: '/admin/pesanan/:id/revisi',
            name: 'admin_order_revise',
            onExit: confirmFormExit,
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => OrderFormPage(
                orderId: id,
                isAdminRevise: true,
                preferredDraftId: state.uri.queryParameters['draft'],
              ),
            ),
          ),
          GoRoute(
            path: '/admin/pesanan/:id/finalisasi',
            name: 'admin_order_finalize',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => OrderFinalizePage(
                orderId: id,
                preferredDraftId: state.uri.queryParameters['draft'],
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.adminTransactions,
            name: 'admin_transactions',
            builder: (context, state) =>
                TransactionsPage(queryParameters: state.uri.queryParameters),
          ),
          GoRoute(
            path: '/admin/riwayat-penjualan/:id',
            name: 'admin_sale_detail',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => SaleDetailPage(saleId: id),
            ),
          ),
          GoRoute(
            path: '/admin/riwayat-penjualan/:id/struk',
            name: 'admin_sale_invoice',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => InvoicePreviewPage(saleId: id),
            ),
          ),
          GoRoute(
            path: '/admin/riwayat-penjualan/:id/retur',
            name: 'admin_sale_return_create',
            onExit: confirmFormExit,
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => ReturnCreatePage(
                saleId: id,
                preferredDraftId: state.uri.queryParameters['draft'],
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.adminReturns,
            name: 'admin_returns',
            builder: (context, state) =>
                ReturnsListPage(queryParameters: state.uri.queryParameters),
          ),
          GoRoute(
            path: '/admin/retur/:id',
            name: 'admin_return_detail',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => ReturnDetailPage(
                returnId: id,
                preferredDraftId: state.uri.queryParameters['draft'],
              ),
            ),
          ),
          GoRoute(
            path: '/admin/retur/:id/bukti',
            name: 'admin_return_receipt',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              (id) => ReturnReceiptPreviewPage(returnId: id),
            ),
          ),
          GoRoute(
            path: AppRoutes.adminReports,
            name: 'admin_reports',
            builder: (context, state) =>
                AdminReportsPage(queryParameters: state.uri.queryParameters),
          ),
          // Satu halaman Akun Karyawan multi-akses menggantikan
          // halaman pengguna sales/admin gudang terpisah;
          // path lama dialihkan ke sini oleh redirect di atas.
          GoRoute(
            path: AppRoutes.adminEmployees,
            name: 'admin_employees',
            builder: (context, state) =>
                EmployeesPage(queryParameters: state.uri.queryParameters),
          ),
          GoRoute(
            path: AppRoutes.adminStockLocations,
            name: 'admin_stock_locations',
            builder: (context, state) => const AdminStockLocationsPage(),
          ),
          GoRoute(
            path: AppRoutes.adminStockTransfer,
            name: 'admin_stock_transfer',
            builder: (context, state) => const StockTransferOrdersPage(),
          ),
          GoRoute(
            path: AppRoutes.adminStockTransferCreateSupplier,
            name: 'admin_stock_transfer_create_supplier',
            builder: (context, state) =>
                const StockTransferCreatePage(supplier: true),
          ),
          GoRoute(
            path: AppRoutes.adminStockTransferCreateMutation,
            name: 'admin_stock_transfer_create_mutation',
            builder: (context, state) =>
                const StockTransferCreatePage(supplier: false),
          ),
          GoRoute(
            path: AppRoutes.adminStockTransferHistory,
            name: 'admin_stock_transfer_history',
            builder: (context, state) => const StockTransferHistoryPage(),
          ),
          GoRoute(
            path: AppRoutes.adminQtyApprovals,
            name: 'admin_qty_approvals',
            builder: (context, state) => const QtyApprovalsPage(),
          ),
          GoRoute(
            path: AppRoutes.adminWarehouseChecklists,
            name: 'admin_warehouse_checklists',
            builder: (context, state) =>
                const WarehouseChecklistsPage(adminMode: true),
          ),
          GoRoute(
            path: '/admin/checklist-gudang/:id',
            name: 'admin_warehouse_checklist_detail',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.administrator,
              // Admin Utama bisa checklist semua lokasi.
              (id) =>
                  WarehouseChecklistDetailPage(orderId: id, adminMode: true),
            ),
          ),
          GoRoute(
            path: AppRoutes.adminPrinter,
            name: 'admin_printer',
            builder: (context, state) => const PrinterSettingsPage(),
          ),
          GoRoute(
            path: AppRoutes.adminSettings,
            name: 'admin_settings',
            builder: (context, state) => const AdminSettingsPage(),
          ),
          GoRoute(
            path: AppRoutes.adminNotifications,
            name: 'admin_notifications',
            builder: (context, state) => const NotificationsPage(),
          ),

          // --- Sales Canonical Routes ---
          GoRoute(
            path: AppRoutes.salesHome,
            name: 'sales_home',
            builder: (context, state) => const SalesHomePage(),
          ),
          GoRoute(
            path: AppRoutes.salesProducts,
            name: 'sales_products',
            builder: (context, state) =>
                UnifiedProductsPage(queryParameters: state.uri.queryParameters),
          ),
          GoRoute(
            path: '/sales/barang/:id',
            name: 'sales_product_detail',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.sales,
              (id) => UnifiedProductDetailPage(productId: id),
            ),
          ),
          GoRoute(
            path: AppRoutes.salesCustomers,
            name: 'sales_customers',
            builder: (context, state) =>
                CustomersPage(queryParameters: state.uri.queryParameters),
          ),
          GoRoute(
            path: '/sales/pelanggan/:id',
            name: 'sales_customer_detail',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.sales,
              (id) => CustomerDetailPage(customerId: id),
            ),
          ),
          GoRoute(
            path: AppRoutes.salesOrders,
            name: 'sales_orders',
            builder: (context, state) =>
                OrdersPage(queryParameters: state.uri.queryParameters),
          ),
          GoRoute(
            path: AppRoutes.salesOrderCreate,
            name: 'sales_order_create',
            onExit: confirmFormExit,
            builder: (context, state) => OrderFormPage(
              preferredDraftId: state.uri.queryParameters['draft'],
            ),
          ),
          GoRoute(
            path: '/sales/pesanan/:id',
            name: 'sales_order_detail',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.sales,
              (id) => OrderDetailPage(orderId: id),
            ),
          ),
          GoRoute(
            path: '/sales/pesanan/:id/ubah',
            name: 'sales_order_edit',
            onExit: confirmFormExit,
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.sales,
              (id) => OrderFormPage(
                orderId: id,
                preferredDraftId: state.uri.queryParameters['draft'],
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.salesTransactions,
            name: 'sales_transactions',
            builder: (context, state) =>
                TransactionsPage(queryParameters: state.uri.queryParameters),
          ),
          GoRoute(
            path: '/sales/riwayat-penjualan/:id',
            name: 'sales_sale_detail',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.sales,
              (id) => SaleDetailPage(saleId: id),
            ),
          ),
          GoRoute(
            path: AppRoutes.salesReturns,
            name: 'sales_returns',
            builder: (context, state) =>
                ReturnsListPage(queryParameters: state.uri.queryParameters),
          ),
          GoRoute(
            path: '/sales/retur/:id',
            name: 'sales_return_detail',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.sales,
              (id) => ReturnDetailPage(returnId: id),
            ),
          ),
          GoRoute(
            path: AppRoutes.salesNotifications,
            name: 'sales_notifications',
            builder: (context, state) => const NotificationsPage(),
          ),

          // --- Admin Gudang Canonical Routes ---
          GoRoute(
            path: AppRoutes.warehouseHome,
            name: 'warehouse_home',
            builder: (context, state) => const WarehouseHomePage(),
          ),
          GoRoute(
            path: AppRoutes.warehouseChecklists,
            name: 'warehouse_checklists',
            builder: (context, state) => const WarehouseChecklistsPage(),
          ),
          GoRoute(
            path: '/gudang/checklist/:id',
            name: 'warehouse_checklist_detail',
            builder: (context, state) => withPositiveId(
              state.pathParameters['id'],
              UserRole.warehouseAdmin,
              (id) => WarehouseChecklistDetailPage(orderId: id),
            ),
          ),
          GoRoute(
            path: AppRoutes.warehouseProducts,
            name: 'warehouse_products',
            builder: (context, state) => const WarehouseProductsPage(),
          ),
          GoRoute(
            path: AppRoutes.warehouseStockTransfer,
            name: 'warehouse_stock_transfer',
            builder: (context, state) => const StockTransferOrdersPage(),
          ),
          GoRoute(
            path: AppRoutes.warehouseStockTransferCreateMutation,
            name: 'warehouse_stock_transfer_create_mutation',
            builder: (context, state) => const StockTransferCreatePage(
              supplier: false,
              warehouseAdmin: true,
            ),
          ),
          GoRoute(
            path: AppRoutes.warehouseStockTransferHistory,
            name: 'warehouse_stock_transfer_history',
            builder: (context, state) => const StockTransferHistoryPage(),
          ),
          GoRoute(
            path: AppRoutes.warehouseQtyApprovals,
            name: 'warehouse_qty_approvals',
            builder: (context, state) => const QtyApprovalsPage(),
          ),
          GoRoute(
            path: AppRoutes.warehouseStockMovements,
            name: 'warehouse_stock_movements',
            builder: (context, state) => StockMovementsPage(
              queryParameters: state.uri.queryParameters,
              adminGudangMode: true,
            ),
          ),
          GoRoute(
            path: AppRoutes.warehouseNotifications,
            name: 'warehouse_notifications',
            builder: (context, state) => const NotificationsPage(),
          ),
        ],
      ),
    ],
  );
});
