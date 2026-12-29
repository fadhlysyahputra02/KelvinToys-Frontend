/// Lokasi stok dalam satu store: gudang store utama + gudang luar.
///
/// Kontrak backend (paralel):
/// - lokasi `{id, name, type: store|external}`
/// - produk `stock_locations: [{id, name, type, quantity_pieces,
///   physical_pieces?, available_pieces, reserved_pieces?}]` + total
///   available; stok fisik lokasi hanya berkurang setelah checklist
///   lokasi itu lengkap, selisih fisik vs tersedia adalah reservasi
/// - item pesanan `allocations: [{stock_location_id, location_name,
///   location_type, quantity_pieces}]`
/// - checklist berkelompok per `location {id, name, type, label}`
///
/// Semua parsing di file ini toleran: field baru boleh absen (data lama
/// tetap jalan) dan alias field yang masuk akal diterima.
enum StockLocationType {
  store,
  external;

  String get apiValue => switch (this) {
    StockLocationType.store => 'store',
    StockLocationType.external => 'external',
  };

  static StockLocationType fromApiValue(dynamic value) {
    return switch (value is String ? value.trim().toLowerCase() : '') {
      'external' ||
      'gudang_luar' ||
      'warehouse_external' => StockLocationType.external,
      _ => StockLocationType.store,
    };
  }
}

/// Keterangan lokasi untuk struk/checklist gudang.
/// Store: `Stock Gudang Store`; gudang luar cukup nama gudangnya:
/// `Stock Gudang [nama]` (mis. `Stock Gudang CC-02`), tanpa kata
/// "Luar" — termasuk label backend lama `Stock Gudang Luar [nama]`
/// dan nama gudang yang terlanjur berawalan `Gudang Luar`.
String stockLocationReceiptLabel({
  required StockLocationType type,
  String? name,
  String? backendLabel,
}) {
  if (type == StockLocationType.store) return 'Stock Gudang Store';
  var trimmed = name?.trim() ?? '';
  for (final prefix in const ['stock gudang luar', 'gudang luar']) {
    if (trimmed.toLowerCase().startsWith(prefix)) {
      trimmed = trimmed.substring(prefix.length).trim();
      break;
    }
  }
  if (trimmed.isNotEmpty) return 'Stock Gudang $trimmed';
  final label = backendLabel?.trim() ?? '';
  const legacyPrefix = 'stock gudang luar';
  if (label.toLowerCase().startsWith(legacyPrefix)) {
    final rest = label.substring(legacyPrefix.length).trim();
    return rest.isEmpty ? 'Stock Gudang' : 'Stock Gudang $rest';
  }
  return label.isEmpty ? 'Stock Gudang' : label;
}

/// Keterangan lokasi singkat untuk daftar item admin.
String stockLocationDisplayLabel({
  required StockLocationType type,
  String? name,
}) {
  if (type == StockLocationType.store) return 'Store';
  final trimmed = name?.trim();
  return trimmed == null || trimmed.isEmpty
      ? 'Gudang Luar'
      : 'Gudang Luar $trimmed';
}

/// Label lokasi untuk form/riwayat transfer Admin Utama:
/// Store tetap `Store`, gudang cukup `Gudang [nama]` (mis.
/// `Gudang CC-02`) tanpa kata "Luar" — termasuk nama yang terlanjur
/// berawalan `Gudang Luar`/`Stock Gudang Luar`, dan nama yang sudah
/// berawalan `Gudang` tidak didobelkan.
String stockLocationTransferLabel({
  required StockLocationType type,
  String? name,
}) {
  if (type == StockLocationType.store) return 'Store';
  var trimmed = name?.trim() ?? '';
  for (final prefix in const ['stock gudang luar', 'gudang luar']) {
    if (trimmed.toLowerCase().startsWith(prefix)) {
      trimmed = trimmed.substring(prefix.length).trim();
      break;
    }
  }
  if (trimmed.isEmpty) return 'Gudang';
  if (trimmed.toLowerCase() == 'gudang') return 'Gudang';
  if (trimmed.toLowerCase().startsWith('gudang ')) return trimmed;
  return 'Gudang $trimmed';
}

