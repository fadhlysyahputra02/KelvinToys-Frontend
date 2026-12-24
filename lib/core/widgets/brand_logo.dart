import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Displays the official Kelvin Toys logo inside a clean white rounded badge
/// so all brand colors remain legible across light, dark, and gradient surfaces.
class BrandLogo extends StatelessWidget {
  const BrandLogo({
    this.size = 48,
    this.borderRadius = 14,
    this.padding = 4,
    this.elevated = true,
    this.borderColor,
    super.key,
  });

  static const String assetPath = 'assets/images/kelvin_toys_logo.png';

  final double size;
  final double borderRadius;
  final double padding;
  final bool elevated;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: borderColor ?? AppTheme.subtleBorder),
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: size * 0.2,
                  offset: Offset(0, size * 0.05),
                ),
              ]
            : null,
      ),
      child: Image.asset(
        assetPath,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        semanticLabel: 'Logo Kelvin Toys',
      ),
    );
  }
}
