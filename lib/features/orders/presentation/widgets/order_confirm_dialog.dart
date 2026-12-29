import 'package:flutter/material.dart';

import '../../../../core/widgets/confirmation_dialog.dart';

class OrderConfirmLinePreview {
  const OrderConfirmLinePreview({
    required this.itemCode,
    required this.productName,
    required this.pricePerPieceFormatted,
    required this.qtyLabel,
    required this.lineTotalFormatted,
  });

  final String itemCode;
  final String productName;
  final String pricePerPieceFormatted;
  final String qtyLabel;
  final String lineTotalFormatted;
}

Future<bool> showOrderConfirmDialog(
  BuildContext context, {
  String? orderNumber,
  required String customerName,
  required List<OrderConfirmLinePreview> items,
  required int totalPieces,
  required String totalAmountFormatted,
  required String warningText,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => ConfirmationDialog(
      title: 'Konfirmasi Pesanan?',
      subtitle: 'Periksa kembali rincian pesanan sebelum dikonfirmasi.',
      icon: Icons.assignment_turned_in_rounded,
      warningText: warningText,
      confirmLabel: 'Konfirmasi Pesanan',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConfirmationDetailCard(
            rows: [
              if (orderNumber != null)
                ConfirmationDetailRow(label: 'Nomor', value: orderNumber),
              ConfirmationDetailRow(label: 'Pelanggan', value: customerName),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Rincian Item',
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Theme.of(
                  context,
                ).colorScheme.outlineVariant.withValues(alpha: 0.65),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var index = 0; index < items.length; index++) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${items[index].itemCode} — ${items[index].productName}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  height: 1.35,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Harga/pcs: ${items[index].pricePerPieceFormatted} • Qty: ${items[index].qtyLabel}',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                      height: 1.4,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          items[index].lineTotalFormatted,
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (index != items.length - 1)
                    Divider(
                      height: 1,
                      color: Theme.of(
                        context,
                      ).colorScheme.outlineVariant.withValues(alpha: 0.55),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          ConfirmationDetailCard(
            rows: [
              ConfirmationDetailRow(
                label: 'Total',
                value: totalAmountFormatted,
                emphasized: true,
              ),
              ConfirmationDetailRow(
                label: 'Jumlah Item',
                value: '${items.length} baris, $totalPieces pcs',
              ),
            ],
          ),
        ],
      ),
    ),
  );
  return result == true;
}
