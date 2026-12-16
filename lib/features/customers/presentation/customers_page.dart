import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/status_badge.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/customer.dart';
import 'customers_controller.dart';

class CustomersPage extends ConsumerStatefulWidget {
  const CustomersPage({
    this.queryParameters = const <String, String>{},
    super.key,
  });

  final Map<String, String> queryParameters;

  @override
  ConsumerState<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends ConsumerState<CustomersPage> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      final page = int.tryParse(widget.queryParameters['page'] ?? '') ?? 1;
      final rawStatus = widget.queryParameters['status']?.toLowerCase();
      final statusFilter = switch (rawStatus) {
        'aktif' => true,
        'nonaktif' => false,
        _ => null,
      };
      ref
          .read(customersControllerProvider.notifier)
          .loadCustomers(
            page: page < 1 ? 1 : page,
            statusFilter: statusFilter,
            updateStatusFilter: true,
          );
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _syncUrlQuery({
    required UserRole role,
    required int page,
    required bool? statusFilter,
  }) {
    final params = <String, String>{};
    if (role == UserRole.administrator && statusFilter != null) {
      params['status'] = statusFilter ? 'aktif' : 'nonaktif';
    }
    if (page > 1) {
      params['page'] = '$page';
    }
    final basePath = AppRoutes.customersFor(role);
    final uri = Uri(
      path: basePath,
      queryParameters: params.isEmpty ? null : params,
    );
    context.go(uri.toString());
  }

  Future<void> _openCreateCustomer(CustomersController controller) async {
    final changed = await context.push<bool>(AppRoutes.adminCustomerCreate);
    if (changed == true && mounted) {
      controller.loadCustomers(page: 1);
    }
  }

  Future<void> _openDetail(
    UserRole role,
    Customer customer,
    CustomersController controller,
  ) async {
    final changed = await context.push<bool>(
      AppRoutes.customerDetailFor(role, customer.id),
    );
    if (changed == true && mounted) {
      controller.loadCustomers();
    }
  }

  Future<void> _openEdit(
    Customer customer,
    CustomersController controller,
  ) async {
    final changed = await context.push<bool>(
      AppRoutes.adminCustomerEdit(customer.id),
    );
    if (changed == true && mounted) {
      controller.loadCustomers();
    }
  }

