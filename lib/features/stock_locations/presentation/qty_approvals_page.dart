import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/indonesian_date.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/qty_approvals_repository.dart';
import '../domain/qty_approval.dart';

/// Halaman Persetujuan Qty.
///
/// Admin Utama: menyetujui/menolak pengajuan perubahan qty admin
/// gudang (koreksi Edit Qty, selisih penerimaan supplier, selisih
/// penyerahan mutasi). Admin Gudang: melihat status pengajuannya
/// sendiri. Selama menunggu, stok belum berubah.
class QtyApprovalsPage extends ConsumerStatefulWidget {
  const QtyApprovalsPage({super.key});

  @override
  ConsumerState<QtyApprovalsPage> createState() => _QtyApprovalsPageState();
}

class _QtyApprovalsPageState extends ConsumerState<QtyApprovalsPage> {
  bool _loading = true;
  ApiFailure? _error;
  List<QtyApproval> _approvals = const [];
  String? _statusFilter;
  int? _busyId;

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
      final items = await ref
          .read(qtyApprovalsRepositoryProvider)
          .fetchApprovals(status: _statusFilter);
      if (!mounted) return;
      setState(() {
        _approvals = items;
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

  Future<void> _decide(QtyApproval approval, {required bool approve}) async {
    String? note;
    if (!approve) {
      final controller = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Tolak Pengajuan Qty'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Stok tidak berubah. Admin gudang bisa mengajukan '
                  'ulang atau checklist ulang dengan qty yang benar.',
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: controller,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Catatan penolakan (opsional)',
                    hintText: 'Mis. hitung ulang dulu...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Tolak Pengajuan'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      note = controller.text.trim();
    }

    setState(() => _busyId = approval.id);
    try {
      final repo = ref.read(qtyApprovalsRepositoryProvider);
      if (approve) {
        await repo.approve(id: approval.id);
        AppSnackBar.showSuccess(
          'Pengajuan disetujui. Perubahan qty sudah diterapkan.',
        );
      } else {
        await repo.reject(id: approval.id, note: note);
        AppSnackBar.showSuccess('Pengajuan ditolak. Stok tidak berubah.');
      }
      await _load();
    } on ApiFailure catch (e) {
      AppSnackBar.showError(e.message);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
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
            title: 'Persetujuan Qty',
            subtitle: isAdmin
                ? 'Perubahan qty admin gudang menunggu keputusan Anda. '
                      'Stok belum berubah sampai disetujui.'
                : 'Status pengajuan perubahan qty Anda. Stok belum '
                      'berubah sampai Admin Utama menyetujui.',
            titleTrailing: IconButton(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              tooltip: 'Muat ulang',
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String?>(
            key: const ValueKey('qty-approval-status-filter'),
            initialValue: _statusFilter,
            decoration: const InputDecoration(
              labelText: 'Status',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: null, child: Text('Semua status')),
              DropdownMenuItem(
                value: 'pending',
                child: Text('Menunggu persetujuan'),
              ),
              DropdownMenuItem(value: 'approved', child: Text('Disetujui')),
              DropdownMenuItem(value: 'rejected', child: Text('Ditolak')),
            ],
            onChanged: (value) {
              setState(() => _statusFilter = value);
              _load();
            },
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            )
          else if (_error != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_error!.message),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Coba Lagi'),
                    ),
                  ],
                ),
              ),
            )
          else if (_approvals.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('Belum ada pengajuan perubahan qty.'),
              ),
            )
          else
            for (final approval in _approvals)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _QtyApprovalCard(
                  approval: approval,
                  isAdmin: isAdmin,
                  busy: _busyId == approval.id,
                  onApprove: () => _decide(approval, approve: true),
                  onReject: () => _decide(approval, approve: false),
                ),
              ),
        ],
      ),
    );
  }
}

class _QtyApprovalCard extends StatelessWidget {
  const _QtyApprovalCard({
    required this.approval,
    required this.isAdmin,
    required this.busy,
    required this.onApprove,
    required this.onReject,
  });

  final QtyApproval approval;
  final bool isAdmin;
  final bool busy;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final a = approval;
    final stockNote = switch (a.status) {
      'pending' => 'Stok belum berubah, menunggu persetujuan Admin Utama.',
      'approved' => 'Disetujui, perubahan qty sudah diterapkan.',
      'rejected' => 'Ditolak, stok tidak berubah.',
      _ => a.statusLabel,
    };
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
                  a.transferOrderId != null
                      ? '${a.typeLabel} • Transfer #${a.transferOrderId}'
                      : a.typeLabel,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                Chip(label: Text(a.shortStatusLabel)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                if (a.requestedByName != null) 'Diajukan ${a.requestedByName}',
                if (a.stockLocationLabel != null) a.stockLocationLabel!,
                if (a.createdAt != null) _shortDateTimeWib(a.createdAt!),
              ].join(' • '),
              style: const TextStyle(color: AppTheme.mutedText),
            ),
            const SizedBox(height: 10),
            for (final item in a.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '• ${item.productName} (${item.productCode}): '
                  '${a.beforeLabel.toLowerCase()} ${item.quantityBefore} pcs '
                  '→ diajukan ${item.quantityRequested} pcs '
                  '(selisih ${item.signedDelta})',
                ),
              ),
            const SizedBox(height: 4),
            Text('Alasan: ${a.reason}'),
            if (a.reviewNote != null && a.reviewNote!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Catatan Admin Utama: ${a.reviewNote}'),
            ],
            if (a.reviewedByName != null) ...[
              const SizedBox(height: 4),
              Text(
                'Diputuskan ${a.reviewedByName}'
                '${a.reviewedAt != null ? ' • ${_shortDateTimeWib(a.reviewedAt!)}' : ''}',
                style: const TextStyle(color: AppTheme.mutedText),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              stockNote,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (isAdmin && a.isPending) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        key: ValueKey('qty-approval-reject-${a.id}'),
                        onPressed: busy ? null : onReject,
                        child: const Text('Tolak', textAlign: TextAlign.center),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: FilledButton(
                        key: ValueKey('qty-approval-approve-${a.id}'),
                        onPressed: busy ? null : onApprove,
                        child: Text(
                          busy ? 'Memproses...' : 'Setujui',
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
      ),
    );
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
