import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../data/warehouse_transfer_requests_repository.dart';
import '../domain/warehouse_transfer_request.dart';
import 'transfer_request_widgets.dart';

/// Admin Utama: persetujuan pengajuan pindah stok dari Admin
/// Gudang (gudang tugasnya -> Store).
///
/// Daftar awal menampilkan pengajuan yang menunggu keputusan;
/// filter status bisa diganti ke disetujui/ditolak/semua. Stok
/// pengajuan yang menunggu belum bergerak: menyetujui memindahkan
/// stoknya ke Store, menolak membiarkannya di gudang asal. Kedua
/// keputusan meminta konfirmasi yang menyebut barang, qty, rute,
/// dan pengaju, dan error backend (mis. stok tersedia sudah
/// berubah) ditampilkan apa adanya.
class AdminTransferRequestsPage extends ConsumerStatefulWidget {
  const AdminTransferRequestsPage({super.key});

  @override
  ConsumerState<AdminTransferRequestsPage> createState() =>
      _AdminTransferRequestsPageState();
}

class _AdminTransferRequestsPageState
    extends ConsumerState<AdminTransferRequestsPage> {
  bool _isLoading = true;
  ApiFailure? _error;

  /// Filter status terpilih; `null` = semua status.
  WarehouseTransferRequestStatus? _statusFilter =
      WarehouseTransferRequestStatus.pending;
  List<WarehouseTransferRequest> _requests = const <WarehouseTransferRequest>[];

  /// ID pengajuan yang sedang diputuskan, untuk menonaktifkan
  /// tombolnya selama permintaan berjalan.
  int? _decidingId;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final requests = await ref
          .read(warehouseTransferRequestsRepositoryProvider)
          .fetchTransferRequests(status: _statusFilter);
      if (!mounted) return;
      setState(() {
        _requests = requests;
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

  Future<void> _approve(WarehouseTransferRequest request) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Setujui pengajuan pindah stok?'),
        content: Text(
          '${request.productLabel}\n'
          'Dari: ${request.fromLabel}\n'
          'Ke: ${request.toLabel}\n'
          'Qty: ${request.quantityPieces} pcs\n'
          '${request.requestedBy == null ? '' : 'Diajukan oleh: ${request.requestedBy!.displayName}\n'}'
          'Alasan: ${request.reason ?? 'Tidak ada alasan.'}\n\n'
          'Setelah disetujui, stok ${request.fromLabel} berkurang '
          'dan stok Store bertambah sebesar qty ini, tercatat di '
          'riwayat pergerakan stok. Admin Gudang menerima '
          'notifikasi hasil keputusan ini.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Ya, setujui'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _decide(
      request,
      () => ref
          .read(warehouseTransferRequestsRepositoryProvider)
          .approveTransferRequest(id: request.id),
    );
  }

  Future<void> _reject(WarehouseTransferRequest request) async {
    // Dialog mengembalikan alasan penolakan (boleh kosong), atau
    // null bila dibatalkan. Controller alasan dimiliki dialog itu
    // sendiri agar tidak di-dispose saat animasi keluar berjalan.
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => _RejectRequestDialog(request: request),
    );
    if (reason == null || !mounted) return;
    await _decide(
      request,
      () => ref
          .read(warehouseTransferRequestsRepositoryProvider)
          .rejectTransferRequest(id: request.id, reason: reason),
    );
  }

  Future<void> _decide(
    WarehouseTransferRequest request,
    Future<WarehouseTransferRequestResult> Function() action,
  ) async {
    setState(() => _decidingId = request.id);
    try {
      final result = await action();
      if (!mounted) return;
      AppSnackBar.showSuccess(result.message);
      await _load();
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      // Error backend ditampilkan jelas, termasuk rincian per
      // field bila backend mengirimnya (mis. qty melebihi stok
      // tersedia gudang asal menurut data server terbaru).
      final fieldMessages = failure is ValidationFailure
          ? failure.fieldErrors.values.expand((messages) => messages).toList()
          : const <String>[];
      AppSnackBar.showError(
        fieldMessages.isEmpty
            ? failure.message
            : <String>[failure.message, ...fieldMessages].join('\n'),
      );
      // Daftar dimuat ulang agar status yang tampil tetap sesuai
      // server (mis. pengajuan sudah diputuskan lebih dulu).
      await _load();
    } finally {
      if (mounted) setState(() => _decidingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pendingCount = _requests.where((r) => r.status.isPending).length;
    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: _load,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Persetujuan Perpindahan',
                subtitle:
                    'Pengajuan pindah stok dari Admin Gudang ke Store. '
                    'Stok belum bergerak sebelum Anda menyetujuinya.',
                onBack: () => context.go(AppRoutes.adminStockTransfer),
                backTooltip: 'Kembali ke Transfer Stok',
                actions: [
                  OutlinedButton.icon(
                    onPressed: () => context.push(AppRoutes.adminMovements),
                    icon: const Icon(Icons.history_outlined, size: 18),
                    label: const Text('Riwayat Pergerakan'),
                  ),
                  FilledButton.icon(
                    onPressed: () => context.push(AppRoutes.adminStockTransfer),
                    icon: const Icon(Icons.swap_horiz_outlined, size: 18),
                    label: const Text('Transfer Langsung'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              AppFilterDropdown<WarehouseTransferRequestStatus?>(
                key: const ValueKey('transfer-request-status-filter'),
                label: 'Status Pengajuan',
                value: _statusFilter,
                options: const [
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
                  AppFilterOption<WarehouseTransferRequestStatus?>(
                    value: null,
                    label: 'Semua Status',
                  ),
                ],
                onChanged: (value) {
                  setState(() => _statusFilter = value);
                  _load();
                },
              ),
              const SizedBox(height: 16),
              if (_isLoading)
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
              else if (_requests.isEmpty)
                AppEmptyState(
                  icon: Icons.fact_check_outlined,
                  title: _statusFilter == WarehouseTransferRequestStatus.pending
                      ? 'Tidak ada pengajuan menunggu'
                      : 'Tidak ada pengajuan',
                  message:
                      _statusFilter == WarehouseTransferRequestStatus.pending
                      ? 'Pengajuan pindah stok dari Admin Gudang yang '
                            'menunggu persetujuan akan tampil di sini.'
                      : 'Belum ada pengajuan dengan status ini.',
                )
              else ...[
                if (pendingCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      '$pendingCount pengajuan menunggu keputusan Anda.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                for (final request in _requests)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TransferRequestCard(
                      request: request,
                      actions: request.status.isPending
                          ? _DecisionButtons(
                              deciding: _decidingId == request.id,
                              onApprove: _decidingId == null
                                  ? () => _approve(request)
                                  : null,
                              onReject: _decidingId == null
                                  ? () => _reject(request)
                                  : null,
                            )
                          : null,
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

/// Tombol Tolak dan Setujui sama lebar berdampingan, di web
/// maupun mobile, agar tidak ada yang terpotong atau timpang.
class _DecisionButtons extends StatelessWidget {
  const _DecisionButtons({
    required this.deciding,
    required this.onApprove,
    required this.onReject,
  });

  final bool deciding;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: onReject,
            icon: const Icon(Icons.close_outlined, size: 18),
            label: const Text('Tolak'),
            style: OutlinedButton.styleFrom(
              foregroundColor: colorScheme.error,
              side: BorderSide(color: colorScheme.error),
              minimumSize: const Size(0, 48),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.icon(
            onPressed: onApprove,
            icon: const Icon(Icons.check_outlined, size: 18),
            label: Text(deciding ? 'Memproses...' : 'Setujui'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          ),
        ),
      ],
    );
  }
}

/// Konfirmasi penolakan pengajuan dengan alasan opsional.
/// Mengembalikan alasan (boleh kosong) bila dikonfirmasi, `null`
/// bila dibatalkan.
class _RejectRequestDialog extends StatefulWidget {
  const _RejectRequestDialog({required this.request});

  final WarehouseTransferRequest request;

  @override
  State<_RejectRequestDialog> createState() => _RejectRequestDialogState();
}

class _RejectRequestDialogState extends State<_RejectRequestDialog> {
  final _reasonController = TextEditingController();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    return AlertDialog(
      title: const Text('Tolak pengajuan pindah stok?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${request.productLabel}\n'
              'Dari: ${request.fromLabel}\n'
              'Ke: ${request.toLabel}\n'
              'Qty: ${request.quantityPieces} pcs\n'
              '${request.requestedBy == null ? '' : 'Diajukan oleh: ${request.requestedBy!.displayName}\n'}'
              'Alasan pengajuan: ${request.reason ?? 'Tidak ada alasan.'}\n\n'
              'Pengajuan ditolak dan stok tetap di '
              '${request.fromLabel}, tidak berpindah ke Store. '
              'Admin Gudang menerima notifikasi hasil keputusan ini.',
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('reject-reason'),
              controller: _reasonController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Alasan penolakan (opsional)',
                hintText: 'Contoh: stok gudang masih dibutuhkan di sana',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_reasonController.text),
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          child: const Text('Ya, tolak'),
        ),
      ],
    );
  }
}
