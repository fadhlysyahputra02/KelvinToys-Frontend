import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/customers_repository.dart';
import '../domain/customer.dart';
import 'customer_detail_controller.dart';

class CustomerDetailPage extends ConsumerStatefulWidget {
  const CustomerDetailPage({required this.customerId, super.key});

  final int customerId;

  @override
  ConsumerState<CustomerDetailPage> createState() => _CustomerDetailPageState();
}

class _CustomerDetailPageState extends ConsumerState<CustomerDetailPage> {
  bool _isUpdatingStatus = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref
            .read(customerDetailControllerProvider.notifier)
            .loadDetail(widget.customerId);
      }
    });
  }

  Future<void> _confirmToggleStatus(Customer customer) async {
    if (_isUpdatingStatus) return;
    final nextActive = !customer.isActive;
    final actionLabel = nextActive ? 'Aktifkan' : 'Nonaktifkan';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$actionLabel Customer?'),
        content: Text(
          nextActive
              ? 'Customer "${customer.name}" akan diaktifkan kembali.'
              : 'Customer "${customer.name}" akan dinonaktifkan. Penonaktifan '
                    'tidak menghapus histori.',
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

    setState(() => _isUpdatingStatus = true);
    try {
      final updated = await ref
          .read(customersRepositoryProvider)
          .updateCustomerStatus(
            id: customer.id,
            isActive: nextActive,
            version: customer.version,
          );
      if (!mounted) return;
      ref
          .read(customerDetailControllerProvider.notifier)
          .applyUpdatedCustomer(updated);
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
          title: const Text('Konflik Versi Data'),
          content: Text(failure.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Tutup'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Muat Ulang Data Terbaru'),
            ),
          ],
        ),
      );
      if (reload == true && mounted) {
        if (failure.currentProductJson != null) {
          ref
              .read(customerDetailControllerProvider.notifier)
              .applyUpdatedCustomer(
                Customer.fromJson(failure.currentProductJson),
              );
        } else {
          await ref
              .read(customerDetailControllerProvider.notifier)
              .loadDetail(widget.customerId);
        }
      }
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(failure.message),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isUpdatingStatus = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final isAdmin =
        authState is AuthAuthenticated &&
        authState.user.role == UserRole.administrator;
    final detailState = ref.watch(customerDetailControllerProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detail Customer'),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            onPressed: () => ref
                .read(customerDetailControllerProvider.notifier)
                .loadDetail(widget.customerId),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 640,
          child: switch (detailState) {
            CustomerDetailLoading() => const Card(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('Memuat detail customer...'),
                    ],
                  ),
                ),
              ),
            ),
            CustomerDetailError(:final failure) => Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 40,
                      color: colorScheme.error,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      failure.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.error,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(failure.message, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => ref
                          .read(customerDetailControllerProvider.notifier)
                          .loadDetail(widget.customerId),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Coba Lagi'),
                    ),
                  ],
                ),
              ),
            ),
            CustomerDetailLoaded(:final customer) => Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'ID: #${customer.id}',
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: colorScheme.primary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                customer.name,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isAdmin)
                          Chip(
                            label: Text(
                              customer.isActive ? 'Aktif' : 'Nonaktif',
                            ),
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
                    const Divider(height: 28),
                    Text(
                      'Customer langganan digunakan sebagai referensi resmi '
                      'pada pembuatan pesanan mendatang.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (isAdmin) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Versi Data: v${customer.version}',
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          FilledButton.icon(
                            onPressed: _isUpdatingStatus
                                ? null
                                : () async {
                                    final updated = await context.push<bool>(
                                      '/admin/customers/${customer.id}/edit',
                                    );
                                    if (updated == true && mounted) {
                                      ref
                                          .read(
                                            customerDetailControllerProvider
                                                .notifier,
                                          )
                                          .loadDetail(widget.customerId);
                                    }
                                  },
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('Ubah Customer'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _isUpdatingStatus
                                ? null
                                : () => _confirmToggleStatus(customer),
                            icon: Icon(
                              customer.isActive
                                  ? Icons.person_off_outlined
                                  : Icons.person_outline,
                            ),
                            label: Text(
                              customer.isActive
                                  ? 'Nonaktifkan Customer'
                                  : 'Aktifkan Customer',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          },
        ),
      ),
    );
  }
}
