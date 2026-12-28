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

/// Formats [value] in WIB (UTC+7) regardless of the device timezone,
/// e.g. `28 Desember 2026 • 22.54 WIB`.
String formatIndonesianDateTimeWib(DateTime value) {
  final wib = value.toUtc().add(const Duration(hours: 7));
  final hour = wib.hour.toString().padLeft(2, '0');
  final minute = wib.minute.toString().padLeft(2, '0');
  return '${wib.day} ${indonesianMonthNames[wib.month]} ${wib.year} '
      '• $hour.$minute WIB';
}
