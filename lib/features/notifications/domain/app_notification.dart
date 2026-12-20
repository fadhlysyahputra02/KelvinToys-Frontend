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

  static DateTime? _parseDateTime(dynamic value) {
    if (value is! String || value.trim().isEmpty) return null;
    return DateTime.tryParse(value.trim());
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
