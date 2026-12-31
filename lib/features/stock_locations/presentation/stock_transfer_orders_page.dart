import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/indonesian_date.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../products/data/products_repository.dart';
import '../data/stock_locations_repository.dart';
import '../data/stock_transfer_orders_repository.dart';
import '../domain/stock_location.dart';
import '../domain/stock_transfer_order.dart';
import 'widgets/transfer_product_search_field.dart';
import 'widgets/warehouse_transfer_product_search_field.dart';

/// Halaman Transfer Stok antar gudang + aksi tahapnya.
///
/// Admin Utama: buat kiriman ke gudang luar / mutasi ke Store dari
/// halaman form tersendiri, terima mutasi di Store.
/// Admin Gudang: buat mutasi ke Store dari gudang tugasnya, terima
/// kiriman, checklist penyerahan mutasi.
///
/// Halaman ini hanya menampilkan 5 riwayat terbaru; riwayat lengkap
/// ada di halaman [StockTransferHistoryPage] (tombol
/// "Lihat Semua Riwayat") dengan filter dan pagination.
class StockTransferOrdersPage extends ConsumerStatefulWidget {
  const StockTransferOrdersPage({super.key});

  /// Jumlah riwayat terbaru yang tampil di halaman utama Transfer Stok.
  static const int latestCount = 5;

  @override
  ConsumerState<StockTransferOrdersPage> createState() => _State();
}

class _State extends ConsumerState<StockTransferOrdersPage> {
  bool _loading = true;
  ApiFailure? _error;
  List<StockTransferOrder> _orders = const [];

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref
          .read(stockTransferOrdersRepositoryProvider)
          .fetchOrderPage(
            page: 1,
            perPage: StockTransferOrdersPage.latestCount,
          );
      if (!mounted) return;
      setState(() {
        _orders = page.items.take(StockTransferOrdersPage.latestCount).toList();
        _loading = false;
      });
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _openCreate({required bool supplier}) async {
    await context.push(
      supplier
          ? AppRoutes.adminStockTransferCreateSupplier
          : AppRoutes.adminStockTransferCreateMutation,
    );
    if (mounted) _load();
  }

  Future<void> _openWarehouseMutation() async {
    await context.push(AppRoutes.warehouseStockTransferCreateMutation);
    if (mounted) _load();
  }

  Future<void> _openHistory({required bool isAdmin}) async {
    await context.push(
      isAdmin
          ? AppRoutes.adminStockTransferHistory
          : AppRoutes.warehouseStockTransferHistory,
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is AuthAuthenticated ? auth.user : null;
    final isAdmin = user?.isAdministrator ?? false;
    return ResponsiveCenterContainer(
      maxWidth: 1200,
      onRefresh: _load,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: 'Transfer Stok',
            subtitle: isAdmin
                ? 'Kirim stok ke gudang luar atau mutasi gudang luar '
                      'ke Store, lalu pantau riwayat terbarunya di sini.'
                : null,
          ),
          if (isAdmin) ...[
            _TransferActionButtons(
              onSupplier: () => _openCreate(supplier: true),
              onMutation: () => _openCreate(supplier: false),
            ),
            const SizedBox(height: 20),
          ] else ...[
            // Admin Gudang: satu tombol full kanan-kiri setinggi
            // tombol aksi Admin Utama, tanpa paragraf penjelasan.
            _EqualActionButtons(
              height: 52,
              children: [
                FilledButton.icon(
                  key: const ValueKey('transfer-action-mutation-warehouse'),
                  onPressed: _openWarehouseMutation,
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text(
                    'Mutasi ke Store',
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
          ],
          _LatestHistoryHeader(onHistory: () => _openHistory(isAdmin: isAdmin)),
          const SizedBox(height: 12),
          if (_loading)
            const _LoadingCard()
          else if (_error != null)
            _ErrorCard(message: _error!.message, onRetry: _load)
          else if (_orders.isEmpty)
            const _EmptyCard(message: 'Belum ada transfer stok.')
          else
            for (final order in _orders)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _TransferOrderCard(
                  order: order,
                  isAdmin: isAdmin,
                  currentUserId: user?.id,
                  onChanged: _load,
                ),
              ),
        ],
      ),
    );
  }
}

/// Deretan tombol aksi yang selalu sama lebar dan sama tinggi:
/// berdampingan full kanan-kiri di layar lebar, bertumpuk
/// full-width sama rata di layar sempit supaya ikon + teks tidak
/// terpotong. Satu tombol tampil full-width.
class _EqualActionButtons extends StatelessWidget {
  const _EqualActionButtons({required this.children, this.height = 48});

  final List<Widget> children;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final buttons = [
          for (final child in children) SizedBox(height: height, child: child),
        ];
        if (buttons.length == 1) {
          return SizedBox(width: double.infinity, child: buttons.single);
        }
        if (constraints.maxWidth >= 600) {
          return Row(
            children: [
              for (var i = 0; i < buttons.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(child: buttons[i]),
              ],
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < buttons.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              buttons[i],
            ],
          ],
        );
      },
    );
  }
}

