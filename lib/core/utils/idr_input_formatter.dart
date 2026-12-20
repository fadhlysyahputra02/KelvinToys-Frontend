import 'package:flutter/services.dart';

import 'decimal_price.dart';

/// Formats a money field while typing using Indonesian grouping:
/// typing `5000000` immediately shows `5.000.000`.
///
/// Rules:
/// - `.` is always a thousand separator and is inserted automatically;
///   pressing it manually is harmless (it is re-derived from the digits).
/// - `,` starts the decimal part (max 2 digits), matching
///   [DecimalPrice.normalizeInput], so `45.000,50` parses to `45000.50`.
/// - Paste of plain (`5000000`) or grouped (`5.000.000`) numbers, with an
///   optional `Rp` prefix, produces the same grouped display.
/// - The cursor stays after the same digit/comma it followed before
///   regrouping, so editing or deleting in the middle feels natural.
class IdrInputFormatter extends TextInputFormatter {
  const IdrInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final formatted = formatIdrInputText(newValue.text);
    if (formatted.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }

    // Count significant characters (digits and the decimal comma) before
    // the cursor in the raw edit, then place the cursor after the same
    // count in the regrouped text.
    final cursor = newValue.selection.end.clamp(0, newValue.text.length);
    var significantBefore = 0;
    for (var i = 0; i < cursor; i++) {
      final ch = newValue.text[i];
      if (_isDigit(ch) || ch == ',') significantBefore++;
    }
    // A leading comma becomes "0,"; keep the cursor after the comma.
    if (formatted.startsWith('0,') && significantBefore == 1) {
      significantBefore = 2;
    }

    var offset = formatted.length;
    var seen = 0;
    for (var i = 0; i < formatted.length; i++) {
      if (seen == significantBefore) {
        offset = i;
        break;
      }
      final ch = formatted[i];
      if (_isDigit(ch) || ch == ',') seen++;
      if (seen == significantBefore) {
        offset = i + 1;
        break;
      }
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }

  static bool _isDigit(String ch) =>
      ch.codeUnitAt(0) >= 0x30 && ch.codeUnitAt(0) <= 0x39;
}

/// Groups raw user/draft money text for display in an input field.
///
/// Accepts plain digits (`5000000`), grouped text (`5.000.000`), decimal
/// comma text (`45000,50`), and an optional `Rp` prefix. Returns `''` when
/// there is nothing numeric to show. Invalid leftovers (e.g. a lone comma
/// becomes `0,`) are normalized the same way as while typing.
String formatIdrInputText(String raw) {
  var text = raw.trim().replaceFirst(RegExp(r'^[rR][pP]\s*'), '');
  text = text.replaceAll(' ', '');
  if (text.isEmpty) return '';

  final commaIndex = text.indexOf(',');
  final String intRaw;
  String? decRaw;
  if (commaIndex >= 0) {
    intRaw = text.substring(0, commaIndex);
    decRaw = text.substring(commaIndex + 1).replaceAll(RegExp(r'[^0-9]'), '');
    if (decRaw.length > 2) decRaw = decRaw.substring(0, 2);
  } else {
    intRaw = text;
  }

  var intDigits = intRaw.replaceAll(RegExp(r'[^0-9]'), '');
  if (intDigits.isEmpty && decRaw == null) return '';
  intDigits = intDigits.replaceFirst(RegExp(r'^0+'), '');
  if (intDigits.isEmpty) intDigits = '0';

  final grouped = _groupThousands(intDigits);
  return decRaw == null ? grouped : '$grouped,$decRaw';
}

/// Re-formats a stored draft money value (plain, grouped, or canonical
/// backend decimal like `45000.50`) for display in an input field.
/// Unparseable drafts are returned unchanged so user input is never lost.
String formatMoneyDraftForInput(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return raw;
  final normalized = DecimalPrice.normalizeInput(trimmed);
  if (normalized == null) return raw;
  return DecimalPrice.formatForInput(normalized);
}

String _groupThousands(String digits) {
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}
