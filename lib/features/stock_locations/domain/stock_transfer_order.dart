import 'qty_approval.dart';

class StockTransferOrderItem {
  const StockTransferOrderItem({
    required this.id,
    required this.productId,
    required this.productCode,
    required this.productName,
    required this.plannedPieces,
    this.handedOverPieces,
    this.receivedPieces,
    this.discrepancyNote,
  });
  final int id;
  final int? productId;
  final String productCode;
  final String productName;
  final int plannedPieces;
  final int? handedOverPieces;
  final int? receivedPieces;
  final String? discrepancyNote;
  int? get handoverDifference =>
      handedOverPieces == null ? null : handedOverPieces! - plannedPieces;
  int? get receiptDifference => receivedPieces == null
      ? null
      : receivedPieces! - (handedOverPieces ?? plannedPieces);
  static StockTransferOrderItem? tryFromJson(dynamic j) {
    if (j is! Map<String, dynamic>) return null;
    int? n(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    final id = n(j['id']);
    if (id == null) return null;
    return StockTransferOrderItem(
      id: id,
      productId: n(j['product_id']),
      productCode: '${j['product_code'] ?? ''}',
      productName: '${j['product_name'] ?? ''}',
      plannedPieces: n(j['planned_pieces']) ?? 0,
      handedOverPieces: n(j['handed_over_pieces']),
      receivedPieces: n(j['received_pieces']),
      discrepancyNote: j['discrepancy_note'] as String?,
    );
  }
}

class StockTransferOrder {
  const StockTransferOrder({
    required this.id,
    required this.type,
    required this.status,
    required this.statusLabel,
    this.fromLocationName,
    this.toLocationName,
    this.note,
    this.createdById,
    this.createdByName,
    this.handedOverById,
    this.handedOverByName,
    this.receivedById,
    this.receivedByName,
    this.cancelledById,
    this.cancelledByName,
    this.createdAt,
    this.handedOverAt,
    this.receivedAt,
    this.cancelledAt,
    this.narrative,
    this.pendingQtyApproval,
    this.items = const [],
  });
  final int id;
  final String type;
  final String status;
  final String statusLabel;
  final String? fromLocationName;
  final String? toLocationName;
  final String? note;
  final int? createdById;
  final String? createdByName;
  final int? handedOverById;
  final String? handedOverByName;
  final int? receivedById;
  final String? receivedByName;
  final int? cancelledById;
  final String? cancelledByName;
  final DateTime? createdAt;
  final DateTime? handedOverAt;
  final DateTime? receivedAt;
  final DateTime? cancelledAt;
  final String? narrative;
  final QtyApproval? pendingQtyApproval;
  final List<StockTransferOrderItem> items;

  /// Type DB lama `supplier_inbound` kini berarti kirim Store ke
  /// gudang luar (satu pintu: barang masuk Store dulu).
  bool get isSupplierInbound => type == 'supplier_inbound';
  bool get isStoreToWarehouse => isSupplierInbound;
  String get typeLabel =>
      isSupplierInbound ? 'Kirim ke Gudang Luar' : 'Mutasi ke Store';

  bool get isAwaitingHandover => status == 'awaiting_handover';
  bool get isAwaitingReceipt => status == 'awaiting_receipt';
  bool get isAwaitingQtyApproval => status == 'awaiting_qty_approval';
  bool get isCompleted => status == 'completed';
  bool get isCancelled => status == 'cancelled';

  /// Label tahap yang jelas siapa menunggu siapa, tidak bergantung
  /// label mentah backend lama.
  String get stageLabel => switch (status) {
    'awaiting_handover' => 'Menunggu penyerahan admin gudang',
    'awaiting_receipt' =>
      isSupplierInbound
          ? 'Menunggu penerimaan admin gudang'
          : 'Menunggu penerimaan admin utama di Store',
    'awaiting_qty_approval' => 'Menunggu persetujuan qty Admin Utama',
    'completed' => 'Selesai',
    'cancelled' => 'Dibatalkan',
    _ => statusLabel,
  };

  /// Aturan batal: Admin Utama kapan pun sebelum selesai; pembuat
  /// (admin gudang) hanya sebelum checklist penyerahan disubmit.
  bool canCancelBy({required int? userId, required bool isAdmin}) {
    if (isCompleted || isCancelled) return false;
    if (isAdmin) return true;
    return userId != null && userId == createdById && isAwaitingHandover;
  }

  static StockTransferOrder? tryFromJson(dynamic j) {
    if (j is! Map<String, dynamic>) return null;
    int? n(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    String? userName(dynamic v) => v is Map ? v['name'] as String? : null;
    int? userId(dynamic v) => v is Map ? n(v['id']) : null;
    DateTime? d(dynamic v) => v is String ? DateTime.tryParse(v) : null;
    final id = n(j['id']);
    if (id == null) return null;
    return StockTransferOrder(
      id: id,
      type: '${j['type'] ?? ''}',
      status: '${j['status'] ?? ''}',
      statusLabel: '${j['status_label'] ?? j['status'] ?? ''}',
      fromLocationName:
          j['from_location_label'] as String? ??
          j['from_location_name'] as String?,
      toLocationName:
          j['to_location_label'] as String? ?? j['to_location_name'] as String?,
      note: j['note'] as String?,
      createdById: userId(j['created_by']),
      createdByName: userName(j['created_by']),
      handedOverById: userId(j['handed_over_by']),
      handedOverByName: userName(j['handed_over_by']),
      receivedById: userId(j['received_by']),
      receivedByName: userName(j['received_by']),
      cancelledById: userId(j['cancelled_by']),
      cancelledByName: userName(j['cancelled_by']),
      createdAt: d(j['created_at']),
      handedOverAt: d(j['handed_over_at']),
      receivedAt: d(j['received_at']),
      cancelledAt: d(j['cancelled_at']),
      narrative: j['narrative'] as String?,
      pendingQtyApproval: QtyApproval.tryFromJson(j['pending_qty_approval']),
      items: (j['items'] is List
          ? (j['items'] as List)
                .map(StockTransferOrderItem.tryFromJson)
                .whereType<StockTransferOrderItem>()
                .toList()
          : const []),
    );
  }
}