/// Dua tombol aksi utama Admin Utama di halaman Transfer Stok.
class _TransferActionButtons extends StatelessWidget {
  const _TransferActionButtons({
    required this.onSupplier,
    required this.onMutation,
  });

  final VoidCallback onSupplier;
  final VoidCallback onMutation;

  @override
  Widget build(BuildContext context) {
    return _EqualActionButtons(
      height: 52,
      children: [
        FilledButton.icon(
          key: const ValueKey('transfer-action-supplier'),
          onPressed: onSupplier,
          icon: const Icon(Icons.local_shipping_outlined),
          label: const Text(
            'Kirim ke Gudang Luar',
            textAlign: TextAlign.center,
          ),
        ),
        FilledButton.icon(
          key: const ValueKey('transfer-action-mutation'),
          onPressed: onMutation,
          icon: const Icon(Icons.swap_horiz),
          label: const Text('Mutasi ke Store', textAlign: TextAlign.center),
        ),
      ],
    );
  }
}

/// Judul "Riwayat Terbaru" + tombol "Lihat Semua Riwayat" yang
/// sejajar simetris: satu baris (judul kiri, tombol kanan sama
/// tinggi) di layar lebar, bertumpuk full-width di layar sempit.
class _LatestHistoryHeader extends StatelessWidget {
  const _LatestHistoryHeader({required this.onHistory});

  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context) {
    final title = Text(
      'Riwayat Terbaru',
      style: Theme.of(
        context,
      ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
    );
    final button = SizedBox(
      height: 48,
      child: OutlinedButton.icon(
        onPressed: onHistory,
        icon: const Icon(Icons.history_outlined, size: 18),
        label: const Text('Lihat Semua Riwayat', textAlign: TextAlign.center),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 600) {
          return Row(
            children: [
              Expanded(child: title),
              const SizedBox(width: 12),
              SizedBox(width: 240, child: button),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [title, const SizedBox(height: 10), button],
        );
      },
    );
  }
}

/// Pagination riwayat: tombol Sebelumnya/Berikutnya selalu sama
/// lebar dan sama tinggi dengan label halaman tepat di tengah.
/// Di layar sempit label pindah ke atas supaya tombol tetap lega.
class _HistoryPagination extends StatelessWidget {
  const _HistoryPagination({
    required this.label,
    required this.onPrevious,
    required this.onNext,
  });

  final String label;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final previous = SizedBox(
      height: 48,
      child: OutlinedButton.icon(
        onPressed: onPrevious,
        icon: const Icon(Icons.chevron_left),
        label: const Text('Sebelumnya', textAlign: TextAlign.center),
      ),
    );
    final next = SizedBox(
      height: 48,
      child: OutlinedButton.icon(
        onPressed: onNext,
        icon: const Icon(Icons.chevron_right),
        label: const Text('Berikutnya', textAlign: TextAlign.center),
      ),
    );
    final pageLabel = Text(
      label,
      textAlign: TextAlign.center,
      style: const TextStyle(color: AppTheme.mutedText),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 600) {
          return Row(
            children: [
              SizedBox(width: 180, child: previous),
              Expanded(child: pageLabel),
              SizedBox(width: 180, child: next),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            pageLabel,
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: previous),
                const SizedBox(width: 12),
                Expanded(child: next),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Halaman semua riwayat transfer stok: filter jenis/status dan
/// pagination (10 riwayat per halaman), dibuka dari tombol
/// "Lihat Semua Riwayat" di halaman Transfer Stok.
class StockTransferHistoryPage extends ConsumerStatefulWidget {
  const StockTransferHistoryPage({super.key});

  static const int pageSize = 10;

  @override
  ConsumerState<StockTransferHistoryPage> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<StockTransferHistoryPage> {
  bool _loading = true;
  ApiFailure? _error;
  StockTransferOrderPage? _page;
  String? _type;
  String? _status;
  int _currentPage = 1;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref
          .read(stockTransferOrdersRepositoryProvider)
          .fetchOrderPage(
            type: _type,
            status: _status,
            page: _currentPage,
            perPage: StockTransferHistoryPage.pageSize,
          );
      if (!mounted) return;
      setState(() {
        _page = page;
        _currentPage = page.currentPage;
        _loading = false;
      });
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _applyFilter({String? type, String? status}) {
    setState(() {
      _type = type;
      _status = status;
      _currentPage = 1;
    });
    _load();
  }

  void _goToPage(int page) {
    if (page < 1 || page == _currentPage) return;
    setState(() => _currentPage = page);
    _load();
  }

  void _back(bool isAdmin) {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      context.go(
        isAdmin
            ? AppRoutes.adminStockTransfer
            : AppRoutes.warehouseStockTransfer,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is AuthAuthenticated ? auth.user : null;
    final isAdmin = user?.isAdministrator ?? false;
    final page = _page;
    return ResponsiveCenterContainer(
      maxWidth: 1200,
      onRefresh: _load,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: 'Semua Riwayat',
            // Admin Gudang tanpa paragraf penjelasan panjang.
            subtitle: isAdmin
                ? 'Seluruh riwayat kiriman ke gudang luar dan mutasi '
                      'ke Store. Saring menurut jenis atau status, lalu '
                      'pindah halaman di bagian bawah.'
                : null,
            onBack: () => _back(isAdmin),
            backTooltip: 'Kembali ke Transfer Stok',
          ),
          // Filter jenis + status selalu sama lebar: berdampingan
          // full kanan-kiri di layar lebar, bertumpuk full-width
          // sama rata di layar sempit.
          LayoutBuilder(
            builder: (context, constraints) {
              final filters = <Widget>[
                DropdownButtonFormField<String?>(
                  initialValue: _type,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Jenis',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Semua jenis')),
                    DropdownMenuItem(
                      value: 'supplier_inbound',
                      child: Text('Kirim ke Gudang Luar'),
                    ),
                    DropdownMenuItem(
                      value: 'warehouse_to_store',
                      child: Text('Mutasi ke Store'),
                    ),
                  ],
                  onChanged: (v) => _applyFilter(type: v, status: _status),
                ),
                DropdownButtonFormField<String?>(
                  initialValue: _status,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Status',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Semua status')),
                    DropdownMenuItem(
                      value: 'awaiting_handover',
                      child: Text('Menunggu penyerahan'),
                    ),
                    DropdownMenuItem(
                      value: 'awaiting_receipt',
                      child: Text('Menunggu penerimaan'),
                    ),
                    DropdownMenuItem(
                      value: 'awaiting_qty_approval',
                      child: Text('Menunggu persetujuan qty'),
                    ),
                    DropdownMenuItem(
                      value: 'completed',
                      child: Text('Selesai'),
                    ),
                    DropdownMenuItem(
                      value: 'cancelled',
                      child: Text('Dibatalkan'),
                    ),
                  ],
                  onChanged: (v) => _applyFilter(type: _type, status: v),
                ),
              ];
              if (constraints.maxWidth >= 600) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: filters[0]),
                    const SizedBox(width: 12),
                    Expanded(child: filters[1]),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [filters[0], const SizedBox(height: 12), filters[1]],
              );
            },
          ),
          const SizedBox(height: 16),
          if (_loading)
            const _LoadingCard()
          else if (_error != null)
            _ErrorCard(message: _error!.message, onRetry: _load)
          else if (page == null || page.items.isEmpty)
            const _EmptyCard(
              message: 'Tidak ada riwayat yang cocok dengan filter ini.',
            )
          else ...[
            for (final order in page.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _TransferOrderCard(
                  order: order,
                  isAdmin: isAdmin,
                  currentUserId: user?.id,
                  onChanged: _load,
                ),
              ),
            const SizedBox(height: 4),
            _HistoryPagination(
              label: _pageLabel(page),
              onPrevious: _currentPage > 1
                  ? () => _goToPage(_currentPage - 1)
                  : null,
              onNext: page.hasMore ? () => _goToPage(_currentPage + 1) : null,
            ),
          ],
        ],
      ),
    );
  }

  String _pageLabel(StockTransferOrderPage page) {
    final parts = <String>[
      'Halaman ${page.currentPage}'
          '${page.lastPage != null ? ' dari ${page.lastPage}' : ''}',
      if (page.total != null) '${page.total} riwayat',
    ];
    return parts.join(' • ');
  }
}

