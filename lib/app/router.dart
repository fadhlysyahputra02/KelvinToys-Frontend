import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/domain/user_account.dart';
import '../features/auth/presentation/auth_controller.dart';
import '../features/auth/presentation/login_page.dart';
import '../features/auth/presentation/startup_page.dart';
import '../features/connection/presentation/connection_page.dart';
import '../features/customers/presentation/customer_detail_page.dart';
import '../features/customers/presentation/customer_form_page.dart';
import '../features/customers/presentation/customers_page.dart';
import '../features/home/presentation/admin_home_page.dart';
import '../features/home/presentation/sales_home_page.dart';
import '../features/inventory/domain/stock_receipt.dart';
import '../features/inventory/presentation/cost_adjustment_page.dart';
import '../features/inventory/presentation/cost_history_page.dart';
import '../features/inventory/presentation/stock_movements_page.dart';
import '../features/inventory/presentation/stock_receipt_detail_page.dart';
import '../features/inventory/presentation/stock_receipt_form_page.dart';
import '../features/inventory/presentation/stock_receipts_page.dart';
import '../features/orders/presentation/order_detail_page.dart';
import '../features/orders/presentation/order_form_page.dart';
import '../features/orders/presentation/orders_page.dart';
import '../features/products/presentation/unified_product_create_page.dart';
import '../features/products/presentation/unified_product_detail_page.dart';
import '../features/products/presentation/unified_products_page.dart';
import '../features/sales/presentation/order_finalize_page.dart';
import '../features/sales/presentation/sale_detail_page.dart';
import '../features/sales/presentation/transactions_page.dart';
import '../features/sales_management/presentation/sales_management_page.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

