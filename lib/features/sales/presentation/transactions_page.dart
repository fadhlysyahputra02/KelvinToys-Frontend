import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/status_badge.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../data/sales_repository.dart';
import '../domain/sale.dart';

class TransactionsPage extends ConsumerStatefulWidget {
  const TransactionsPage({
    this.queryParameters = const <String, String>{},
    super.key,
  });

  final Map<String, String> queryParameters;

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
    final initialPage = int.tryParse(widget.queryParameters['page'] ?? '') ?? 1;
    Future.microtask(() => _load(page: initialPage < 1 ? 1 : initialPage));
  }

  void _syncPageQuery(UserRole role, int page) {
    final uri = Uri(
      path: AppRoutes.transactionsFor(role),
      queryParameters: page > 1 ? <String, String>{'page': '$page'} : null,
    );
    context.go(uri.toString());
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
    final role = authState is AuthAuthenticated
        ? authState.user.role
        : UserRole.sales;
    final isAdmin = role == UserRole.administrator;
    final homePath = AppRoutes.homeFor(role);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1080,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: isAdmin ? 'Semua Penjualan' : 'Penjualan Saya',
                onBack: () => context.go(homePath),
                backTooltip: 'Kembali ke Beranda',
                actions: [
                  IconButton(
                    tooltip: 'Muat Ulang',
                    onPressed: _isLoading ? null : () => _load(page: _page),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    controller: _searchController,
                    decoration: const InputDecoration(
                      labelText: 'Cari nomor penjualan / pelanggan',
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
                    child: InkWell(
                      onTap: () =>
                          context.push(AppRoutes.saleDetailFor(role, sale.id)),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 640),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    sale.saleNumber,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.bold,
                                          color: colorScheme.primary,
                                        ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Pelanggan: ${sale.displayCustomerName}'
                                    '${sale.salesOwner != null ? ' • Sales: ${sale.salesOwner!.name}' : ''}'
                                    ' • Metode: ${sale.payment.paymentMethod.displayLabel}',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  DecimalPrice.formatIdr(sale.netTotal),
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                StatusBadge(
                                  label: 'Final',
                                  icon: Icons.check_circle_outline,
                                  backgroundColor: const Color(0xFFCCFBF1),
                                  foregroundColor: const Color(0xFF0F3D38),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (_pagination != null)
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
                            'Halaman ${_pagination!.currentPage} / ${_pagination!.lastPage}',
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton(
                                onPressed: _pagination!.hasPreviousPage
                                    ? () {
                                        final target = _page - 1;
                                        _load(page: target);
                                        _syncPageQuery(role, target);
                                      }
                                    : null,
                                child: const Text('Sebelumnya'),
                              ),
                              OutlinedButton(
                                onPressed: _pagination!.hasNextPage
                                    ? () {
                                        final target = _page + 1;
                                        _load(page: target);
                                        _syncPageQuery(role, target);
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
              ],
            ],
          ),
        ),
      ),
    );
  }
}
