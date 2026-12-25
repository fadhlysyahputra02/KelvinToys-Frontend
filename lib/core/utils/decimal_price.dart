/// Pure string-based decimal parser and Indonesian Rupiah formatter.
///
/// Avoids binary `double` conversion to preserve exact decimal precision
/// required by the backend (`"45000.50"`).
class DecimalPrice {
  DecimalPrice._();

  static final RegExp _canonicalRegex = RegExp(r'^\d+(\.\d{1,2})?$');
  static final RegExp _signedCanonicalRegex = RegExp(r'^-?\d+(\.\d{1,2})?$');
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
  /// display format without decimals, rounded half-up to the nearest rupiah
  /// (`"Rp 45.001"`, `"5210666.67"` -> `"Rp 5.210.667"`, `"0.00"` -> `"Rp 0"`).
  ///
  /// Display only: the stored/API value keeps its exact 2-decimal precision.
  static String formatIdr(String canonicalDecimal) {
    final normalized = parseBackendDecimal(canonicalDecimal);
    if (normalized == null) return canonicalDecimal;

    final parts = normalized.split('.');
    final cents = BigInt.parse('${parts[0]}${parts[1]}');
    final roundedRupiah = (cents + BigInt.from(50)) ~/ BigInt.from(100);
    return 'Rp ${_groupThousands(roundedRupiah.toString())}';
  }

  /// Formats a canonical backend decimal string for editing in an Indonesian
  /// text field with thousand separators (`"45000.50"` -> `"45.000,50"`,
  /// `"510000.00"` -> `"510.000"`). [normalizeInput] parses it back to the
  /// same canonical value.
  static String formatForInput(String canonicalDecimal) {
    final normalized = parseBackendDecimal(canonicalDecimal);
    if (normalized == null) return canonicalDecimal;
    final parts = normalized.split('.');
    final grouped = _groupThousands(parts[0]);
    if (parts[1] == '00') {
      return grouped;
    }
    return '$grouped,${parts[1]}';
  }

  /// Multiplies a canonical decimal string [unitCostPiece] by integer
  /// [totalPieces] using exact integer `BigInt` arithmetic (no `double`)
  /// and returns a canonical 2-decimal string (e.g. `"252000.00"`).
  static String? multiplyByInt(String unitCostPiece, int totalPieces) {
    if (totalPieces < 0) return null;
    final normalized = parseBackendDecimal(unitCostPiece);
    if (normalized == null) return null;

    final parts = normalized.split('.');
    final cents = BigInt.parse('${parts[0]}${parts[1]}');
    final totalCents = cents * BigInt.from(totalPieces);
    final padded = totalCents.toString().padLeft(3, '0');
    final intPart = padded.substring(0, padded.length - 2);
    final decPart = padded.substring(padded.length - 2);
    return '$intPart.$decPart';
  }

  /// Subtracts [b] from [a] using exact integer `BigInt` arithmetic.
  /// Returns `null` if either input is invalid or `a < b`.
  static String? subtractDecimals(String a, String b) {
    final na = parseBackendDecimal(a);
    final nb = parseBackendDecimal(b);
    if (na == null || nb == null) return null;
    final pa = na.split('.');
    final pb = nb.split('.');
    final ca = BigInt.parse('${pa[0]}${pa[1]}');
    final cb = BigInt.parse('${pb[0]}${pb[1]}');
    if (ca < cb) return null;
    final diff = ca - cb;
    final padded = diff.toString().padLeft(3, '0');
    final intPart = padded.substring(0, padded.length - 2);
    final decPart = padded.substring(padded.length - 2);
    return '$intPart.$decPart';
  }

  /// Compares two canonical decimal strings using exact integer `BigInt` arithmetic.
  /// Returns `< 0` if `a < b`, `0` if equal, `> 0` if `a > b`.
  static int compareDecimals(String a, String b) {
    final na = parseBackendDecimal(a) ?? '0.00';
    final nb = parseBackendDecimal(b) ?? '0.00';
    final pa = na.split('.');
    final pb = nb.split('.');
    final ca = BigInt.parse('${pa[0]}${pa[1]}');
    final cb = BigInt.parse('${pb[0]}${pb[1]}');
    return ca.compareTo(cb);
  }

  static bool isZero(String canonicalDecimal) {
    return parseBackendDecimal(canonicalDecimal) == '0.00';
  }

