/// Indonesian date formatting helpers (no `intl` dependency needed).
const indonesianMonthNames = <int, String>{
  1: 'Januari',
  2: 'Februari',
  3: 'Maret',
  4: 'April',
  5: 'Mei',
  6: 'Juni',
  7: 'Juli',
  8: 'Agustus',
  9: 'September',
  10: 'Oktober',
  11: 'November',
  12: 'Desember',
};

/// Formats [value] as e.g. `20 Desember 2026` in local time.
String formatIndonesianDate(DateTime value) {
  final local = value.toLocal();
  return '${local.day} ${indonesianMonthNames[local.month]} ${local.year}';
}

/// Formats [value] as e.g. `20 Desember 2026, 14.32` in local time.
String formatIndonesianDateTime(DateTime value) {
  final local = value.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${formatIndonesianDate(local)}, $hour.$minute';
}

/// Wall-clock time in Asia/Jakarta (WIB, UTC+7) for [value], regardless
/// of the device timezone. The returned [DateTime] is UTC-based but its
/// year/month/day/hour/minute fields read as Jakarta local time.
DateTime jakartaWallClock(DateTime value) =>
    value.toUtc().add(const Duration(hours: 7));

/// Formats [value] as e.g. `29 Desember 2026` in Asia/Jakarta (WIB),
/// regardless of the device timezone.
String formatIndonesianDateWib(DateTime value) {
  final wib = jakartaWallClock(value);
  return '${wib.day} ${indonesianMonthNames[wib.month]} ${wib.year}';
}

/// Formats [value] in WIB (UTC+7) regardless of the device timezone,
/// e.g. `28 Desember 2026 • 22.54 WIB`.
String formatIndonesianDateTimeWib(DateTime value) {
  final wib = jakartaWallClock(value);
  final hour = wib.hour.toString().padLeft(2, '0');
  final minute = wib.minute.toString().padLeft(2, '0');
  return '${formatIndonesianDateWib(value)} • $hour.$minute WIB';
}

/// Whole calendar days between [from] and [to] in Asia/Jakarta.
///
/// Only the Jakarta calendar dates count, not the hours: an order at
/// 23.30 WIB yesterday is 1 day ago at 00.30 WIB today, and an order
/// earlier today is 0. Negative when [from] is after [to].
int jakartaCalendarDaysBetween(DateTime from, DateTime to) {
  final fromWib = jakartaWallClock(from);
  final toWib = jakartaWallClock(to);
  final fromDate = DateTime.utc(fromWib.year, fromWib.month, fromWib.day);
  final toDate = DateTime.utc(toWib.year, toWib.month, toWib.day);
  return toDate.difference(fromDate).inDays;
}