Object? _authRoutingKey(AuthState? state) {
  return switch (state) {
    null => 'null',
    AuthInitializing() => 'initializing',
    AuthRestoreFailed() => 'restore_failed',
    AuthUnauthenticated() => 'unauthenticated',
    AuthAuthenticated(:final user) => ('authenticated', user.id, user.role),
  };
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ref.listen<AuthState>(authControllerProvider, (previous, next) {
    if (_authRoutingKey(previous) != _authRoutingKey(next)) {
      refreshNotifier.refresh();
    }
  });
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    initialLocation: '/startup',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final authState = ref.read(authControllerProvider);
      final location = state.matchedLocation;
      final isConnectionRoute = location == '/connection';
      final isStartupRoute = location == '/startup';
      final isLoginRoute = location == '/login';

      if (authState is AuthInitializing || authState is AuthRestoreFailed) {
        if (isStartupRoute || isConnectionRoute) {
          return null;
        }
        return '/startup';
      }

      if (authState is AuthUnauthenticated) {
        if (isLoginRoute || isConnectionRoute) {
          return null;
        }
        return '/login';
      }

      if (authState is AuthAuthenticated) {
        final homePath = authState.user.role == UserRole.administrator
            ? '/admin'
            : '/sales';

        if (isStartupRoute || isLoginRoute || location == '/') {
          return homePath;
        }

        if (authState.user.role == UserRole.sales &&
            location.startsWith('/admin')) {
          return '/sales';
        }

        if (authState.user.role == UserRole.administrator &&
            location.startsWith('/sales')) {
          return '/admin';
        }
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/startup',
        name: 'startup',
        builder: (context, state) => const StartupPage(),
      ),
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: '/admin',
        name: 'admin_home',
        builder: (context, state) => const AdminHomePage(),
        routes: [
          GoRoute(
            path: 'sales',
            name: 'admin_sales',
            builder: (context, state) => const SalesManagementPage(),
          ),
          GoRoute(
            path: 'products/new',
            name: 'admin_product_create',
            builder: (context, state) => const UnifiedProductCreatePage(),
          ),
          GoRoute(
            path: 'products/:id/edit',
            name: 'admin_product_edit',
            redirect: (context, state) {
              final id = state.pathParameters['id'] ?? '0';
              return '/products/$id';
            },
          ),
          GoRoute(
            path: 'customers/new',
            name: 'admin_customer_create',
            builder: (context, state) => const CustomerFormPage(),
          ),
          GoRoute(
            path: 'customers/:id/edit',
            name: 'admin_customer_edit',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return CustomerFormPage(customerId: id);
            },
          ),
          GoRoute(
            path: 'products/:id/cost',
            name: 'admin_product_cost',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return CostAdjustmentPage(productId: id);
            },
          ),
          GoRoute(
            path: 'products/:id/cost-history',
            name: 'admin_product_cost_history',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return CostHistoryPage(productId: id);
            },
          ),
          GoRoute(
            path: 'inventory/initial-stock',
            name: 'admin_initial_stock',
            builder: (context, state) =>
                const StockReceiptFormPage(type: StockReceiptType.initialStock),
          ),
          GoRoute(
            path: 'inventory/restock',
            name: 'admin_restock',
            builder: (context, state) =>
                const StockReceiptFormPage(type: StockReceiptType.restock),
          ),
          GoRoute(
            path: 'inventory/receipts',
            name: 'admin_receipts',
            builder: (context, state) => const StockReceiptsPage(),
            routes: [
              GoRoute(
                path: ':id',
                name: 'admin_receipt_detail',
                builder: (context, state) {
                  final id =
                      int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
                  return StockReceiptDetailPage(receiptId: id);
                },
              ),
            ],
          ),
          GoRoute(
            path: 'inventory/movements',
            name: 'admin_movements',
            builder: (context, state) => const StockMovementsPage(),
          ),
          GoRoute(
            path: 'orders/:id/revise',
            name: 'admin_order_revise',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return OrderFormPage(orderId: id, isAdminRevise: true);
            },
          ),
          GoRoute(
            path: 'orders/:id/finalize',
            name: 'admin_order_finalize',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return OrderFinalizePage(orderId: id);
            },
          ),
        ],
      ),
      GoRoute(
        path: '/transactions',
        name: 'transactions',
        builder: (context, state) => const TransactionsPage(),
        routes: [
          GoRoute(
            path: ':id',
            name: 'transaction_detail',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return SaleDetailPage(saleId: id);
            },
          ),
        ],
      ),
      GoRoute(
        path: '/orders',
        name: 'orders',
        builder: (context, state) => const OrdersPage(),
        routes: [
          GoRoute(
            path: 'new',
            name: 'order_create',
            builder: (context, state) => const OrderFormPage(),
          ),
          GoRoute(
            path: ':id',
            name: 'order_detail',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return OrderDetailPage(orderId: id);
            },
            routes: [
              GoRoute(
                path: 'edit',
                name: 'order_edit',
                builder: (context, state) {
                  final id =
                      int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
                  return OrderFormPage(orderId: id);
                },
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/inventory',
        name: 'inventory_legacy_redirect',
        redirect: (context, state) => '/products',
        routes: [
          GoRoute(
            path: ':id',
            name: 'inventory_detail_legacy_redirect',
            redirect: (context, state) {
              final id = state.pathParameters['id'] ?? '0';
              return '/products/$id';
            },
          ),
        ],
      ),
      GoRoute(
        path: '/customers',
        name: 'customers',
        builder: (context, state) => const CustomersPage(),
        routes: [
          GoRoute(
            path: ':id',
            name: 'customer_detail',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return CustomerDetailPage(customerId: id);
            },
          ),
        ],
      ),
      GoRoute(
        path: '/products',
        name: 'products',
        builder: (context, state) => const UnifiedProductsPage(),
        routes: [
          GoRoute(
            path: ':id',
            name: 'product_detail',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return UnifiedProductDetailPage(productId: id);
            },
          ),
        ],
      ),
      GoRoute(
        path: '/sales',
        name: 'sales_home',
        builder: (context, state) => const SalesHomePage(),
      ),
      GoRoute(
        path: '/connection',
        name: 'connection',
        builder: (context, state) => const ConnectionPage(),
      ),
    ],
  );
});
