import '../../../core/network/api_failure.dart';
import '../../sales_management/domain/sales_page_result.dart';
import '../../stock_locations/domain/stock_location.dart';
import 'stock_operation.dart';

/// Kategori riwayat pergerakan stok untuk filter UI.
///
/// Nilai [apiValue] dikirim sebagai query `category` ke
/// `GET /admin/inventory/movements` (asumsi kontrak backend paralel;
/// backend lama yang mengabaikannya tetap aman karena UI juga
/// menyaring kategori di klien dari `movement_type`).
enum StockMovementCategory {
  transfer,
  checklistDeduction,
  quantityEdit,
  addDelete,
  cancelRelease,
  salesReturn,
  other;

  String get apiValue => switch (this) {
    StockMovementCategory.transfer => 'transfer',
    StockMovementCategory.checklistDeduction => 'checklist_deduction',
    StockMovementCategory.quantityEdit => 'quantity_edit',
    StockMovementCategory.addDelete => 'add_delete',
    StockMovementCategory.cancelRelease => 'cancel_release',
    StockMovementCategory.salesReturn => 'return',
    StockMovementCategory.other => 'other',
  };

  String get displayLabel => switch (this) {
    StockMovementCategory.transfer => 'Transfer',
    StockMovementCategory.checklistDeduction => 'Pengurangan Checklist',
    StockMovementCategory.quantityEdit => 'Edit Qty',
    StockMovementCategory.addDelete => 'Tambah/Hapus Barang',
    StockMovementCategory.cancelRelease => 'Batal/Release Reservasi',
    StockMovementCategory.salesReturn => 'Retur',
    StockMovementCategory.other => 'Lainnya',
  };

  /// Kategori dari `movement_type` backend, toleran terhadap alias.
  static StockMovementCategory fromMovementType(String movementType) {
    final type = movementType.trim().toLowerCase();
    if (type.contains('transfer')) return StockMovementCategory.transfer;
    if (type.contains('checklist')) {
      return StockMovementCategory.checklistDeduction;
    }
    if (type.contains('return') || type.contains('retur')) {
      return StockMovementCategory.salesReturn;
    }
    if (type.contains('cancel') ||
        type.contains('release') ||
        type.contains('reservation')) {
      return StockMovementCategory.cancelRelease;
    }
    if (type.contains('delete') ||
        type.contains('remove') ||
        type.contains('product_add') ||
        type.contains('stock_add') ||
        type == 'add_product' ||
        type == 'add_stock') {
      return StockMovementCategory.addDelete;
    }
    if (type.contains('adjust') ||
        type.contains('qty') ||
        type.contains('quantity') ||
        type.contains('edit') ||
        type.contains('correction') ||
        type.contains('set_stock')) {
      return StockMovementCategory.quantityEdit;
    }
    return StockMovementCategory.other;
  }
}

class StockMovement {
  const StockMovement({
    required this.id,
    required this.productId,
    required this.productCode,
    required this.productName,
    required this.movementType,
    required this.quantityDelta,
    required this.balanceBefore,
    required this.balanceAfter,
    required this.referenceType,
    required this.referenceId,
    required this.actorName,
    required this.actorUsername,
    required this.notes,
    required this.createdAt,
    this.stockBucket,
    this.pairGroupId,
    this.location,
    this.fromLocation,
    this.toLocation,
    this.referenceLabel,
    this.reason,
  });

  final int id;
  final int productId;
  final String productCode;
  final String productName;
  final String movementType;
  final int quantityDelta;
  final int balanceBefore;
  final int balanceAfter;
  final String? referenceType;
  final int? referenceId;
  final String actorName;
  final String actorUsername;
  final String? notes;
  final DateTime? createdAt;
  final StockBucket? stockBucket;
  final String? pairGroupId;

  /// Lokasi stok pergerakan ini bila payload menyediakannya.
  final StockLocation? location;

  /// Lokasi asal/tujuan untuk transfer (dan pergerakan antar lokasi).
  final StockLocation? fromLocation;
  final StockLocation? toLocation;