/// Halaman form buat transfer stok (bukan dialog): kirim ke gudang
/// luar ([supplier] true) atau mutasi gudang luar ke Store.
/// Picker barang tetap search server 10 item per halaman dengan
/// scroll pagination, bisa multi-item, qty, dan catatan.
///
/// [warehouseAdmin] true = Admin Gudang membuat mutasi ke Store
/// dari gudang tugasnya sendiri: gudang asal terkunci, picker hanya
/// barang gudang itu, tanpa paragraf penjelasan panjang.
class StockTransferCreatePage extends ConsumerStatefulWidget {
  const StockTransferCreatePage({
    super.key,
    required this.supplier,
    this.warehouseAdmin = false,
  });

  final bool supplier;
  final bool warehouseAdmin;

  @override
  ConsumerState<StockTransferCreatePage> createState() => _CreateState();
}

class _CreateState extends ConsumerState<StockTransferCreatePage> {
  bool _loadingWarehouses = true;
  ApiFailure? _warehouseError;
  List<StockLocation> _warehouses = const [];
  int? _warehouseId;
  bool _submitting = false;
  String? _validationMessage;

  var _nextRowKey = 0;
  late final List<_TransferItemRow> _rows = [
    _TransferItemRow(key: _nextRowKey++),
  ];
  final _note = TextEditingController();

  bool get _supplier => widget.supplier;
  bool get _warehouseAdmin => widget.warehouseAdmin;
  String get _title => _supplier ? 'Kirim ke Gudang Luar' : 'Mutasi ke Store';

