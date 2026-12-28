import '../../../core/network/api_failure.dart';
import '../../stock_locations/domain/stock_location.dart';

/// Model role gudang: checklist pengambilan barang + barang qty-only.
/// Payload backend sengaja tanpa harga/modal untuk role ini.

enum WarehouseChecklistStatus {
  pending,
  inProgress,
  completed;

  String get displayLabel => switch (this) {
    WarehouseChecklistStatus.pending => 'Belum dicek',
    WarehouseChecklistStatus.inProgress => 'Sedang dicek',
    WarehouseChecklistStatus.completed => 'Selesai dicek',
  };

  static WarehouseChecklistStatus fromApiValue(dynamic value) {
    return switch (value) {
      'in_progress' => WarehouseChecklistStatus.inProgress,
      'completed' => WarehouseChecklistStatus.completed,
      _ => WarehouseChecklistStatus.pending,
    };
  }
}

class WarehouseActorRef {
  const WarehouseActorRef({required this.id, this.name, this.username});

  final int id;
  final String? name;
  final String? username;

  String get displayName {
    final n = name?.trim();
    if (n != null && n.isNotEmpty) return n;
    final u = username?.trim();
    if (u != null && u.isNotEmpty) return u;
    return 'Pengguna #$id';
  }

  static WarehouseActorRef? fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['id'] is! int) return null;
    return WarehouseActorRef(
      id: json['id'] as int,
      name: json['name'] is String ? json['name'] as String : null,
      username: json['username'] is String ? json['username'] as String : null,
    );
  }
}

class WarehouseChecklistSummary {
  const WarehouseChecklistSummary({
    required this.orderId,
    required this.orderNumber,
    required this.orderStatus,
    required this.customerName,
    required this.status,
    required this.totalItems,
    required this.checkedItems,
    this.salesOwner,
    this.saleNumber,
    this.confirmedAt,
    this.finalizedAt,
    this.completedBy,
    this.completedAt,
    this.notes,
    this.locations = const <StockLocation>[],
  });

  final int orderId;
  final String orderNumber;

  /// `confirmed` (terkonfirmasi) atau `finalized` (final/lunas).
  final String orderStatus;
  final String customerName;
  final WarehouseChecklistStatus status;
  final int totalItems;
  final int checkedItems;
  final WarehouseActorRef? salesOwner;
  final String? saleNumber;
  final DateTime? confirmedAt;
  final DateTime? finalizedAt;
  final WarehouseActorRef? completedBy;
  final DateTime? completedAt;
  final String? notes;

  /// Lokasi pengambilan checklist ini (store/gudang luar); kosong data lama.
  final List<StockLocation> locations;

  String get locationLabels => locations.map((l) => l.receiptLabel).join(' • ');

  bool get isFinalized => orderStatus == 'finalized';
  bool get isCompleted => status == WarehouseChecklistStatus.completed;
  double get progress =>
      totalItems <= 0 ? 0 : (checkedItems / totalItems).clamp(0, 1).toDouble();

  String get orderStatusLabel =>
      isFinalized ? 'Final / Lunas' : 'Terkonfirmasi';

  factory WarehouseChecklistSummary.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data checklist gudang tidak valid.',
      );
    }
    final checklist = json['checklist'];
    if (json['order_id'] is! int || checklist is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field checklist gudang tidak valid.',
      );
    }
    return WarehouseChecklistSummary(
      orderId: json['order_id'] as int,
      orderNumber: _stringOr(json['order_number'], '-'),
      orderStatus: _stringOr(json['order_status'], 'confirmed'),
      customerName: _stringOr(json['customer_name_snapshot'], '-'),
      status: WarehouseChecklistStatus.fromApiValue(checklist['status']),
      totalItems: _intOr(checklist['total_items'], 0),
      checkedItems: _intOr(checklist['checked_items'], 0),
      salesOwner: WarehouseActorRef.fromJson(json['sales_owner']),
      saleNumber: json['sale_number'] is String
          ? json['sale_number'] as String
          : null,
      confirmedAt: _dateOrNull(json['confirmed_at']),
      finalizedAt: _dateOrNull(json['finalized_at']),
      completedBy: WarehouseActorRef.fromJson(checklist['completed_by']),
      completedAt: _dateOrNull(checklist['completed_at']),
      notes: json['notes'] is String ? json['notes'] as String : null,
      locations: _parseSummaryLocations(json, checklist),
    );
  }
}

class WarehouseChecklistItem {
  const WarehouseChecklistItem({
    required this.id,
    required this.productId,
    required this.itemCode,
    required this.productName,
    required this.inputQuantity,
    required this.inputUnit,
    required this.snapshotPiecesPerBox,
    required this.totalPieces,
    required this.isChecked,
    this.checkedBy,
    this.checkedAt,
    this.allocations = const <StockAllocation>[],
  });