  /// Label referensi terbaca (nomor pesanan/penjualan/retur/transfer).
  final String? referenceLabel;

  /// Alasan pergerakan bila terpisah dari [notes].
  final String? reason;

  StockMovementCategory get category =>
      StockMovementCategory.fromMovementType(movementType);

  /// `Stock Gudang Store → Stock Gudang Luar A`, atau lokasi tunggal.
  String? get locationLabel {
    if (fromLocation != null && toLocation != null) {
      return '${fromLocation!.receiptLabel} → ${toLocation!.receiptLabel}';
    }
    final single = location ?? toLocation ?? fromLocation;
    return single?.receiptLabel;
  }

  String? get reasonLabel {
    final r = reason?.trim();
    if (r != null && r.isNotEmpty) return r;
    return notes;
  }

  /// Nilai `movement_type` yang ditawarkan filter riwayat.
  static const List<String> knownMovementTypes = <String>[
    'transfer_out',
    'transfer_in',
    'checklist_deduction',
    'quantity_edit',
    'stock_adjustment',
    'product_added',
    'product_deleted',
    'reservation_release',
    'order_cancelled',
    'sales_return',
    'initial_stock',
    'restock',
    'sale',
  ];

  static String labelForMovementType(String movementType) =>
      switch (movementType) {
        'initial_stock' => 'Stok Awal',
        'restock' => 'Tambah Stok',
        'mark_unsellable' => 'Tandai Tidak Layak Jual',
        'receive_unsellable' => 'Terima Barang Tidak Layak',
        'restore_sellable' => 'Kembalikan ke Layak Jual',
        'write_off_unsellable' => 'Keluarkan Barang Tidak Layak',
        'stock_adjustment' => 'Koreksi Stok Fisik',
        'sale' => 'Penjualan',
        'transfer_out' => 'Transfer Keluar',
        'transfer_in' => 'Transfer Masuk',
        'stock_transfer' => 'Transfer Stok',
        'checklist_deduction' => 'Pengurangan Checklist',
        'sale_checklist_deduction' => 'Pengurangan Checklist',
        'quantity_edit' => 'Edit Qty',
        'qty_edit' => 'Edit Qty',
        'product_added' => 'Barang Ditambahkan',
        'product_deleted' => 'Barang Dihapus',
        'stock_deleted' => 'Stok Dihapus',
        'order_cancelled' => 'Pesanan Dibatalkan',
        'cancel_release' => 'Batal/Release Reservasi',
        'reservation_release' => 'Release Reservasi',
        'sales_return' => 'Retur Penjualan',
        'return' => 'Retur',
        _ => movementType,
      };

  String get movementTypeLabel => labelForMovementType(movementType);