/// Nama lokasi saja untuk kolom/card Lokasi Stok daftar barang:
/// Store tetap `Store`, gudang luar hanya namanya (`CC-02`), tanpa
/// awalan `Gudang Luar`. Awalan yang terlanjur jadi bagian nama
/// gudang ikut dibuang. Konteks kolom sudah menjelaskan ini lokasi
/// stok; narasi riwayat/checklist/struk tetap memakai label penuh.
String stockLocationShortLabel({
  required StockLocationType type,
  String? name,
}) {
  if (type == StockLocationType.store) return 'Store';
  var trimmed = name?.trim() ?? '';
  const prefix = 'gudang luar';
  if (trimmed.toLowerCase().startsWith(prefix)) {
    trimmed = trimmed.substring(prefix.length).trim();
  }
  return trimmed.isEmpty ? 'Gudang Luar' : trimmed;
}

class StockLocation {
  const StockLocation({
    required this.id,
    required this.name,
    required this.type,
    this.label,
    this.isActive = true,
    this.totalQuantityPieces,
    this.totalReservedPieces,
    this.productCount,
    this.activeUserCount,
  });

  final int id;
  final String name;
  final StockLocationType type;
  final String? label;
  final bool isActive;
  final int? totalQuantityPieces;
  final int? totalReservedPieces;
  final int? productCount;
  final int? activeUserCount;

  bool get isExternal => type == StockLocationType.external;
  String get displayLabel => stockLocationDisplayLabel(type: type, name: name);

  /// `Store` / `Gudang [nama]` untuk form transfer, tanpa "Luar".
  String get transferLabel =>
      stockLocationTransferLabel(type: type, name: name);
  String get receiptLabel =>
      stockLocationReceiptLabel(type: type, name: name, backendLabel: label);

