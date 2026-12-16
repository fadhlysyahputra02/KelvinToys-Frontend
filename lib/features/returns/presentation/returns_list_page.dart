import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../data/returns_repository.dart';
import '../domain/sales_return.dart';

class ReturnsListPage extends ConsumerStatefulWidget {
  const ReturnsListPage({
    this.queryParameters = const <String, String>{},
    super.key,
  });

  final Map<String, String> queryParameters;

  @override
  ConsumerState<ReturnsListPage> createState() => _ReturnsListPageState();
}

class _ReturnsListPageState extends ConsumerState<ReturnsListPage> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  List<SalesReturn> _items = const <SalesReturn>[];
  PaginationMeta? _pagination;
  int _currentPage = 1;
  String _searchQuery = '';
  ReturnInspectionStatus? _inspectionFilter;
  ReturnRefundStatus? _refundFilter;

  bool _isLoading = true;
  bool _isRefreshing = false;
  ApiFailure? _error;
  int _requestEpoch = 0;
  int? _activeUserId;

  @override
  void initState() {
    super.initState();
    final auth = ref.read(authControllerProvider);
    _activeUserId = auth is AuthAuthenticated ? auth.user.id : null;
    final initialPage = int.tryParse(widget.queryParameters['page'] ?? '') ?? 1;
    _refundFilter = switch (widget.queryParameters['refund']?.toLowerCase()) {
      'pending' => ReturnRefundStatus.pending,
      'settled' => ReturnRefundStatus.settled,
      'not_required' => ReturnRefundStatus.notRequired,
      _ => null,
    };
    _inspectionFilter = switch (widget.queryParameters['inspection']
        ?.toLowerCase()) {
      'pending' => ReturnInspectionStatus.pending,
      'partial' => ReturnInspectionStatus.partial,
      'completed' => ReturnInspectionStatus.completed,
      _ => null,
    };
    Future.microtask(() => _load(page: initialPage < 1 ? 1 : initialPage));
  }

  void _syncUrlQuery(UserRole role, int page) {
    final params = <String, String>{};
    if (_refundFilter != null) {
      params['refund'] = switch (_refundFilter!) {
        ReturnRefundStatus.pending => 'pending',
        ReturnRefundStatus.settled => 'settled',
        ReturnRefundStatus.notRequired => 'not_required',
      };
    }
    if (_inspectionFilter != null) {
      params['inspection'] = _inspectionFilter!.name;
    }
    if (page > 1) {
      params['page'] = '$page';
    }
    final uri = Uri(
      path: AppRoutes.returnsFor(role),
      queryParameters: params.isEmpty ? null : params,
    );
    context.go(uri.toString());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _resetForUserSwitch(int? nextUserId) {
    _requestEpoch++;
    _activeUserId = nextUserId;
    _items = const <SalesReturn>[];
    _pagination = null;
    _error = null;
    _isLoading = true;
    _isRefreshing = false;
  }

  Future<void> _load({required int page, bool keepExisting = false}) async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated) {
      return;
    }
    final userId = auth.user.id;
    final isAdmin = auth.user.role == UserRole.administrator;
    final epoch = ++_requestEpoch;

    setState(() {
      _currentPage = page;
      _error = null;
      if (keepExisting && _items.isNotEmpty) {
        _isRefreshing = true;
      } else {
        _isLoading = true;
      }
    });

    try {
      final result = await ref
          .read(returnsRepositoryProvider)
          .fetchReturns(
            page: page,
            inspectionStatus: _inspectionFilter,
            refundStatus: _refundFilter,
            search: _searchQuery,
            includeAdminCostFields: isAdmin,
          );
      final latestAuth = ref.read(authControllerProvider);
      if (!mounted ||
          epoch != _requestEpoch ||
          latestAuth is! AuthAuthenticated ||
          latestAuth.user.id != userId) {
        return;
      }
      setState(() {
        _items = result.items;
        _pagination = result.pagination;
        _isLoading = false;
        _isRefreshing = false;
      });
    } on ApiFailure catch (failure) {
      final latestAuth = ref.read(authControllerProvider);
      if (!mounted ||
          epoch != _requestEpoch ||
          latestAuth is! AuthAuthenticated ||
          latestAuth.user.id != userId) {
        return;
      }
      setState(() {
        _error = failure;
        _isLoading = false;
        _isRefreshing = false;
      });
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      final trimmed = value.trim();
      if (trimmed == _searchQuery) return;
      _searchQuery = trimmed;
      _load(page: 1, keepExisting: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      if (next is! AuthAuthenticated) {
        _resetForUserSwitch(null);
        return;
      }
      if (_activeUserId != null && _activeUserId != next.user.id) {
        _resetForUserSwitch(next.user.id);
        _load(page: 1);
      } else {
        _activeUserId = next.user.id;
      }
    });

    final auth = ref.watch(authControllerProvider);
    final role = auth is AuthAuthenticated ? auth.user.role : UserRole.sales;
    final isAdmin = role == UserRole.administrator;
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
                title: isAdmin
                    ? 'Daftar Retur Penjualan'
                    : 'Ringkasan Retur Saya',
                onBack: () => context.go(AppRoutes.homeFor(role)),
                backTooltip: 'Kembali ke Beranda',
                actions: [
                  IconButton(
                    onPressed: _isLoading || _isRefreshing
                        ? null
                        : () => _load(page: _currentPage, keepExisting: true),
                    tooltip: 'Muat ulang',
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              _buildFiltersCard(theme, role),
              if (_isRefreshing) const LinearProgressIndicator(minHeight: 3),
              const SizedBox(height: 12),
              if (_error != null && _items.isEmpty)
                _buildErrorCard(theme, colorScheme)
              else if (_isLoading && _items.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_items.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      children: [
                        Icon(
                          Icons.assignment_return_outlined,
                          size: 48,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Belum ada data retur sesuai filter.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: MaterialBanner(
                      content: Text(_error!.message),
                      actions: [
                        TextButton(
                          onPressed: () =>
                              _load(page: _currentPage, keepExisting: true),
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                ..._items.map(
                  (item) => _buildReturnCard(item, role, theme, colorScheme),
                ),
                if (_pagination != null) _buildPaginationBar(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFiltersCard(ThemeData theme, UserRole role) {
    return Card(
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
                decoration: InputDecoration(
                  labelText: 'Cari no. retur / penjualan / pelanggan',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchController.text.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _searchController.clear();
                            _onSearchChanged('');
                          },
                          icon: const Icon(Icons.clear),
                        ),
                ),
              ),
            ),
            SizedBox(
              width: 240,
              child: DropdownButtonFormField<ReturnRefundStatus?>(
                initialValue: _refundFilter,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Status Pengembalian Uang',
                ),
                items: const [
                  DropdownMenuItem(
                    value: null,
                    child: Text(
                      'Semua Status',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: ReturnRefundStatus.pending,
                    child: Text(
                      'Menunggu Pengembalian Uang',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: ReturnRefundStatus.settled,
                    child: Text(
                      'Pengembalian Uang Dicatat',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: ReturnRefundStatus.notRequired,
                    child: Text(
                      'Tidak Perlu Pengembalian Uang',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                onChanged: (value) {
                  setState(() => _refundFilter = value);
                  _load(page: 1, keepExisting: false);
                  _syncUrlQuery(role, 1);
                },
              ),
            ),
            SizedBox(
              width: 240,
              child: DropdownButtonFormField<ReturnInspectionStatus?>(
                initialValue: _inspectionFilter,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Status Pemeriksaan',
                ),
                items: const [
                  DropdownMenuItem(
                    value: null,
                    child: Text(
                      'Semua Status',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: ReturnInspectionStatus.pending,
                    child: Text(
                      'Menunggu Pemeriksaan',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: ReturnInspectionStatus.partial,
                    child: Text(
                      'Sebagian Diperiksa',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: ReturnInspectionStatus.completed,
                    child: Text(
                      'Selesai Diperiksa',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                onChanged: (value) {
                  setState(() => _inspectionFilter = value);
                  _load(page: 1, keepExisting: false);
                  _syncUrlQuery(role, 1);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReturnCard(
    SalesReturn item,
    UserRole role,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final createdStr = item.createdAt != null
        ? item.createdAt!.toLocal().toString().split('.').first
        : '-';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          await context.push(AppRoutes.returnDetailFor(role, item.id));
          if (mounted) {
            _load(page: _currentPage, keepExisting: true);
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.returnNumber,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Text(
                    DecimalPrice.formatIdr(item.refundDue),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text('Pelanggan: ${item.customerName}'),
              Text(
                'Ref. Penjualan: ${item.saleNumber} • Tanggal: $createdStr',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _StatusBadge(
                    label:
                        'Pengembalian uang: ${item.refundStatus.displayLabel}',
                    isDone:
                        item.refundStatus == ReturnRefundStatus.settled ||
                        item.refundStatus == ReturnRefundStatus.notRequired,
                    colorScheme: colorScheme,
                  ),
                  _StatusBadge(
                    label: 'Inspeksi: ${item.inspectionStatus.displayLabel}',
                    isDone:
                        item.inspectionStatus ==
                        ReturnInspectionStatus.completed,
                    colorScheme: colorScheme,
                  ),
                  _StatusBadge(
                    label: item.overallStatus == ReturnOverallStatus.completed
                        ? 'Retur Selesai'
                        : 'Retur Terbuka',
                    isDone: item.overallStatus == ReturnOverallStatus.completed,
                    colorScheme: colorScheme,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorCard(ThemeData theme, ColorScheme colorScheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.error_outline, size: 42, color: colorScheme.error),
            const SizedBox(height: 10),
            Text(
              _error!.title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(_error!.message, textAlign: TextAlign.center),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => _load(page: _currentPage),
              icon: const Icon(Icons.refresh),
              label: const Text('Coba Lagi'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaginationBar() {
    final p = _pagination!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Halaman ${p.currentPage} dari ${p.lastPage} (${p.total} retur)',
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: p.currentPage > 1 && !_isLoading && !_isRefreshing
                    ? () => _load(page: p.currentPage - 1, keepExisting: true)
                    : null,
                child: const Text('Sebelumnya'),
              ),
              OutlinedButton(
                onPressed:
                    p.currentPage < p.lastPage && !_isLoading && !_isRefreshing
                    ? () => _load(page: p.currentPage + 1, keepExisting: true)
                    : null,
                child: const Text('Berikutnya'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.label,
    required this.isDone,
    required this.colorScheme,
  });

  final String label;
  final bool isDone;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isDone
            ? colorScheme.secondaryContainer
            : colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: isDone
              ? colorScheme.secondary.withValues(alpha: 0.35)
              : colorScheme.outlineVariant,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isDone ? Icons.check_circle_outline : Icons.schedule,
            size: 14,
            color: isDone
                ? colorScheme.onSecondaryContainer
                : colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDone
                    ? colorScheme.onSecondaryContainer
                    : colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
