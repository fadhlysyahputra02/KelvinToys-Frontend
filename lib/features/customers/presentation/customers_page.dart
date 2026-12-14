import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/customer.dart';
import 'customers_controller.dart';

class CustomersPage extends ConsumerStatefulWidget {
  const CustomersPage({super.key});

  @override
  ConsumerState<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends ConsumerState<CustomersPage> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref.read(customersControllerProvider.notifier).loadCustomers(page: 1);
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _confirmToggleStatus(Customer customer) async {
    final nextActive = !customer.isActive;
    final actionLabel = nextActive ? 'Aktifkan' : 'Nonaktifkan';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$actionLabel Customer?'),
        content: Text(
          nextActive
              ? 'Customer "${customer.name}" (ID #${customer.id}) akan '
                    'diaktifkan kembali.'
              : 'Customer "${customer.name}" (ID #${customer.id}) akan '
                    'dinonaktifkan. Penonaktifan tidak menghapus histori.',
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextActive
                ? 'Customer berhasil diaktifkan.'
                : 'Customer berhasil dinonaktifkan.',
          ),
        ),
      );
    } on VersionConflictFailure catch (failure) {
      if (!mounted) return;
      final reload = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Data Customer Sudah Diubah'),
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(failure.message),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final isAdmin =
        authState is AuthAuthenticated &&
        authState.user.role == UserRole.administrator;
    final state = ref.watch(customersControllerProvider);
    final controller = ref.read(customersControllerProvider.notifier);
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
        title: const Text('Customer Langganan'),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            onPressed: state.isLoading
                ? null
                : () => controller.loadCustomers(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: isAdmin
          ? FloatingActionButton.extended(
              onPressed: state.isSubmitting
                  ? null
                  : () async {
                      final changed = await context.push<bool>(
                        '/admin/customers/new',
                      );
                      if (changed == true && mounted) {
                        controller.loadCustomers(page: 1);
                      }
                    },
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Tambah Customer'),
            )
          : null,
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 880,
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
                        width: 320,
                        child: TextField(
                          controller: _searchController,
                          textInputAction: TextInputAction.search,
                          onChanged: controller.onSearchChanged,
                          onSubmitted: (value) => controller.loadCustomers(
                            page: 1,
                            searchQuery: value,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Cari nama customer...',
                            prefixIcon: const Icon(Icons.search),
                            border: const OutlineInputBorder(),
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
                        ),
                      ),
                      if (isAdmin)
                        SegmentedButton<bool?>(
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
                            controller.loadCustomers(
                              page: 1,
                              statusFilter: selection.first,
                              updateStatusFilter: true,
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (state.isLoading && !state.hasLoaded)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Memuat daftar customer...'),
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
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Text('Belum ada customer yang sesuai pencarian.'),
                    ),
                  ),
                )
              else if (state.items.isNotEmpty) ...[
                if (state.isLoading) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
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
                  const SizedBox(height: 12),
                ],
                ...state.items.map(
                  (customer) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _CustomerListCard(
                      customer: customer,
                      isAdmin: isAdmin,
                      isBusy: state.isSubmitting,
                      onTap: () async {
                        final changed = await context.push<bool>(
                          '/customers/${customer.id}',
                        );
                        if (changed == true && mounted) {
                          controller.loadCustomers();
                        }
                      },
                      onEdit: isAdmin
                          ? () async {
                              final changed = await context.push<bool>(
                                '/admin/customers/${customer.id}/edit',
                              );
                              if (changed == true && mounted) {
                                controller.loadCustomers();
                              }
                            }
                          : null,
                      onToggleStatus: isAdmin
                          ? () => _confirmToggleStatus(customer)
                          : null,
                    ),
                  ),
                ),
                if (state.pagination != null)
                  _CustomersPaginationBar(
                    currentPage: state.pagination!.currentPage,
                    lastPage: state.pagination!.lastPage,
                    total: state.pagination!.total,
                    hasPreviousPage: state.pagination!.hasPreviousPage,
                    hasNextPage: state.pagination!.hasNextPage,
                    isLoading: state.isLoading,
                    onPrevious: () => controller.loadCustomers(
                      page: state.pagination!.currentPage - 1,
                    ),
                    onNext: () => controller.loadCustomers(
                      page: state.pagination!.currentPage + 1,
                    ),
                  ),
              ],
              const SizedBox(height: 72),
            ],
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
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          customer.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'ID: #${customer.id}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isAdmin)
                    Chip(
                      label: Text(customer.isActive ? 'Aktif' : 'Nonaktif'),
                      backgroundColor: customer.isActive
                          ? colorScheme.primaryContainer
                          : colorScheme.errorContainer,
                      labelStyle: TextStyle(
                        color: customer.isActive
                            ? colorScheme.onPrimaryContainer
                            : colorScheme.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              if (isAdmin) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: isBusy ? null : onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Ubah'),
                    ),
                    OutlinedButton.icon(
                      onPressed: isBusy ? null : onToggleStatus,
                      icon: Icon(
                        customer.isActive
                            ? Icons.person_off_outlined
                            : Icons.person_outline,
                        size: 18,
                      ),
                      label: Text(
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
            Text('Halaman $currentPage dari $lastPage ($total customer)'),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  onPressed: !isLoading && hasPreviousPage ? onPrevious : null,
                  child: const Text('Sebelumnya'),
                ),
                const SizedBox(width: 8),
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