  /// Qty baris melebihi stok tersedia lokasi asal: Store untuk
  /// Kirim ke Gudang Luar, gudang asal untuk Mutasi ke Store.
  /// Satu pintu: barang masuk Store dulu, jadi kirim ke gudang
  /// luar tidak boleh melebihi stok Store tersedia.
  bool _rowInsufficient(_TransferItemRow row) {
    final available = row.availablePieces;
    if (available == null) return false;
    return (int.tryParse(row.qty.text) ?? 0) > available;
  }

  String get _sourceLabel => _supplier ? 'Store' : 'gudang asal';

  bool get _hasInsufficientStock => _rows.any(_rowInsufficient);

  /// Gudang asal efektif: Admin Gudang selalu gudang tugasnya,
  /// Admin Utama gudang yang dipilih di dropdown.
  int? get _effectiveWarehouseId {
    if (!_warehouseAdmin) return _warehouseId;
    final auth = ref.read(authControllerProvider);
    return auth is AuthAuthenticated ? auth.user.stockLocationId : null;
  }

  String get _warehouseAdminLabel {
    final auth = ref.read(authControllerProvider);
    final name = auth is AuthAuthenticated ? auth.user.stockLocationName : null;
    return stockLocationTransferLabel(
      type: StockLocationType.external,
      name: name,
    );
  }

