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
import '../../returns/domain/sales_return.dart';
import '../../sales/domain/sale.dart';
import '../../sales_management/data/sales_management_repository.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../data/reports_repository.dart';
import '../domain/report_models.dart';

enum _DatePreset {
  currentMonth,
  today,
  custom;

  String get label => switch (this) {
    _DatePreset.currentMonth => 'Bulan Ini',
    _DatePreset.today => 'Hari Ini',
    _DatePreset.custom => 'Rentang Tanggal',
  };
}

enum _ReportTab {
  trends,
  bySales,
  byProduct,
  salesDetail,
  returnsDetail;

  String get label => switch (this) {
    _ReportTab.trends => 'Tren',
    _ReportTab.bySales => 'Per Sales',
    _ReportTab.byProduct => 'Per Produk',
    _ReportTab.salesDetail => 'Detail Penjualan',
    _ReportTab.returnsDetail => 'Detail Retur',
  };
}

class AdminReportsPage extends ConsumerStatefulWidget {
  const AdminReportsPage({
    this.queryParameters = const <String, String>{},
    super.key,
  });

  final Map<String, String> queryParameters;

  @override
  ConsumerState<AdminReportsPage> createState() => _AdminReportsPageState();
}

class _AdminReportsPageState extends ConsumerState<AdminReportsPage> {
  _DatePreset _draftPreset = _DatePreset.currentMonth;
  String? _draftDateFrom;
  String? _draftDateTo;
  ReportGrouping _draftGrouping = ReportGrouping.day;
  int? _draftSalesId;

  _DatePreset _appliedPreset = _DatePreset.currentMonth;
  String? _appliedDateFrom;
  String? _appliedDateTo;
  ReportGrouping _appliedGrouping = ReportGrouping.day;
  int? _appliedSalesId;
  String? _businessTodayYmd;

  bool get _hasPendingFilterChanges =>
      _draftPreset != _appliedPreset ||
      _draftDateFrom != _appliedDateFrom ||
      _draftDateTo != _appliedDateTo ||
      _draftGrouping != _appliedGrouping ||
      _draftSalesId != _appliedSalesId;

  _ReportTab _activeTab = _ReportTab.trends;
  String _productSortBy = 'net_sales';
  String _productSortDir = 'desc';

  List<UserAccount> _salesUsers = const <UserAccount>[];
  ReportSummaryData? _summary;
  DateTime? _lastFetchedAt;
  List<ReportTrendPoint> _trends = const <ReportTrendPoint>[];
  List<ReportSalesBreakdownRow> _bySales = const <ReportSalesBreakdownRow>[];
  ReportProductPageResult? _byProduct;
  SalePageResult? _salesDetail;
  ReturnPageResult? _returnsDetail;

  bool _isLoadingSummary = true;
  bool _isRefreshingSummary = false;
  ApiFailure? _summaryError;

  bool _isLoadingTab = true;
  ApiFailure? _tabError;

  int _summaryEpoch = 0;
  int _tabEpoch = 0;
  int? _activeUserId;

  @override
  void initState() {
    super.initState();
    final auth = ref.read(authControllerProvider);
    _activeUserId = auth is AuthAuthenticated ? auth.user.id : null;
    final presetParam = widget.queryParameters['preset'];
    if (presetParam == 'today') {
      _draftPreset = _DatePreset.today;
      _appliedPreset = _DatePreset.today;
    } else if (presetParam == 'custom') {
      _draftPreset = _DatePreset.custom;
      _appliedPreset = _DatePreset.custom;
      _draftDateFrom = widget.queryParameters['from'];
      _appliedDateFrom = _draftDateFrom;
      _draftDateTo = widget.queryParameters['to'];
      _appliedDateTo = _draftDateTo;
    }
    final groupParam = widget.queryParameters['group'];
    if (groupParam == 'month') {
      _draftGrouping = ReportGrouping.month;
      _appliedGrouping = ReportGrouping.month;
    }
    final salesParam = int.tryParse(widget.queryParameters['sales'] ?? '');
    if (salesParam != null && salesParam > 0) {
      _draftSalesId = salesParam;
      _appliedSalesId = salesParam;
    }
    _activeTab = switch (widget.queryParameters['tab']) {
      'sales' => _ReportTab.bySales,
      'product' => _ReportTab.byProduct,
      'sales_detail' => _ReportTab.salesDetail,
      'returns_detail' => _ReportTab.returnsDetail,
      _ => _ReportTab.trends,
    };
    Future.microtask(() {
      _loadSalesOptions();
      _applyAndFetch(isSameFilterRefresh: false);
    });
  }