  final int id;
  final int productId;
  final String itemCode;
  final String productName;
  final int inputQuantity;

  /// `box` (dus) atau `pcs`.
  final String inputUnit;
  final int snapshotPiecesPerBox;
  final int totalPieces;
  final bool isChecked;
  final WarehouseActorRef? checkedBy;
  final DateTime? checkedAt;

  /// Rincian alokasi per lokasi bila backend mengirimnya.
  final List<StockAllocation> allocations;

  String get qtyLabel {
    final unit = inputUnit == 'box' ? 'dus' : 'pcs';
    if (inputUnit == 'box') {
      return '$inputQuantity $unit ($totalPieces pcs • $snapshotPiecesPerBox pcs/dus)';
    }
    return '$inputQuantity $unit';
  }

  factory WarehouseChecklistItem.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['id'] is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Item checklist gudang tidak valid.',
      );
    }
    // Di dalam kelompok lokasi, qty item adalah qty lokasi itu saja:
    // backend boleh mengirimnya sebagai quantity_pieces/allocated_pieces.
    final locationQty = _intOrNull(
      json['quantity_pieces'] ?? json['allocated_pieces'] ?? json['qty_pieces'],
    );
    final totalPieces = locationQty ?? _intOr(json['total_pieces'], 0);
    final hasLocationQty = locationQty != null;
    return WarehouseChecklistItem(
      id: json['id'] as int,
      productId: _intOr(json['product_id'], 0),
      itemCode: _stringOr(json['item_code_snapshot'] ?? json['item_code'], '-'),
      productName: _stringOr(
        json['product_name_snapshot'] ?? json['product_name'] ?? json['name'],
        '-',
      ),
      inputQuantity: hasLocationQty
          ? totalPieces
          : _intOr(json['input_quantity'], 0),
      inputUnit: hasLocationQty ? 'pcs' : _stringOr(json['input_unit'], 'pcs'),
      snapshotPiecesPerBox: _intOr(
        json['snapshot_pieces_per_box'] ?? json['pieces_per_box'],
        1,
      ),
      totalPieces: totalPieces,
      isChecked: json['is_checked'] == true,
      checkedBy: WarehouseActorRef.fromJson(json['checked_by']),
      checkedAt: _dateOrNull(json['checked_at']),
      allocations: StockAllocation.listFromJson(json['allocations']),
    );
  }
}

/// Kelompok checklist satu lokasi pengambilan.
class WarehouseChecklistLocationGroup {
  const WarehouseChecklistLocationGroup({
    required this.location,
    required this.items,
    this.checklistId,
    this.status = WarehouseChecklistStatus.pending,
    this.totalItems,
    this.checkedItems,
    this.completedBy,
    this.completedAt,
  });

  final StockLocation location;
  final List<WarehouseChecklistItem> items;

  /// Checklist kelompok ini (backend: groups[].checklist).
  final int? checklistId;
  final WarehouseChecklistStatus status;
  final int? totalItems;
  final int? checkedItems;
  final WarehouseActorRef? completedBy;
  final DateTime? completedAt;

  bool get isCompleted => status == WarehouseChecklistStatus.completed;
  int get effectiveTotalItems => totalItems ?? items.length;
  int get effectiveCheckedItems =>
      checkedItems ?? items.where((i) => i.isChecked).length;

  String get label => location.receiptLabel;
  int get totalPieces =>
      items.fold<int>(0, (sum, item) => sum + item.totalPieces);
}

class WarehouseChecklistDetail {
  const WarehouseChecklistDetail({
    required this.summary,
    required this.items,
    this.groups = const <WarehouseChecklistLocationGroup>[],
  });

  final WarehouseChecklistSummary summary;

  /// Semua item (gabungan semua lokasi) untuk kompatibilitas lama.
  final List<WarehouseChecklistItem> items;

  /// Kelompok per lokasi; kosong pada payload lama tanpa lokasi.
  final List<WarehouseChecklistLocationGroup> groups;

  bool get allChecked =>
      items.isNotEmpty && items.every((item) => item.isChecked);

  /// Kelompok yang ditampilkan: dari backend bila ada, kalau tidak
  /// diturunkan dari alokasi item, terakhir satu kelompok Store.
  List<WarehouseChecklistLocationGroup> get displayGroups {
    if (groups.isNotEmpty) return groups;
    final derived = _deriveGroupsFromAllocations(items);
    if (derived.isNotEmpty) return derived;
    if (items.isEmpty) return const <WarehouseChecklistLocationGroup>[];
    return <WarehouseChecklistLocationGroup>[
      WarehouseChecklistLocationGroup(
        location: const StockLocation(
          id: 0,
          name: 'Store',
          type: StockLocationType.store,
        ),
        items: items,
      ),
    ];
  }

