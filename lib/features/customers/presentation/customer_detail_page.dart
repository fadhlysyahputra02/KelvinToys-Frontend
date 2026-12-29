import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/detail_label_value_row.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/status_badge.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/customers_repository.dart';
import '../domain/customer.dart';
import 'customer_detail_controller.dart';
import 'customer_last_order_widgets.dart';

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
        title: Text('$actionLabel Pelanggan?'),
        content: Text(
          nextActive
              ? 'Pelanggan "${customer.name}" akan diaktifkan kembali.'
              : 'Pelanggan "${customer.name}" akan dinonaktifkan. Penonaktifan '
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
      AppSnackBar.showError(failure.message, context: context);
    } finally {
      if (mounted) setState(() => _isUpdatingStatus = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final role = authState is AuthAuthenticated
        ? authState.user.role
        : UserRole.sales;
    final isAdmin = role == UserRole.administrator;
    final detailState = ref.watch(customerDetailControllerProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 720,
          onRefresh: () => ref
              .read(customerDetailControllerProvider.notifier)
              .loadDetail(widget.customerId),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Detail Pelanggan',
                onBack: () => context.canPop()
                    ? context.pop()
                    : context.go(AppRoutes.customersFor(role)),
              ),
              switch (detailState) {
                CustomerDetailLoading() => const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Memuat detail pelanggan...'),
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
                        FilledButton(
                          onPressed: () => ref
                              .read(customerDetailControllerProvider.notifier)
                              .loadDetail(widget.customerId),
                          child: const Text('Coba Lagi'),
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
                              child: Text(
                                customer.name,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (isAdmin)
                              customer.isActive
                                  ? StatusBadge.active(colorScheme)
                                  : StatusBadge.inactive(colorScheme),
                          ],
                        ),
                        const Divider(height: 28),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: colorScheme.outlineVariant.withValues(
                                alpha: 0.6,
                              ),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              DetailLabelValueRow(
                                label: 'Order Terakhir',
                                value: customer.hasOrdered
                                    ? customerLastOrderDateLabel(customer)
                                    : 'Belum pernah order',
                              ),
                              DetailLabelValueRow(
                                label: 'Jarak Order',
                                value:
                                    customerDaysSinceLastOrderLabel(customer) ??
                                    '—',
                                bottomPadding: 0,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Pelanggan langganan digunakan sebagai referensi resmi '
                          'pada pembuatan pesanan mendatang.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (isAdmin) ...[
                          const SizedBox(height: 20),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              FilledButton.icon(
                                onPressed: _isUpdatingStatus
                                    ? null
                                    : () async {
                                        final updated = await context
                                            .push<bool>(
                                              AppRoutes.adminCustomerEdit(
                                                customer.id,
                                              ),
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
                                label: const Text('Ubah Pelanggan'),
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
                                      ? 'Nonaktifkan Pelanggan'
                                      : 'Aktifkan Pelanggan',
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
            ],
          ),
        ),
      ),
    );
  }
}
