import '../../products/domain/product.dart';
import 'stock_location.dart';

/// Transfer item dua arah antara Store dan gudang oleh Admin Utama:
/// memindahkan dari Store ke gudang, atau menarik/menurunkan dari
/// gudang kembali ke Store.
///
/// Kontrak backend: `GET/POST /admin/inventory/transfers` (di bawah
/// `/api/v1`). Body POST `{product_id, to_stock_location_id,
/// quantity_pieces, reason, direction, idempotency_key?}`; field
/// gudang lama `to_stock_location_id` tetap dipakai untuk kedua arah
/// (id gudang yang terlibat), arahnya dinyatakan `direction`
/// (`store_to_warehouse` / `warehouse_to_store`). Respons sukses
/// envelope `data` berisi `message` dan/atau `transfer`.
///
/// Qty transfer tidak boleh melebihi stok tersedia di lokasi asal
/// (stok fisik dikurangi reservasi); validasi yang sama ditegakkan
/// backend.
enum StockTransferDirection {
  storeToWarehouse,
  warehouseToStore;

  /// Nilai `direction` yang dikirim ke backend.
  String get apiValue => switch (this) {
    StockTransferDirection.storeToWarehouse => 'store_to_warehouse',
    StockTransferDirection.warehouseToStore => 'warehouse_to_store',
  };

  bool get isStoreToWarehouse =>
      this == StockTransferDirection.storeToWarehouse;
}

class StockTransferResult {
  const StockTransferResult({required this.message, this.transferId});

  final String message;
  final int? transferId;
}

/// Satu catatan transfer dari `GET /admin/inventory/transfers`.
/// Parsing toleran terhadap alias field backend.
class StockTransferRecord {
  const StockTransferRecord({
    required this.id,
    required this.productLabel,
    required this.quantityPieces,
    this.fromLabel,
    this.toLabel,
    this.reason,
    this.actorName,
    this.createdAt,
  });

  final int id;
  final String productLabel;
  final int quantityPieces;
  final String? fromLabel;
  final String? toLabel;
  final String? reason;
  final String? actorName;
  final DateTime? createdAt;

  String get routeLabel {
    if (fromLabel != null && toLabel != null) {
      return '$fromLabel → $toLabel';
    }
    return toLabel ?? fromLabel ?? '-';
  }

  static StockTransferRecord? tryFromJson(dynamic json) {
    if (json is! Map<String, dynamic>) return null;
    final id = json['id'];
    if (id is! int) return null;
    final product = json['product'];
    final productMap = product is Map<String, dynamic> ? product : null;
    final code = _stringOrNull(
      productMap?['item_code'] ??
          json['item_code'] ??
          json['item_code_snapshot'],
    );
    final name = _stringOrNull(
      productMap?['name'] ??
          json['product_name'] ??
          json['product_name_snapshot'],
    );
    final actor = json['actor'] ?? json['created_by'];
    final actorMap = actor is Map<String, dynamic> ? actor : null;
    return StockTransferRecord(
      id: id,
      productLabel: <String>[
        if (code != null) code,
        if (name != null) name,
      ].join(' — ').ifEmpty('Barang #${json['product_id'] ?? id}'),
      quantityPieces: _intOr(
        json['quantity_pieces'] ?? json['quantity'] ?? json['qty_pieces'],
        0,
      ),
      fromLabel: _locationLabel(
        json['from_stock_location'] ?? json['from_location'],
        name: json['from_stock_location_name'] ?? json['from_location_name'],
        type: json['from_stock_location_type'] ?? json['from_location_type'],
      ),
      toLabel: _locationLabel(
        json['to_stock_location'] ??
            json['to_location'] ??
            json['destination_stock_location'],
        name:
            json['to_stock_location_name'] ??
            json['to_location_name'] ??
            json['destination_stock_location_name'],
        type:
            json['to_stock_location_type'] ??
            json['to_location_type'] ??
            json['destination_stock_location_type'],
      ),
      reason: _stringOrNull(json['reason'] ?? json['notes']),
      actorName: _stringOrNull(actorMap?['name'] ?? actorMap?['username']),
      createdAt: json['created_at'] is String
          ? DateTime.tryParse((json['created_at'] as String).trim())
          : null,
    );
  }
}

