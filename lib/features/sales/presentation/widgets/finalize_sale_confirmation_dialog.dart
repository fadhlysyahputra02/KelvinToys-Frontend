import 'package:flutter/material.dart';

import '../../../../core/widgets/confirmation_dialog.dart';

/// Dialog konfirmasi finalisasi penjualan.
///
/// Nilai uang sudah diformat pemanggil agar widget ini murni tampilan dan
/// mudah diuji layout-nya di ukuran mobile maupun web.
Future<bool> showFinalizeSaleConfirmationDialog(
  BuildContext context, {
  required String customerName,
  required String salesName,
  required String totalAmountFormatted,
  required String transferAmountFormatted,
  required String cashAppliedFormatted,
  required String changeAmountFormatted,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => ConfirmationDialog(
      title: 'Selesaikan Penjualan?',
      subtitle: 'Periksa kembali rincian pembayaran sebelum difinalisasi.',
      icon: Icons.receipt_long_rounded,
      warningText:
          'Setelah difinalisasi, stok berkurang dan transaksi tidak dapat '
          'diedit melalui form pesanan.',
      confirmLabel: 'Selesaikan Penjualan',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConfirmationDetailCard(
            rows: [
              ConfirmationDetailRow(label: 'Pelanggan', value: customerName),
              ConfirmationDetailRow(label: 'Sales', value: salesName),
            ],
          ),
          const SizedBox(height: 12),
          ConfirmationDetailCard(
            dividerAfterIndex: 0,
            rows: [
              ConfirmationDetailRow(
                label: 'Total Tagihan',
                value: totalAmountFormatted,
                emphasized: true,
              ),
              ConfirmationDetailRow(
                label: 'Transfer',
                value: transferAmountFormatted,
              ),
              ConfirmationDetailRow(
                label: 'Cash Digunakan',
                value: cashAppliedFormatted,
              ),
              ConfirmationDetailRow(
                label: 'Kembalian',
                value: changeAmountFormatted,
              ),
            ],
          ),
        ],
      ),
    ),
  );
  return result == true;
}
