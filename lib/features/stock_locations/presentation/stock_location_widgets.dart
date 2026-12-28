import 'package:flutter/material.dart';

import '../domain/stock_location.dart';

/// Rincian stok per lokasi untuk card/detail item admin:
/// `Store: 10 pcs • Gudang Luar A: 5 pcs` + total.
class StockLocationBreakdown extends StatelessWidget {
  const StockLocationBreakdown({
    required this.locations,
    this.totalAvailablePieces,
    this.showTotal = true,
    super.key,
  });

  final List<ProductStockLocation> locations;
  final int? totalAvailablePieces;
  final bool showTotal;

  @override
  Widget build(BuildContext context) {
    if (locations.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final totalQty = locations.fold<int>(0, (sum, l) => sum + l.quantityPieces);
    final totalAvailable =
        totalAvailablePieces ??
        locations.fold<int>(0, (sum, l) => sum + l.availablePieces);
    final lines = <String>[
      for (final location in locations) location.breakdownLabel,
      if (showTotal)
        totalAvailable != totalQty
            ? 'Total: $totalQty pcs (tersedia $totalAvailable pcs)'
            : 'Total: $totalQty pcs',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.warehouse_outlined,
              size: 15,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 5),
            Text(
              'Lokasi stok',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        for (final line in lines)
          Text(
            line,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: line.startsWith('Total:')
                  ? FontWeight.w700
                  : FontWeight.w500,
            ),
          ),
      ],
    );
  }
}

/// Rincian alokasi item pesanan: `Alokasi: Store 10 pcs • Gudang Luar A 5 pcs`.
class StockAllocationLabel extends StatelessWidget {
  const StockAllocationLabel({required this.allocations, super.key});

  final List<StockAllocation> allocations;

  @override
  Widget build(BuildContext context) {
    if (allocations.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Text(
      StockAllocation.summaryLabel(allocations),
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.primary,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
