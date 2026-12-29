import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../warehouse/domain/warehouse_models.dart';
import '../data/stock_locations_repository.dart';
import '../data/warehouse_transfer_requests_repository.dart';
import '../domain/stock_location.dart';
import '../domain/stock_transfer.dart';
import '../domain/warehouse_transfer_request.dart';
import 'transfer_request_widgets.dart';

/// Admin Gudang: ajukan pindah stok dari gudang tugasnya ke Store,
/// dan lihat status pengajuannya (menunggu/disetujui/ditolak).
///
/// Pengajuan tidak menggerakkan stok: qty yang diajukan tetap di
/// gudang ini sampai Admin Utama menyetujuinya, dan tetap di sini
/// bila ditolak. Hasil keputusan juga dikirim backend sebagai
/// notifikasi. Qty divalidasi tidak melebihi stok tersedia gudang
/// ini; backend menegakkan batas yang sama dan errornya
/// ditampilkan apa adanya di form.
class WarehouseTransferRequestsPage extends ConsumerStatefulWidget {
  const WarehouseTransferRequestsPage({
    super.key,
    this.initialProductId,
    this.initialQuantityPieces,
    this.initialReason,
  });

  /// Isian awal dari edit qty turun / hapus baris gudang luar:
  /// penurunan qty Admin Gudang tidak langsung kembali ke Store,
  /// melainkan diajukan sebesar qty selisih / qty penuh baris itu
  /// dan baru bergerak setelah disetujui Admin Utama. Nilai tetap
  /// bisa diubah sebelum pengajuan dikirim.
  final int? initialProductId;
  final int? initialQuantityPieces;
  final String? initialReason;

  @override
  ConsumerState<WarehouseTransferRequestsPage> createState() =>
      _WarehouseTransferRequestsPageState();
}