  static StockLocation? tryFromJson(dynamic json) {
    if (json is! Map<String, dynamic>) return null;
    final id = _intOrNull(json['id'] ?? json['stock_location_id']);
    if (id == null) return null;
    final type = StockLocationType.fromApiValue(
      json['type'] ?? json['location_type'],
    );
    final rawName = json['name'] ?? json['location_name'];
    final name = rawName is String && rawName.trim().isNotEmpty
        ? rawName.trim()
        : (type == StockLocationType.store ? 'Store' : 'Gudang Luar');
    final rawLabel = json['label'];
    return StockLocation(
      id: id,
      name: name,
      type: type,
      label: rawLabel is String && rawLabel.trim().isNotEmpty
          ? rawLabel.trim()
          : null,
      isActive: json['is_active'] != false,
      totalQuantityPieces: _intOrNull(json['total_quantity_pieces']),
      totalReservedPieces: _intOrNull(json['total_reserved_pieces']),
      productCount: _intOrNull(json['product_count']),
      activeUserCount: _intOrNull(json['active_user_count']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is StockLocation &&
      other.id == id &&
      other.name == name &&
      other.type == type;

  @override
  int get hashCode => Object.hash(id, name, type);
}

/// Stok satu produk di satu lokasi.
class ProductStockLocation {
  const ProductStockLocation({
    required this.id,
    required this.name,
    required this.type,
    required this.quantityPieces,
    required this.availablePieces,
    this.reservedPieces = 0,
    this.heldPieces = 0,
    this.label,
    int? physicalPieces,
  }) : physicalPieces = physicalPieces ?? quantityPieces;

  final int id;
  final String name;
  final StockLocationType type;
  final int quantityPieces;

  /// Stok fisik lokasi ini; payload lama memakai [quantityPieces].
  final int physicalPieces;
  final int availablePieces;
  final int reservedPieces;
  final int heldPieces;
  final String? label;

  bool get isExternal => type == StockLocationType.external;

  String get displayLabel => stockLocationDisplayLabel(type: type, name: name);

  /// `Store` / `Gudang [nama]` untuk form transfer, tanpa "Luar".
  String get transferLabel =>
      stockLocationTransferLabel(type: type, name: name);

  /// Nama lokasi saja (`Store` / `CC-02`) untuk rincian Lokasi Stok.
  String get shortLabel => stockLocationShortLabel(type: type, name: name);
  String get receiptLabel =>
      stockLocationReceiptLabel(type: type, name: name, backendLabel: label);

  /// Total reservasi yang menahan stok fisik lokasi ini.
  int get totalReservedPieces {
    final explicit = reservedPieces + heldPieces;
    if (explicit > 0) return explicit;
    final diff = physicalPieces - availablePieces;
    return diff > 0 ? diff : 0;
  }

  /// `Store: fisik 10 pcs • tersedia 7 pcs • reservasi 3 pcs`, atau
  /// bentuk singkat bila tidak ada reservasi. Gudang luar hanya
  /// namanya: `CC-02: 0 pcs`, tanpa awalan `Gudang Luar`.
  String get breakdownLabel {
    final reserved = totalReservedPieces;
    if (reserved > 0 || availablePieces != physicalPieces) {
      return '$shortLabel: fisik $physicalPieces pcs • '
          'tersedia $availablePieces pcs • reservasi $reserved pcs';
    }
    return '$shortLabel: $physicalPieces pcs';
  }

  static ProductStockLocation? tryFromJson(dynamic json) {
    if (json is! Map<String, dynamic>) return null;
    final location = StockLocation.tryFromJson(json);
    if (location == null) return null;
    final quantity =
        _intOrNull(
          json['quantity_pieces'] ??
              json['quantity'] ??
              json['stock_pieces'] ??
              json['sellable_stock'] ??
              json['qty_pieces'],
        ) ??
        0;
    final available =
        _intOrNull(
          json['available_pieces'] ??
              json['available_quantity'] ??
              json['available_stock'] ??
              json['available'],
        ) ??
        quantity;
    return ProductStockLocation(
      id: location.id,
      name: location.name,
      type: location.type,
      quantityPieces: quantity,
      physicalPieces: _intOrNull(
        json['physical_pieces'] ??
            json['physical_stock'] ??
            json['physical_quantity_pieces'],
      ),
      availablePieces: available,
      reservedPieces:
          _intOrNull(json['reserved_pieces'] ?? json['reserved_stock']) ?? 0,
      heldPieces:
          _intOrNull(json['held_pieces'] ?? json['temp_reserved_stock']) ?? 0,
      label: location.label,
    );
  }

  /// Parse `stock_locations` toleran; urutan store dulu lalu gudang luar.
  static List<ProductStockLocation> listFromJson(dynamic json) {
    if (json is! List) return const <ProductStockLocation>[];
    final parsed = json
        .map(ProductStockLocation.tryFromJson)
        .whereType<ProductStockLocation>()
        .toList();
    parsed.sort((a, b) {
      final byType = (a.type == StockLocationType.store ? 0 : 1).compareTo(
        b.type == StockLocationType.store ? 0 : 1,
      );
      return byType != 0 ? byType : a.id.compareTo(b.id);
    });
    return List.unmodifiable(parsed);
  }
}

/// Alokasi qty satu item pesanan ke satu lokasi (store dulu, lalu luar;
/// alokasi diputuskan backend, frontend hanya menampilkan).
class StockAllocation {
  const StockAllocation({
    required this.stockLocationId,
    required this.locationName,
    required this.locationType,
    required this.quantityPieces,
    this.label,
    this.physicalPieces,
    this.availablePieces,
    this.reservedPieces,
  });

  final int? stockLocationId;
  final String locationName;
  final StockLocationType locationType;
  final int quantityPieces;
  final String? label;

  /// Stok fisik/tersedia/reservasi lokasi ini bila payload
  /// menyediakannya; `null` pada payload lama.
  final int? physicalPieces;
  final int? availablePieces;
  final int? reservedPieces;

  String get displayLabel =>
      stockLocationDisplayLabel(type: locationType, name: locationName);
  String get receiptLabel => stockLocationReceiptLabel(
    type: locationType,
    name: locationName,
    backendLabel: label,
  );

  /// `Store 10 pcs` / `Gudang Luar A 5 pcs`, ditambah rincian
  /// fisik/tersedia/reservasi bila payload menyediakannya.
  String get breakdownLabel {
    final base = '$displayLabel $quantityPieces pcs';
    if (physicalPieces == null &&
        availablePieces == null &&
        reservedPieces == null) {
      return base;
    }
    final parts = <String>[
      if (physicalPieces != null) 'fisik $physicalPieces',
      if (availablePieces != null) 'tersedia $availablePieces',
      if (reservedPieces != null) 'reservasi $reservedPieces',
    ];
    return '$base (${parts.join(' • ')} pcs)';
  }

  static StockAllocation? tryFromJson(dynamic json) {
    if (json is! Map<String, dynamic>) return null;
    final quantity = _intOrNull(
      json['quantity_pieces'] ??
          json['quantity'] ??
          json['allocated_pieces'] ??
          json['qty_pieces'] ??
          json['total_pieces'],
    );
    if (quantity == null || quantity <= 0) return null;
    final nested = json['stock_location'] ?? json['location'];
    final nestedMap = nested is Map<String, dynamic> ? nested : null;
    final type = StockLocationType.fromApiValue(
      json['location_type'] ?? json['type'] ?? nestedMap?['type'],
    );
    final rawName = json['location_name'] ?? json['name'] ?? nestedMap?['name'];
    final rawLabel =
        json['location_label'] ?? json['label'] ?? nestedMap?['label'];
    return StockAllocation(
      stockLocationId: _intOrNull(
        json['stock_location_id'] ??
            json['location_id'] ??
            json['id'] ??
            nestedMap?['id'],
      ),
      locationName: rawName is String && rawName.trim().isNotEmpty
          ? rawName.trim()
          : (type == StockLocationType.store ? 'Store' : 'Gudang Luar'),
      locationType: type,
      quantityPieces: quantity,
      label: rawLabel is String && rawLabel.trim().isNotEmpty
          ? rawLabel.trim()
          : null,
      physicalPieces: _intOrNull(
        json['physical_pieces'] ?? json['physical_stock'],
      ),
      availablePieces: _intOrNull(
        json['available_pieces'] ?? json['available_stock'],
      ),
      reservedPieces: _intOrNull(
        json['reserved_pieces'] ?? json['reserved_stock'],
      ),
    );
  }

  static List<StockAllocation> listFromJson(dynamic json) {
    if (json is! List) return const <StockAllocation>[];
    final parsed = json
        .map(StockAllocation.tryFromJson)
        .whereType<StockAllocation>()
        .toList();
    parsed.sort((a, b) {
      final byType = (a.locationType == StockLocationType.store ? 0 : 1)
          .compareTo(b.locationType == StockLocationType.store ? 0 : 1);
      if (byType != 0) return byType;
      return (a.stockLocationId ?? 0).compareTo(b.stockLocationId ?? 0);
    });
    return List.unmodifiable(parsed);
  }

  /// `Alokasi: Store 10 pcs • Gudang Luar A 5 pcs`, kosong bila tak ada.
  static String summaryLabel(List<StockAllocation> allocations) {
    if (allocations.isEmpty) return '';
    return 'Alokasi: ${allocations.map((a) => a.breakdownLabel).join(' • ')}';
  }
}

int? _intOrNull(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}