  factory WarehouseChecklistDetail.fromJson(dynamic json) {
    final summary = WarehouseChecklistSummary.fromJson(json);
    final map = json as Map<String, dynamic>;
    final groups = _parseLocationGroups(map);
    final rawItems = map['items'];
    final items = rawItems is List
        ? rawItems.map(WarehouseChecklistItem.fromJson).toList()
        : groups.expand((g) => g.items).toList();
    return WarehouseChecklistDetail(
      summary: summary,
      items: items,
      groups: groups,
    );
  }
}

List<StockLocation> _parseSummaryLocations(
  Map<String, dynamic> json,
  Map<String, dynamic> checklist,
) {
  // Kontrak backend: daftar menyertakan checklists[] per lokasi.
  final rawChecklists = json['checklists'] ?? checklist['checklists'];
  if (rawChecklists is List && rawChecklists.isNotEmpty) {
    final locations = <StockLocation>[];
    for (final entry in rawChecklists) {
      if (entry is Map<String, dynamic>) {
        final location = StockLocation.tryFromJson(entry['location'] ?? entry);
        if (location != null) locations.add(location);
      }
    }
    if (locations.isNotEmpty) return locations;
  }
  final raw =
      json['locations'] ??
      json['stock_locations'] ??
      checklist['locations'] ??
      checklist['stock_locations'];
  if (raw is List) {
    return raw
        .map(StockLocation.tryFromJson)
        .whereType<StockLocation>()
        .toList();
  }
  final single = StockLocation.tryFromJson(
    json['location'] ?? checklist['location'],
  );
  return single == null ? const <StockLocation>[] : <StockLocation>[single];
}

List<WarehouseChecklistLocationGroup> _parseLocationGroups(
  Map<String, dynamic> json,
) {
  final checklist = json['checklist'];
  final checklistMap = checklist is Map<String, dynamic> ? checklist : null;
  final raw =
      json['location_groups'] ??
      json['groups'] ??
      json['locations'] ??
      json['checklists_by_location'] ??
      checklistMap?['location_groups'] ??
      checklistMap?['groups'] ??
      checklistMap?['locations'];
  if (raw is! List) return const <WarehouseChecklistLocationGroup>[];
  final groups = <WarehouseChecklistLocationGroup>[];
  for (final entry in raw) {
    if (entry is! Map<String, dynamic>) continue;
    final location = StockLocation.tryFromJson(entry['location'] ?? entry);
    if (location == null) continue;
    final rawItems = entry['items'];
    final groupChecklist = entry['checklist'];
    final groupChecklistMap = groupChecklist is Map<String, dynamic>
        ? groupChecklist
        : null;
    groups.add(
      WarehouseChecklistLocationGroup(
        location: location,
        items: rawItems is List
            ? rawItems.map(WarehouseChecklistItem.fromJson).toList()
            : const <WarehouseChecklistItem>[],
        checklistId: _intOrNull(groupChecklistMap?['id']),
        status: WarehouseChecklistStatus.fromApiValue(
          groupChecklistMap?['status'],
        ),
        totalItems: _intOrNull(groupChecklistMap?['total_items']),
        checkedItems: _intOrNull(groupChecklistMap?['checked_items']),
        completedBy: WarehouseActorRef.fromJson(
          groupChecklistMap?['completed_by'],
        ),
        completedAt: _dateOrNull(groupChecklistMap?['completed_at']),
      ),
    );
  }
  groups.sort((a, b) {
    final byType = (a.location.type == StockLocationType.store ? 0 : 1)
        .compareTo(b.location.type == StockLocationType.store ? 0 : 1);
    return byType != 0 ? byType : a.location.id.compareTo(b.location.id);
  });
  return groups;
}

List<WarehouseChecklistLocationGroup> _deriveGroupsFromAllocations(
  List<WarehouseChecklistItem> items,
) {
  if (items.every((item) => item.allocations.isEmpty)) {
    return const <WarehouseChecklistLocationGroup>[];
  }
  final byKey = <String, List<WarehouseChecklistItem>>{};
  final locations = <String, StockLocation>{};
  for (final item in items) {
    if (item.allocations.isEmpty) {
      const key = 'store-0';
      locations[key] = const StockLocation(
        id: 0,
        name: 'Store',
        type: StockLocationType.store,
      );
      byKey.putIfAbsent(key, () => <WarehouseChecklistItem>[]).add(item);
      continue;
    }
    for (final allocation in item.allocations) {
      final key =
          '${allocation.locationType.apiValue}-${allocation.stockLocationId ?? allocation.locationName}';
      locations[key] = StockLocation(
        id: allocation.stockLocationId ?? 0,
        name: allocation.locationName,
        type: allocation.locationType,
        label: allocation.label,
      );
      byKey
          .putIfAbsent(key, () => <WarehouseChecklistItem>[])
          .add(
            WarehouseChecklistItem(
              id: item.id,
              productId: item.productId,
              itemCode: item.itemCode,
              productName: item.productName,
              inputQuantity: allocation.quantityPieces,
              inputUnit: 'pcs',
              snapshotPiecesPerBox: item.snapshotPiecesPerBox,
              totalPieces: allocation.quantityPieces,
              isChecked: item.isChecked,
              checkedBy: item.checkedBy,
              checkedAt: item.checkedAt,
              allocations: item.allocations,
            ),
          );
    }
  }
  final groups = byKey.entries
      .map(
        (e) => WarehouseChecklistLocationGroup(
          location: locations[e.key]!,
          items: e.value,
        ),
      )
      .toList();
  groups.sort((a, b) {
    final byType = (a.location.type == StockLocationType.store ? 0 : 1)
        .compareTo(b.location.type == StockLocationType.store ? 0 : 1);
    return byType != 0 ? byType : a.location.id.compareTo(b.location.id);
  });
  return groups;
}

