import 'package:flutter/material.dart';

/// Accessible status pill that pairs color with an icon and text label.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    required this.label,
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    this.borderColor,
    super.key,
  });

  final String label;
  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? borderColor;

  factory StatusBadge.active(
    ColorScheme colorScheme, {
    String label = 'Aktif',
  }) {
    return StatusBadge(
      label: label,
      icon: Icons.check_circle_outline,
      backgroundColor: const Color(0xFFCCFBF1),
      foregroundColor: const Color(0xFF0F3D38),
      borderColor: const Color(0xFF99F6E4),
    );
  }

  factory StatusBadge.inactive(
    ColorScheme colorScheme, {
    String label = 'Nonaktif',
  }) {
    return StatusBadge(
      label: label,
      icon: Icons.block_outlined,
      backgroundColor: colorScheme.errorContainer,
      foregroundColor: colorScheme.onErrorContainer,
      borderColor: colorScheme.error.withValues(alpha: 0.25),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: borderColor ?? foregroundColor.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: foregroundColor),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foregroundColor,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
