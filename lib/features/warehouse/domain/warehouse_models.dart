import '../../../core/network/api_failure.dart';
import '../../stock_locations/domain/stock_location.dart';

/// Model Admin Gudang: checklist pengambilan barang + barang qty-only
/// gudang luar yang ditugaskan. Payload backend sengaja tanpa
/// harga/modal untuk role ini.

/// Status pengurangan stok satu lokasi checklist.
///
/// Stok lokasi hanya berkurang setelah checklist lokasi itu lengkap.
/// Kontrak final backend: `stock_deducted`, `stock_deducted_at`,
/// `stock_deducted_by`, dan objek respons `stock_deduction`. Payload
/// lama tanpa field itu menghasilkan [unknown] dan UI tidak
/// mengklaim stok sudah atau belum berkurang.
enum StockDeductionStatus {
  unknown,
  pendingChecklist,
  deducted;

  String? get displayLabel => switch (this) {
    StockDeductionStatus.unknown => null,
    StockDeductionStatus.pendingChecklist =>
      'Menunggu checklist — stok belum berkurang',
    StockDeductionStatus.deducted => 'Stok sudah berkurang',
  };

  static StockDeductionStatus fromJsonFields(Map<String, dynamic>? json) {
    if (json == null) return StockDeductionStatus.unknown;
    // Objek respons `stock_deduction` (atau bool langsung).
    final nested = json['stock_deduction'];
    if (nested is bool) {
      return nested
          ? StockDeductionStatus.deducted
          : StockDeductionStatus.pendingChecklist;
    }
    if (nested is Map<String, dynamic>) {
      final fromNested = fromJsonFields(nested);
      if (fromNested != StockDeductionStatus.unknown) return fromNested;
      final nestedDeducted = nested['deducted'] ?? nested['is_deducted'];
      if (nestedDeducted is bool) {
        return nestedDeducted
            ? StockDeductionStatus.deducted
            : StockDeductionStatus.pendingChecklist;
      }
    }
    final raw =
        json['deduction_status'] ??
        json['stock_deduction_status'] ??
        json['stock_status'];
    if (raw is String) {
      return switch (raw.trim().toLowerCase()) {
        'deducted' ||
        'completed' ||
        'done' ||
        'reduced' => StockDeductionStatus.deducted,
        'pending' ||
        'pending_checklist' ||
        'waiting_checklist' ||
        'reserved' ||
        'not_deducted' => StockDeductionStatus.pendingChecklist,
        _ => StockDeductionStatus.unknown,
      };
    }
    final deducted = json['stock_deducted'] ?? json['is_stock_deducted'];
    if (deducted is bool) {
      return deducted
          ? StockDeductionStatus.deducted
          : StockDeductionStatus.pendingChecklist;
    }
    final deductedAt = json['stock_deducted_at'] ?? json['deducted_at'];
    if (deductedAt is String && deductedAt.trim().isNotEmpty) {
      return StockDeductionStatus.deducted;
    }
    return StockDeductionStatus.unknown;
  }
}

/// Status checklist satu lokasi pada ringkasan daftar checklist,
/// supaya Admin Utama melihat hasil checklist Admin Gudang tersinkron
/// per lokasi tanpa membuka detail.
class WarehouseChecklistLocationStatus {
  const WarehouseChecklistLocationStatus({
    required this.location,
    required this.status,
    this.totalItems,
    this.checkedItems,
    this.deductionStatus = StockDeductionStatus.unknown,
    this.completedBy,
    this.completedAt,
    this.deductedBy,
    this.deductedAt,
  });

  final StockLocation location;
  final WarehouseChecklistStatus status;
  final int? totalItems;
  final int? checkedItems;
  final StockDeductionStatus deductionStatus;
  final WarehouseActorRef? completedBy;
  final DateTime? completedAt;
  final WarehouseActorRef? deductedBy;
  final DateTime? deductedAt;

