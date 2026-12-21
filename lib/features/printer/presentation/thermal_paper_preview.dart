import 'package:flutter/material.dart';

/// Visual preview of one thermal document exactly as it will print.
///
/// [lines] must come from the same ESC/POS line builders that feed the
/// printer bytes (single source of truth), so what the user sees on this
/// paper is what comes out of the printer: same wrapping, same columns
/// (48 for 80 mm, 32 for 58 mm), same totals. This is a plain Flutter
/// rendering of those lines, not a PDF page, so it is safe on Android
/// where PDF printing was removed entirely.
class ThermalPaperPreview extends StatelessWidget {
  const ThermalPaperPreview({
    required this.label,
    required this.lines,
    required this.columns,
    this.centeredTitles = const <String>{},
    this.boldPrefixes = const <String>[],
    super.key,
  });

  /// Document label shown above the paper, e.g. 'Struk Pelanggan'.
  final String label;

  /// Exact ESC/POS text lines, already wrapped to [columns].
  final List<String> lines;

  /// Paper column width the lines were built for (48 or 32).
  final int columns;

  /// Lines printed centered + bold by the ESC/POS renderer.
  final Set<String> centeredTitles;

  /// Line prefixes printed bold by the ESC/POS renderer (e.g. TOTAL).
  final List<String> boldPrefixes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 58 mm paper is visibly narrower than 80 mm, like the real roll.
    final maxPaperWidth = columns >= 48 ? 430.0 : 310.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(
              '$columns kolom',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxPaperWidth),
            child: LayoutBuilder(
              builder: (context, constraints) {
                const horizontalPadding = 14.0;
                // Monospace advance width is ~0.6em, so size the font so
                // a full [columns]-wide line fits the paper exactly.
                final fontSize =
                    ((constraints.maxWidth - horizontalPadding * 2) /
                            (columns * 0.6))
                        .clamp(8.0, 14.0);
                final lineStyle = TextStyle(
                  fontFamily: 'monospace',
                  fontSize: fontSize,
                  height: 1.35,
                  color: const Color(0xFF1C1917),
                );
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: const Color(0xFFE7E2DA)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1A1C1917),
                        blurRadius: 10,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: SelectionArea(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final line in lines)
                          Text(
                            line.isEmpty ? ' ' : line,
                            softWrap: false,
                            overflow: TextOverflow.clip,
                            textAlign: centeredTitles.contains(line)
                                ? TextAlign.center
                                : TextAlign.left,
                            style: lineStyle.copyWith(
                              fontWeight:
                                  centeredTitles.contains(line) ||
                                      boldPrefixes.any(line.startsWith)
                                  ? FontWeight.w800
                                  : FontWeight.w400,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
