import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Responsive width container for mobile, tablet, and desktop viewports.
///
/// Top-aligned by default so list/detail screens do not float with excessive
/// vertical whitespace; set [centerVertically] to `true` for auth screens.
/// When [onRefresh] is provided, wraps content in a pull-to-refresh indicator
/// with [AlwaysScrollableScrollPhysics] so short screens can still be pulled
/// down to refresh.
class ResponsiveCenterContainer extends StatelessWidget {
  const ResponsiveCenterContainer({
    required this.child,
    this.maxWidth = 640,
    this.centerVertically = false,
    this.onRefresh,
    super.key,
  });

  final Widget child;
  final double maxWidth;
  final bool centerVertically;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final horizontalPadding = screenWidth >= 1024
        ? 32.0
        : (screenWidth >= 600 ? 20.0 : 12.0);
    final verticalPadding = screenWidth >= 1024 ? 24.0 : (screenWidth >= 600 ? 16.0 : 12.0);
    final bottomPadding = centerVertically
        ? verticalPadding
        : verticalPadding + 40;

    if (onRefresh != null) {
      return LayoutBuilder(
        builder: (context, viewportConstraints) {
          return RefreshIndicator(
            onRefresh: onRefresh!,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                verticalPadding,
                horizontalPadding,
                bottomPadding,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(
                    0,
                    viewportConstraints.maxHeight -
                        verticalPadding -
                        bottomPadding,
                  ),
                ),
                child: Align(
                  alignment: centerVertically
                      ? Alignment.center
                      : Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    child: child,
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    return Align(
      alignment: centerVertically ? Alignment.center : Alignment.topCenter,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          verticalPadding,
          horizontalPadding,
          bottomPadding,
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