class _WarehouseTransferRequestsPageState
    extends ConsumerState<WarehouseTransferRequestsPage> {
  final _formKey = GlobalKey<FormState>();
  final _qtyController = TextEditingController();
  final _reasonController = TextEditingController();

  bool _isLoading = true;
  bool _isSubmitting = false;
  ApiFailure? _error;
  List<WarehouseProduct> _products = const <WarehouseProduct>[];
  StockLocation? _stockLocation;
  int? _productId;
  String? _formError;

  /// Filter status daftar pengajuan; `null` = semua status.
  WarehouseTransferRequestStatus? _statusFilter;
  List<WarehouseTransferRequest> _requests = const <WarehouseTransferRequest>[];
  ApiFailure? _requestsError;

  /// `true` selama isian awal dari edit turun/hapus masih berlaku;
  /// dimatikan bila barang isian awal tidak ada di gudang ini.
  bool _hasPrefill = false;

  @override
  void initState() {
    super.initState();
    final initialQuantity = widget.initialQuantityPieces;
    _hasPrefill =
        widget.initialProductId != null &&
        initialQuantity != null &&
        initialQuantity > 0;
    if (_hasPrefill) {
      _productId = widget.initialProductId;
      _qtyController.text = '$initialQuantity';
      final initialReason = widget.initialReason?.trim() ?? '';
      if (initialReason.isNotEmpty) {
        _reasonController.text = initialReason;
      }
    }
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _qtyController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  WarehouseProduct? get _selectedProduct {
    for (final product in _products) {
      if (product.id == _productId) return product;
    }
    return null;
  }

  /// Label gudang tugas `Gudang [nama]` tanpa kata "Luar".
  String get _warehouseLabel {
    final location = _stockLocation;
    if (location != null) return location.transferLabel;
    final authState = ref.read(authControllerProvider);
    final user = authState is AuthAuthenticated ? authState.user : null;
    final name = user?.stockLocationName;
    if (name != null && name.trim().isNotEmpty) {
      return stockLocationTransferLabel(
        type: StockLocationType.external,
        name: name,
      );
    }
    return 'Gudang';
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      // Semua barang gudang ini (per halaman 100) agar pilihan
      // barang tidak terpotong halaman pertama saja.
      final products = <WarehouseProduct>[];
      StockLocation? stockLocation;
      var page = 1;
      var lastPage = 1;
      do {
        final result = await ref
            .read(stockLocationsRepositoryProvider)
            .fetchExternalWarehouseProducts(page: page, perPage: 100);
        products.addAll(result.items.where((item) => item.inStockLocation));
        stockLocation ??= result.stockLocation;
        lastPage = result.pagination.lastPage;
        page++;
      } while (page <= lastPage && page <= 20);

      // Daftar pengajuan bersifat pendamping form; gagal
      // memuatnya ditampilkan di bagiannya sendiri.
      var requests = _requests;
      ApiFailure? requestsError;
      try {
        requests = await ref
            .read(warehouseTransferRequestsRepositoryProvider)
            .fetchTransferRequests(status: _statusFilter);
      } on ApiFailure catch (failure) {
        requestsError = failure;
      }
      if (!mounted) return;
      // Barang isian awal (edit turun/hapus) sudah tidak ada di
      // gudang ini: buang isian qty/alasannya agar tidak terkirim
      // untuk barang lain yang terpilih otomatis.
      final prefillProductMissing =
          _hasPrefill &&
          !products.any((product) => product.id == widget.initialProductId);
      if (prefillProductMissing) {
        _hasPrefill = false;
        _qtyController.clear();
        _reasonController.clear();
      }
      setState(() {
        _products = products;
        _stockLocation = stockLocation;
        _productId = products.any((product) => product.id == _productId)
            ? _productId
            : (products.isEmpty ? null : products.first.id);
        _requests = requests;
        _requestsError = requestsError;
        _isLoading = false;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _error = failure;
        _isLoading = false;
      });
    }
  }

  Future<void> _loadRequests() async {
    try {
      final requests = await ref
          .read(warehouseTransferRequestsRepositoryProvider)
          .fetchTransferRequests(status: _statusFilter);
      if (!mounted) return;
      setState(() {
        _requests = requests;
        _requestsError = null;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() => _requestsError = failure);
    }
  }

  Future<void> _submit() async {
    final product = _selectedProduct;
    if (product == null) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final quantity = int.tryParse(_qtyController.text.trim());
    final quantityError = validateTransferQuantity(
      quantityPieces: quantity,
      availablePieces: product.availableStock,
      sourceLabel: _warehouseLabel,
    );
    if (quantityError != null) {
      setState(() => _formError = quantityError);
      return;
    }
    final reason = _reasonController.text.trim();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ajukan pindah stok ke Store?'),
        content: Text(
          '${product.itemCode} — ${product.name}\n'
          'Dari: $_warehouseLabel\n'
          'Ke: Store\n'
          'Qty: $quantity pcs\n'
          'Alasan: ${reason.isEmpty ? 'Tidak ada alasan.' : reason}\n\n'
          'Ini pengajuan, bukan pindahan langsung: stok belum '
          'bergerak dan tetap di $_warehouseLabel sampai Admin '
          'Utama menyetujuinya. Hasil keputusannya tampil di '
          'daftar pengajuan di bawah dan sebagai notifikasi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Ya, ajukan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isSubmitting = true;
      _formError = null;
    });
    try {
      final result = await ref
          .read(warehouseTransferRequestsRepositoryProvider)
          .createTransferRequest(
            productId: product.id,
            quantityPieces: quantity!,
            reason: reason,
          );
      if (!mounted) return;
      AppSnackBar.showSuccess(result.message);
      _hasPrefill = false;
      _qtyController.clear();
      _reasonController.clear();
      await _load();
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      // Error backend ditampilkan jelas di form, termasuk rincian
      // per field bila backend mengirimnya (mis. qty melebihi
      // stok tersedia gudang ini menurut data server terbaru).
      final fieldMessages = failure is ValidationFailure
          ? failure.fieldErrors.values.expand((messages) => messages).toList()
          : const <String>[];
      setState(
        () => _formError = fieldMessages.isEmpty
            ? failure.message
            : <String>[failure.message, ...fieldMessages].join('\n'),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final authState = ref.watch(authControllerProvider);
    final user = authState is AuthAuthenticated ? authState.user : null;
    final isUnbound = user?.isUnboundWarehouseAdmin ?? false;
    final product = _selectedProduct;
    final available = product?.availableStock;
    final canSubmit =
        !_isSubmitting && !isUnbound && product != null && available != 0;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: _load,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Pengajuan Pindah Stok',
                subtitle:
                    'Ajukan pindah stok $_warehouseLabel ke Store. '
                    'Stok belum bergerak sebelum disetujui Admin '
                    'Utama.',
                onBack: () => context.go(AppRoutes.warehouseProducts),
                backTooltip: 'Kembali ke Barang Gudang',
                actions: [
                  OutlinedButton.icon(
                    onPressed: () =>
                        context.push(AppRoutes.warehouseStockMovements),
                    icon: const Icon(Icons.history_outlined, size: 18),
                    label: const Text('Riwayat Stok'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (isUnbound)
                const AppEmptyState(
                  icon: Icons.warehouse_outlined,
                  title: 'Belum terikat gudang',
                  message:
                      'Akun Admin Gudang ini belum terikat ke satu '
                      'gudang. Hubungi Admin Utama agar diikat dulu '
                      'sebelum mengajukan pindah stok.',
                )
              else if (_isLoading)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (_error != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Text(
                          _error!.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.error,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(_error!.message),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _load,
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (_products.isEmpty)
                const AppEmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: 'Belum ada barang di gudang ini',
                  message:
                      'Barang yang ada di gudang ini akan bisa '
                      'diajukan pindah ke Store dari halaman ini.',
                )
              else
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_hasPrefill) ...[
                            Container(
                              key: const ValueKey(
                                'transfer-request-prefill-info',
                              ),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppTheme.orangeSoftTint,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: AppTheme.orangeBorderTint,
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(
                                    Icons.fact_check_outlined,
                                    size: 18,
                                    color: AppTheme.deepOrange,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Form terisi dari penurunan qty / '
                                      'hapus baris gudang: qty '
                                      '${widget.initialQuantityPieces} pcs '
                                      'diajukan pindah ke Store, bukan '
                                      'langsung dikembalikan. Periksa '
                                      'lalu kirim pengajuan; stok belum '
                                      'bergerak sebelum disetujui '
                                      'Admin Utama.',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: AppTheme.inkText,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                          AppSearchableDropdown<int>(
                            label: 'Barang',
                            value: _productId,
                            searchHint: 'Cari kode atau nama barang',
                            emptyMessage:
                                'Barang tidak ditemukan. Coba kata '
                                'kunci lain.',
                            options: [
                              for (final item in _products)
                                AppFilterOption<int>(
                                  value: item.id,
                                  label:
                                      '${item.itemCode} — ${item.name} '
                                      '(tersedia ${item.availableStock} '
                                      'pcs)',
                                ),
                            ],
                            onChanged: (value) => setState(() {
                              _productId = value;
                              _formError = null;
                            }),
                          ),
                          if (product != null) ...[
                            const SizedBox(height: 16),
                            _RequestRouteSummary(
                              warehouseLabel: _warehouseLabel,
                              physical: product.physicalStock,
                              available: product.availableStock,
                              reserved: product.totalReservedStock,
                            ),
                          ],
                          const SizedBox(height: 16),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final qtyField = TextFormField(
                                key: const ValueKey('transfer-request-qty'),
                                controller: _qtyController,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                decoration: InputDecoration(
                                  labelText: 'Qty Diajukan (pcs)',
                                  hintText: available == null
                                      ? 'Contoh: 10'
                                      : 'Maksimal $available pcs',
                                  border: const OutlineInputBorder(),
                                ),
                                validator: (value) => validateTransferQuantity(
                                  quantityPieces: int.tryParse(
                                    (value ?? '').trim(),
                                  ),
                                  availablePieces: available,
                                  sourceLabel: _warehouseLabel,
                                ),
                              );
                              final reasonField = TextFormField(
                                key: const ValueKey('transfer-request-reason'),
                                controller: _reasonController,
                                maxLines: 2,
                                decoration: const InputDecoration(
                                  labelText: 'Alasan (opsional)',
                                  hintText:
                                      'Contoh: stok Store menipis, '
                                      'gudang masih cukup',
                                  border: OutlineInputBorder(),
                                ),
                              );
                              if (constraints.maxWidth < 720) {
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    qtyField,
                                    const SizedBox(height: 16),
                                    reasonField,
                                  ],
                                );
                              }
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: qtyField),
                                  const SizedBox(width: 16),
                                  Expanded(flex: 2, child: reasonField),
                                ],
                              );
                            },
                          ),
                          if (_formError != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              _formError!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.error,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            key: const ValueKey('transfer-request-submit'),
                            onPressed: canSubmit ? _submit : null,
                            icon: const Icon(Icons.send_outlined),
                            label: Text(
                              _isSubmitting
                                  ? 'Mengirim pengajuan...'
                                  : available == 0
                                  ? 'Stok tersedia di $_warehouseLabel '
                                        'kosong'
                                  : 'Ajukan Pindah ke Store',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              Text(
                'Pengajuan Saya',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              AppFilterDropdown<WarehouseTransferRequestStatus?>(
                key: const ValueKey('my-transfer-request-status-filter'),
                label: 'Status Pengajuan',
                value: _statusFilter,
                options: const [
                  AppFilterOption<WarehouseTransferRequestStatus?>(
                    value: null,
                    label: 'Semua Status',
                  ),
                  AppFilterOption<WarehouseTransferRequestStatus?>(
                    value: WarehouseTransferRequestStatus.pending,
                    label: 'Menunggu Persetujuan',
                  ),
                  AppFilterOption<WarehouseTransferRequestStatus?>(
                    value: WarehouseTransferRequestStatus.approved,
                    label: 'Disetujui',
                  ),
                  AppFilterOption<WarehouseTransferRequestStatus?>(
                    value: WarehouseTransferRequestStatus.rejected,
                    label: 'Ditolak',
                  ),
                ],
                onChanged: (value) {
                  setState(() => _statusFilter = value);
                  _loadRequests();
                },
              ),
              const SizedBox(height: 16),
              if (_requestsError != null)
                Card(
                  color: theme.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(child: Text(_requestsError!.message)),
                        TextButton(
                          onPressed: _loadRequests,
                          child: const Text('Coba lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (!_isLoading && _requests.isEmpty)
                const AppEmptyState(
                  icon: Icons.fact_check_outlined,
                  title: 'Belum ada pengajuan',
                  message:
                      'Pengajuan pindah stok yang Anda kirim akan '
                      'tampil di sini beserta statusnya: menunggu '
                      'persetujuan, disetujui, atau ditolak.',
                )
              else
                for (final request in _requests)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TransferRequestCard(request: request),
                  ),
              const SizedBox(height: 72),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ringkasan rute pengajuan simetris: kotak gudang asal dan Store
/// sama lebar (web) / sama penuh bertumpuk (mobile), dengan stok
/// fisik/tersedia/reservasi gudang asal.
class _RequestRouteSummary extends StatelessWidget {
  const _RequestRouteSummary({
    required this.warehouseLabel,
    required this.physical,
    required this.available,
    required this.reserved,
  });

  final String warehouseLabel;
  final int physical;
  final int available;
  final int reserved;

  @override
  Widget build(BuildContext context) {
    final source = _RouteBox(
      caption: 'Dari',
      label: warehouseLabel,
      detail:
          'Fisik $physical pcs • tersedia $available pcs'
          '${reserved > 0 ? ' • reservasi $reserved pcs' : ''}',
    );
    const destination = _RouteBox(
      caption: 'Ke',
      label: 'Store',
      detail: 'Bertambah sebesar qty pengajuan bila disetujui',
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 720) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              source,
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Icon(Icons.arrow_downward_outlined, size: 20),
              ),
              destination,
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: source),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Center(
                  child: Icon(Icons.arrow_forward_outlined, size: 22),
                ),
              ),
              const Expanded(child: destination),
            ],
          ),
        );
      },
    );
  }
}

class _RouteBox extends StatelessWidget {
  const _RouteBox({
    required this.caption,
    required this.label,
    required this.detail,
  });

  final String caption;
  final String label;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.orangeSoftTint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.orangeBorderTint),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            caption,
            style: theme.textTheme.labelMedium?.copyWith(
              color: AppTheme.mutedText,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppTheme.deepOrange,
            ),
          ),
          const SizedBox(height: 4),
          Text(detail, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}