  factory StockMovement.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data movement stok tidak valid.',
      );
    }
    final id = json['id'];
    final productId = json['product_id'];
    final product = json['product'];
    final rawMovementType = json['movement_type'];
    final quantityDelta = json['quantity_delta'];
    final balanceBefore = json['balance_before'];
    final balanceAfter = json['balance_after'];
    final actor = json['actor'];

    if (id is! int ||
        (productId != null && productId is! int) ||
        rawMovementType is! String ||
        rawMovementType.trim().isEmpty ||
        quantityDelta is! int ||
        balanceBefore is! int ||
        balanceAfter is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Field movement stok tidak sesuai kontrak.',
      );
    }

    final code =
        product is Map<String, dynamic> && product['item_code'] is String
        ? (product['item_code'] as String).trim()
        : (json['item_code_snapshot'] is String
              ? (json['item_code_snapshot'] as String).trim()
              : '#$productId');
    final name = product is Map<String, dynamic> && product['name'] is String
        ? (product['name'] as String).trim()
        : (json['product_name_snapshot'] is String
              ? (json['product_name_snapshot'] as String).trim()
              : 'Produk #$productId');

    final actorName = actor is Map<String, dynamic> && actor['name'] is String
        ? (actor['name'] as String).trim()
        : '-';
    final actorUsername =
        actor is Map<String, dynamic> && actor['username'] is String
        ? (actor['username'] as String).trim()
        : '-';

    return StockMovement(
      id: id,
      productId: productId is int ? productId : 0,
      productCode: code,
      productName: name,
      movementType: rawMovementType.trim(),
      quantityDelta: quantityDelta,
      balanceBefore: balanceBefore,
      balanceAfter: balanceAfter,
      referenceType: json['reference_type'] is String
          ? (json['reference_type'] as String).trim()
          : null,
      referenceId: json['reference_id'] is int
          ? json['reference_id'] as int
          : null,
      actorName: actorName,
      actorUsername: actorUsername,
      notes:
          json['notes'] is String && (json['notes'] as String).trim().isNotEmpty
          ? (json['notes'] as String).trim()
          : null,
      createdAt: json['created_at'] is String
          ? DateTime.tryParse((json['created_at'] as String).trim())
          : null,
      stockBucket: StockBucket.tryFromApiValue(json['stock_bucket']),
      pairGroupId: json['pair_group_id'] is String
          ? (json['pair_group_id'] as String).trim()
          : null,
      location: _locationFrom(
        json['stock_location'] ?? json['location'],
        id: json['stock_location_id'] ?? json['location_id'],
        name: json['stock_location_name'] ?? json['location_name'],
        type: json['stock_location_type'] ?? json['location_type'],
      ),
      fromLocation: _locationFrom(
        json['from_stock_location'] ?? json['from_location'],
        id: json['from_stock_location_id'] ?? json['from_location_id'],
        name: json['from_stock_location_name'] ?? json['from_location_name'],
        type: json['from_stock_location_type'] ?? json['from_location_type'],
      ),
      toLocation: _locationFrom(
        json['to_stock_location'] ??
            json['to_location'] ??
            json['destination_stock_location'] ??
            json['destination_location'],
        id:
            json['to_stock_location_id'] ??
            json['to_location_id'] ??
            json['destination_stock_location_id'] ??
            json['destination_location_id'],
        name:
            json['to_stock_location_name'] ??
            json['to_location_name'] ??
            json['destination_stock_location_name'] ??
            json['destination_location_name'],
        type:
            json['to_stock_location_type'] ??
            json['to_location_type'] ??
            json['destination_stock_location_type'] ??
            json['destination_location_type'],
      ),
      referenceLabel: _stringOrNull(
        json['reference_label'] ??
            json['reference_number'] ??
            json['order_number'] ??
            json['sale_number'] ??
            json['return_number'] ??
            json['transfer_number'],
      ),
      reason: _stringOrNull(json['reason']),
    );
  }
}

String? _stringOrNull(dynamic value) {
  if (value is String && value.trim().isNotEmpty) return value.trim();
  return null;
}

StockLocation? _locationFrom(
  dynamic nested, {
  dynamic id,
  dynamic name,
  dynamic type,
}) {
  final fromNested = StockLocation.tryFromJson(nested);
  if (fromNested != null) return fromNested;
  final parsedId = id is int ? id : (id is num ? id.toInt() : null);
  final parsedName = _stringOrNull(name);
  if (parsedId == null && parsedName == null && type == null) return null;
  final locationType = StockLocationType.fromApiValue(type);
  return StockLocation(
    id: parsedId ?? 0,
    name:
        parsedName ??
        (locationType == StockLocationType.store ? 'Store' : 'Gudang Luar'),
    type: locationType,
  );
}

class StockMovementPageResult {
  const StockMovementPageResult({
    required this.items,
    required this.pagination,
  });

  final List<StockMovement> items;
  final PaginationMeta pagination;

  factory StockMovementPageResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons riwayat movement tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" riwayat movement tidak valid.',
      );
    }
    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "items" riwayat movement tidak valid.',
      );
    }
    return StockMovementPageResult(
      items: rawItems.map(StockMovement.fromJson).toList(),
      pagination: PaginationMeta.fromJson(data['pagination']),
    );
  }
}