class WarehouseProduct {
  const WarehouseProduct({
    required this.id,
    required this.itemCode,
    required this.name,
    required this.piecesPerBox,
    required this.sellableStock,
    required this.reservedStock,
    required this.tempReservedStock,
    required this.availableStock,
    required this.unsellableStock,
    required this.isActive,
    required this.version,
    this.stockLocations = const <ProductStockLocation>[],
    this.stockLocationId,
    this.stockLocationName,
    this.heldPieces = 0,
    this.inStockLocation = true,
  });

  final int id;
  final String itemCode;
  final String name;
  final int piecesPerBox;
  final int sellableStock;
  final int reservedStock;
  final int tempReservedStock;
  final int availableStock;
  final int unsellableStock;
  final bool isActive;
  final int version;

  /// Rincian per lokasi bila backend mengirimnya (admin utama/gudang).
  final List<ProductStockLocation> stockLocations;
  final int? stockLocationId;
  final String? stockLocationName;

  /// Qty ditahan hold draft di lokasi ini (admin_gudang).
  final int heldPieces;

  /// false = barang katalog belum ada di gudang luar ini.
  final bool inStockLocation;

  /// Format qty pcs sebagai "X dus Y pcs" (atau "Y pcs" bila di bawah 1 dus).
  String formatQty(int pieces) {
    if (piecesPerBox <= 1) return '$pieces pcs';
    final boxes = pieces ~/ piecesPerBox;
    final rest = pieces % piecesPerBox;
    if (boxes == 0) return '$rest pcs';
    if (rest == 0) return '$boxes dus';
    return '$boxes dus $rest pcs';
  }

  factory WarehouseProduct.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['id'] is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Data barang gudang tidak valid.',
      );
    }
    return WarehouseProduct(
      id: json['id'] as int,
      itemCode: _stringOr(json['item_code'], '-'),
      name: _stringOr(json['name'], '-'),
      piecesPerBox: _intOr(json['pieces_per_box'], 1),
      sellableStock: _intOr(
        json['sellable_stock'] ?? json['quantity_pieces'],
        0,
      ),
      reservedStock: _intOr(
        json['reserved_stock'] ?? json['reserved_pieces'],
        0,
      ),
      tempReservedStock: _intOr(json['temp_reserved_stock'], 0),
      availableStock: _intOr(
        json['available_stock'] ?? json['available_pieces'],
        0,
      ),
      unsellableStock: _intOr(json['unsellable_stock'], 0),
      isActive: json['is_active'] != false,
      version: _intOr(json['version'], 1),
      stockLocations: ProductStockLocation.listFromJson(
        json['stock_locations'],
      ),
      stockLocationId: _intOrNull(
        json['stock_location_id'] ??
            (json['stock_location'] is Map<String, dynamic>
                ? (json['stock_location'] as Map<String, dynamic>)['id']
                : null),
      ),
      heldPieces: _intOr(json['held_pieces'], 0),
      inStockLocation: json['in_stock_location'] != false,
      stockLocationName: json['stock_location_name'] is String
          ? json['stock_location_name'] as String
          : (json['stock_location'] is Map<String, dynamic> &&
                    (json['stock_location'] as Map<String, dynamic>)['name']
                        is String
                ? (json['stock_location'] as Map<String, dynamic>)['name']
                      as String
                : null),
    );
  }
}

String _stringOr(dynamic value, String fallback) {
  if (value is String && value.trim().isNotEmpty) return value.trim();
  return fallback;
}

int _intOr(dynamic value, int fallback) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return fallback;
}

DateTime? _dateOrNull(dynamic value) {
  if (value is! String || value.trim().isEmpty) return null;
  return DateTime.tryParse(value.trim());
}

int? _intOrNull(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}
