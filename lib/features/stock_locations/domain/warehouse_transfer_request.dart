import 'stock_location.dart';

/// Pengajuan pindah stok dari gudang tugas Admin Gudang ke Store.
///
/// Berbeda dari transfer langsung Admin Utama
/// (`POST /admin/inventory/transfers` dua arah), pengajuan ini
/// TIDAK menggerakkan stok saat dibuat: stok baru berpindah setelah
/// Admin Utama menyetujuinya, dan tidak berpindah sama sekali bila
/// ditolak.
///
/// Kontrak backend persis (di bawah prefix `/api/v1`):
/// - `POST /warehouse-transfer-requests` body `{product_id,
///   quantity_pieces, reason?}` (Admin Gudang; gudang asal adalah
///   gudang tugasnya, tujuan selalu Store).
/// - `GET /warehouse-transfer-requests?status=` daftar pengajuan;
///   Admin Gudang melihat pengajuannya, Admin Utama melihat
///   pengajuan yang perlu diputuskan.
/// - `POST /admin/warehouse-transfer-requests/{id}/approve`
/// - `POST /admin/warehouse-transfer-requests/{id}/reject` body
///   `{reason?}`.
///
/// Respons `data` satu pengajuan: `{id, product_id, product_name,
/// product_code, from_stock_location_id, from_location_name,
/// to_stock_location_id, to_location_name, quantity_pieces, reason,
/// status: pending|approved|rejected, requested_by: {id, name,
/// username}, reviewed_by: null|{id, name, username}, reviewed_at,
/// created_at}`.
enum WarehouseTransferRequestStatus {
  pending,
  approved,
  rejected;

  /// Nilai `status` kontrak backend / query filter.
  String get apiValue => switch (this) {
    WarehouseTransferRequestStatus.pending => 'pending',
    WarehouseTransferRequestStatus.approved => 'approved',
    WarehouseTransferRequestStatus.rejected => 'rejected',
  };

  String get displayLabel => switch (this) {
    WarehouseTransferRequestStatus.pending => 'Menunggu Persetujuan',
    WarehouseTransferRequestStatus.approved => 'Disetujui',
    WarehouseTransferRequestStatus.rejected => 'Ditolak',
  };

  bool get isPending => this == WarehouseTransferRequestStatus.pending;

  static WarehouseTransferRequestStatus? fromApiValue(dynamic value) {
    return switch (value is String ? value.trim().toLowerCase() : '') {
      'pending' => WarehouseTransferRequestStatus.pending,
      'approved' => WarehouseTransferRequestStatus.approved,
      'rejected' => WarehouseTransferRequestStatus.rejected,
      _ => null,
    };
  }
}

/// Pelaku pengajuan/keputusan (`requested_by` / `reviewed_by`).
class TransferRequestActor {
  const TransferRequestActor({required this.id, this.name, this.username});

  final int id;
  final String? name;
  final String? username;

  /// `Nama (username)`, atau salah satunya bila yang lain kosong.
  String get displayName {
    final n = name?.trim();
    final u = username?.trim();
    final hasName = n != null && n.isNotEmpty;
    final hasUsername = u != null && u.isNotEmpty;
    if (hasName && hasUsername && n != u) return '$n ($u)';
    if (hasName) return n;
    if (hasUsername) return u;
    return 'Pengguna #$id';
  }

  static TransferRequestActor? tryFromJson(dynamic json) {
    if (json is! Map<String, dynamic>) return null;
    final id = _intOrNull(json['id']);
    if (id == null) return null;
    return TransferRequestActor(
      id: id,
      name: _stringOrNull(json['name']),
      username: _stringOrNull(json['username']),
    );
  }
}

/// Satu pengajuan pindah stok gudang -> Store.
class WarehouseTransferRequest {
  const WarehouseTransferRequest({
    required this.id,
    required this.productId,
    required this.productName,
    required this.productCode,
    required this.fromStockLocationId,
    required this.fromLocationName,
    required this.toStockLocationId,
    required this.toLocationName,
    required this.quantityPieces,
    required this.status,
    this.reason,
    this.requestedBy,
    this.reviewedBy,
    this.reviewedAt,
    this.createdAt,
    this.reviewReason,
  });

