import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'page_refresh.dart';

/// Responsive width container for mobile, tablet, and desktop viewports.
///
/// Top-aligned by default so list/detail screens do not float with excessive
/// vertical whitespace; set [centerVertically] to `true` for auth screens.
/// When [onRefresh] is provided, wraps content in a pull-to-refresh indicator
/// with [AlwaysScrollableScrollPhysics] so short screens can still be pulled
/// down to refresh — termasuk daftar kosong, keadaan error, dan form yang
/// isinya lebih pendek dari layar.
///
/// Handler yang sama juga didaftarkan ke [PageRefreshScope] terdekat
/// (shell aplikasi) supaya ikon refresh di app bar web memuat ulang
/// halaman yang sedang dibuka ini, bukan halaman lain di tumpukan.
class ResponsiveCenterContainer extends StatefulWidget {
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
  final PageRefreshHandler? onRefresh;

  @override
  State<ResponsiveCenterContainer> createState() =>
      _ResponsiveCenterContainerState();
}

class _ResponsiveCenterContainerState extends State<ResponsiveCenterContainer> {
  PageRefreshRegistry? _registry;
  Object? _registrationToken;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final registry = PageRefreshScope.maybeOf(context);
    if (!identical(registry, _registry)) {
      _unregister();
      _registry = registry;
    }
    _syncRegistration();
  }

  @override
  void didUpdateWidget(covariant ResponsiveCenterContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onRefresh != widget.onRefresh) {
      _syncRegistration();
    }
  }

  void _syncRegistration() {
    final registry = _registry;
    final handler = widget.onRefresh;
    if (registry == null || handler == null) {
      _unregister();
      return;
    }
    final token = _registrationToken;
    if (token == null) {
      _registrationToken = registry.register(handler);
    } else {
      registry.update(token, handler);
    }
  }

  void _unregister() {
    final token = _registrationToken;
    if (token != null) {
      _registry?.unregister(token);
      _registrationToken = null;
    }
  }

  @override
  void dispose() {
    _unregister();
    super.dispose();
  }

  Future<void> _handlePullRefresh() {
    final handler = widget.onRefresh!;
    final registry = _registry;
    // Lewat registry agar tarikan dan ikon app bar tidak dobel jalan
    // dan indikator app bar ikut berputar.
    if (registry != null) {
      return registry.runHandler(handler);
    }
    return handler();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final horizontalPadding = screenWidth >= 1024
        ? 32.0
        : (screenWidth >= 600 ? 20.0 : 12.0);
    final verticalPadding = screenWidth >= 1024
        ? 24.0
        : (screenWidth >= 600 ? 16.0 : 12.0);
    final bottomPadding = widget.centerVertically
        ? verticalPadding
        : verticalPadding + 40;

    if (widget.onRefresh != null) {
      return LayoutBuilder(
        builder: (context, viewportConstraints) {
          return RefreshIndicator(
            onRefresh: _handlePullRefresh,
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
                  alignment: widget.centerVertically
                      ? Alignment.center
                      : Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: widget.maxWidth),
                    child: widget.child,
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    return Align(
      alignment: widget.centerVertically
          ? Alignment.center
          : Alignment.topCenter,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          verticalPadding,
          horizontalPadding,
          bottomPadding,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.maxWidth),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