  Future<void> _confirmToggleStatus(Customer customer) async {
    final nextActive = !customer.isActive;
    final actionLabel = nextActive ? 'Aktifkan' : 'Nonaktifkan';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$actionLabel Pelanggan?'),
        content: Text(
          nextActive
              ? 'Pelanggan "${customer.name}" akan diaktifkan kembali.'
              : 'Pelanggan "${customer.name}" akan dinonaktifkan. Penonaktifan tidak menghapus histori.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(actionLabel),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      final updated = await ref
          .read(customersControllerProvider.notifier)
          .updateCustomerStatus(customer: customer, isActive: nextActive);
      if (updated == null || !mounted) return;
      AppSnackBar.showSuccess(
        nextActive
            ? 'Pelanggan berhasil diaktifkan.'
            : 'Pelanggan berhasil dinonaktifkan.',
        context: context,
      );
    } on VersionConflictFailure catch (failure) {
      if (!mounted) return;
      final reload = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Data Pelanggan Sudah Diubah'),
          content: Text(failure.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Tutup'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Muat Ulang Data'),
            ),
          ],
        ),
      );
      if (reload == true && mounted) {
        await ref.read(customersControllerProvider.notifier).loadCustomers();
      }
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      AppSnackBar.showError(failure.message, context: context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final role = authState is AuthAuthenticated
        ? authState.user.role
        : UserRole.sales;
    final isAdmin = role == UserRole.administrator;
    final state = ref.watch(customersControllerProvider);
    final controller = ref.read(customersControllerProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isCompactViewport =
        ResponsiveBreakpoints.of(context) == ScreenSizeClass.compact;

    return Scaffold(
      floatingActionButton: isAdmin && isCompactViewport
          ? FloatingActionButton.extended(
              onPressed: state.isSubmitting
                  ? null
                  : () => _openCreateCustomer(controller),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Tambah Pelanggan'),
            )
          : null,
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1120,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Pelanggan Langganan',
                subtitle: isAdmin
                    ? 'Kelola daftar pelanggan langganan, status aktif, dan pembaruan nama.'
                    : 'Daftar pelanggan langganan aktif untuk pembuatan pesanan.',
                onBack: () => context.go(AppRoutes.homeFor(role)),
                backTooltip: 'Kembali ke Beranda',
                actions: [
                  IconButton(
                    tooltip: 'Muat Ulang',
                    onPressed: state.isLoading
                        ? null
                        : () => controller.loadCustomers(),
                    icon: const Icon(Icons.refresh),
                  ),
                  if (isAdmin && !isCompactViewport)
                    FilledButton.icon(
                      onPressed: state.isSubmitting
                          ? null
                          : () => _openCreateCustomer(controller),
                      icon: const Icon(Icons.person_add_alt_1, size: 18),
                      label: const Text('Tambah Pelanggan'),
                    ),
                ],
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wideToolbar = constraints.maxWidth >= 680;
                      final searchField = TextField(
                        controller: _searchController,
                        textInputAction: TextInputAction.search,
                        onChanged: controller.onSearchChanged,
                        onSubmitted: (value) => controller.loadCustomers(
                          page: 1,
                          searchQuery: value,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Cari nama pelanggan...',
                          prefixIcon: const Icon(Icons.search),
                          isDense: true,
                          suffixIcon: IconButton(
                            tooltip: 'Cari',
                            onPressed: () => controller.loadCustomers(
                              page: 1,
                              searchQuery: _searchController.text,
                            ),
                            icon: const Icon(Icons.arrow_forward),
                          ),
                        ),
                      );

                      final statusSegmented = isAdmin
                          ? SegmentedButton<bool?>(
                              segments: const [
                                ButtonSegment<bool?>(
                                  value: null,
                                  label: Text('Semua'),
                                ),
                                ButtonSegment<bool?>(
                                  value: true,
                                  label: Text('Aktif'),
                                ),
                                ButtonSegment<bool?>(
                                  value: false,
                                  label: Text('Nonaktif'),
                                ),
                              ],
                              selected: <bool?>{state.statusFilter},
                              onSelectionChanged: (selection) {
                                final nextStatus = selection.first;
                                controller.loadCustomers(
                                  page: 1,
                                  statusFilter: nextStatus,
                                  updateStatusFilter: true,
                                );
                                _syncUrlQuery(
                                  role: role,
                                  page: 1,
                                  statusFilter: nextStatus,
                                );
                              },
                            )
                          : null;

                      if (wideToolbar) {
                        return Row(
                          children: [
                            Expanded(child: searchField),
                            if (statusSegmented != null) ...[
                              const SizedBox(width: 12),
                              statusSegmented,
                            ],
                          ],
                        );
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          searchField,
                          if (statusSegmented != null) ...[
                            const SizedBox(height: 10),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: statusSegmented,
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (state.isLoading && !state.hasLoaded)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Memuat daftar pelanggan...'),
                        ],
                      ),
                    ),
                  ),
                )
              else if (state.error != null && state.items.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 40,
                          color: colorScheme.error,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          state.error!.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.error,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(state.error!.message, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => controller.loadCustomers(),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (state.hasLoaded &&
                  !state.isLoading &&
                  state.error == null &&
                  state.items.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.store_mall_directory_outlined,
                          size: 36,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Belum ada pelanggan yang sesuai pencarian.',
                          textAlign: TextAlign.center,
                        ),
                        if (isAdmin &&
                            _searchController.text.trim().isEmpty) ...[
                          const SizedBox(height: 12),
                          FilledButton.tonalIcon(
                            onPressed: state.isSubmitting
                                ? null
                                : () => _openCreateCustomer(controller),
                            icon: const Icon(Icons.person_add_alt_1, size: 18),
                            label: const Text('Tambah Pelanggan'),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              else if (state.items.isNotEmpty) ...[
                if (state.isLoading) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 10),
                ],
                if (state.error != null) ...[
                  Card(
                    color: colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            color: colorScheme.onErrorContainer,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              state.error!.message,
                              style: TextStyle(
                                color: colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => controller.loadCustomers(),
                            child: const Text('Coba Lagi'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >= 780) {
                      return _CustomersTable(
                        items: state.items,
                        isAdmin: isAdmin,
                        isBusy: state.isSubmitting,
                        minWidth: constraints.maxWidth,
                        onDetail: (c) => _openDetail(role, c, controller),
                        onEdit: (c) => _openEdit(c, controller),
                        onToggleStatus: _confirmToggleStatus,
                      );
                    }
                    return Column(
                      children: state.items
                          .map(
                            (customer) => Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _CustomerListCard(
                                customer: customer,
                                isAdmin: isAdmin,
                                isBusy: state.isSubmitting,
                                onTap: () =>
                                    _openDetail(role, customer, controller),
                                onEdit: isAdmin
                                    ? () => _openEdit(customer, controller)
                                    : null,
                                onToggleStatus: isAdmin
                                    ? () => _confirmToggleStatus(customer)
                                    : null,
                              ),
                            ),
                          )
                          .toList(growable: false),
                    );
                  },
                ),
                if (state.pagination != null) ...[
                  const SizedBox(height: 12),
                  _CustomersPaginationBar(
                    currentPage: state.pagination!.currentPage,
                    lastPage: state.pagination!.lastPage,
                    total: state.pagination!.total,
                    hasPreviousPage: state.pagination!.hasPreviousPage,
                    hasNextPage: state.pagination!.hasNextPage,
                    isLoading: state.isLoading,
                    onPrevious: () {
                      final target = state.pagination!.currentPage - 1;
                      controller.loadCustomers(page: target);
                      _syncUrlQuery(
                        role: role,
                        page: target,
                        statusFilter: state.statusFilter,
                      );
                    },
                    onNext: () {
                      final target = state.pagination!.currentPage + 1;
                      controller.loadCustomers(page: target);
                      _syncUrlQuery(
                        role: role,
                        page: target,
                        statusFilter: state.statusFilter,
                      );
                    },
                  ),
                ],
              ],
              if (isAdmin && isCompactViewport) const SizedBox(height: 72),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomersTable extends StatelessWidget {
  const _CustomersTable({
    required this.items,
    required this.isAdmin,
    required this.isBusy,
    required this.minWidth,
    required this.onDetail,
    required this.onEdit,
    required this.onToggleStatus,
  });

  final List<Customer> items;
  final bool isAdmin;
  final bool isBusy;
  final double minWidth;
  final ValueChanged<Customer> onDetail;
  final ValueChanged<Customer> onEdit;
  final ValueChanged<Customer> onToggleStatus;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: minWidth),
          child: DataTable(
            showCheckboxColumn: false,
            columns: [
              const DataColumn(label: Text('Nama Pelanggan')),
              if (isAdmin) const DataColumn(label: Text('Status')),
              const DataColumn(label: Text('Aksi')),
            ],
            rows: items
                .map(
                  (c) => DataRow(
                    onSelectChanged: (_) => onDetail(c),
                    cells: [
                      DataCell(
                        Text(
                          c.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (isAdmin)
                        DataCell(
                          c.isActive
                              ? StatusBadge.active(colorScheme)
                              : StatusBadge.inactive(colorScheme),
                        ),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              onPressed: () => onDetail(c),
                              child: const Text('Detail'),
                            ),
                            if (isAdmin) ...[
                              const SizedBox(width: 4),
                              OutlinedButton.icon(
                                onPressed: isBusy ? null : () => onEdit(c),
                                icon: const Icon(Icons.edit_outlined, size: 16),
                                label: const Text('Ubah'),
                              ),
                              const SizedBox(width: 4),
                              PopupMenuButton<String>(
                                enabled: !isBusy,
                                tooltip: 'Menu aksi lainnya',
                                onSelected: (value) {
                                  if (value == 'toggle') {
                                    onToggleStatus(c);
                                  }
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem<String>(
                                    value: 'toggle',
                                    child: Text(
                                      c.isActive ? 'Nonaktifkan' : 'Aktifkan',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                )
                .toList(growable: false),
          ),
        ),
      ),
    );
  }
}

class _CustomerListCard extends StatelessWidget {
  const _CustomerListCard({
    required this.customer,
    required this.isAdmin,
    required this.isBusy,
    required this.onTap,
    this.onEdit,
    this.onToggleStatus,
  });

  final Customer customer;
  final bool isAdmin;
  final bool isBusy;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onToggleStatus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  customer.name,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (isAdmin) ...[
                const SizedBox(width: 8),
                customer.isActive
                    ? StatusBadge.active(colorScheme)
                    : StatusBadge.inactive(colorScheme),
                PopupMenuButton<String>(
                  enabled: !isBusy,
                  tooltip: 'Aksi pelanggan',
                  onSelected: (value) {
                    if (value == 'edit') {
                      onEdit?.call();
                    } else if (value == 'toggle') {
                      onToggleStatus?.call();
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem<String>(
                      value: 'edit',
                      child: Text('Ubah'),
                    ),
                    PopupMenuItem<String>(
                      value: 'toggle',
                      child: Text(
                        customer.isActive ? 'Nonaktifkan' : 'Aktifkan',
                      ),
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

class _CustomersPaginationBar extends StatelessWidget {
  const _CustomersPaginationBar({
    required this.currentPage,
    required this.lastPage,
    required this.total,
    required this.hasPreviousPage,
    required this.hasNextPage,
    required this.isLoading,
    required this.onPrevious,
    required this.onNext,
  });

  final int currentPage;
  final int lastPage;
  final int total;
  final bool hasPreviousPage;
  final bool hasNextPage;
  final bool isLoading;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Halaman $currentPage dari $lastPage ($total pelanggan)'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: !isLoading && hasPreviousPage ? onPrevious : null,
                  child: const Text('Sebelumnya'),
                ),
                OutlinedButton(
                  onPressed: !isLoading && hasNextPage ? onNext : null,
                  child: const Text('Berikutnya'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
