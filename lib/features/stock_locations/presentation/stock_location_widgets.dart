import 'package:flutter/material.dart';

import '../domain/stock_location.dart';

/// Rincian stok per lokasi untuk tabel/card/detail item admin:
/// baris `Store: 10 pcs`, `CC-02: 5 pcs` (nama gudang luar saja,
/// tanpa awalan `Gudang Luar`), lalu `Total: 15 pcs`.
///
/// Tanpa judul per item (kolom tabel/card sudah memberi konteksnya)
/// supaya baris antar item tidak bertumpuk. Tinggi tiap baris teks
/// eksplisit agar pemanggil di tabel bisa menghitung tinggi baris
/// yang cukup dan tidak ada teks yang overlap antar baris item.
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

  /// Tinggi satu baris teks rincian pada skala teks 1.0.
  static const double lineHeight = 20;

  /// Jarak vertikal antar baris rincian.
  static const double lineSpacing = 2;

  /// Jumlah baris teks yang akan tampil (lokasi + total bila ada).
  int get lineCount => locations.length + (showTotal ? 1 : 0);

  /// Tinggi total rincian ini pada [textScale] tertentu; dipakai
  /// tabel admin untuk menentukan tinggi baris DataTable.
  double heightForTextScale(double textScale) {
    if (lineCount == 0) return 0;
    return lineCount * lineHeight * textScale + (lineCount - 1) * lineSpacing;
  }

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
    final fontSize = theme.textTheme.bodySmall?.fontSize ?? 12;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < lines.length; i++) ...[
          if (i > 0) const SizedBox(height: lineSpacing),
          Text(
            lines[i],
            style: theme.textTheme.bodySmall?.copyWith(
              height: lineHeight / fontSize,
              fontWeight: lines[i].startsWith('Total:')
                  ? FontWeight.w700
                  : FontWeight.w500,
            ),
          ),
        ],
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
