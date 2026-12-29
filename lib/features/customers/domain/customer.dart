import '../../../core/network/api_failure.dart';
import '../../../core/utils/indonesian_date.dart';
import '../../sales_management/domain/sales_page_result.dart';

class Customer {
  const Customer({
    required this.id,
    required this.name,
    required this.isActive,
    required this.version,
    this.createdAt,
    this.updatedAt,
    this.lastOrderAt,
    this.daysSinceLastOrder,
  });

  final int id;
  final String name;
  final bool isActive;
  final int version;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Waktu order terakhir pelanggan (`last_order_at` dari backend).
  ///
  /// `null` bila pelanggan belum pernah order, atau bila backend lama
  /// belum menyediakan field ini.
  final DateTime? lastOrderAt;

  /// Total hari dari order terakhir sampai hari ini menurut backend
  /// (`days_since_last_order`, kalender Asia/Jakarta).
  ///
  /// `null` bila belum pernah order atau field belum disediakan backend;
  /// dalam kasus terakhir jaraknya dihitung dari [lastOrderAt].
  final int? daysSinceLastOrder;

  /// Apakah pelanggan tercatat pernah order.
  bool get hasOrdered => lastOrderAt != null || daysSinceLastOrder != null;

  /// Total hari sejak order terakhir sampai [now] (bawaan: sekarang),
  /// dihitung per tanggal kalender Asia/Jakarta.
  ///
  /// Nilai dari backend dipakai bila ada; bila backend belum mengirim
  /// `days_since_last_order`, jarak dihitung dari [lastOrderAt].
  /// Mengembalikan `null` bila belum pernah order. Order hari ini
  /// menghasilkan 0, dan nilai negatif (jam server/perangkat miring)
  /// dijepit ke 0 agar tidak tampil membingungkan.
  int? effectiveDaysSinceLastOrder({DateTime? now}) {
    final fromBackend = daysSinceLastOrder;
    if (fromBackend != null) return fromBackend < 0 ? 0 : fromBackend;
    final lastOrder = lastOrderAt;
    if (lastOrder == null) return null;
    final days = jakartaCalendarDaysBetween(lastOrder, now ?? DateTime.now());
    return days < 0 ? 0 : days;
  }

  factory Customer.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data customer pada respons server tidak valid.',
      );
    }

    final id = json['id'];
    final name = json['name'];
    final isActive = json['is_active'];
    final version = json['version'];

    if (id is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "id" customer tidak valid.',
      );
    }
    if (name is! String || name.trim().isEmpty) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "name" customer tidak valid.',
      );
    }
    if (isActive is! bool) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "is_active" customer tidak valid.',
      );
    }
    if (version is! int || version < 1) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "version" customer tidak valid.',
      );
    }

    return Customer(
      id: id,
      name: name.trim(),
      isActive: isActive,
      version: version,
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
      lastOrderAt: _parseLastOrderAt(json['last_order_at']),
      daysSinceLastOrder: _parseDaysSinceLastOrder(
        json['days_since_last_order'],
      ),
    );
  }

  static DateTime? _parseDateTime(dynamic value) {
    if (value is! String || value.trim().isEmpty) return null;
    return DateTime.tryParse(value.trim());
  }

  /// Parsing `last_order_at` yang toleran terhadap bentuk payload backend.
  ///
  /// Nilai ber-zona (`...Z` atau `...+07:00`) dipakai apa adanya. Nilai
  /// tanpa zona (mis. `2026-12-29 14:30:00` atau tanggal saja
  /// `2026-12-29`) dianggap jam dinding Asia/Jakarta, bukan zona
  /// perangkat, supaya tanggal tampil dan hitungan hari tidak bergeser
  /// di perangkat ber-zona lain.
  static DateTime? _parseLastOrderAt(dynamic value) {
    if (value is! String || value.trim().isEmpty) return null;
    final raw = value.trim();
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;

    final hasTimeZone = RegExp(
      r'(z|[+-]\d{2}:?\d{2})$',
      caseSensitive: false,
    ).hasMatch(raw);
    if (hasTimeZone) return parsed;

    // Tanpa zona: komponen tanggal/jam adalah jam Jakarta, jadi waktu
    // UTC-nya adalah komponen itu dikurangi 7 jam.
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

  static int? _parseDaysSinceLastOrder(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }
}

class CustomerPageResult {
  const CustomerPageResult({required this.items, required this.pagination});

  final List<Customer> items;
  final PaginationMeta pagination;

  factory CustomerPageResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons daftar customer tidak sesuai kontrak.',
      );
    }

    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" daftar customer tidak valid.',
      );
    }

    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "items" daftar customer tidak valid.',
      );
    }

    return CustomerPageResult(
      items: rawItems.map(Customer.fromJson).toList(),
      pagination: PaginationMeta.fromJson(data['pagination']),
    );
  }
}
