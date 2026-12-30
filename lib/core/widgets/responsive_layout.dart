import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_theme.dart';

/// Width-based responsive breakpoints (independent of platform).
enum ScreenSizeClass { compact, medium, expanded }

class ResponsiveBreakpoints {
  ResponsiveBreakpoints._();

  static const double mediumMinWidth = 600;
  static const double expandedMinWidth = 1024;

  static ScreenSizeClass ofWidth(double width) {
    if (width >= expandedMinWidth) return ScreenSizeClass.expanded;
    if (width >= mediumMinWidth) return ScreenSizeClass.medium;
    return ScreenSizeClass.compact;
  }

  static ScreenSizeClass of(BuildContext context) {
    return ofWidth(MediaQuery.sizeOf(context).width);
  }
}

/// Consistent page header rendered inside page content area (avoiding stacked
/// AppBars inside [AppShell]).
class PageHeader extends StatelessWidget {
  const PageHeader({
    required this.title,
    this.subtitle,
    this.onBack,
    this.backTooltip = 'Kembali',
    this.actions = const <Widget>[],
    this.titleTrailing,
    super.key,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final String backTooltip;
  final List<Widget> actions;

  /// Widget kecil (mis. tombol refresh) yang selalu menempel di kanan
  /// baris judul pada semua lebar layar, bukan ikut membungkus bersama
  /// [actions] ke baris berikutnya di layar sempit. Pakai tanpa
  /// [actions] supaya posisinya benar-benar di tepi kanan.
  final Widget? titleTrailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 720;
          final titleBlock = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (onBack != null) ...[
                Tooltip(
                  message: backTooltip,
                  child: Material(
                    color: AppTheme.orangeSoftTint,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onBack,
                      customBorder: const CircleBorder(),
                      child: const SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(
                          Icons.arrow_back_rounded,
                          size: 20,
                          color: AppTheme.deepOrange,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style:
                          (isCompact
                                  ? theme.textTheme.titleLarge
                                  : theme.textTheme.headlineSmall)
                              ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (titleTrailing != null) ...[
                const SizedBox(width: 12),
                titleTrailing!,
              ],
            ],
          );

          if (actions.isEmpty) {
            return titleBlock;
          }

          if (constraints.maxWidth < 1024) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                titleBlock,
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ],
            );
          }

          // Wide (web/desktop): back + title/subtitle on the left, every
          // action on one row at the right edge, vertically centered with
          // the title block. The actions keep their intrinsic width so
          // secondary and primary buttons stay on a single line instead of
          // wrapping into a floating second row.
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: titleBlock),
              const SizedBox(width: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Arranges two form fields side-by-side on wide screens and stacks them in a
/// single column on compact screens without recreating controllers.
class ResponsiveFormPair extends StatelessWidget {
  const ResponsiveFormPair({
    required this.first,
    required this.second,
    this.breakpoint = 640,
    this.spacing = 12,
    super.key,
  });

  final Widget first;
  final Widget second;
  final double breakpoint;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= breakpoint) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: first),
              SizedBox(width: spacing),
              Expanded(child: second),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            first,
            SizedBox(height: spacing),
            second,
          ],
        );
      },
    );
  }
}

/// Shared route/resource not-found view without redirect loops.
class RouteNotFoundView extends StatelessWidget {
  const RouteNotFoundView({
    required this.title,
    required this.message,
    required this.homePath,
    this.homeLabel = 'Kembali ke Beranda',
    super.key,
  });

  final String title;
  final String message;
  final String homePath;
  final String homeLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: AppTheme.orangeSoftTint,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppTheme.orangeBorderTint),
                    ),
                    child: Icon(
                      Icons.find_in_page_outlined,
                      size: 34,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () => context.go(homePath),
                    icon: const Icon(Icons.home_outlined),
                    label: Text(homeLabel),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
