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

/// One selectable option for [AppFilterDropdown].
class AppFilterOption<T> {
  const AppFilterOption({required this.value, required this.label});

  final T value;
  final String label;
}

/// Soft, rounded dropdown filter with a small label above the field.
///
/// This is the single-choice filter pattern for list pages: a calm white
/// field with a warm border, an orange focus ring, and a chevron in a soft
/// orange medallion, matching [AppSearchField] beside it. Long option labels
/// wrap inside the opened menu and ellipsize inside the closed field, so
/// nothing is cut off or needs horizontal scrolling.
class AppFilterDropdown<T> extends StatelessWidget {
  const AppFilterDropdown({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    super.key,
  });

  final String label;
  final T value;
  final List<AppFilterOption<T>> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    OutlineInputBorder border(Color color, [double width = 1]) {
      return OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: color, width: width),
      );
    }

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
          menuMaxHeight: 340,
          items: [
            for (final option in options)
              DropdownMenuItem<T>(
                value: option.value,
                child: Text(
                  option.label,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: AppTheme.inkText,
                  ),
                ),
              ),
          ],
          selectedItemBuilder: (context) => [
            for (final option in options)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  option.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: AppTheme.inkText,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          ],
          onChanged: (next) {
            if (next is T) onChanged(next);
          },
          icon: Container(
            width: 30,
            height: 30,
            decoration: const BoxDecoration(
              color: AppTheme.orangeSoftTint,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.expand_more_rounded,
              size: 20,
              color: AppTheme.deepOrange,
            ),
          ),
          dropdownColor: AppTheme.cardSurface,
          borderRadius: BorderRadius.circular(16),
          elevation: 6,
          decoration: InputDecoration(
            filled: true,
            fillColor: AppTheme.cardSurface,
            contentPadding: const EdgeInsets.fromLTRB(16, 13, 10, 13),
            enabledBorder: border(AppTheme.subtleBorder),
            focusedBorder: border(AppTheme.primaryOrange, 1.5),
            border: border(AppTheme.subtleBorder),
          ),
        ),
      ],
    );
  }
}

/// Dropdown dengan kolom pencarian di atasnya untuk daftar opsi panjang,
/// misalnya katalog barang. Mengetik menyaring opsi secara realtime
/// berdasarkan label (kode/nama); hasil kosong menampilkan pesan dan
/// melaporkan pilihan `null` lewat [onChanged] agar tombol simpan bisa
/// dinonaktifkan pemanggil.
class AppSearchableDropdown<T> extends StatefulWidget {
  const AppSearchableDropdown({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.searchHint = 'Ketik untuk mencari',
    this.emptyMessage = 'Tidak ada pilihan yang cocok.',
    super.key,
  });

  final String label;
  final T? value;
  final List<AppFilterOption<T>> options;
  final ValueChanged<T?> onChanged;
  final String searchHint;
  final String emptyMessage;

  @override
  State<AppSearchableDropdown<T>> createState() =>
      _AppSearchableDropdownState<T>();
}

class _AppSearchableDropdownState<T> extends State<AppSearchableDropdown<T>> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<AppFilterOption<T>> get _filtered {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return widget.options;
    return [
      for (final option in widget.options)
        if (option.label.toLowerCase().contains(query)) option,
    ];
  }

  void _handleQueryChanged(String query) {
    setState(() => _query = query);
    final filtered = _filtered;
    final stillVisible = filtered.any((option) => option.value == widget.value);
    if (!stillVisible) {
      widget.onChanged(filtered.isEmpty ? null : filtered.first.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = _filtered;
    final effectiveValue = filtered.any((o) => o.value == widget.value)
        ? widget.value
        : (filtered.isEmpty ? null : filtered.first.value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AppSearchField(
          controller: _searchController,
          hintText: widget.searchHint,
          onChanged: _handleQueryChanged,
        ),
        const SizedBox(height: 10),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              widget.emptyMessage,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppTheme.mutedText,
              ),
            ),
          )
        else ...[
          AppFilterDropdown<T>(
            label: widget.label,
            value: effectiveValue as T,
            options: filtered,
            onChanged: widget.onChanged,
          ),
          if (_query.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '${filtered.length} barang cocok',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppTheme.mutedText,
              ),
            ),
          ],
        ],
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
        padding: const EdgeInsets.all(16),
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
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < filters.length; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Flexible(child: filters[i]),
                  ],
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(flex: 3, child: search!),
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
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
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
