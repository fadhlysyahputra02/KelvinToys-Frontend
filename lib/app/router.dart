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
import '../features/products/presentation/product_detail_page.dart';
import '../features/products/presentation/product_form_page.dart';
import '../features/products/presentation/products_page.dart';
import '../features/sales_management/presentation/sales_management_page.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ref.listen<AuthState>(authControllerProvider, (_, __) {
    refreshNotifier.refresh();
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
            builder: (context, state) => const ProductFormPage(),
          ),
          GoRoute(
            path: 'products/:id/edit',
            name: 'admin_product_edit',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return ProductFormPage(productId: id);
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
        builder: (context, state) => const ProductsPage(),
        routes: [
          GoRoute(
            path: ':id',
            name: 'product_detail',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return ProductDetailPage(productId: id);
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
