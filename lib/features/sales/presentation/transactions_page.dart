import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../data/sales_repository.dart';
import '../domain/sale.dart';

class TransactionsPage extends ConsumerStatefulWidget {
  const TransactionsPage({super.key});

  @override
  ConsumerState<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends ConsumerState<TransactionsPage> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  bool _isLoading = true;
  ApiFailure? _error;
  List<Sale> _items = const <Sale>[];
  PaginationMeta? _pagination;
  int _page = 1;
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => _load(page: 1));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({required int page}) async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated) return;
    final userId = auth.user.id;
    final epoch = ++_epoch;

    setState(() {
      _isLoading = true;
      _error = null;
      _page = page;
    });

    try {
      final res = await ref
          .read(salesRepositoryProvider)
          .fetchSales(page: page, perPage: 25, search: _searchController.text);
      final latestAuth = ref.read(authControllerProvider);
      if (!mounted ||
          epoch != _epoch ||
          latestAuth is! AuthAuthenticated ||
          latestAuth.user.id != userId) {
        return;
      }
      setState(() {
        _items = res.items;
        _pagination = res.pagination;
        _isLoading = false;
      });
    } on ApiFailure catch (failure) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _isLoading = false;
        _error = failure;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final isAdmin =
        authState is AuthAuthenticated &&
        authState.user.role == UserRole.administrator;
    final homePath = isAdmin ? '/admin' : '/sales';
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.go(homePath),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(isAdmin ? 'Semua Penjualan' : 'Penjualan Saya'),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            onPressed: _isLoading ? null : () => _load(page: _page),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1000,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    controller: _searchController,
                    decoration: const InputDecoration(
                      labelText: 'Cari nomor penjualan / customer',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) {
                      _debounce?.cancel();
                      _debounce = Timer(
                        const Duration(milliseconds: 400),
                        () => _load(page: 1),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (_isLoading && _items.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (_error != null)
                Card(
                  color: colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _error!.message,
                            style: TextStyle(
                              color: colorScheme.onErrorContainer,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => _load(page: _page),
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (_items.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Text('Belum ada transaksi penjualan.'),
                    ),
                  ),
                )
              else ...[
                ..._items.map(
                  (sale) => Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      onTap: () => context.push('/transactions/${sale.id}'),
                      title: Text(
                        sale.saleNumber,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.primary,
                        ),
                      ),
                      subtitle: Text(
                        'Customer: ${sale.displayCustomerName}'
                        '${sale.salesOwner != null ? ' • Sales: ${sale.salesOwner!.name}' : ''}'
                        ' • Metode: ${sale.payment.paymentMethod.displayLabel}',
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            DecimalPrice.formatIdr(sale.netTotal),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Text('Final'),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_pagination != null)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Halaman ${_pagination!.currentPage} / ${_pagination!.lastPage}',
                      ),
                      Row(
                        children: [
                          OutlinedButton(
                            onPressed: _pagination!.hasPreviousPage
                                ? () => _load(page: _page - 1)
                                : null,
                            child: const Text('Sebelumnya'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: _pagination!.hasNextPage
                                ? () => _load(page: _page + 1)
                                : null,
                            child: const Text('Berikutnya'),
                          ),
                        ],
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
