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
import '../domain/customer.dart';
import 'customer_last_order_widgets.dart';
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
          maxWidth: 1440,
          onRefresh: () => controller.loadCustomers(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Pelanggan Langganan',
                subtitle: isAdmin
                    ? 'Kelola pelanggan langganan, status aktif, dan pantau order terakhirnya.'
                    : 'Daftar pelanggan langganan aktif beserta order terakhir untuk pembuatan pesanan.',
                onBack: () => context.go(AppRoutes.homeFor(role)),
                backTooltip: 'Kembali ke Beranda',
                actions: [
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
              AppFilterBar(
                search: AppSearchField(
                  controller: _searchController,
                  hintText: 'Cari nama pelanggan...',
                  onChanged: controller.onSearchChanged,
                  onSubmitted: (value) =>
                      controller.loadCustomers(page: 1, searchQuery: value),
                ),
                filters: [
                  if (isAdmin)
                    AppFilterDropdown<bool?>(
                      label: 'Status Pelanggan',
                      options: const [
                        AppFilterOption<bool?>(value: null, label: 'Semua'),
                        AppFilterOption<bool?>(value: true, label: 'Aktif'),
                        AppFilterOption<bool?>(value: false, label: 'Nonaktif'),
                      ],
                      value: state.statusFilter,
                      onChanged: (nextStatus) {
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
                    ),
                ],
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
                        FilledButton(
                          onPressed: () => controller.loadCustomers(),
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (state.hasLoaded &&
                  !state.isLoading &&
                  state.error == null &&
                  state.items.isEmpty)
                AppEmptyState(
                  icon: Icons.store_mall_directory_outlined,
                  title: 'Belum ada pelanggan yang sesuai pencarian.',
                  message: 'Coba ubah kata kunci pencarian atau filter status.',
                  action: isAdmin && _searchController.text.trim().isEmpty
                      ? FilledButton.tonalIcon(
                          onPressed: state.isSubmitting
                              ? null
                              : () => _openCreateCustomer(controller),
                          icon: const Icon(Icons.person_add_alt_1, size: 18),
                          label: const Text('Tambah Pelanggan'),
                        )
                      : null,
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
                    // Tabel hanya di layar lebar: kolom order terakhir + dua
                    // tombol aksi butuh ruang, di bawah itu kartu yang
                    // aksinya tetap tampil jelas tanpa geser horizontal.
                    if (constraints.maxWidth >= 1024) {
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

/// Tabel pelanggan layar lebar (web full-width).
///
/// Kolomnya selalu sama urutan dan rata kirinya — Nama Pelanggan,
/// Order Terakhir (tanggal Asia/Jakarta), Jarak Order (total hari
/// sejak order terakhir), Status (admin), lalu Aksi — supaya mata
/// gampang memindai ke bawah. Baris berselang-seling warna tipis,
/// tinggi baris seragam, dan tabel direntangkan selebar area konten
/// (tetap bisa digeser horizontal bila layar sempit).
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
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: minWidth),
          child: DataTable(
            showCheckboxColumn: false,
            headingRowHeight: 52,
            dataRowMinHeight: 64,
            dataRowMaxHeight: 76,
            horizontalMargin: 20,
            columnSpacing: 24,
            headingTextStyle: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurfaceVariant,
            ),
            border: TableBorder(
              horizontalInside: BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            columns: [
              const DataColumn(label: Text('Nama Pelanggan')),
              const DataColumn(label: Text('Order Terakhir')),
              const DataColumn(label: Text('Jarak Order')),
              if (isAdmin) const DataColumn(label: Text('Status')),
              if (isAdmin) const DataColumn(label: Text('Aksi')),
            ],
            rows: [
              for (final (index, c) in items.indexed)
                DataRow(
                  color: WidgetStatePropertyAll(
                    index.isOdd
                        ? colorScheme.surfaceContainerLow.withValues(
                            alpha: 0.55,
                          )
                        : Colors.transparent,
                  ),
                  onSelectChanged: (_) => onDetail(c),
                  cells: [
                    DataCell(
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 300),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: colorScheme.primaryContainer,
                              foregroundColor: colorScheme.onPrimaryContainer,
                              child: Text(
                                c.name.characters.first.toUpperCase(),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Text(
                                c.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        customerLastOrderDateLabel(c),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: c.hasOrdered
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: c.hasOrdered
                              ? colorScheme.onSurface
                              : colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    DataCell(CustomerLastOrderChip(customer: c)),
                    if (isAdmin)
                      DataCell(
                        c.isActive
                            ? StatusBadge.active(colorScheme)
                            : StatusBadge.inactive(colorScheme),
                      ),
                    if (isAdmin)
                      DataCell(
                        _CustomerActionButtons(
                          customer: c,
                          isBusy: isBusy,
                          onEdit: () => onEdit(c),
                          onToggleStatus: () => onToggleStatus(c),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kartu pelanggan mobile: baris nama + status/aksi di atas, lalu
/// kotak ringkasan order terakhir (tanggal + jarak hari) selebar
/// kartu di bawahnya, sama untuk semua pelanggan.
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
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: colorScheme.primaryContainer,
                    foregroundColor: colorScheme.onPrimaryContainer,
                    child: Text(
                      customer.name.characters.first.toUpperCase(),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      customer.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
                  ] else
                    Icon(
                      Icons.chevron_right_rounded,
                      color: colorScheme.onSurfaceVariant,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              CustomerLastOrderSummaryBox(customer: customer),
              if (isAdmin) ...[
                const SizedBox(height: 12),
                _CustomerActionButtons(
                  customer: customer,
                  isBusy: isBusy,
                  expand: true,
                  onEdit: onEdit,
                  onToggleStatus: onToggleStatus,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Dua tombol aksi pelanggan yang selalu tampil jelas dan sejajar:
/// Ubah di kiri, lalu Aktifkan/Nonaktifkan mengikuti status pelanggan
/// di kanan. Tanpa tombol Detail (baris/kartu tetap bisa diketuk untuk
/// membuka detail) dan tanpa menu titik tiga. Kedua tombol sama lebar
/// dan sama tinggi supaya simetris di tabel maupun kartu mobile.
class _CustomerActionButtons extends StatelessWidget {
  const _CustomerActionButtons({
    required this.customer,
    required this.isBusy,
    required this.onEdit,
    required this.onToggleStatus,
    this.expand = false,
  });

  final Customer customer;
  final bool isBusy;
  final VoidCallback? onEdit;
  final VoidCallback? onToggleStatus;

  /// `true` di kartu mobile: kedua tombol berbagi lebar kartu sama rata.
  /// `false` di tabel: lebar tetap yang sama untuk semua baris.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final editButton = OutlinedButton.icon(
      onPressed: isBusy ? null : onEdit,
      icon: const Icon(Icons.edit_outlined, size: 16),
      label: const Text('Ubah'),
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
    );
    final toggleButton = FilledButton.tonalIcon(
      onPressed: isBusy ? null : onToggleStatus,
      icon: Icon(
        customer.isActive
            ? Icons.person_off_outlined
            : Icons.person_outline_rounded,
        size: 16,
      ),
      label: Text(customer.isActive ? 'Nonaktifkan' : 'Aktifkan'),
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 40),
        backgroundColor: customer.isActive
            ? colorScheme.errorContainer
            : const Color(0xFFCCFBF1),
        foregroundColor: customer.isActive
            ? colorScheme.onErrorContainer
            : const Color(0xFF0F3D38),
      ),
    );

    if (expand) {
      return Row(
        children: [
          Expanded(child: editButton),
          const SizedBox(width: 10),
          Expanded(child: toggleButton),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(width: 140, child: editButton),
        const SizedBox(width: 10),
        SizedBox(width: 140, child: toggleButton),
      ],
    );
  }
}

/// Bilah pagination tiga kolom simetris: tombol Sebelumnya dan
/// Berikutnya sama lebar di kiri-kanan, info halaman di tengah.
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
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Expanded(
              flex: 2,
              child: OutlinedButton.icon(
                onPressed: !isLoading && hasPreviousPage ? onPrevious : null,
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                label: const Text('Sebelumnya'),
              ),
            ),
            Expanded(
              flex: 3,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Halaman $currentPage dari $lastPage',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '$total pelanggan',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 2,
              child: OutlinedButton.icon(
                onPressed: !isLoading && hasNextPage ? onNext : null,
                icon: const Icon(Icons.chevron_right_rounded, size: 18),
                iconAlignment: IconAlignment.end,
                label: const Text('Berikutnya'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
