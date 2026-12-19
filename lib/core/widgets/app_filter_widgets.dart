import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Soft, rounded search field shared by list pages.
///
/// Shows a clear button while there is text; clearing empties the controller
/// and reports the empty query through [onChanged] (and [onClear] if given),
/// so existing debounce/query callbacks keep working unchanged.
class AppSearchField extends StatefulWidget {
  const AppSearchField({
    required this.controller,
    required this.hintText,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    super.key,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;

  @override
  State<AppSearchField> createState() => _AppSearchFieldState();
}

class _AppSearchFieldState extends State<AppSearchField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_handleTextChanged);
  }

  @override
  void didUpdateWidget(AppSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleTextChanged);
      widget.controller.addListener(_handleTextChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleTextChanged);
    super.dispose();
  }

  void _handleTextChanged() {
    if (mounted) setState(() {});
  }

  void _clear() {
    widget.controller.clear();
    widget.onChanged?.call('');
    widget.onClear?.call();
  }

  @override
  Widget build(BuildContext context) {
    final hasText = widget.controller.text.isNotEmpty;
    return TextField(
      controller: widget.controller,
      textInputAction: TextInputAction.search,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      decoration: InputDecoration(
        hintText: widget.hintText,
        prefixIcon: const Icon(
          Icons.search_rounded,
          size: 21,
          color: AppTheme.mutedText,
        ),
        suffixIcon: hasText
            ? IconButton(
                tooltip: 'Hapus pencarian',
                onPressed: _clear,
                icon: const Icon(
                  Icons.close_rounded,
                  size: 19,
                  color: AppTheme.mutedText,
                ),
              )
            : null,
      ),
    );
  }
}

/// One selectable option for [AppFilterChips].
class AppFilterOption<T> {
  const AppFilterOption({required this.value, required this.label});

  final T value;
  final String label;
}

/// Horizontally scrolling pill filter chips (no checkmark).
///
/// The selected pill uses the soft orange tint with a deep-orange semibold
/// label; unselected pills stay white with a subtle border.
class AppFilterChips<T> extends StatelessWidget {
  const AppFilterChips({
    required this.options,
    required this.selected,
    required this.onSelected,
    this.label,
    super.key,
  });

  final List<AppFilterOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;

  /// Optional small group label shown above the pills.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chips = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            _FilterPill(
              label: options[i].label,
              selected: options[i].value == selected,
              onTap: () => onSelected(options[i].value),
            ),
          ],
        ],
      ),
    );

    if (label == null) return chips;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            label!,
            style: theme.textTheme.labelMedium?.copyWith(
              color: AppTheme.mutedText,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        chips,
      ],
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              color: selected ? AppTheme.orangeSoftPill : AppTheme.cardSurface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected
                    ? AppTheme.orangeBorderTint
                    : AppTheme.subtleBorder,
              ),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? AppTheme.deepOrange : AppTheme.inkText,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dropdown filter with a small label above the field instead of a floating
/// label inside it, so it sits calmly next to search fields and chips.
class AppFilterDropdown<T> extends StatelessWidget {
  const AppFilterDropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    super.key,
  });

  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: AppTheme.mutedText,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        DropdownButtonFormField<T>(
          initialValue: value,
          isExpanded: true,
          items: items,
          onChanged: onChanged,
          icon: const Icon(
            Icons.expand_more_rounded,
            color: AppTheme.mutedText,
          ),
          style: theme.textTheme.bodyLarge?.copyWith(color: AppTheme.inkText),
          dropdownColor: AppTheme.cardSurface,
          borderRadius: BorderRadius.circular(16),
        ),
      ],
    );
  }
}

/// Responsive container for a search field plus filter controls.
///
/// Compact widths stack the search full-width with the filters below it;
/// wider layouts place the search (flex 2) beside the filters. The surface
/// is a very soft warm tint rather than a hard white card.
class AppFilterBar extends StatelessWidget {
  const AppFilterBar({this.search, this.filters = const <Widget>[], super.key});

  final Widget? search;
  final List<Widget> filters;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.orangeSoftTint.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 720;
            if (!wide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (search != null) search!,
                  for (final filter in filters) ...[
                    if (search != null || filter != filters.first)
                      const SizedBox(height: 12),
                    filter,
                  ],
                ],
              );
            }
            if (search == null) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  for (var i = 0; i < filters.length; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Flexible(child: filters[i]),
                  ],
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(flex: 2, child: search!),
                for (final filter in filters) ...[
                  const SizedBox(width: 12),
                  Flexible(flex: 2, child: filter),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Friendly empty state: soft orange icon medallion, title, and a short
/// helper message. No surrounding card; callers may wrap it if needed.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  color: AppTheme.orangeSoftTint,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 30, color: AppTheme.deepOrange),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppTheme.mutedText,
                ),
              ),
              if (action != null) ...[const SizedBox(height: 16), action!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Label/value info grid for list cards (2 columns on narrow widths,
/// 3 when there is room), replacing dense wrapped text rows.
///
/// Each entry keeps a combined semantics label ("Label: value") so screen
/// readers announce it as one fact.
class AppInfoGrid extends StatelessWidget {
  const AppInfoGrid({required this.entries, super.key});

  final List<(String, String)> entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 520 ? 3 : 2;
        const spacing = 12.0;
        final itemWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: 10,
          children: [
            for (final (label, value) in entries)
              SizedBox(
                width: itemWidth,
                child: Semantics(
                  container: true,
                  label: '$label: $value',
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: AppTheme.mutedText,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          value,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
