import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/status_badge.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../sales_management/data/sales_management_repository.dart';
import '../domain/order.dart';
import 'orders_controller.dart';
import 'widgets/delete_draft_order_dialog.dart';

class OrdersPage extends ConsumerStatefulWidget {
  const OrdersPage({
    this.queryParameters = const <String, String>{},
    super.key,
  });

  final Map<String, String> queryParameters;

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
      final page = int.tryParse(widget.queryParameters['page'] ?? '') ?? 1;
      final statusParam = widget.queryParameters['status']?.toLowerCase();
      final status = switch (statusParam) {
        'draft' => OrderStatus.draft,
        'confirmed' => OrderStatus.confirmed,
        'finalized' => OrderStatus.finalized,
        'cancelled' => OrderStatus.cancelled,
        _ => null,
      };
      final ownerId = int.tryParse(widget.queryParameters['sales'] ?? '');
      ref
          .read(ordersListControllerProvider.notifier)
          .load(
            page: page < 1 ? 1 : page,
            status: status,
            clearStatus: status == null,
            ownerId: ownerId != null && ownerId > 0 ? ownerId : null,
            clearOwnerId: ownerId == null || ownerId <= 0,
          );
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

  void _syncUrlQuery({
    required UserRole role,
    required int page,
    required OrderStatus? status,
    required int? ownerId,
  }) {
    final params = <String, String>{};
    if (status != null) {
      params['status'] = status.name;
    }
    if (role == UserRole.administrator && ownerId != null && ownerId > 0) {
      params['sales'] = '$ownerId';
    }
    if (page > 1) {
      params['page'] = '$page';
    }
    final uri = Uri(
      path: AppRoutes.ordersFor(role),
      queryParameters: params.isEmpty ? null : params,
    );
    context.go(uri.toString());
  }

  Future<void> _openCreateOrder(
    UserRole role,
    OrdersListController controller,
  ) async {
    final created = await context.push<bool>(AppRoutes.orderCreateFor(role));
    if (created == true && mounted) {
      controller.load(page: 1);
    }
  }