  String get label {
    final progress = totalItems == null
        ? status.displayLabel
        : '${checkedItems ?? 0}/$totalItems • ${status.displayLabel}';
    final deduction = deductionStatus.displayLabel;
    return '${location.receiptLabel}: $progress'
        '${deduction == null ? '' : ' • $deduction'}'
        '${completedBy == null ? '' : ' • oleh ${completedBy!.displayName}'}';
  }
}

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
    this.locationStatuses = const <WarehouseChecklistLocationStatus>[],
    this.deductionStatus = StockDeductionStatus.unknown,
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

  /// Status checklist per lokasi bila backend mengirim `checklists[]`.
  final List<WarehouseChecklistLocationStatus> locationStatuses;

  /// Status pengurangan stok keseluruhan bila payload menyediakannya.
  final StockDeductionStatus deductionStatus;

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
      locationStatuses: _parseSummaryLocationStatuses(json, checklist),
      deductionStatus:
          StockDeductionStatus.fromJsonFields(checklist) ==
              StockDeductionStatus.unknown
          ? StockDeductionStatus.fromJsonFields(json)
          : StockDeductionStatus.fromJsonFields(checklist),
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
    this.deductionStatus = StockDeductionStatus.unknown,
    this.deductedAt,
    this.deductedBy,
    this.canCheck,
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

  /// Pengurangan stok lokasi ini; [StockDeductionStatus.unknown]
  /// pada payload lama.
  final StockDeductionStatus deductionStatus;
  final DateTime? deductedAt;
  final WarehouseActorRef? deductedBy;

  /// Izin checklist kelompok ini untuk pengguna yang login dari
  /// backend (`can_mutate`); `null` pada payload lama berarti UI
  /// menurunkan dari role + ikatan lokasi.
  final bool? canCheck;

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
        checklistId: _intOrNull(groupChecklistMap?['id'] ?? entry['id']),
        status: WarehouseChecklistStatus.fromApiValue(
          groupChecklistMap?['status'] ?? entry['status'],
        ),
        totalItems: _intOrNull(
          groupChecklistMap?['total_items'] ?? entry['total_items'],
        ),
        checkedItems: _intOrNull(
          groupChecklistMap?['checked_items'] ?? entry['checked_items'],
        ),
        completedBy: WarehouseActorRef.fromJson(
          groupChecklistMap?['completed_by'] ?? entry['completed_by'],
        ),
        completedAt: _dateOrNull(
          groupChecklistMap?['completed_at'] ?? entry['completed_at'],
        ),
        deductionStatus: _deductionFrom(entry, groupChecklistMap),
        deductedAt: _deductedAtFrom(entry, groupChecklistMap),
        deductedBy: _deductedByFrom(entry, groupChecklistMap),
        canCheck: _boolOrNull(
          entry['can_mutate'] ??
              entry['can_check'] ??
              entry['can_edit'] ??
              entry['is_assigned'] ??
              groupChecklistMap?['can_mutate'] ??
              groupChecklistMap?['can_check'] ??
              groupChecklistMap?['can_edit'],
        ),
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

StockDeductionStatus _deductionFrom(
  Map<String, dynamic> entry,
  Map<String, dynamic>? checklist,
) {
  final fromChecklist = StockDeductionStatus.fromJsonFields(checklist);
  return fromChecklist == StockDeductionStatus.unknown
      ? StockDeductionStatus.fromJsonFields(entry)
      : fromChecklist;
}

bool? _boolOrNull(dynamic value) => value is bool ? value : null;

Map<String, dynamic>? _stockDeductionMap(Map<String, dynamic>? json) {
  final nested = json?['stock_deduction'];
  return nested is Map<String, dynamic> ? nested : null;
}

DateTime? _deductedAtFrom(
  Map<String, dynamic> entry,
  Map<String, dynamic>? checklist,
) {
  for (final source in <Map<String, dynamic>?>[
    checklist,
    entry,
    _stockDeductionMap(checklist),
    _stockDeductionMap(entry),
  ]) {
    final value = _dateOrNull(
      source?['stock_deducted_at'] ?? source?['deducted_at'],
    );
    if (value != null) return value;
  }
  return null;
}

WarehouseActorRef? _deductedByFrom(
  Map<String, dynamic> entry,
  Map<String, dynamic>? checklist,
) {
  for (final source in <Map<String, dynamic>?>[
    checklist,
    entry,
    _stockDeductionMap(checklist),
    _stockDeductionMap(entry),
  ]) {
    final value = WarehouseActorRef.fromJson(
      source?['stock_deducted_by'] ?? source?['deducted_by'],
    );
    if (value != null) return value;
  }
  return null;
}

