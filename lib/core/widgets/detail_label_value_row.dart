import 'package:flutter/material.dart';

/// Satu baris rincian `Label : Nilai` dengan titik dua yang selalu
/// sejajar antarbaris dalam satu card.
///
/// Label rata kiri pada kolom selebar tetap, titik dua pada kolomnya
/// sendiri, lalu nilai rata kiri mengisi sisa lebar. Lebar kolom label
/// menyesuaikan lebar card: lebih ramping di mobile agar nilai tetap
/// punya ruang, lebih lega di layar lebar.
class DetailLabelValueRow extends StatelessWidget {
  const DetailLabelValueRow({
    required this.label,
    required this.value,
    this.labelStyle,
    this.valueStyle,
    this.bottomPadding = 5,
    super.key,
  });

  final String label;
  final String value;
  final TextStyle? labelStyle;
  final TextStyle? valueStyle;

  /// Jarak ke baris berikutnya; baris terakhir boleh diisi 0.
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: bottomPadding),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labelWidth = constraints.maxWidth < 420 ? 138.0 : 178.0;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: labelWidth,
                child: Text(
                  label,
                  style:
                      labelStyle ??
                      theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
              const SizedBox(
                width: 16,
                child: Text(':', textAlign: TextAlign.center),
              ),
              Expanded(
                child: Text(
                  value,
                  style:
                      valueStyle ??
                      theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