  Future<void> _deleteDraft(
    Order order,
    OrdersListController controller,
  ) async {
    final confirmed = await showDeleteDraftOrderDialog(context, order: order);
    if (!confirmed || !mounted) return;
    try {
      await controller.deleteDraft(order);
      if (!mounted) return;
      AppSnackBar.showSuccess(
        'Draft ${order.orderNumber} berhasil dihapus.',
        context: context,
      );
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      AppSnackBar.showError(
        'Draft ${order.orderNumber} gagal dihapus: ${failure.message}',
        context: context,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final currentUser = authState is AuthAuthenticated ? authState.user : null;
    final role = currentUser?.role ?? UserRole.sales;
    final isAdmin = role == UserRole.administrator;
    final state = ref.watch(ordersListControllerProvider);
    final controller = ref.read(ordersListControllerProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final homePath = AppRoutes.homeFor(role);
    final isCompactViewport =
        ResponsiveBreakpoints.of(context) == ScreenSizeClass.compact;

    return Scaffold(
      floatingActionButton: isCompactViewport
          ? FloatingActionButton.extended(
              onPressed: () => _openCreateOrder(role, controller),
              icon: const Icon(Icons.add_shopping_cart),
              label: const Text('Buat Pesanan'),
            )
          : null,
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: () => controller.load(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: isAdmin ? 'Semua Pesanan' : 'Pesanan Saya',
                subtitle: isAdmin
                    ? 'Pantau dan kelola pesanan pelanggan.'
                    : 'Pesanan yang kamu buat untuk pelanggan.',
                onBack: () => context.go(homePath),
                backTooltip: 'Kembali ke Beranda',
                actions: [
                  if (!isCompactViewport)
                    FilledButton.icon(
                      onPressed: () => _openCreateOrder(role, controller),
                      icon: const Icon(Icons.add_shopping_cart, size: 18),
                      label: const Text('Buat Pesanan'),
                    ),
                ],
              ),
              AppFilterBar(
                search: AppSearchField(
                  controller: _searchController,
                  hintText: 'Cari nomor pesanan / pelanggan',
                  onChanged: _onSearchChanged,
                ),
                filters: [
                  AppFilterDropdown<OrderStatus?>(
                    label: 'Status Pesanan',
                    options: [
                      const AppFilterOption<OrderStatus?>(
                        value: null,
                        label: 'Semua Status',
                      ),
                      ...OrderStatus.values.map(
                        (status) => AppFilterOption<OrderStatus?>(
                          value: status,
                          label: status.displayLabel,
                        ),
                      ),
                    ],
                    value: state.statusFilter,
                    onChanged: (v) {
                      controller.load(
                        page: 1,
                        status: v,
                        clearStatus: v == null,
                      );
                      _syncUrlQuery(
                        role: role,
                        page: 1,
                        status: v,
                        ownerId: state.ownerIdFilter,
                      );
                    },
                  ),
                  if (isAdmin && _salesUsers.isNotEmpty)
                    AppFilterDropdown<int?>(
                      label: 'Sales Pemilik',
                      value: state.ownerIdFilter,
                      options: [
                        const AppFilterOption<int?>(
                          value: null,
                          label: 'Semua Sales',
                        ),
                        ..._salesUsers.map(
                          (u) =>
                              AppFilterOption<int?>(value: u.id, label: u.name),
                        ),
                      ],
                      onChanged: (v) {
                        controller.load(
                          page: 1,
                          ownerId: v,
                          clearOwnerId: v == null,
                        );
                        _syncUrlQuery(
                          role: role,
                          page: 1,
                          status: state.statusFilter,
                          ownerId: v,
                        );
                      },
                    ),
                ],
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
                const AppEmptyState(
                  icon: Icons.shopping_bag_outlined,
                  title: 'Belum ada pesanan yang sesuai.',
                  message: 'Coba ubah kata kunci pencarian atau filter status.',
                )
              else ...[
                ...state.items.map(
                  (order) => _OrderListCard(
                    order: order,
                    isAdmin: isAdmin,
                    canDelete: canDeleteDraftOrder(
                      order: order,
                      user: currentUser,
                    ),
                    isDeleting: state.deletingOrderIds.contains(order.id),
                    onDelete: () => _deleteDraft(order, controller),
                    onTap: () async {
                      final mutated = await context.push<bool>(
                        AppRoutes.orderDetailFor(role, order.id),
                      );
                      if (mutated == true && mounted) {
                        controller.load();
                      }
                    },
                  ),
                ),
                if (state.pagination != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Halaman ${state.pagination!.currentPage} / '
                            '${state.pagination!.lastPage} '
                            '(${state.pagination!.total} pesanan)',
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton(
                                onPressed: state.pagination!.hasPreviousPage
                                    ? () {
                                        final target =
                                            state.pagination!.currentPage - 1;
                                        controller.load(page: target);
                                        _syncUrlQuery(
                                          role: role,
                                          page: target,
                                          status: state.statusFilter,
                                          ownerId: state.ownerIdFilter,
                                        );
                                      }
                                    : null,
                                child: const Text('Sebelumnya'),
                              ),
                              OutlinedButton(
                                onPressed: state.pagination!.hasNextPage
                                    ? () {
                                        final target =
                                            state.pagination!.currentPage + 1;
                                        controller.load(page: target);
                                        _syncUrlQuery(
                                          role: role,
                                          page: target,
                                          status: state.statusFilter,
                                          ownerId: state.ownerIdFilter,
                                        );
                                      }
                                    : null,
                                child: const Text('Berikutnya'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                if (isCompactViewport) const SizedBox(height: 72),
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
    required this.canDelete,
    required this.isDeleting,
    required this.onDelete,
    required this.onTap,
  });

  final Order order;
  final bool isAdmin;
  final bool canDelete;
  final bool isDeleting;
  final VoidCallback onDelete;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final (bg, fg, statusIcon) = switch (order.status) {
      OrderStatus.draft => (
        colorScheme.surfaceContainerHighest,
        colorScheme.onSurfaceVariant,
        Icons.edit_note_outlined,
      ),
      OrderStatus.confirmed => (
        const Color(0xFFFFF4EC),
        const Color(0xFFC2410C),
        Icons.bookmark_added_outlined,
      ),
      OrderStatus.finalized => (
        const Color(0xFFCCFBF1),
        const Color(0xFF0F3D38),
        Icons.check_circle_outline,
      ),
      OrderStatus.cancelled => (
        colorScheme.errorContainer,
        colorScheme.onErrorContainer,
        Icons.cancel_outlined,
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
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    order.orderNumber,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.primary,
                    ),
                  ),
                  StatusBadge(
                    label: order.status.displayLabel,
                    icon: statusIcon,
                    backgroundColor: bg,
                    foregroundColor: fg,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Pelanggan: ${order.displayCustomerName}'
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
              if (canDelete) ...[
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    DeleteDraftOrderButton(
                      onPressed: onDelete,
                      isDeleting: isDeleting,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
