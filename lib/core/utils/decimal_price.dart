/// Pure string-based decimal parser and Indonesian Rupiah formatter.
///
/// Avoids binary `double` conversion to preserve exact decimal precision
/// required by the backend (`"45000.50"`).
class DecimalPrice {
  DecimalPrice._();

  static final RegExp _canonicalRegex = RegExp(r'^\d+(\.\d{1,2})?$');
  static final RegExp _thousandGroupRegex = RegExp(r'^\d{1,3}(\.\d{3})+$');

  /// Validates and normalizes an Indonesian or standard decimal price input
  /// into a canonical backend decimal string with 2 fractional digits
  /// (e.g. `"45.000,50"` -> `"45000.50"`, `"510000"` -> `"510000.00"`).
  ///
  /// Returns `null` if the input is empty or invalid.
  static String? normalizeInput(String raw) {
    var cleaned = raw.trim();
    if (cleaned.isEmpty) return null;

    // Strip optional "Rp" prefix and whitespace.
    cleaned = cleaned.replaceFirst(RegExp(r'^[rR][pP]\s*'), '').trim();
    cleaned = cleaned.replaceAll(' ', '');
    if (cleaned.isEmpty || cleaned.startsWith('-')) return null;

    String normalized;
    if (cleaned.contains(',')) {
      final parts = cleaned.split(',');
      if (parts.length != 2) return null;
      final intPart = parts[0];
      final decPart = parts[1];
      if (intPart.isEmpty || decPart.isEmpty || decPart.length > 2) {
        return null;
      }
      if (!RegExp(r'^\d+$').hasMatch(decPart)) return null;

      final cleanInt = intPart.contains('.')
          ? (_thousandGroupRegex.hasMatch(intPart)
                ? intPart.replaceAll('.', '')
                : null)
          : (RegExp(r'^\d+$').hasMatch(intPart) ? intPart : null);
      if (cleanInt == null) return null;

      normalized = '$cleanInt.$decPart';
    } else if (cleaned.contains('.')) {
      if (_thousandGroupRegex.hasMatch(cleaned)) {
        normalized = cleaned.replaceAll('.', '');
      } else {
        final parts = cleaned.split('.');
        if (parts.length != 2) return null;
        final intPart = parts[0];
        final decPart = parts[1];
        if (intPart.isEmpty ||
            decPart.isEmpty ||
            decPart.length > 2 ||
            !RegExp(r'^\d+$').hasMatch(intPart) ||
            !RegExp(r'^\d+$').hasMatch(decPart)) {
          return null;
        }
        normalized = '$intPart.$decPart';
      }
    } else {
      if (!RegExp(r'^\d+$').hasMatch(cleaned)) return null;
      normalized = cleaned;
    }

    if (!_canonicalRegex.hasMatch(normalized)) return null;

    final parts = normalized.split('.');
    final intPart = _stripLeadingZeros(parts[0]);
    final decPart = parts.length == 2 ? parts[1].padRight(2, '0') : '00';
    return '$intPart.$decPart';
  }

  /// Validates that [value] from the backend is a valid non-negative decimal
  /// string (up to 2 decimal places) and returns it normalized to 2 decimals.
  static String? parseBackendDecimal(dynamic value) {
    if (value is int) {
      if (value < 0) return null;
      return '$value.00';
    }
    if (value is! String) return null;
    final trimmed = value.trim();
    if (!_canonicalRegex.hasMatch(trimmed)) return null;
    final parts = trimmed.split('.');
    final intPart = _stripLeadingZeros(parts[0]);
    final decPart = parts.length == 2 ? parts[1].padRight(2, '0') : '00';
    return '$intPart.$decPart';
  }

  /// Formats a canonical backend decimal string (`"45000.50"`) into Indonesian
  /// display format (`"Rp 45.000,50"` or `"Rp 510.000"` when `.00`).
  static String formatIdr(String canonicalDecimal) {
    final normalized = parseBackendDecimal(canonicalDecimal);
    if (normalized == null) return canonicalDecimal;

    final parts = normalized.split('.');
    final intGrouped = _groupThousands(parts[0]);
    final decPart = parts[1];
    if (decPart == '00') {
      return 'Rp $intGrouped';
    }
    return 'Rp $intGrouped,$decPart';
  }

  /// Formats a canonical backend decimal string for editing in an Indonesian
  /// text field (`"45000.50"` -> `"45000,50"`, `"510000.00"` -> `"510000"`).
  static String formatForInput(String canonicalDecimal) {
    final normalized = parseBackendDecimal(canonicalDecimal);
    if (normalized == null) return canonicalDecimal;
    final parts = normalized.split('.');
    if (parts[1] == '00') {
      return parts[0];
    }
    return '${parts[0]},${parts[1]}';
  }

  static String _stripLeadingZeros(String digits) {
    final stripped = digits.replaceFirst(RegExp(r'^0+'), '');
    return stripped.isEmpty ? '0' : stripped;
  }

  static String _groupThousands(String digits) {
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}
