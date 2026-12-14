import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../sales_management/data/sales_management_repository.dart';
import '../domain/order.dart';
import 'orders_controller.dart';

class OrdersPage extends ConsumerStatefulWidget {
  const OrdersPage({super.key});

  @override
  ConsumerState<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends ConsumerState<OrdersPage>
    with WidgetsBindingObserver {
  final _searchController = TextEditingController();
  Timer? _searchDebounce;
  Timer? _pollingTimer;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  List<UserAccount> _salesUsers = const <UserAccount>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() {
      if (!mounted) return;
      ref.read(ordersListControllerProvider.notifier).load(page: 1);
      _loadSalesFilterOptionsIfAdmin();
    });
    _startPolling();
  }

  Future<void> _loadSalesFilterOptionsIfAdmin() async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated ||
        auth.user.role != UserRole.administrator) {
      return;
    }
    try {
      final page = await ref
          .read(salesManagementRepositoryProvider)
          .fetchSales(page: 1, perPage: 100);
      if (!mounted) return;
      setState(() => _salesUsers = page.items);
    } catch (_) {
      // Optional filter list; fail silently without blocking orders list.
    }
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    final interval = ref.read(orderPollingIntervalProvider);
    if (interval <= Duration.zero) return;
    _pollingTimer = Timer.periodic(interval, (_) {
      if (!mounted) return;
      if (_lifecycleState != AppLifecycleState.resumed) return;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      if (ref.read(authControllerProvider) is! AuthAuthenticated) {
        _pollingTimer?.cancel();
        return;
      }
      ref.read(ordersListControllerProvider.notifier).load(background: true);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchDebounce?.cancel();
    _pollingTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      ref
          .read(ordersListControllerProvider.notifier)
          .load(page: 1, search: query);
    });
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final isAdmin =
        authState is AuthAuthenticated &&
        authState.user.role == UserRole.administrator;
    final state = ref.watch(ordersListControllerProvider);
    final controller = ref.read(ordersListControllerProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final homePath = isAdmin ? '/admin' : '/sales';

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Kembali ke Beranda',
          onPressed: () => context.go(homePath),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(isAdmin ? 'Semua Pesanan' : 'Pesanan Saya'),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            onPressed: state.isLoading ? null : () => controller.load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final created = await context.push<bool>('/orders/new');
          if (created == true && mounted) {
            controller.load(page: 1);
          }
        },
        icon: const Icon(Icons.add_shopping_cart),
        label: const Text('Buat Pesanan'),
      ),
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1040,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 280,
                        child: TextField(
                          controller: _searchController,
                          onChanged: _onSearchChanged,
                          decoration: const InputDecoration(
                            labelText: 'Cari nomor pesanan / customer',
                            prefixIcon: Icon(Icons.search),
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 220,
                        child: DropdownButtonFormField<OrderStatus?>(
                          initialValue: state.statusFilter,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Status Pesanan',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            const DropdownMenuItem<OrderStatus?>(
                              value: null,
                              child: Text('Semua Status'),
                            ),
                            ...OrderStatus.values.map(
                              (s) => DropdownMenuItem<OrderStatus?>(
                                value: s,
                                child: Text(s.displayLabel),
                              ),
                            ),
                          ],
                          onChanged: (v) {
                            controller.load(
                              page: 1,
                              status: v,
                              clearStatus: v == null,
                            );
                          },
                        ),
                      ),
                      if (isAdmin && _salesUsers.isNotEmpty)
                        SizedBox(
                          width: 220,
                          child: DropdownButtonFormField<int?>(
                            initialValue: state.ownerIdFilter,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Sales Pemilik',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: [
                              const DropdownMenuItem<int?>(
                                value: null,
                                child: Text('Semua Sales'),
                              ),
                              ..._salesUsers.map(
                                (u) => DropdownMenuItem<int?>(
                                  value: u.id,
                                  child: Text(u.name),
                                ),
                              ),
                            ],
                            onChanged: (v) {
                              controller.load(
                                page: 1,
                                ownerId: v,
                                clearOwnerId: v == null,
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (state.isRefreshing) const LinearProgressIndicator(),
              if (state.error != null) ...[
                const SizedBox(height: 8),
                Card(
                  color: colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            state.error!.message,
                            style: TextStyle(
                              color: colorScheme.onErrorContainer,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => controller.load(),
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (state.isLoading && state.items.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (state.hasLoaded && state.items.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Text('Belum ada pesanan yang sesuai.'),
                    ),
                  ),
                )
              else ...[
                ...state.items.map(
                  (order) => _OrderListCard(
                    order: order,
                    isAdmin: isAdmin,
                    onTap: () async {
                      final mutated = await context.push<bool>(
                        '/orders/${order.id}',
                      );
                      if (mutated == true && mounted) {
                        controller.load();
                      }
                    },
                  ),
                ),
                if (state.pagination != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Halaman ${state.pagination!.currentPage} / '
                          '${state.pagination!.lastPage} '
                          '(${state.pagination!.total} pesanan)',
                        ),
                        Row(
                          children: [
                            OutlinedButton(
                              onPressed: state.pagination!.hasPreviousPage
                                  ? () => controller.load(
                                      page: state.pagination!.currentPage - 1,
                                    )
                                  : null,
                              child: const Text('Sebelumnya'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: state.pagination!.hasNextPage
                                  ? () => controller.load(
                                      page: state.pagination!.currentPage + 1,
                                    )
                                  : null,
                              child: const Text('Berikutnya'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OrderListCard extends StatelessWidget {
  const _OrderListCard({
    required this.order,
    required this.isAdmin,
    required this.onTap,
  });

  final Order order;
  final bool isAdmin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final (bg, fg) = switch (order.status) {
      OrderStatus.draft => (
        colorScheme.surfaceContainerHighest,
        colorScheme.onSurfaceVariant,
      ),
      OrderStatus.confirmed => (
        colorScheme.primaryContainer,
        colorScheme.onPrimaryContainer,
      ),
      OrderStatus.finalized => (
        colorScheme.tertiaryContainer,
        colorScheme.onTertiaryContainer,
      ),
      OrderStatus.cancelled => (
        colorScheme.errorContainer,
        colorScheme.onErrorContainer,
      ),
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      order.orderNumber,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.primary,
                      ),
                    ),
                  ),
                  Chip(
                    label: Text(order.status.displayLabel),
                    backgroundColor: bg,
                    labelStyle: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Customer: ${order.displayCustomerName}'
                '${order.customerType == OrderCustomerType.master
                    ? ' (Langganan)'
                    : order.customerType == OrderCustomerType.manual
                    ? ' (Manual)'
                    : ''}',
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  Text(
                    'Total: ${order.formattedTotalAmount}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (order.owner != null) Text('Sales: ${order.owner!.name}'),
                  if (isAdmin && order.updatedBy != null)
                    Text('Diubah admin: ${order.updatedBy!.name}'),
                  if (isAdmin && order.cancelledBy != null)
                    Text('Dibatalkan admin: ${order.cancelledBy!.name}'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
