import 'package:flutter/material.dart';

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
    builder: (context) => AlertDialog(
      title: const Text('Konfirmasi Pesanan?'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (orderNumber != null) Text('Nomor: $orderNumber'),
              Text(
                'Pelanggan: $customerName',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              const Text(
                'Rincian Item:',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              ...items.map(
                (item) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${item.itemCode} — ${item.productName}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Harga/pcs: ${item.pricePerPieceFormatted} • Qty: ${item.qtyLabel}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        item.lineTotalFormatted,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Total (${items.length} baris, $totalPieces pcs)',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    totalAmountFormatted,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(warningText, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Konfirmasi Pesanan'),
        ),
      ],
    ),
  );
  return result == true;
}
