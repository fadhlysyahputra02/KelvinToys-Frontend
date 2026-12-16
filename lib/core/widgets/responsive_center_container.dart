import 'package:flutter/material.dart';

/// Responsive width container for mobile, tablet, and desktop viewports.
///
/// Top-aligned by default so list/detail screens do not float with excessive
/// vertical whitespace; set [centerVertically] to `true` for auth screens.
class ResponsiveCenterContainer extends StatelessWidget {
  const ResponsiveCenterContainer({
    required this.child,
    this.maxWidth = 640,
    this.centerVertically = false,
    super.key,
  });

  final Widget child;
  final double maxWidth;
  final bool centerVertically;

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final horizontalPadding = screenWidth >= 1024
        ? 24.0
        : (screenWidth >= 600 ? 20.0 : 12.0);
    final verticalPadding = screenWidth >= 600 ? 16.0 : 12.0;

    return Align(
      alignment: centerVertically ? Alignment.center : Alignment.topCenter,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          verticalPadding,
          horizontalPadding,
          centerVertically ? verticalPadding : verticalPadding + 40,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        ),
      ),
    );
  }
}