  /// Validates that [value] from the backend is a signed decimal string
  /// (up to 2 decimal places, e.g. `"-15000.00"` or `"63000.00"`).
  static String? parseSignedBackendDecimal(dynamic value) {
    if (value is int) {
      return '$value.00';
    }
    if (value is! String) return null;
    final trimmed = value.trim();
    if (!_signedCanonicalRegex.hasMatch(trimmed)) return null;
    final isNeg = trimmed.startsWith('-');
    final unsigned = isNeg ? trimmed.substring(1) : trimmed;
    final parts = unsigned.split('.');
    final intPart = _stripLeadingZeros(parts[0]);
    final decPart = parts.length == 2 ? parts[1].padRight(2, '0') : '00';
    if (intPart == '0' && decPart == '00') {
      return '0.00';
    }
    return isNeg ? '-$intPart.$decPart' : '$intPart.$decPart';
  }

  /// Formats a signed canonical backend decimal string (`"-15000.50"`) into
  /// Indonesian display format without decimals, rounded half-up to the
  /// nearest rupiah (`"-Rp 15.001"`, `"-619066.67"` -> `"-Rp 619.067"`).
  /// Values that round to zero display as `"Rp 0"` without a minus sign.
  static String formatSignedIdr(String canonicalDecimal) {
    final normalized = parseSignedBackendDecimal(canonicalDecimal);
    if (normalized == null) return canonicalDecimal;
    final isNeg = normalized.startsWith('-');
    final unsigned = isNeg ? normalized.substring(1) : normalized;
    final formatted = formatIdr(unsigned);
    if (!isNeg || formatted == 'Rp 0') return formatted;
    return '-$formatted';
  }

  static bool isNegative(String canonicalDecimal) {
    final normalized = parseSignedBackendDecimal(canonicalDecimal);
    return normalized != null && normalized.startsWith('-');
  }

  /// Sums signed canonical decimal strings using exact `BigInt` arithmetic
  /// (no `double`) and returns a signed canonical 2-decimal string.
  static String sumSignedDecimals(Iterable<String> signedDecimals) {
    var totalCents = BigInt.zero;
    for (final raw in signedDecimals) {
      final normalized = parseSignedBackendDecimal(raw);
      if (normalized == null) continue;
      final isNeg = normalized.startsWith('-');
      final unsigned = isNeg ? normalized.substring(1) : normalized;
      final parts = unsigned.split('.');
      final cents = BigInt.parse('${parts[0]}${parts[1]}');
      totalCents += isNeg ? -cents : cents;
    }
    if (totalCents == BigInt.zero) return '0.00';
    final isNeg = totalCents.isNegative;
    final absCents = isNeg ? -totalCents : totalCents;
    final padded = absCents.toString().padLeft(3, '0');
    final intPart = padded.substring(0, padded.length - 2);
    final decPart = padded.substring(padded.length - 2);
    return isNeg ? '-$intPart.$decPart' : '$intPart.$decPart';
  }

  /// Formats a numeric percentage string (e.g. `"21.0526"` or `"21.05"`) into
  /// Indonesian 2-decimal format (`"21,05%"`) using `BigInt` half-up rounding,
  /// or `"—"` when `null`.
  static String formatPercentId(dynamic rawPercent) {
    if (rawPercent == null) return '—';
    final rawStr = rawPercent is num
        ? rawPercent.toString()
        : rawPercent is String
        ? rawPercent.trim()
        : null;
    if (rawStr == null || rawStr.isEmpty) return '—';
    final match = RegExp(r'^(-?)(\d+)(?:\.(\d+))?$').firstMatch(rawStr);
    if (match == null) return '$rawStr%';

    final isNeg = match.group(1) == '-';
    final intDigits = match.group(2)!;
    final fracDigits = match.group(3) ?? '';

    final paddedFrac = fracDigits.padRight(3, '0');
    final twoFrac = paddedFrac.substring(0, 2);
    final thirdDigit = int.parse(paddedFrac[2]);

    var scaled = BigInt.parse('$intDigits$twoFrac');
    if (thirdDigit >= 5) {
      scaled += BigInt.one;
    }
    if (scaled == BigInt.zero) return '0,00%';

    final padded = scaled.toString().padLeft(3, '0');
    final intOut = _stripLeadingZeros(padded.substring(0, padded.length - 2));
    final decOut = padded.substring(padded.length - 2);
    return '${isNeg ? '-' : ''}$intOut,$decOut%';
  }

  /// Sums canonical decimal strings using exact integer `BigInt` arithmetic
  /// (no `double`) and returns a canonical 2-decimal string.
  static String sumDecimals(Iterable<String> canonicalDecimals) {
    var totalCents = BigInt.zero;
    for (final raw in canonicalDecimals) {
      final normalized = parseBackendDecimal(raw);
      if (normalized == null) continue;
      final parts = normalized.split('.');
      totalCents += BigInt.parse('${parts[0]}${parts[1]}');
    }
    final padded = totalCents.toString().padLeft(3, '0');
    final intPart = padded.substring(0, padded.length - 2);
    final decPart = padded.substring(padded.length - 2);
    return '$intPart.$decPart';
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