List<WarehouseChecklistLocationStatus> _parseSummaryLocationStatuses(
  Map<String, dynamic> json,
  Map<String, dynamic> checklist,
) {
  final raw = json['checklists'] ?? checklist['checklists'];
  if (raw is! List) return const <WarehouseChecklistLocationStatus>[];
  final statuses = <WarehouseChecklistLocationStatus>[];
  for (final entry in raw) {
    if (entry is! Map<String, dynamic>) continue;
    final location = StockLocation.tryFromJson(entry['location'] ?? entry);
    if (location == null) continue;
    final nested = entry['checklist'];
    final nestedMap = nested is Map<String, dynamic> ? nested : entry;
    statuses.add(
      WarehouseChecklistLocationStatus(
        location: location,
        status: WarehouseChecklistStatus.fromApiValue(nestedMap['status']),
        totalItems: _intOrNull(nestedMap['total_items']),
        checkedItems: _intOrNull(nestedMap['checked_items']),
        deductionStatus: _deductionFrom(entry, nestedMap),
        completedBy: WarehouseActorRef.fromJson(
          nestedMap['completed_by'] ?? entry['completed_by'],
        ),
        completedAt: _dateOrNull(
          nestedMap['completed_at'] ?? entry['completed_at'],
        ),
        deductedBy: _deductedByFrom(entry, nestedMap),
        deductedAt: _deductedAtFrom(entry, nestedMap),
      ),
    );
  }
  statuses.sort((a, b) {
    final byType = (a.location.type == StockLocationType.store ? 0 : 1)
        .compareTo(b.location.type == StockLocationType.store ? 0 : 1);
    return byType != 0 ? byType : a.location.id.compareTo(b.location.id);
  });
  return statuses;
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
    this.storeAvailablePieces,
    this.storePhysicalPieces,
    int? physicalStock,
  }) : physicalStock = physicalStock ?? sellableStock;

  final int id;
  final String itemCode;
  final String name;
  final int piecesPerBox;
  final int sellableStock;

  /// Stok fisik di lokasi ini; payload lama memakai [sellableStock].
  final int physicalStock;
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

  /// Stok Store yang tersedia untuk dipindahkan ke gudang luar ini.
  ///
  /// Stok gudang luar adalah pindahan dari Store: tambah/naikkan qty
  /// mengambil dari angka ini, turunkan/hapus mengembalikannya.
  /// `null` bila payload API belum mengirimnya (daftar
  /// admin_gudang backend PR #16 head `8e0fb97` baru mengirim qty
  /// lokasi gudang luar itu sendiri); UI
  /// saat itu tidak mengarang angka dan menyerahkan penegakan batas
  /// ke server.
  final int? storeAvailablePieces;

  /// Stok fisik Store bila payload menyediakannya.
  final int? storePhysicalPieces;

  /// Total reservasi (booking + hold draft) yang menahan stok fisik.
  int get totalReservedStock => reservedStock + tempReservedStock + heldPieces;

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
    final stockLocations = ProductStockLocation.listFromJson(
      json['stock_locations'],
    );
    final storeStock = _storeStockFromJson(json, stockLocations);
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
      stockLocations: stockLocations,
      storeAvailablePieces: storeStock.availablePieces,
      storePhysicalPieces: storeStock.physicalPieces,
      stockLocationId: _intOrNull(
        json['stock_location_id'] ??
            (json['stock_location'] is Map<String, dynamic>
                ? (json['stock_location'] as Map<String, dynamic>)['id']
                : null),
      ),
      heldPieces: _intOr(json['held_pieces'], 0),
      physicalStock: _intOrNull(
        json['physical_stock'] ??
            json['physical_pieces'] ??
            json['physical_quantity_pieces'],
      ),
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

/// Baca stok Store (sumber pindahan ke gudang luar) secara toleran.
///
/// Urutan sumber yang diterima:
/// 1. field langsung `store_available_pieces` (nama kontrak yang
///    diharapkan dari backend) dan aliasnya;
/// 2. objek bersarang `store_stock` / `source_stock` / sejenisnya
///    dengan `available_pieces` + `physical_pieces`/`quantity_pieces`;
/// 3. entri bertipe `store` di dalam `stock_locations[]`.
///
/// `stock_location` tunggal TIDAK dipakai: pada payload admin_gudang
/// field itu adalah gudang luar tugasnya sendiri, bukan Store.
({int? availablePieces, int? physicalPieces}) _storeStockFromJson(
  Map<String, dynamic> json,
  List<ProductStockLocation> stockLocations,
) {
  int? available = _intOrNull(
    json['store_available_pieces'] ??
        json['store_available_stock'] ??
        json['available_store_pieces'] ??
        json['store_stock_available_pieces'] ??
        json['source_available_pieces'] ??
        json['source_store_available_pieces'],
  );
  int? physical = _intOrNull(
    json['store_physical_pieces'] ??
        json['store_quantity_pieces'] ??
        json['store_stock_pieces'] ??
        json['source_quantity_pieces'],
  );

  for (final key in const <String>[
    'store_stock',
    'store_location_stock',
    'source_stock',
    'source_store_stock',
    'store',
  ]) {
    final nested = json[key];
    if (nested is! Map<String, dynamic>) continue;
    // Objek lokasi yang jelas bukan Store jangan dipakai.
    final type = nested['type'] ?? nested['location_type'];
    if (type is String &&
        type.trim().isNotEmpty &&
        StockLocationType.fromApiValue(type) != StockLocationType.store) {
      continue;
    }
    available ??= _intOrNull(
      nested['available_pieces'] ??
          nested['available_stock'] ??
          nested['available_quantity'] ??
          nested['available'],
    );
    physical ??= _intOrNull(
      nested['physical_pieces'] ??
          nested['physical_stock'] ??
          nested['quantity_pieces'] ??
          nested['quantity'] ??
          nested['stock_pieces'],
    );
    if (available != null && physical != null) break;
  }

  if (available == null || physical == null) {
    for (final location in stockLocations) {
      if (location.type != StockLocationType.store) continue;
      available ??= location.availablePieces;
      physical ??= location.physicalPieces;
      break;
    }
  }

  return (availablePieces: available, physicalPieces: physical);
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
