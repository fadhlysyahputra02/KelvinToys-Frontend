import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/network/api_failure.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../products/data/products_repository.dart';
import '../../../products/domain/product.dart';
import '../../domain/stock_location.dart';

/// Picker barang transfer: search kode/nama ke server, hasil
/// dibatasi 10 item per halaman dan halaman berikutnya baru
/// dimuat saat daftar hasil di-scroll ke bawah, supaya katalog
/// ribuan item tidak diambil semua di awal.
class TransferProductSearchField extends StatefulWidget {
  const TransferProductSearchField({
    super.key,
    required this.repository,
    required this.warehouseId,
    required this.warehouseLabel,
    required this.supplier,
    required this.onChanged,
    this.excludedProductIds = const <int>{},
  });

  final ProductsRepository repository;

  /// Gudang tujuan (kirim dari Store) / asal (mutasi) terpilih.
  /// Pada mode [supplier] (kirim Store ke gudang luar) stok yang
  /// ditampilkan adalah stok Store tersedia, karena dari situlah
  /// barang dikirim; pada mutasi stok tersedia gudang asal.
  final int warehouseId;
  final String warehouseLabel;
  final bool supplier;
  final ValueChanged<Product?> onChanged;

  /// Barang yang sudah dipilih baris lain; tidak bisa dipilih lagi.
  final Set<int> excludedProductIds;

  static const int pageSize = 10;

  @override
  State<TransferProductSearchField> createState() =>
      _TransferProductSearchFieldState();
}

class _TransferProductSearchFieldState
    extends State<TransferProductSearchField> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  final _scrollController = ScrollController();
  Timer? _debounce;

  Product? _selected;
  List<Product> _results = const [];
  String _query = '';
  int _page = 0;
  int _lastPage = 1;
  int _total = 0;
  bool _open = false;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  int _requestToken = 0;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (_focusNode.hasFocus) {
      if (!_open) {
        setState(() => _open = true);
        if (_results.isEmpty && !_loading) _fetchPage(1);
      }
    }
    // Kehilangan fokus TIDAK menutup panel: klik mouse di web
    // memindahkan fokus saat pointer turun, dan panel yang tutup
    // sebelum pointer naik membatalkan tap hasil (bug barang tidak
    // terpilih). Panel hanya tutup saat tap di luar (TapRegion)
    // atau setelah barang dipilih.
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _loading || _loadingMore) return;
    final position = _scrollController.position;
    if (position.pixels > 40 &&
        position.pixels >= position.maxScrollExtent - 80 &&
        _page < _lastPage) {
      _fetchPage(_page + 1, append: true);
    }
  }

  void _onQueryChanged(String value) {
    if (_selected != null) {
      _selected = null;
      widget.onChanged(null);
    }
    _query = value.trim();
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _fetchPage(1);
    });
    setState(() => _open = true);
  }

  Future<void> _fetchPage(int page, {bool append = false}) async {
    final token = ++_requestToken;
    setState(() {
      if (append) {
        _loadingMore = true;
      } else {
        _loading = true;
      }
      _error = null;
    });
    try {
      final result = await widget.repository.fetchProducts(
        page: page,
        perPage: TransferProductSearchField.pageSize,
        search: _query.isEmpty ? null : _query,
        isActive: true,
        sortBy: 'item_code',
        sortDir: 'asc',
      );
      if (!mounted || token != _requestToken) return;
      setState(() {
        _results = append ? [..._results, ...result.items] : result.items;
        _page = result.pagination.currentPage;
        _lastPage = result.pagination.lastPage;
        _total = result.pagination.total;
        _loading = false;
        _loadingMore = false;
      });
      if (!append && _scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    } on ApiFailure catch (e) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _error = e.message;
        _loading = false;
        _loadingMore = false;
        if (!append) _results = const [];
      });
    }
  }

  void _select(Product product) {
    if (_selected?.id == product.id && !_open) return;
    _debounce?.cancel();
    _requestToken++;
    setState(() {
      _selected = product;
      _open = false;
      _controller.text = '${product.itemCode} — ${product.name}';
      _controller.selection = TextSelection.collapsed(
        offset: _controller.text.length,
      );
    });
    widget.onChanged(product);
    _focusNode.unfocus();
  }

  String _stockLabel(Product product) {
    if (widget.supplier) {
      final store = product.stockLocations
          .where((l) => l.type == StockLocationType.store)
          .firstOrNull;
      return 'Stok Store tersedia: ${store?.availablePieces ?? 0} pcs';
    }
    final location = product.stockLocations
        .where((l) => l.id == widget.warehouseId)
        .firstOrNull;
    return 'Tersedia ${widget.warehouseLabel}: '
        '${location?.availablePieces ?? 0} pcs';
  }

  @override
  Widget build(BuildContext context) {
    return TapRegion(
      onTapOutside: (_) {
        if (_open) setState(() => _open = false);
      },
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _controller,
          focusNode: _focusNode,
          onChanged: _onQueryChanged,
          decoration: InputDecoration(
            labelText: 'Barang',
            hintText: 'Cari kode atau nama barang',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _loading
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : (_controller.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Bersihkan',
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _controller.clear();
                            _onQueryChanged('');
                          },
                        )),
          ),
        ),
        if (_selected != null && !_open)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _stockLabel(_selected!),
              style: const TextStyle(color: AppTheme.mutedText, fontSize: 12.5),
            ),
          ),
        if (_open) _resultsPanel(),
        ],
      ),
    );
  }

  Widget _resultsPanel() {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      constraints: const BoxConstraints(maxHeight: 320),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: _panelContent(),
    );
  }

  Widget _panelContent() {
    if (_loading && _results.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null && _results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => _fetchPage(1),
              child: const Text('Coba Lagi'),
            ),
          ],
        ),
      );
    }
    if (_results.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('Barang tidak ditemukan.'),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Text(
            'Menampilkan ${_results.length} dari $_total barang'
            '${_page < _lastPage ? ' — scroll untuk memuat lagi' : ''}',
            style: const TextStyle(color: AppTheme.mutedText, fontSize: 12),
          ),
        ),
        Flexible(
          child: ListView.builder(
            controller: _scrollController,
            shrinkWrap: true,
            itemCount: _results.length + (_loadingMore ? 1 : 0),
            itemBuilder: (context, index) {
              if (index >= _results.length) {
                return const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                );
              }
              final product = _results[index];
              final excluded = widget.excludedProductIds.contains(product.id);
              // Pilih saat pointer turun, bukan menunggu tap selesai:
              // klik web yang lambat tetap terpilih walau fokus field
              // sudah pindah sebelum pointer naik.
              return Listener(
                onPointerDown: excluded ? null : (_) => _select(product),
                child: ListTile(
                dense: true,
                enabled: !excluded,
                title: Text(
                  '${product.itemCode} — ${product.name}',
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  excluded
                      ? 'Sudah dipilih di baris lain'
                      : _stockLabel(product),
                ),
                onTap: excluded ? null : () => _select(product),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