String? _stringOrNull(dynamic value) {
  if (value is String && value.trim().isNotEmpty) return value.trim();
  return null;
}

int _intOr(dynamic value, int fallback) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return fallback;
}

String? _locationLabel(dynamic nested, {dynamic name, dynamic type}) {
  final location = StockLocation.tryFromJson(nested);
  if (location != null) return location.transferLabel;
  final parsedName = _stringOrNull(name);
  if (parsedName == null && type == null) return null;
  return stockLocationTransferLabel(
    type: StockLocationType.fromApiValue(type),
    name: parsedName,
  );
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

/// Stok tersedia satu barang di Store untuk batas qty transfer.
///
/// Mengembalikan `null` bila payload produk tidak memuat rincian per
/// lokasi maupun total tersedia, supaya UI tidak mengarang angka.
int? storeAvailablePieces(Product product) {
  for (final location in product.stockLocations) {
    if (location.type == StockLocationType.store) {
      return location.availablePieces;
    }
  }
  if (product.stockLocations.isNotEmpty) {
    // Ada rincian lokasi tetapi tidak ada baris Store: tersedia di
    // Store dianggap 0, bukan total semua lokasi.
    return 0;
  }
  return product.totalAvailablePieces;
}

/// Stok fisik satu barang di Store bila payload menyediakannya.
int? storePhysicalPieces(Product product) {
  for (final location in product.stockLocations) {
    if (location.type == StockLocationType.store) {
      return location.physicalPieces;
    }
  }
  return null;
}

/// Stok tersedia satu barang di gudang [warehouseStockLocationId]
/// untuk batas qty tarik ke Store.
///
/// `null` bila payload tidak memuat rincian per lokasi (UI tidak
/// mengarang angka; backend tetap penegak batas). Bila rincian ada
/// tetapi barang belum ada di gudang itu, tersedia dianggap 0.
int? warehouseAvailablePieces(
  Product product, {
  required int? warehouseStockLocationId,
}) {
  if (product.stockLocations.isEmpty) return null;
  for (final location in product.stockLocations) {
    if (location.isExternal && location.id == warehouseStockLocationId) {
      return location.availablePieces;
    }
  }
  return 0;
}

/// Stok fisik satu barang di gudang [warehouseStockLocationId] bila
/// payload menyediakannya.
int? warehousePhysicalPieces(
  Product product, {
  required int? warehouseStockLocationId,
}) {
  for (final location in product.stockLocations) {
    if (location.isExternal && location.id == warehouseStockLocationId) {
      return location.physicalPieces;
    }
  }
  return null;
}

/// Stok tersedia di lokasi asal sesuai [direction]: Store untuk
/// `store_to_warehouse`, gudang terpilih untuk `warehouse_to_store`.
int? transferSourceAvailablePieces(
  Product product, {
  required StockTransferDirection direction,
  required int? warehouseStockLocationId,
}) {
  return direction.isStoreToWarehouse
      ? storeAvailablePieces(product)
      : warehouseAvailablePieces(
          product,
          warehouseStockLocationId: warehouseStockLocationId,
        );
}

/// Stok fisik di lokasi asal sesuai [direction], bila diketahui.
int? transferSourcePhysicalPieces(
  Product product, {
  required StockTransferDirection direction,
  required int? warehouseStockLocationId,
}) {
  return direction.isStoreToWarehouse
      ? storePhysicalPieces(product)
      : warehousePhysicalPieces(
          product,
          warehouseStockLocationId: warehouseStockLocationId,
        );
}

/// Pesan kesalahan qty transfer, atau `null` bila qty valid.
///
/// [availablePieces] `null` berarti stok tersedia lokasi asal tidak
/// diketahui dari payload; qty positif tetap diterima dan backend
/// yang menolak bila melebihi tersedia. [sourceLabel] nama lokasi
/// asal yang tampil di pesan (mis. `Store` / `Gudang A`).
String? validateTransferQuantity({
  required int? quantityPieces,
  required int? availablePieces,
  String sourceLabel = 'Store',
}) {
  if (quantityPieces == null || quantityPieces <= 0) {
    return 'Qty transfer harus lebih dari 0 pcs.';
  }
  if (availablePieces != null && quantityPieces > availablePieces) {
    return 'Qty transfer melebihi stok tersedia di $sourceLabel '
        '($availablePieces pcs).';
  }
  return null;
}
