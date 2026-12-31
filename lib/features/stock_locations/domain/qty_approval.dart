/// Pengajuan perubahan qty admin gudang yang wajib disetujui
/// Admin Utama: koreksi Edit Qty, selisih penerimaan gudang luar
/// dari Store,
/// atau selisih penyerahan mutasi. Selama menunggu, stok belum
/// berubah.
class QtyApprovalItem {
  const QtyApprovalItem({
    required this.productCode,
    required this.productName,
    required this.quantityBefore,
    required this.quantityRequested,
    this.productId,
    this.discrepancyNote,
  });

  final int? productId;
  final String productCode;
  final String productName;

  /// Qty sekarang (koreksi) atau qty rencana (checklist transfer).
  final int quantityBefore;
  final int quantityRequested;
  final String? discrepancyNote;

  int get delta => quantityRequested - quantityBefore;
  String get signedDelta => delta > 0 ? '+$delta' : '$delta';

  static QtyApprovalItem? tryFromJson(dynamic j) {
    if (j is! Map<String, dynamic>) return null;
    int? n(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    return QtyApprovalItem(
      productId: n(j['product_id']),
      productCode: '${j['product_code'] ?? ''}',
      productName: '${j['product_name'] ?? ''}',
      quantityBefore: n(j['quantity_before']) ?? 0,
      quantityRequested: n(j['quantity_requested']) ?? 0,
      discrepancyNote: j['discrepancy_note'] as String?,
    );
  }
}

class QtyApproval {
  const QtyApproval({
    required this.id,
    required this.type,
    required this.typeLabel,
    required this.status,
    required this.statusLabel,
    required this.reason,
    this.stockLocationLabel,
    this.transferOrderId,
    this.reviewNote,
    this.requestedByName,
    this.reviewedByName,
    this.createdAt,
    this.reviewedAt,
    this.items = const [],
  });

  final int id;
  final String type;
  final String typeLabel;
  final String status;
  final String statusLabel;
  final String reason;
  final String? stockLocationLabel;
  final int? transferOrderId;
  final String? reviewNote;
  final String? requestedByName;
  final String? reviewedByName;
  final DateTime? createdAt;
  final DateTime? reviewedAt;
  final List<QtyApprovalItem> items;

  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';
  bool get isRejected => status == 'rejected';

  String get shortStatusLabel => switch (status) {
    'pending' => 'Menunggu persetujuan',
    'approved' => 'Disetujui',
    'rejected' => 'Ditolak',
    _ => statusLabel,
  };

  /// Label qty sebelum sesuai jenis pengajuan.
  String get beforeLabel =>
      type == 'stock_correction' ? 'Qty sekarang' : 'Qty rencana';

  static QtyApproval? tryFromJson(dynamic j) {
    if (j is! Map<String, dynamic>) return null;
    int? n(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    String? userName(dynamic v) => v is Map ? v['name'] as String? : null;
    DateTime? d(dynamic v) => v is String ? DateTime.tryParse(v) : null;
    final id = n(j['id']);
    if (id == null) return null;
    return QtyApproval(
      id: id,
      type: '${j['type'] ?? ''}',
      typeLabel: '${j['type_label'] ?? j['type'] ?? ''}',
      status: '${j['status'] ?? ''}',
      statusLabel: '${j['status_label'] ?? j['status'] ?? ''}',
      reason: '${j['reason'] ?? ''}',
      stockLocationLabel:
          j['stock_location_label'] as String? ??
          j['stock_location_name'] as String?,
      transferOrderId: n(j['stock_transfer_order_id']),
      reviewNote: j['review_note'] as String?,
      requestedByName: userName(j['requested_by']),
      reviewedByName: userName(j['reviewed_by']),
      createdAt: d(j['created_at']),
      reviewedAt: d(j['reviewed_at']),
      items: (j['items'] is List
          ? (j['items'] as List)
                .map(QtyApprovalItem.tryFromJson)
                .whereType<QtyApprovalItem>()
                .toList()
          : const []),
    );
  }
}
