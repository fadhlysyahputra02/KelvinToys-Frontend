import '../../../core/network/api_failure.dart';

/// Satu notifikasi in-app milik pengguna yang sedang masuk.
///
/// Bentuknya mengikuti kontrak backend:
/// `{id, type, title, body, target_type, target_id, target_path,
/// read_at, created_at}`.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    this.targetType,
    this.targetId,
    this.targetPath,
    this.readAt,
    this.createdAt,
  });

  final int id;

  /// Jenis notifikasi dari backend, mis. `order_created` atau `low_stock`.
  final String type;
  final String title;
  final String body;
  final String? targetType;
  final int? targetId;

  /// Path internal tujuan saat notifikasi diklik, mis. `/admin/pesanan/5`.
  final String? targetPath;
  final DateTime? readAt;
  final DateTime? createdAt;

  bool get isUnread => readAt == null;

  AppNotification copyWith({DateTime? readAt, bool clearReadAt = false}) {
    return AppNotification(
      id: id,
      type: type,
      title: title,
      body: body,
      targetType: targetType,
      targetId: targetId,
      targetPath: targetPath,
      readAt: clearReadAt ? null : (readAt ?? this.readAt),
      createdAt: createdAt,
    );
  }

  factory AppNotification.fromJson(dynamic json) {
    final parsed = tryFromJson(json);
    if (parsed == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Data notifikasi pada respons server tidak valid.',
      );
    }
    return parsed;
  }

  /// Parsing toleran untuk payload broadcast: kembalikan `null` bila bentuk
  /// tidak dikenali, jangan sampai event realtime merusak aplikasi.
  static AppNotification? tryFromJson(dynamic json) {
    if (json is! Map<String, dynamic>) return null;

    final id = _asInt(json['id']);
    if (id == null) return null;

    final title = json['title'];
    final body = json['body'];
    final type = json['type'];
    final targetType = json['target_type'];
    final targetPath = json['target_path'];

    return AppNotification(
      id: id,
      type: type is String && type.trim().isNotEmpty ? type.trim() : 'general',
      title: title is String && title.trim().isNotEmpty
          ? title.trim()
          : 'Notifikasi',
      body: body is String ? body.trim() : '',
      targetType: targetType is String && targetType.trim().isNotEmpty
          ? targetType.trim()
          : null,
      targetId: _asInt(json['target_id']),
      targetPath: targetPath is String && targetPath.trim().isNotEmpty
          ? targetPath.trim()
          : null,
      readAt: _parseDateTime(json['read_at']),
      createdAt: _parseDateTime(json['created_at']),
    );
  }

  static int? _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  /// Akhiran offset zona pada payload, mis. `Z`, `+07:00`, `+0700`, `+07`.
  static final RegExp _offsetSuffix = RegExp(
    r'[T ]\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?\s*(Z|[+-]\d{2}(?::?\d{2})?)$',
    caseSensitive: false,
  );

  /// Parse `created_at`/`read_at` payload backend menjadi instant yang
  /// benar (UTC), apa pun bentuk akhirannya.
  ///
  /// Kontrak nyata backend: angka jam yang tertulis adalah jam dinding
  /// Asia/Jakarta (WIB, UTC+7). Buktinya 2026-12-29: notifikasi yang
  /// dibuat pagi WIB tampil +7 jam di halaman Notifikasi karena
  /// akhirannya `Z`/`+00:00` padahal angkanya sudah jam Jakarta, lalu
  /// label WIB menambah +7 lagi. Karena itu:
  ///
  /// - `2026-12-29T13:36:00+07:00` (offset eksplisit bukan nol) dihormati
  ///   apa adanya sebagai instant.
  /// - `2026-12-29T13:36:00.000Z`, `...+00:00`, dan tanpa offset
  ///   (`2026-12-29T13:36:00`) dibaca sebagai jam dinding Jakarta,
  ///   bukan UTC dan bukan zona perangkat.
  ///
  /// Ketiganya menghasilkan instant yang sama (06.36 UTC), sehingga
  /// label WIB, waktu relatif, dan urutan daftar tidak melesat +7 jam
  /// dan tidak bergantung zona waktu perangkat. Bila backend kelak
  /// beralih mengirim instant UTC sejati berlabel `Z`/`+00:00`
  /// (angka jam UTC), normalisasi ini harus dicabut.
  static DateTime? _parseDateTime(dynamic value) {
    if (value is! String || value.trim().isEmpty) return null;
    final raw = value.trim();
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;

    final suffix = _offsetSuffix.firstMatch(raw)?.group(1)?.toUpperCase();
    if (suffix != null && suffix != 'Z' && !_isZeroOffset(suffix)) {
      // Offset eksplisit bukan nol (mis. +07:00): instant sudah benar.
      return parsed.toUtc();
    }

    // Tanpa offset, `Z`, atau offset nol: komponen tertulis adalah jam
    // dinding Jakarta. Ambil komponennya saja (zona perangkat tidak
    // ikut campur), lalu geser ke instant UTC-nya.
    return DateTime.utc(
      parsed.year,
      parsed.month,
      parsed.day,
      parsed.hour,
      parsed.minute,
      parsed.second,
      parsed.millisecond,
      parsed.microsecond,
    ).subtract(const Duration(hours: 7));
  }

  static bool _isZeroOffset(String suffix) {
    final digits = suffix.substring(1).replaceAll(':', '');
    return int.tryParse(digits) == 0;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppNotification &&
        other.id == id &&
        other.type == type &&
        other.title == title &&
        other.body == body &&
        other.targetType == targetType &&
        other.targetId == targetId &&
        other.targetPath == targetPath &&
        other.readAt == readAt &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    type,
    title,
    body,
    targetType,
    targetId,
    targetPath,
    readAt,
    createdAt,
  );
}

/// Hasil satu halaman daftar notifikasi beserta jumlah belum dibaca.
class NotificationPageResult {
  const NotificationPageResult({
    required this.items,
    required this.unreadCount,
    required this.currentPage,
    required this.hasMore,
  });

  final List<AppNotification> items;
  final int unreadCount;
  final int currentPage;

  /// Masih ada halaman berikutnya yang bisa dimuat.
  final bool hasMore;
}
