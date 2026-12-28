import '../../products/domain/product.dart';
import 'stock_location.dart';

/// Transfer item dari Store ke gudang luar oleh Admin Utama.
///
/// Kontrak backend final: `GET/POST /admin/inventory/transfers`
/// (di bawah `/api/v1`). Body POST `{product_id,
/// to_stock_location_id, quantity_pieces, reason,
/// idempotency_key?}`. Respons sukses envelope `data` berisi
/// `message` dan/atau `transfer`.
///
/// Qty transfer tidak boleh melebihi stok tersedia di Store (stok
/// fisik dikurangi reservasi); validasi yang sama ditegakkan backend.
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
  if (location != null) return location.receiptLabel;
  final parsedName = _stringOrNull(name);
  if (parsedName == null && type == null) return null;
  return stockLocationReceiptLabel(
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

/// Pesan kesalahan qty transfer, atau `null` bila qty valid.
///
/// [availablePieces] `null` berarti stok tersedia Store tidak
/// diketahui dari payload; qty positif tetap diterima dan backend
/// yang menolak bila melebihi tersedia.
String? validateTransferQuantity({
  required int? quantityPieces,
  required int? availablePieces,
}) {
  if (quantityPieces == null || quantityPieces <= 0) {
    return 'Qty transfer harus lebih dari 0 pcs.';
  }
  if (availablePieces != null && quantityPieces > availablePieces) {
    return 'Qty transfer melebihi stok tersedia di Store '
        '($availablePieces pcs).';
  }
  return null;
}
