import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/indonesian_date.dart';
import '../../../core/widgets/status_badge.dart';
import '../domain/warehouse_transfer_request.dart';

/// Chip status pengajuan: menunggu (oranye), disetujui (hijau),
/// ditolak (merah) — selalu dengan ikon + teks, bukan warna saja.
class TransferRequestStatusBadge extends StatelessWidget {
  const TransferRequestStatusBadge({required this.status, super.key});

  final WarehouseTransferRequestStatus status;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return switch (status) {
      WarehouseTransferRequestStatus.pending => StatusBadge(
        label: status.displayLabel,
        icon: Icons.hourglass_top_outlined,
        backgroundColor: AppTheme.orangeSoftTint,
        foregroundColor: AppTheme.deepOrange,
        borderColor: AppTheme.orangeBorderTint,
      ),
      WarehouseTransferRequestStatus.approved => StatusBadge(
        label: status.displayLabel,
        icon: Icons.check_circle_outline,
        backgroundColor: const Color(0xFFCCFBF1),
        foregroundColor: const Color(0xFF0F3D38),
        borderColor: const Color(0xFF99F6E4),
      ),
      WarehouseTransferRequestStatus.rejected => StatusBadge(
        label: status.displayLabel,
        icon: Icons.cancel_outlined,
        backgroundColor: colorScheme.errorContainer,
        foregroundColor: colorScheme.onErrorContainer,
        borderColor: colorScheme.error.withValues(alpha: 0.25),
      ),
    };
  }
}

/// Kartu satu pengajuan pindah stok, dipakai halaman persetujuan
/// Admin Utama dan daftar pengajuan Admin Gudang supaya keduanya
/// menampilkan rincian yang sama: barang, qty, rute
/// `Gudang [nama] → Store`, pengaju, alasan, status, dan keputusan
/// (siapa + kapan) bila sudah diputuskan.
///
/// [actions] (tombol Setujui/Tolak) hanya diisi Admin Utama untuk
/// pengajuan yang masih menunggu; tombolnya dirender simetris
/// sama lebar oleh pemanggil.
class TransferRequestCard extends StatelessWidget {
  const TransferRequestCard({required this.request, this.actions, super.key});

  final WarehouseTransferRequest request;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final requestedBy = request.requestedBy;
    final reviewedBy = request.reviewedBy;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    request.productLabel,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TransferRequestStatusBadge(status: request.status),
              ],
            ),
            const SizedBox(height: 10),
            _RouteLine(
              fromLabel: request.fromLabel,
              toLabel: request.toLabel,
              quantityPieces: request.quantityPieces,
            ),
            const SizedBox(height: 10),
            if (requestedBy != null)
              _DetailLine(
                label: 'Diajukan oleh',
                value: requestedBy.displayName,
              ),
            if (request.createdAt != null)
              _DetailLine(
                label: 'Waktu pengajuan',
                value: formatIndonesianDateTimeWib(request.createdAt!),
              ),
            _DetailLine(
              label: 'Alasan',
              value: request.reason ?? 'Tidak ada alasan.',
            ),
            if (request.status.isPending)
              const _DetailLine(
                label: 'Stok',
                value:
                    'Belum bergerak. Stok baru berpindah setelah '
                    'disetujui Admin Utama.',
              )
            else ...[
              if (reviewedBy != null)
                _DetailLine(
                  label:
                      request.status == WarehouseTransferRequestStatus.approved
                      ? 'Disetujui oleh'
                      : 'Ditolak oleh',
                  value: reviewedBy.displayName,
                ),
              if (request.reviewedAt != null)
                _DetailLine(
                  label: 'Waktu keputusan',
                  value: formatIndonesianDateTimeWib(request.reviewedAt!),
                ),
              if (request.reviewReason != null)
                _DetailLine(
                  label: 'Alasan penolakan',
                  value: request.reviewReason!,
                ),
            ],
            if (actions != null) ...[const SizedBox(height: 14), actions!],
          ],
        ),
      ),
    );
  }
}

/// Rute pengajuan simetris: kotak asal dan tujuan sama lebar
/// (web) / sama penuh bertumpuk (mobile), panah di tengah, qty di
/// kotak asal.
class _RouteLine extends StatelessWidget {
  const _RouteLine({
    required this.fromLabel,
    required this.toLabel,
    required this.quantityPieces,
  });

  final String fromLabel;
  final String toLabel;
  final int quantityPieces;

  @override
  Widget build(BuildContext context) {
    final source = _RouteBox(
      caption: 'Dari',
      label: fromLabel,
      detail: '$quantityPieces pcs diajukan pindah',
    );
    final destination = _RouteBox(
      caption: 'Ke',
      label: toLabel,
      detail: 'Bertambah $quantityPieces pcs bila disetujui',
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 560) {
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
              Expanded(child: destination),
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
      padding: const EdgeInsets.all(12),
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
          const SizedBox(height: 2),
          Text(
            label,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppTheme.deepOrange,
            ),
          ),
          const SizedBox(height: 2),
          Text(detail, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 132,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppTheme.mutedText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}