  final int id;
  final int productId;
  final String productName;
  final String productCode;
  final int? fromStockLocationId;
  final String fromLocationName;
  final int? toStockLocationId;
  final String toLocationName;
  final int quantityPieces;
  final WarehouseTransferRequestStatus status;

  /// Alasan pengajuan dari Admin Gudang (opsional di kontrak).
  final String? reason;
  final TransferRequestActor? requestedBy;
  final TransferRequestActor? reviewedBy;
  final DateTime? reviewedAt;
  final DateTime? createdAt;

  /// Alasan penolakan bila backend menyertakannya di respons
  /// (`review_reason`/`rejection_reason`); kontrak dasar tidak
  /// mewajibkannya, jadi `null` berarti tidak ditampilkan.
  final String? reviewReason;

  String get productLabel {
    final parts = <String>[
      if (productCode.trim().isNotEmpty) productCode.trim(),
      if (productName.trim().isNotEmpty) productName.trim(),
    ];
    return parts.isEmpty ? 'Barang #$productId' : parts.join(' — ');
  }

  /// Label lokasi asal `Gudang [nama]` tanpa kata "Luar".
  String get fromLabel => _requestLocationLabel(fromLocationName);

  /// Label lokasi tujuan; pengajuan selalu menuju `Store`.
  String get toLabel => _requestLocationLabel(toLocationName);

  String get routeLabel => '$fromLabel → $toLabel';

  static WarehouseTransferRequest? tryFromJson(dynamic json) {
    if (json is! Map<String, dynamic>) return null;
    final id = _intOrNull(json['id']);
    final status = WarehouseTransferRequestStatus.fromApiValue(json['status']);
    if (id == null || status == null) return null;
    return WarehouseTransferRequest(
      id: id,
      productId: _intOrNull(json['product_id']) ?? 0,
      productName: _stringOrNull(json['product_name']) ?? '',
      productCode: _stringOrNull(json['product_code']) ?? '',
      fromStockLocationId: _intOrNull(json['from_stock_location_id']),
      fromLocationName: _stringOrNull(json['from_location_name']) ?? '',
      toStockLocationId: _intOrNull(json['to_stock_location_id']),
      toLocationName: _stringOrNull(json['to_location_name']) ?? 'Store',
      quantityPieces: _intOrNull(json['quantity_pieces']) ?? 0,
      status: status,
      reason: _stringOrNull(json['reason']),
      requestedBy: TransferRequestActor.tryFromJson(json['requested_by']),
      reviewedBy: TransferRequestActor.tryFromJson(json['reviewed_by']),
      reviewedAt: _dateOrNull(json['reviewed_at']),
      createdAt: _dateOrNull(json['created_at']),
      reviewReason: _stringOrNull(
        json['review_reason'] ??
            json['rejection_reason'] ??
            json['review_notes'],
      ),
    );
  }
}

/// Hasil aksi pengajuan (buat/setujui/tolak): pesan backend apa
/// adanya untuk ditampilkan, plus pengajuan terbaru bila respons
/// menyertakannya.
class WarehouseTransferRequestResult {
  const WarehouseTransferRequestResult({required this.message, this.request});

  final String message;
  final WarehouseTransferRequest? request;
}

/// Label lokasi pengajuan: Store tetap `Store`, gudang cukup
/// `Gudang [nama]` tanpa kata "Luar" (nama backend yang terlanjur
/// berawalan `Gudang Luar`/`Stock Gudang Luar` ikut dibersihkan).
String _requestLocationLabel(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return 'Gudang';
  final lower = trimmed.toLowerCase();
  if (lower == 'store' || lower == 'stock gudang store') return 'Store';
  return stockLocationTransferLabel(
    type: StockLocationType.external,
    name: trimmed,
  );
}

String? _stringOrNull(dynamic value) {
  if (value is String && value.trim().isNotEmpty) return value.trim();
  return null;
}

int? _intOrNull(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

DateTime? _dateOrNull(dynamic value) {
  if (value is! String || value.trim().isEmpty) return null;
  return DateTime.tryParse(value.trim());
}