  void _clearAllState(int? nextUserId) {
    _summaryEpoch++;
    _tabEpoch++;
    _activeUserId = nextUserId;
    _salesUsers = const <UserAccount>[];
    _summary = null;
    _lastFetchedAt = null;
    _trends = const <ReportTrendPoint>[];
    _bySales = const <ReportSalesBreakdownRow>[];
    _byProduct = null;
    _salesDetail = null;
    _returnsDetail = null;
    _summaryError = null;
    _tabError = null;
    _isLoadingSummary = true;
    _isRefreshingSummary = false;
    _isLoadingTab = true;
  }

  Future<void> _loadSalesOptions() async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated) return;
    final userId = auth.user.id;
    try {
      final result = await ref
          .read(salesManagementRepositoryProvider)
          .fetchSales(page: 1, perPage: 100);
      final latest = ref.read(authControllerProvider);
      if (!mounted ||
          latest is! AuthAuthenticated ||
          latest.user.id != userId) {
        return;
      }
      setState(() => _salesUsers = result.items);
    } on ApiFailure {
      // Sales dropdown is optional enhancement; filter still works without it.
    }
  }

  String _formatDateYmd(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  void _onPresetChanged(_DatePreset preset) {
    setState(() {
      _draftPreset = preset;
      if (preset == _DatePreset.currentMonth) {
        _draftDateFrom = null;
        _draftDateTo = null;
      } else if (preset == _DatePreset.today) {
        final todayStr = _businessTodayYmd ?? _formatDateYmd(DateTime.now());
        _draftDateFrom = todayStr;
        _draftDateTo = todayStr;
      } else {
        _draftDateFrom ??=
            _summary?.metadata.dateFrom != null &&
                _summary!.metadata.dateFrom != '-'
            ? _summary!.metadata.dateFrom
            : _formatDateYmd(DateTime.now());
        _draftDateTo ??=
            _summary?.metadata.dateTo != null &&
                _summary!.metadata.dateTo != '-'
            ? _summary!.metadata.dateTo
            : _formatDateYmd(DateTime.now());
      }
    });
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final now = DateTime.now();
    final initialText = isFrom ? _draftDateFrom : _draftDateTo;
    final initialDate =
        (initialText != null ? DateTime.tryParse(initialText) : null) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _draftPreset = _DatePreset.custom;
      final formatted = _formatDateYmd(picked);
      if (isFrom) {
        _draftDateFrom = formatted;
      } else {
        _draftDateTo = formatted;
      }
    });
  }

  Future<void> _applyAndFetch({required bool isSameFilterRefresh}) async {
    final filterChanged =
        _appliedPreset != _draftPreset ||
        _appliedDateFrom != _draftDateFrom ||
        _appliedDateTo != _draftDateTo ||
        _appliedGrouping != _draftGrouping ||
        _appliedSalesId != _draftSalesId;

    _appliedPreset = _draftPreset;
    _appliedDateFrom = _draftDateFrom;
    _appliedDateTo = _draftDateTo;
    _appliedGrouping = _draftGrouping;
    _appliedSalesId = _draftSalesId;

    await Future.wait([
      _fetchSummary(keepExisting: isSameFilterRefresh && !filterChanged),
      _fetchActiveTab(
        page: 1,
        keepExisting: isSameFilterRefresh && !filterChanged,
      ),
    ]);
  }

  Future<void> _fetchSummary({required bool keepExisting}) async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated) return;
    final userId = auth.user.id;
    final epoch = ++_summaryEpoch;

    setState(() {
      _summaryError = null;
      if (keepExisting && _summary != null) {
        _isRefreshingSummary = true;
      } else {
        _summary = null;
        _isLoadingSummary = true;
        _isRefreshingSummary = false;
      }
    });

    try {
      final data = await ref
          .read(reportsRepositoryProvider)
          .fetchSummary(
            dateFrom: _appliedDateFrom,
            dateTo: _appliedDateTo,
            salesId: _appliedSalesId,
          );
      final latest = ref.read(authControllerProvider);
      if (!mounted ||
          epoch != _summaryEpoch ||
          latest is! AuthAuthenticated ||
          latest.user.id != userId) {
        return;
      }
      setState(() {
        _summary = data;
        if (data.metadata.generatedAtBusinessDate != null) {
          _businessTodayYmd = data.metadata.generatedAtBusinessDate;
        } else if (_appliedPreset == _DatePreset.currentMonth &&
            data.metadata.dateTo != '-') {
          _businessTodayYmd = data.metadata.dateTo;
        }
        _lastFetchedAt = DateTime.now();
        _isLoadingSummary = false;
        _isRefreshingSummary = false;
      });
    } on ApiFailure catch (failure) {
      final latest = ref.read(authControllerProvider);
      if (!mounted ||
          epoch != _summaryEpoch ||
          latest is! AuthAuthenticated ||
          latest.user.id != userId) {
        return;
      }
      setState(() {
        _summaryError = failure;
        _isLoadingSummary = false;
        _isRefreshingSummary = false;
      });
    }
  }

  Future<void> _fetchActiveTab({
    required int page,
    bool keepExisting = false,
  }) async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated) return;
    final userId = auth.user.id;
    final epoch = ++_tabEpoch;
    final tab = _activeTab;

    setState(() {
      _tabError = null;
      if (!keepExisting) {
        if (tab == _ReportTab.trends) _trends = const <ReportTrendPoint>[];
        if (tab == _ReportTab.bySales) {
          _bySales = const <ReportSalesBreakdownRow>[];
        }
        if (tab == _ReportTab.byProduct) _byProduct = null;
        if (tab == _ReportTab.salesDetail) _salesDetail = null;
        if (tab == _ReportTab.returnsDetail) _returnsDetail = null;
      }
      _isLoadingTab = true;
    });

    try {
      final repo = ref.read(reportsRepositoryProvider);
      switch (tab) {
        case _ReportTab.trends:
          final list = await repo.fetchTrends(
            dateFrom: _appliedDateFrom,
            dateTo: _appliedDateTo,
            grouping: _appliedGrouping,
            salesId: _appliedSalesId,
          );
          if (!_isValidTabResponse(epoch, userId)) return;
          setState(() {
            _trends = list;
            _isLoadingTab = false;
          });
          break;
        case _ReportTab.bySales:
          final list = await repo.fetchBySales(
            dateFrom: _appliedDateFrom,
            dateTo: _appliedDateTo,
            salesId: _appliedSalesId,
          );
          if (!_isValidTabResponse(epoch, userId)) return;
          setState(() {
            _bySales = list;
            _isLoadingTab = false;
          });
          break;
        case _ReportTab.byProduct:
          final res = await repo.fetchByProduct(
            dateFrom: _appliedDateFrom,
            dateTo: _appliedDateTo,
            salesId: _appliedSalesId,
            page: page,
            sortBy: _productSortBy,
            sortDir: _productSortDir,
          );
          if (!_isValidTabResponse(epoch, userId)) return;
          setState(() {
            _byProduct = res;
            _isLoadingTab = false;
          });
          break;
        case _ReportTab.salesDetail:
          final res = await repo.fetchSalesDetail(
            dateFrom: _appliedDateFrom,
            dateTo: _appliedDateTo,
            salesId: _appliedSalesId,
            page: page,
          );
          if (!_isValidTabResponse(epoch, userId)) return;
          setState(() {
            _salesDetail = res;
            _isLoadingTab = false;
          });
          break;
        case _ReportTab.returnsDetail:
          final res = await repo.fetchReturnsDetail(
            dateFrom: _appliedDateFrom,
            dateTo: _appliedDateTo,
            salesId: _appliedSalesId,
            page: page,
          );
          if (!_isValidTabResponse(epoch, userId)) return;
          setState(() {
            _returnsDetail = res;
            _isLoadingTab = false;
          });
          break;
      }
    } on ApiFailure catch (failure) {
      if (!_isValidTabResponse(epoch, userId)) return;
      setState(() {
        _tabError = failure;
        _isLoadingTab = false;
      });
    }
  }

  bool _isValidTabResponse(int epoch, int userId) {
    final latest = ref.read(authControllerProvider);
    return mounted &&
        epoch == _tabEpoch &&
        latest is AuthAuthenticated &&
        latest.user.id == userId;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      if (next is! AuthAuthenticated) {
        _clearAllState(null);
        return;
      }
      if (_activeUserId != null && _activeUserId != next.user.id) {
        _clearAllState(next.user.id);
        _loadSalesOptions();
        _applyAndFetch(isSameFilterRefresh: false);
      } else {
        _activeUserId = next.user.id;
      }
    });

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1160,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Laporan Penjualan & Laba Kotor',
                onBack: () => context.go(AppRoutes.adminHome),
                backTooltip: 'Kembali ke Beranda',
                actions: [
                  IconButton(
                    tooltip: 'Muat Ulang',
                    onPressed: _isLoadingSummary || _isRefreshingSummary
                        ? null
                        : () => _applyAndFetch(isSameFilterRefresh: true),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              _buildFilterCard(theme),
              if (_isRefreshingSummary)
                const LinearProgressIndicator(minHeight: 3),
              const SizedBox(height: 12),
              if (_isLoadingSummary && _summary == null)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_summaryError != null && _summary == null)
                _buildErrorCard(
                  _summaryError!,
                  () => _applyAndFetch(isSameFilterRefresh: false),
                  theme,
                  colorScheme,
                )
              else if (_summary != null) ...[
                if (_summaryError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: MaterialBanner(
                      content: Text(_summaryError!.message),
                      actions: [
                        TextButton(
                          onPressed: () =>
                              _applyAndFetch(isSameFilterRefresh: true),
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                _buildMetadataBanner(_summary!.metadata, theme, colorScheme),
                const SizedBox(height: 12),
                _buildProfitSummaryCard(_summary!, theme, colorScheme),
                const SizedBox(height: 12),
                _buildMovementsAndPendingCard(_summary!, theme, colorScheme),
                const SizedBox(height: 12),
                _buildDateExplanationCard(theme, colorScheme),
                const SizedBox(height: 12),
                _buildTabSection(theme, colorScheme),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<_DatePreset>(
                  segments: _DatePreset.values
                      .map((p) => ButtonSegment(value: p, label: Text(p.label)))
                      .toList(growable: false),
                  selected: {_draftPreset},
                  onSelectionChanged: (s) => _onPresetChanged(s.first),
                ),
                if (_draftPreset == _DatePreset.custom) ...[
                  OutlinedButton.icon(
                    onPressed: () => _pickDate(isFrom: true),
                    icon: const Icon(Icons.calendar_today, size: 16),
                    label: Text('Dari: ${_draftDateFrom ?? '-'}'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _pickDate(isFrom: false),
                    icon: const Icon(Icons.calendar_today, size: 16),
                    label: Text('Sampai: ${_draftDateTo ?? '-'}'),
                  ),
                ],
                SizedBox(
                  width: 150,
                  child: DropdownButtonFormField<ReportGrouping>(
                    initialValue: _draftGrouping,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Pengelompokan',
                      isDense: true,
                    ),
                    items: ReportGrouping.values
                        .map(
                          (g) => DropdownMenuItem(
                            value: g,
                            child: Text(g.displayLabel),
                          ),
                        )
                        .toList(growable: false),
                    onChanged: (v) {
                      if (v != null) setState(() => _draftGrouping = v);
                    },
                  ),
                ),
                SizedBox(
                  width: 210,
                  child: DropdownButtonFormField<int?>(
                    initialValue: _draftSalesId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Filter Sales',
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
                    onChanged: (v) => setState(() => _draftSalesId = v),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _applyAndFetch(isSameFilterRefresh: false),
                  icon: const Icon(Icons.filter_alt_outlined),
                  label: const Text('Terapkan'),
                ),
              ],
            ),
            if (_hasPendingFilterChanges) ...[
              const SizedBox(height: 10),
              Text(
                'Pilihan filter berubah. Tekan Terapkan untuk memperbarui laporan.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMetadataBanner(
    ReportMetadata meta,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final fetchedStr = _lastFetchedAt != null
        ? _lastFetchedAt!.toLocal().toString().split('.').first
        : '-';
    return Card(
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            Text(
              'Periode: ${formatIndonesianDateRangeYmd(meta.dateFrom, meta.dateTo)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text('Timezone bisnis: ${meta.businessTimezone}'),
            Text('Terakhir diperbarui: $fetchedStr'),
          ],
        ),
      ),
    );
  }

  Widget _buildProfitSummaryCard(
    ReportSummaryData data,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final p = data.profitSummary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ringkasan Penjualan & Laba Kotor',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _MetricTile(
                  label: 'Transaksi penjualan',
                  rawDisplayText: p.salesCount == null
                      ? '—'
                      : '${p.salesCount} transaksi',
                ),
                _MetricTile(
                  label: 'Dokumen retur',
                  rawDisplayText: p.returnCount == null
                      ? '—'
                      : '${p.returnCount} dokumen',
                ),
                _MetricTile(
                  label: 'Barang terjual',
                  rawDisplayText: p.pcsSold == null ? '—' : '${p.pcsSold} pcs',
                ),
                _MetricTile(
                  label: 'Barang dikembalikan',
                  rawDisplayText: p.pcsReturned == null
                      ? '—'
                      : '${p.pcsReturned} pcs',
                ),
                if (p.netPcs != null)
                  _MetricTile(
                    label: 'Jumlah terjual bersih',
                    rawDisplayText: '${p.netPcs} pcs',
                    isNegativeValue: p.netPcs! < 0,
                  ),
              ],
            ),
            if (p.hasMissingCounts) ...[
              const SizedBox(height: 8),
              Text(
                'Sebagian data jumlah transaksi/barang belum tersedia dari server (ditampilkan —).',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (p.netPcs != null) ...[
              const SizedBox(height: 6),
              Text(
                'Retur dihitung pada tanggal retur dicatat sehingga jumlah terjual bersih dapat bernilai negatif.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const Divider(height: 24),
            const SizedBox(height: 12),
            Text(
              'Ringkasan Utama',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _MetricTile(
                  label: 'Penjualan Bersih',
                  decimalValue: p.netSales,
                  emphasize: true,
                ),
                _MetricTile(
                  label: 'Modal Bersih Barang Terjual',
                  decimalValue: p.netCogs,
                  emphasize: true,
                ),
                _MetricTile(
                  label: 'Laba Kotor',
                  decimalValue: p.grossProfit,
                  emphasize: true,
                ),
              ],
            ),
            const Divider(height: 24),
            Text(
              'Rincian Perhitungan',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _MetricTile(
                  label: 'Penjualan sebelum diskon',
                  decimalValue: p.grossSalesBeforeDiscount,
                ),
                _MetricTile(label: 'Diskon', decimalValue: p.salesDiscount),
                _MetricTile(
                  label: 'Penjualan setelah diskon',
                  decimalValue: p.salesAfterDiscount,
                ),
                _MetricTile(
                  label: 'Barang dikembalikan (nilai retur)',
                  decimalValue: p.postedReturnValue,
                ),
                _MetricTile(
                  label: 'Penjualan bersih',
                  decimalValue: p.netSales,
                ),
                _MetricTile(
                  label: 'Modal barang terjual',
                  decimalValue: p.salesCogs,
                ),
                _MetricTile(
                  label: 'Pengurang modal karena barang dikembalikan',
                  decimalValue: p.returnCogsReversal,
                ),
                _MetricTile(
                  label: 'Modal bersih barang terjual',
                  decimalValue: p.netCogs,
                ),
                _MetricTile(label: 'Laba kotor', decimalValue: p.grossProfit),
                Tooltip(
                  message: 'Laba kotor dibandingkan dengan penjualan bersih.',
                  child: _MetricTile(
                    label: 'Persentase laba kotor',
                    rawDisplayText: p.formattedMargin,
                    isNegativeValue:
                        p.grossMarginPercent != null &&
                        DecimalPrice.isNegative(p.grossMarginPercent!),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Modal mengikuti nilai saat penjualan diselesaikan.\n'
              'Laba kotor belum termasuk biaya operasional dan kerugian barang rusak.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMovementsAndPendingCard(
    ReportSummaryData data,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final m = data.movements;
    final pending = data.currentPendingRefunds;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pergerakan Pembayaran & Pengembalian Uang Periode (Bukan Saldo Kas/Bank)',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _MetricTile(
                  label: 'Tunai diterima setelah kembalian',
                  decimalValue: m.cashReceivedApplied,
                ),
                _MetricTile(
                  label: 'Transfer diterima',
                  decimalValue: m.transferReceived,
                ),
                _MetricTile(
                  label: 'Pengembalian uang tunai',
                  decimalValue: m.cashRefunded,
                ),
                _MetricTile(
                  label: 'Pengembalian uang transfer',
                  decimalValue: m.transferRefunded,
                ),
                _MetricTile(
                  label: 'Pergerakan bersih tunai',
                  decimalValue: m.netCashMovement,
                  emphasize: true,
                ),
                _MetricTile(
                  label: 'Pergerakan bersih transfer',
                  decimalValue: m.netTransferMovement,
                  emphasize: true,
                ),
                _MetricTile(
                  label: 'Total pergerakan uang bersih',
                  decimalValue: m.totalNetMovement,
                  emphasize: true,
                ),
              ],
            ),
            if (pending != null) ...[
              const Divider(height: 24),
              Text(
                'Pengembalian uang yang belum diselesaikan (per: ${pending.asOf?.toLocal().toString().split('.').first ?? '-'})',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                '${pending.pendingReturnCount} dokumen retur menunggu pengembalian uang • '
                'Total: ${DecimalPrice.formatSignedIdr(pending.pendingRefundAmount)}',
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDateExplanationCard(ThemeData theme, ColorScheme colorScheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Text(
          'Penjualan dihitung pada tanggal selesai. '
          'Barang yang dikembalikan dihitung pada tanggal retur dicatat. '
          'Pengembalian uang dihitung pada tanggal pembayaran refund dicatat. '
          'Retur bulan berikutnya tidak mengubah laporan bulan penjualan asal.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _buildTabSection(ThemeData theme, ColorScheme colorScheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _ReportTab.values
                  .map(
                    (tab) => ChoiceChip(
                      label: Text(tab.label),
                      selected: _activeTab == tab,
                      onSelected: (selected) {
                        if (!selected || _activeTab == tab) return;
                        setState(() => _activeTab = tab);
                        _fetchActiveTab(page: 1, keepExisting: false);
                      },
                    ),
                  )
                  .toList(growable: false),
            ),
            const SizedBox(height: 16),
            if (_isLoadingTab)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_tabError != null)
              _buildErrorCard(
                _tabError!,
                () => _fetchActiveTab(page: 1),
                theme,
                colorScheme,
              )
            else
              _buildActiveTabContent(theme, colorScheme),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveTabContent(ThemeData theme, ColorScheme colorScheme) {
    switch (_activeTab) {
      case _ReportTab.trends:
        if (_trends.isEmpty) {
          return const _EmptyReportMessage();
        }
        final showTrendPcs = _trends.any(
          (row) => row.pcsSold != null || row.pcsReturned != null,
        );
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columns: [
              const DataColumn(label: Text('Periode')),
              const DataColumn(
                label: Text('Transaksi penjualan'),
                numeric: true,
              ),
              const DataColumn(label: Text('Dokumen retur'), numeric: true),
              if (showTrendPcs) ...const [
                DataColumn(label: Text('Barang terjual (pcs)'), numeric: true),
                DataColumn(
                  label: Text('Barang dikembalikan (pcs)'),
                  numeric: true,
                ),
              ],
              const DataColumn(label: Text('Penjualan Bersih'), numeric: true),
              const DataColumn(
                label: Text('Modal Bersih Barang Terjual'),
                numeric: true,
              ),
              const DataColumn(label: Text('Laba Kotor'), numeric: true),
              const DataColumn(
                label: Text('Persentase Laba Kotor'),
                numeric: true,
              ),
            ],
            rows: _trends
                .map(
                  (row) => DataRow(
                    cells: [
                      DataCell(Text(formatIndonesianDateYmd(row.periodLabel))),
                      DataCell(
                        Text(
                          row.salesCount == null ? '—' : '${row.salesCount}',
                        ),
                      ),
                      DataCell(
                        Text(
                          row.returnCount == null ? '—' : '${row.returnCount}',
                        ),
                      ),
                      if (showTrendPcs) ...[
                        DataCell(
                          Text(row.pcsSold == null ? '—' : '${row.pcsSold}'),
                        ),
                        DataCell(
                          Text(
                            row.pcsReturned == null
                                ? '—'
                                : '${row.pcsReturned}',
                          ),
                        ),
                      ],
                      DataCell(_SignedText(row.netSales)),
                      DataCell(_SignedText(row.netCogs)),
                      DataCell(_SignedText(row.grossProfit, bold: true)),
                      DataCell(Text(row.formattedMargin)),
                    ],
                  ),
                )
                .toList(growable: false),
          ),
        );

      case _ReportTab.bySales:
        if (_bySales.isEmpty) {
          return const _EmptyReportMessage();
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columns: const [
              DataColumn(label: Text('Sales')),
              DataColumn(label: Text('Transaksi penjualan'), numeric: true),
              DataColumn(label: Text('Dokumen retur'), numeric: true),
              DataColumn(label: Text('Penjualan Bersih'), numeric: true),
              DataColumn(
                label: Text('Modal Bersih Barang Terjual'),
                numeric: true,
              ),
              DataColumn(label: Text('Laba Kotor'), numeric: true),
              DataColumn(label: Text('Persentase Laba Kotor'), numeric: true),
            ],
            rows: _bySales
                .map(
                  (row) => DataRow(
                    cells: [
                      DataCell(Text(row.salesName)),
                      DataCell(Text('${row.salesCount}')),
                      DataCell(Text('${row.returnCount}')),
                      DataCell(_SignedText(row.netSales)),
                      DataCell(_SignedText(row.netCogs)),
                      DataCell(_SignedText(row.grossProfit, bold: true)),
                      DataCell(Text(row.formattedMargin)),
                    ],
                  ),
                )
                .toList(growable: false),
          ),
        );

      case _ReportTab.byProduct:
        final res = _byProduct;
        if (res == null || res.items.isEmpty) {
          return const _EmptyReportMessage();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 200,
                  child: DropdownButtonFormField<String>(
                    initialValue: _productSortBy,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Urutkan Berdasarkan',
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'net_sales',
                        child: Text('Penjualan Bersih'),
                      ),
                      DropdownMenuItem(
                        value: 'gross_profit',
                        child: Text('Laba Kotor'),
                      ),
                      DropdownMenuItem(
                        value: 'pcs_sold',
                        child: Text('Pcs Terjual'),
                      ),
                      DropdownMenuItem(
                        value: 'net_pcs',
                        child: Text('Pcs Bersih'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => _productSortBy = v);
                      _fetchActiveTab(page: 1);
                    },
                  ),
                ),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'desc', label: Text('Tertinggi')),
                    ButtonSegment(value: 'asc', label: Text('Terendah')),
                  ],
                  selected: {_productSortDir},
                  onSelectionChanged: (s) {
                    setState(() => _productSortDir = s.first);
                    _fetchActiveTab(page: 1);
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Total modal adalah akumulasi modal saat tiap transaksi diselesaikan dalam periode ini.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Kode Barang')),
                  DataColumn(label: Text('Produk')),
                  DataColumn(label: Text('Terjual'), numeric: true),
                  DataColumn(label: Text('Retur'), numeric: true),
                  DataColumn(label: Text('Jumlah Bersih'), numeric: true),
                  DataColumn(label: Text('Penjualan Bersih'), numeric: true),
                  DataColumn(label: Text('Total Modal'), numeric: true),
                  DataColumn(label: Text('Laba Kotor'), numeric: true),
                ],
                rows: res.items
                    .map(
                      (row) => DataRow(
                        cells: [
                          DataCell(Text(row.itemCode)),
                          DataCell(Text(row.productName)),
                          DataCell(Text('${row.pcsSold}')),
                          DataCell(Text('${row.pcsReturned}')),
                          DataCell(Text('${row.netPcs}')),
                          DataCell(_SignedText(row.netSales)),
                          DataCell(_SignedText(row.netCogs)),
                          DataCell(_SignedText(row.grossProfit, bold: true)),
                        ],
                      ),
                    )
                    .toList(growable: false),
              ),
            ),
            _buildPagination(res.pagination),
          ],
        );

      case _ReportTab.salesDetail:
        final res = _salesDetail;
        if (res == null || res.items.isEmpty) {
          return const _EmptyReportMessage();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Penjualan awal saat diselesaikan (penyesuaian karena barang dikembalikan dicatat terpisah pada tab Detail Retur).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            ...res.items.map(
              (sale) => Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${sale.saleNumber} — ${sale.displayCustomerName}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          'Penjualan awal • Sales: ${sale.salesOwner?.name ?? '-'} • '
                          'Penjualan setelah diskon: ${DecimalPrice.formatIdr(sale.netTotal)}'
                          '${sale.costTotal != null ? ' • Total modal: ${DecimalPrice.formatIdr(sale.costTotal!)}' : ''}'
                          '${sale.grossProfit != null ? ' • Laba kotor: ${DecimalPrice.formatSignedIdr(sale.grossProfit!)}' : ''}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () =>
                            context.push(AppRoutes.adminSaleDetail(sale.id)),
                      ),
                      if (sale.items.isNotEmpty) ...[
                        const Divider(height: 12),
                        ...sale.items.map(
                          (item) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '• ${item.itemCodeSnapshot} — ${item.productNameSnapshot}: '
                              '${item.totalPieces} pcs • '
                              'Penjualan setelah diskon: ${DecimalPrice.formatIdr(item.netLineAmount)}'
                              '${item.unitCostSnapshot != null ? ' • Modal/pcs: ${DecimalPrice.formatIdr(item.unitCostSnapshot!)}' : ''}'
                              '${item.lineCostTotal != null ? ' • Total modal: ${DecimalPrice.formatIdr(item.lineCostTotal!)}' : ''}'
                              '${item.lineGrossProfit != null ? ' • Laba kotor: ${DecimalPrice.formatSignedIdr(item.lineGrossProfit!)}' : ''}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            _buildPagination(res.pagination),
          ],
        );

      case _ReportTab.returnsDetail:
        final res = _returnsDetail;
        if (res == null || res.items.isEmpty) {
          return const _EmptyReportMessage();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Penyesuaian karena barang dikembalikan pada periode ini.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            ...res.items.map(
              (ret) => ListTile(
                title: Text('${ret.returnNumber} — ${ret.customerName}'),
                subtitle: Text(
                  'Penyesuaian karena barang dikembalikan • Ref: ${ret.saleNumber} • '
                  'Nilai retur: ${DecimalPrice.formatIdr(ret.refundDue)}'
                  '${ret.costReversalTotal != null ? ' • Pengurang modal: ${DecimalPrice.formatIdr(ret.costReversalTotal!)}' : ''}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(AppRoutes.adminReturnDetail(ret.id)),
              ),
            ),
            _buildPagination(res.pagination),
          ],
        );
    }
  }

  Widget _buildPagination(PaginationMeta p) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Halaman ${p.currentPage} dari ${p.lastPage} (${p.total} data)'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: p.currentPage > 1
                    ? () => _fetchActiveTab(page: p.currentPage - 1)
                    : null,
                child: const Text('Sebelumnya'),
              ),
              OutlinedButton(
                onPressed: p.currentPage < p.lastPage
                    ? () => _fetchActiveTab(page: p.currentPage + 1)
                    : null,
                child: const Text('Berikutnya'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard(
    ApiFailure failure,
    VoidCallback onRetry,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.error_outline, size: 42, color: colorScheme.error),
            const SizedBox(height: 10),
            Text(
              failure.title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(failure.message, textAlign: TextAlign.center),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Coba Lagi'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    this.decimalValue,
    this.rawDisplayText,
    this.emphasize = false,
    this.isNegativeValue = false,
  });

  final String label;
  final String? decimalValue;
  final String? rawDisplayText;
  final bool emphasize;
  final bool isNegativeValue;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final neg =
        isNegativeValue ||
        (decimalValue != null && DecimalPrice.isNegative(decimalValue!));
    final valueText =
        rawDisplayText ?? DecimalPrice.formatSignedIdr(decimalValue ?? '0.00');

    return Container(
      width: 225,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border.all(
          width: emphasize ? 1.4 : 1,
          color: neg
              ? colorScheme.error
              : (emphasize
                    ? colorScheme.primary.withValues(alpha: 0.45)
                    : colorScheme.outlineVariant),
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Text(
            valueText,
            style: TextStyle(
              fontSize: 16,
              fontWeight: emphasize ? FontWeight.bold : FontWeight.w600,
              color: neg ? colorScheme.error : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _SignedText extends StatelessWidget {
  const _SignedText(this.decimalValue, {this.bold = false});

  final String decimalValue;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final neg = DecimalPrice.isNegative(decimalValue);
    return Text(
      DecimalPrice.formatSignedIdr(decimalValue),
      style: TextStyle(
        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        color: neg ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }
}

class _EmptyReportMessage extends StatelessWidget {
  const _EmptyReportMessage();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(24),
      child: Center(
        child: Text('Tidak ada data pada periode dan filter yang dipilih.'),
      ),
    );
  }
}