  @override
  void initState() {
    super.initState();
    if (_warehouseAdmin) {
      // Gudang asal terkunci ke gudang tugas; daftar gudang Admin
      // Utama tidak diambil (endpoint-nya khusus admin utama).
      _loadingWarehouses = false;
    } else {
      Future.microtask(_loadWarehouses);
    }
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadWarehouses() async {
    setState(() {
      _loadingWarehouses = true;
      _warehouseError = null;
    });
    try {
      final locations = await ref
          .read(stockLocationsRepositoryProvider)
          .fetchStockLocations();
      if (!mounted) return;
      final warehouses = locations
          .where((e) => e.isExternal && e.isActive)
          .toList();
      setState(() {
        _warehouses = warehouses;
        // Refresh mempertahankan gudang yang sedang dipilih selama
        // masih ada; baris barang dan catatan tidak disentuh.
        final selectedStillExists = warehouses.any((w) => w.id == _warehouseId);
        if (!selectedStillExists) {
          _warehouseId = warehouses.isEmpty ? null : warehouses.first.id;
        }
        _loadingWarehouses = false;
      });
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _warehouseError = e;
        _loadingWarehouses = false;
      });
    }
  }

  /// Pull-to-refresh / ikon refresh app bar: daftar gudang luar
  /// dimuat ulang (Admin Utama) atau sesi/gudang tugas diperiksa
  /// (Admin Gudang); baris barang, qty, dan catatan dipertahankan.
  Future<void> _refreshPage() async {
    if (_submitting || _loadingWarehouses) return;
    if (_warehouseAdmin) {
      await ref.read(authControllerProvider.notifier).checkActiveSession();
    } else {
      await _loadWarehouses();
    }
  }

  void _back() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      context.go(
        _warehouseAdmin
            ? AppRoutes.warehouseStockTransfer
            : AppRoutes.adminStockTransfer,
      );
    }
  }

  Future<void> _submit() async {
    final warehouseId = _effectiveWarehouseId;
    final items = _rows
        .map(
          (r) => (
            productId: r.productId ?? 0,
            quantityPieces: int.tryParse(r.qty.text) ?? 0,
          ),
        )
        .toList();
    String? problem;
    if (warehouseId == null) {
      problem = _warehouseAdmin
          ? 'Akun Admin Gudang belum terikat gudang luar.'
          : 'Pilih gudang luar terlebih dahulu.';
    } else if (items.any((e) => e.productId == 0)) {
      problem = 'Setiap baris wajib memilih barang.';
    } else if (items.any((e) => e.quantityPieces <= 0)) {
      problem = 'Qty setiap item wajib lebih dari 0 pcs.';
    } else if (items.map((e) => e.productId).toSet().length != items.length) {
      problem = 'Barang yang sama tidak boleh dipilih dua kali.';
    } else {
      // Kedua arah tidak boleh melebihi stok tersedia lokasi asal
      // (Store / gudang asal); backend tetap penegak terakhirnya.
      for (var i = 0; i < _rows.length; i++) {
        final available = _rows[i].availablePieces;
        if (available != null && items[i].quantityPieces > available) {
          problem =
              'Qty ${_rows[i].productLabel ?? 'barang'} melebihi stok '
              'tersedia $available pcs di $_sourceLabel.';
          break;
        }
      }
    }
    if (problem != null) {
      setState(() => _validationMessage = problem);
      AppSnackBar.showError(problem);
      return;
    }
    setState(() {
      _validationMessage = null;
      _submitting = true;
    });
    try {
      final repo = ref.read(stockTransferOrdersRepositoryProvider);
      if (_supplier) {
        await repo.createStoreToWarehouse(
          warehouseId: warehouseId!,
          items: items,
          note: _note.text,
        );
      } else {
        await repo.createMutation(
          warehouseId: warehouseId!,
          items: items,
          note: _note.text,
        );
      }
      if (!mounted) return;
      AppSnackBar.showSuccess(
        _warehouseAdmin
            ? 'Mutasi ke Store dibuat dan Admin Utama ternotifikasi. '
                  'Checklist penyerahan dari kartu transfer.'
            : 'Transfer dibuat dan Admin Gudang ternotifikasi.',
      );
      _back();
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      AppSnackBar.showError(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final warehouse = _warehouses
        .where((w) => w.id == _warehouseId)
        .firstOrNull;
    return ResponsiveCenterContainer(
      maxWidth: 960,
      onRefresh: _refreshPage,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: _title,
            // Admin Gudang tanpa paragraf penjelasan panjang.
            subtitle: _warehouseAdmin
                ? null
                : _supplier
                ? 'Kirim barang dari Store ke gudang luar. Qty '
                      'ter-reservasi di Store; stok Store berkurang dan '
                      'gudang bertambah saat Admin Gudang menerima dan '
                      'menchecklist qty yang sampai.'
                : 'Minta gudang luar menyerahkan barang ke Store. '
                      'Admin Gudang checklist penyerahan dulu; stok baru '
                      'bergerak saat Anda submit penerimaan di Store.',
            onBack: _back,
            backTooltip: 'Kembali ke Transfer Stok',
          ),
          const SizedBox(height: 8),
          if (_loadingWarehouses)
            const _LoadingCard()
          else if (_warehouseError != null)
            _ErrorCard(
              message: _warehouseError!.message,
              onRetry: _loadWarehouses,
            )
          else if (!_warehouseAdmin && _warehouses.isEmpty)
            const _EmptyCard(
              message:
                  'Gudang luar aktif belum ada. Tambahkan dulu di menu '
                  'Gudang Luar, lalu kembali ke halaman ini.',
            )
          else if (_warehouseAdmin && _effectiveWarehouseId == null)
            const _EmptyCard(
              message: 'Akun Admin Gudang belum terikat gudang luar.',
            )
          else ...[
            if (_warehouseAdmin)
              _SectionCard(
                title: 'Gudang Asal',
                icon: Icons.warehouse_outlined,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$_warehouseAdminLabel → Store',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              )
            else
              _SectionCard(
                title: _supplier ? 'Gudang Tujuan' : 'Gudang Asal',
                icon: Icons.warehouse_outlined,
                child: DropdownButtonFormField<int>(
                  initialValue: _warehouseId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: _supplier ? 'Gudang tujuan' : 'Gudang asal',
                    border: const OutlineInputBorder(),
                  ),
                  items: _warehouses
                      .map(
                        (w) => DropdownMenuItem(
                          value: w.id,
                          child: Text(w.transferLabel),
                        ),
                      )
                      .toList(),
                  onChanged: _submitting
                      ? null
                      : (v) => setState(() {
                          _warehouseId = v ?? _warehouseId;
                          _validationMessage = null;
                          // Patokan stok tersedia mengikuti gudang
                          // asal baru; peringatan langsung dinilai
                          // ulang tanpa menunggu submit.
                          // Kirim dari Store: patokan stok Store
                          // tidak berubah walau gudang tujuan ganti.
                          if (!_supplier) {
                            for (final row in _rows) {
                              row.availablePieces = row.productId == null
                                  ? null
                                  : row.availableByLocationId[_warehouseId] ??
                                        0;
                            }
                          }
                        }),
                ),
              ),
            const SizedBox(height: 16),
            _SectionCard(
              title: 'Barang',
              icon: Icons.inventory_2_outlined,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < _rows.length; i++) ...[
                    if (i > 0) const SizedBox(height: 16),
                    _itemRow(i, warehouse),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: _submitting
                          ? null
                          : () => setState(
                              () => _rows.add(
                                _TransferItemRow(key: _nextRowKey++),
                              ),
                            ),
                      icon: const Icon(Icons.add),
                      label: const Text(
                        'Tambah Item',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _SectionCard(
              title: 'Catatan',
              icon: Icons.notes_outlined,
              child: TextField(
                controller: _note,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Catatan (opsional)',
                  hintText: 'Mis. nama kurir atau keterangan kiriman',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            if (_validationMessage != null) ...[
              const SizedBox(height: 16),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline,
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(_validationMessage!)),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            // Batal + Buat Transfer sama lebar sama tinggi sejajar
            // full kanan-kiri, termasuk di mobile.
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: OutlinedButton(
                      onPressed: _submitting ? null : _back,
                      child: const Text('Batal', textAlign: TextAlign.center),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      // Nonaktif selama ada qty melebihi stok tersedia
                      // gudang asal (validasi langsung, bukan saat klik).
                      onPressed: _submitting || _hasInsufficientStock
                          ? null
                          : _submit,
                      icon: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.send_outlined),
                      label: Text(
                        _submitting ? 'Mengirim...' : 'Buat Transfer',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _itemRow(int index, StockLocation? warehouse) {
    final row = _rows[index];
    final excludedProductIds = {
      for (final other in _rows)
        if (other.key != row.key && other.productId != null) other.productId!,
    };
    // Admin Gudang: picker barang gudang tugasnya saja. Admin
    // Utama: picker katalog dengan stok gudang terpilih.
    final Widget picker = _warehouseAdmin
        ? WarehouseTransferProductSearchField(
            repository: ref.read(stockLocationsRepositoryProvider),
            warehouseLabel: _warehouseAdminLabel,
            excludedProductIds: excludedProductIds,
            onChanged: (product) => setState(() {
              row.productId = product?.id;
              row.productLabel = product == null
                  ? null
                  : '${product.itemCode} — ${product.name}';
              row.availableByLocationId = const {};
              row.availablePieces = product?.availableStock;
              _validationMessage = null;
            }),
          )
        : TransferProductSearchField(
            repository: ref.read(productsRepositoryProvider),
            warehouseId: _warehouseId ?? 0,
            warehouseLabel: warehouse?.transferLabel ?? 'Gudang Luar',
            supplier: _supplier,
            excludedProductIds: excludedProductIds,
            onChanged: (product) => setState(() {
              row.productId = product?.id;
              row.productLabel = product == null
                  ? null
                  : '${product.itemCode} — ${product.name}';
              row.availableByLocationId = {
                for (final location in product?.stockLocations ?? const [])
                  location.id: location.availablePieces,
              };
              row.availablePieces = product == null
                  ? null
                  : _supplier
                  ? (product.stockLocations
                            .where((l) => l.type == StockLocationType.store)
                            .firstOrNull
                            ?.availablePieces ??
                        0)
                  : row.availableByLocationId[_warehouseId] ?? 0;
              _validationMessage = null;
            }),
          );
    final qtyField = TextField(
      controller: row.qty,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      // Validasi langsung tiap qty diketik/diubah: peringatan stok
      // tidak mencukupi dan status tombol submit dinilai ulang
      // seketika, tidak menunggu klik Buat Transfer.
      onChanged: (_) => setState(() => _validationMessage = null),
      decoration: const InputDecoration(
        labelText: 'Qty pcs',
        border: OutlineInputBorder(),
      ),
    );
    return Container(
      key: ValueKey(row.key),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Item ${index + 1}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                onPressed: _rows.length == 1 || _submitting
                    ? null
                    : () => setState(() {
                        _rows.removeAt(index).dispose();
                      }),
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Hapus item',
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 560) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [picker, const SizedBox(height: 10), qtyField],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: picker),
                  const SizedBox(width: 10),
                  Expanded(child: qtyField),
                ],
              );
            },
          ),
          if (_rowInsufficient(row)) ...[
            const SizedBox(height: 10),
            Container(
              key: ValueKey('insufficient-stock-${row.key}'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Theme.of(context).colorScheme.error),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Peringatan: stok tidak mencukupi. Tersedia '
                      '${row.availablePieces} pcs di $_sourceLabel, qty '
                      'transfer ${int.tryParse(row.qty.text) ?? 0} pcs.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 20),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(message),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: onRetry,
                child: const Text('Coba Lagi', textAlign: TextAlign.center),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(padding: const EdgeInsets.all(24), child: Text(message)),
    );
  }
}

/// Kartu ringkas satu transfer stok; dipakai halaman utama (5
/// terbaru) dan halaman semua riwayat supaya tampilannya sama persis.
class _TransferOrderCard extends ConsumerWidget {
  const _TransferOrderCard({
    required this.order,
    required this.isAdmin,
    required this.currentUserId,
    required this.onChanged,
  });

  final StockTransferOrder order;
  final bool isAdmin;
  final int? currentUserId;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = order;
    final canHandover = !isAdmin && o.isAwaitingHandover;
    final canReceive =
        o.isAwaitingReceipt && (o.isSupplierInbound ? !isAdmin : isAdmin);
    // Batal: pembuat sebelum penyerahan, Admin Utama sebelum selesai.
    final canCancel = o.canCancelBy(userId: currentUserId, isAdmin: isAdmin);
    final actors = [
      if (o.createdByName != null) 'Dibuat ${o.createdByName}',
      if (o.handedOverByName != null) 'Diserahkan ${o.handedOverByName}',
      if (o.receivedByName != null) 'Diterima ${o.receivedByName}',
      if (o.cancelledByName != null) 'Dibatalkan ${o.cancelledByName}',
    ].join(' • ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${o.typeLabel} #${o.id}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                Chip(label: Text(o.stageLabel)),
              ],
            ),
            if (o.createdAt != null) ...[
              const SizedBox(height: 4),
              Text(
                _shortDateTimeWib(o.createdAt!),
                style: const TextStyle(color: AppTheme.mutedText),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              '${_shortLocation(o.fromLocationName ?? 'Store')} → '
              '${_shortLocation(o.toLocationName ?? '-')}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(_transferSummary(o)),
            const SizedBox(height: 8),
            for (final item in o.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('• ${_compactItemLine(item)}'),
              ),
            if (o.pendingQtyApproval != null) ...[
              const SizedBox(height: 8),
              Text(
                'Pengajuan selisih qty oleh '
                '${o.pendingQtyApproval!.requestedByName ?? 'admin gudang'}: '
                '${o.pendingQtyApproval!.items.map((i) => '${i.productName} rencana ${i.quantityBefore} → diajukan ${i.quantityRequested} pcs (selisih ${i.signedDelta})').join('; ')}. '
                'Alasan: ${o.pendingQtyApproval!.reason}. '
                'Stok belum berubah, menunggu persetujuan Admin Utama'
                '${isAdmin ? ' di menu Persetujuan Qty' : ''}.',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
            if (actors.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(actors, style: const TextStyle(color: AppTheme.mutedText)),
            ],
            if (canHandover || canReceive || canCancel)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: _EqualActionButtons(
                  children: [
                    if (canHandover)
                      FilledButton.icon(
                        onPressed: () =>
                            _checklistDialog(context, ref, o, handover: true),
                        icon: const Icon(Icons.checklist),
                        label: const Text(
                          'Checklist Penyerahan',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    if (canReceive)
                      FilledButton.icon(
                        onPressed: () =>
                            _checklistDialog(context, ref, o, handover: false),
                        icon: const Icon(Icons.fact_check_outlined),
                        label: Text(
                          o.isSupplierInbound
                              ? 'Checklist Penerimaan'
                              : 'Submit Penerimaan di Store',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    if (canCancel)
                      OutlinedButton(
                        onPressed: () => _cancel(ref, o),
                        child: const Text(
                          'Batalkan',
                          textAlign: TextAlign.center,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _cancel(WidgetRef ref, StockTransferOrder o) async {
    try {
      await ref.read(stockTransferOrdersRepositoryProvider).cancel(id: o.id);
      AppSnackBar.showSuccess('Transfer dibatalkan.');
      await onChanged();
    } on ApiFailure catch (e) {
      AppSnackBar.showError(e.message);
    }
  }

  Future<void> _checklistDialog(
    BuildContext context,
    WidgetRef ref,
    StockTransferOrder o, {
    required bool handover,
  }) async {
    final controllers = {
      for (final i in o.items)
        i.id: TextEditingController(
          text:
              '${handover ? i.plannedPieces : (i.handedOverPieces ?? i.plannedPieces)}',
        ),
    };
    final noteControllers = {
      for (final i in o.items) i.id: TextEditingController(),
    };
    final reasonController = TextEditingController();
    // Selisih qty admin gudang (penyerahan mutasi / penerimaan
    // gudang luar dari Store) wajib persetujuan Admin Utama.
    // Penerimaan mutasi
    // oleh Admin Utama sendiri tidak perlu persetujuan.
    final approvalApplies = handover || o.isSupplierInbound;
    String? dialogError;

    bool hasDifference() => o.items.any(
      (i) => (int.tryParse(controllers[i.id]!.text) ?? -1) != i.plannedPieces,
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final difference = approvalApplies && hasDifference();
          return AlertDialog(
            title: Text(
              handover ? 'Checklist Penyerahan' : 'Checklist Penerimaan',
            ),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      handover
                          ? 'Qty sama dengan rencana langsung lanjut. '
                                'Stok belum berkurang; berkurang saat '
                                'Admin Utama menerima di Store.'
                          : (o.isSupplierInbound
                                ? 'Qty sama dengan rencana langsung '
                                      'tercatat. Stok Store berkurang '
                                      'dan gudang bertambah qty diterima.'
                                : 'Stok gudang berkurang, Store '
                                      'bertambah qty diterima.'),
                    ),
                    if (difference) ...[
                      const SizedBox(height: 12),
                      Text(
                        handover
                            ? 'Qty beda dari rencana: wajib alasan '
                                  'singkat, lalu menunggu persetujuan '
                                  'Admin Utama. Stok belum berubah dan '
                                  'penerimaan Store belum bisa '
                                  'dilanjutkan sampai disetujui.'
                            : 'Qty beda dari rencana: wajib alasan '
                                  'singkat, lalu menunggu persetujuan '
                                  'Admin Utama. Stok belum bertambah '
                                  'sampai disetujui.',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                    const SizedBox(height: 16),
                    for (final item in o.items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${item.productCode} — ${item.productName} (direncanakan ${item.plannedPieces} pcs${item.handedOverPieces != null ? ', diserahkan ${item.handedOverPieces} pcs' : ''})',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: controllers[item.id],
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    decoration: const InputDecoration(
                                      labelText: 'Qty pcs',
                                      border: OutlineInputBorder(),
                                    ),
                                    onChanged: (_) => setDialogState(() {
                                      dialogError = null;
                                    }),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    controller: noteControllers[item.id],
                                    decoration: const InputDecoration(
                                      labelText: 'Catatan selisih (opsional)',
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    if (approvalApplies) ...[
                      TextField(
                        key: const ValueKey('checklist-qty-reason'),
                        controller: reasonController,
                        maxLines: 2,
                        decoration: InputDecoration(
                          labelText: difference
                              ? 'Alasan selisih (wajib)'
                              : 'Alasan selisih (wajib bila qty beda rencana)',
                          hintText: 'Mis. 2 pcs rusak / kurang kirim...',
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (_) => setDialogState(() {
                          dialogError = null;
                        }),
                      ),
                    ],
                    if (dialogError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        dialogError!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () {
                  if (difference && reasonController.text.trim().length < 3) {
                    setDialogState(() {
                      dialogError =
                          'Alasan selisih wajib diisi singkat karena '
                          'qty beda dari rencana.';
                    });
                    return;
                  }
                  Navigator.pop(context, true);
                },
                child: Text(
                  difference ? 'Ajukan Persetujuan Qty' : 'Submit Checklist',
                ),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    final items = o.items
        .map(
          (i) => (
            itemId: i.id,
            quantityPieces: int.tryParse(controllers[i.id]!.text) ?? -1,
            discrepancyNote: noteControllers[i.id]!.text,
          ),
        )
        .toList();
    if (items.any((e) => e.quantityPieces < 0)) {
      AppSnackBar.showError('Qty harus angka 0 atau lebih.');
      return;
    }
    try {
      final repo = ref.read(stockTransferOrdersRepositoryProvider);
      final reason = reasonController.text.trim();
      final result = handover
          ? await repo.handover(id: o.id, items: items, reason: reason)
          : await repo.receive(id: o.id, items: items, reason: reason);
      AppSnackBar.showSuccess(
        result.isAwaitingQtyApproval
            ? 'Qty beda rencana: pengajuan terkirim, stok belum '
                  'berubah. Menunggu persetujuan Admin Utama.'
            : 'Checklist tersimpan.',
      );
      await onChanged();
    } on ApiFailure catch (e) {
      AppSnackBar.showError(e.message);
    }
  }
}

String _shortDateTimeWib(DateTime value) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  final wib = jakartaWallClock(value);
  final hour = wib.hour.toString().padLeft(2, '0');
  final minute = wib.minute.toString().padLeft(2, '0');
  return '${wib.day} ${months[wib.month - 1]} ${wib.year} • $hour.$minute WIB';
}

String _shortLocation(String value) {
  var label = value.trim();
  label = label.replaceFirst(RegExp(r'^Stock\s+', caseSensitive: false), '');
  label = label.replaceFirst(
    RegExp(r'^Gudang\s+Luar\s+', caseSensitive: false),
    'Gudang ',
  );
  if (label.toLowerCase() == 'gudang store') return 'Store';
  return label;
}

String _transferSummary(StockTransferOrder o) {
  final hasReceived = o.items.any((item) => item.receivedPieces != null);
  final hasHandedOver = o.items.any((item) => item.handedOverPieces != null);
  final total = o.items.fold<int>(
    0,
    (sum, item) =>
        sum +
        (hasReceived
            ? (item.receivedPieces ?? 0)
            : hasHandedOver
            ? (item.handedOverPieces ?? 0)
            : item.plannedPieces),
  );
  final stage = hasReceived
      ? 'diterima'
      : hasHandedOver
      ? 'diserahkan'
      : 'direncanakan';
  return '${o.items.length} item • $total pcs $stage';
}

String _compactItemLine(StockTransferOrderItem item) {
  final quantity =
      item.receivedPieces ?? item.handedOverPieces ?? item.plannedPieces;
  final stages = <String>[
    'rencana ${item.plannedPieces}',
    if (item.handedOverPieces != null) 'diserahkan ${item.handedOverPieces}',
    if (item.receivedPieces != null) 'diterima ${item.receivedPieces}',
  ];
  final hasDifference =
      (item.handedOverPieces != null &&
          item.handedOverPieces != item.plannedPieces) ||
      (item.receivedPieces != null &&
          item.receivedPieces != item.plannedPieces);
  if (!hasDifference) {
    return '${item.productName} ×$quantity'
        '${item.discrepancyNote == null ? '' : ' (${item.discrepancyNote})'}';
  }
  final difference = quantity - item.plannedPieces;
  final signedDifference = difference > 0 ? '+$difference' : '$difference';
  return '${item.productName} ×$quantity — ${stages.join(', ')} '
      '(selisih $signedDifference)'
      '${item.discrepancyNote == null ? '' : ' (${item.discrepancyNote})'}';
}

class _TransferItemRow {
  _TransferItemRow({required this.key});

  final int key;
  int? productId;
  String? productLabel;

  /// Stok tersedia lokasi asal saat barang dipilih: Store untuk
  /// Kirim ke Gudang Luar, gudang asal untuk Mutasi ke Store.
  int? availablePieces;

  /// Stok tersedia per lokasi dari picker katalog Admin Utama,
  /// supaya ganti gudang asal langsung menilai ulang peringatan.
  Map<int, int> availableByLocationId = const {};
  final TextEditingController qty = TextEditingController();

  void dispose() => qty.dispose();
}
