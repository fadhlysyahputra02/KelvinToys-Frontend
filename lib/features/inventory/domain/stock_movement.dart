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

/// Satu baris riwayat pergerakan stok.
///
/// Kontrak backend baru: transfer tampil sebagai SATU event
/// `type: transfer` dengan `quantity`, `from_location{name}`,
/// `to_location{name}`, `actor{name, username}`, `occurred_at` ISO,
/// `from_balance_before/after`, `to_balance_before/after`,
/// `total_before/after`, dan referensi transfer. Event lain membawa
/// label Indonesia, lokasi dari/ke, aktor, `occurred_at`, referensi.
///
/// API lama mengirim transfer sebagai pasangan `transfer_out` +
/// `transfer_in` dan label mentah snake_case; parsing di sini tetap
/// menerima bentuk lama, [mergeLegacyTransferPairs] menggabungkan
/// pasangannya jadi satu baris, dan [labelForMovementType] memetakan
/// snake_case lama ke label Indonesia agar tidak pernah tampil mentah.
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
    this.backendLabel,
    this.fromBalanceBefore,
    this.fromBalanceAfter,
    this.toBalanceBefore,
    this.toBalanceAfter,
    this.totalBalanceBefore,
    this.totalBalanceAfter,
    this.locationBalanceBefore,
    this.locationBalanceAfter,
    this.direction,
    this.movementIds = const <int>[],
  });

  final int id;
  final int productId;
  final String productCode;
  final String productName;
  final String movementType;

  /// Selisih qty event ini. Untuk transfer gabungan: qty yang
  /// dipindahkan (positif), bukan selisih satu lokasi.
  final int quantityDelta;
  final int balanceBefore;
  final int balanceAfter;
  final String? referenceType;
  final int? referenceId;
  final String actorName;
  final String actorUsername;
  final String? notes;

  /// Waktu kejadian (`occurred_at` kontrak baru, `created_at` lama).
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

  /// Label Indonesia dari backend bila payload menyediakannya.
  final String? backendLabel;

  /// Saldo lokasi asal/tujuan dan total untuk transfer gabungan.
  final int? fromBalanceBefore;
  final int? fromBalanceAfter;
  final int? toBalanceBefore;
  final int? toBalanceAfter;
  final int? totalBalanceBefore;
  final int? totalBalanceAfter;

  /// Saldo lokasi event non-transfer (`location_balance_before/after`
  /// kontrak backend); totalnya di [totalBalanceBefore]/[totalBalanceAfter].
  final int? locationBalanceBefore;
  final int? locationBalanceAfter;

  /// Arah transfer relatif filter lokasi (`out`/`in`, `null` tanpa
  /// filter). Barisnya tetap satu event gabungan.
  final String? direction;

  /// ID baris movement mentah di balik event gabungan ini.
  final List<int> movementIds;

  StockMovementCategory get category =>
      StockMovementCategory.fromMovementType(movementType);

  bool get isTransfer => category == StockMovementCategory.transfer;

  /// Transfer satu baris (kontrak baru atau hasil gabungan pasangan
  /// lama), bukan sisi keluar/masuk sendirian.
  bool get isCombinedTransfer =>
      isTransfer &&
      (movementType == 'transfer' ||
          movementType == 'stock_transfer' ||
          fromBalanceBefore != null ||
          toBalanceBefore != null);

  /// Nama lokasi yang enak dibaca: `Store`, `Gudang Luar 1`.
  /// Nama backend yang sudah memuat awalan itu dipakai apa adanya,
  /// nama pendek gudang luar (`A`) dilengkapi jadi `Gudang Luar A`.
  static String displayLocationName(StockLocation location) {
    final name = location.name.trim();
    if (location.type == StockLocationType.store) {
      if (name.isEmpty || name.toLowerCase() == 'store') return 'Store';
      return name;
    }
    if (name.isEmpty) return 'Gudang Luar';
    if (name.toLowerCase().startsWith('gudang luar')) return name;
    return 'Gudang Luar $name';
  }

  String? get fromLocationLabel =>
      fromLocation == null ? null : displayLocationName(fromLocation!);

  String? get toLocationLabel =>
      toLocation == null ? null : displayLocationName(toLocation!);

  /// `Store → Gudang Luar 1`, atau lokasi tunggal.
  String? get locationLabel {
    if (fromLocation != null && toLocation != null) {
      return '$fromLocationLabel → $toLocationLabel';
    }
    final single = location ?? toLocation ?? fromLocation;
    return single == null ? null : displayLocationName(single);
  }

  String? get reasonLabel {
    final r = reason?.trim();
    if (r != null && r.isNotEmpty) return r;
    return notes;
  }

  /// `Nama Tampil (username)`; bagian yang kosong/`-` tidak ditampilkan.
  String get actorLabel {
    final name = actorName.trim();
    final username = actorUsername.trim();
    final hasName = name.isNotEmpty && name != '-';
    final hasUsername = username.isNotEmpty && username != '-';
    if (hasName && hasUsername && name != username) {
      return '$name ($username)';
    }
    if (hasName) return name;
    if (hasUsername) return username;
    return '-';
  }

  /// Referensi terbaca; `reference_type` snake_case lama diterjemahkan
  /// (mis. `stock_transfer` → `Transfer Stok #12`), tidak tampil mentah.
  String? get referenceDisplay {
    final label = referenceLabel?.trim();
    if (label != null && label.isNotEmpty) {
      return _looksLikeSnakeCase(label) ? labelForMovementType(label) : label;
    }
    if (referenceType != null && referenceId != null) {
      return '${labelForMovementType(referenceType!)} #$referenceId';
    }
    return null;
  }

  /// Judul baris riwayat.
  ///
  /// Transfer gabungan: `Dipindahkan 9 pcs dari Store ke Gudang Luar 1`.
  /// Event lain: label Indonesia backend, atau hasil pemetaan
  /// snake_case lama — tidak pernah label mentah.
  String get headlineLabel {
    if (isCombinedTransfer) {
      final qty = quantityDelta.abs();
      final from = fromLocationLabel;
      final to = toLocationLabel;
      if (from != null && to != null) {
        return 'Dipindahkan $qty pcs dari $from ke $to';
      }
      if (from != null) return 'Dipindahkan $qty pcs dari $from';
      if (to != null) return 'Dipindahkan $qty pcs ke $to';
      return 'Dipindahkan $qty pcs antar lokasi';
    }
    final label = backendLabel?.trim();
    if (label != null && label.isNotEmpty && !_looksLikeSnakeCase(label)) {
      return label;
    }
    return movementTypeLabel;
  }

  /// Ringkasan saldo satu baris.
  ///
  /// Transfer gabungan: `Store 69→60 pcs • Gudang Luar 1 0→9 pcs •
  /// Total tetap 69 pcs`. Event lain: `69 → 60 pcs` (dengan nama
  /// lokasi di depannya bila lokasinya diketahui).
  String get balanceSummaryLabel {
    if (isCombinedTransfer &&
        fromBalanceBefore != null &&
        fromBalanceAfter != null &&
        toBalanceBefore != null &&
        toBalanceAfter != null) {
      final from = fromLocationLabel ?? 'Lokasi asal';
      final to = toLocationLabel ?? 'Lokasi tujuan';
      final totalBefore =
          totalBalanceBefore ?? (fromBalanceBefore! + toBalanceBefore!);
      final totalAfter =
          totalBalanceAfter ?? (fromBalanceAfter! + toBalanceAfter!);
      final total = totalBefore == totalAfter
          ? 'Total tetap $totalAfter pcs'
          : 'Total $totalBefore→$totalAfter pcs';
      return '$from $fromBalanceBefore→$fromBalanceAfter pcs • '
          '$to $toBalanceBefore→$toBalanceAfter pcs • $total';
    }
    final single = locationLabel;
    final locationBefore = locationBalanceBefore ?? balanceBefore;
    final locationAfter = locationBalanceAfter ?? balanceAfter;
    final balances = '$locationBefore → $locationAfter pcs';
    final base = single != null && !isTransfer
        ? '$single: $balances'
        : balances;
    if (!isTransfer &&
        totalBalanceBefore != null &&
        totalBalanceAfter != null &&
        (totalBalanceBefore != locationBefore ||
            totalBalanceAfter != locationAfter)) {
      final total = totalBalanceBefore == totalBalanceAfter
          ? 'Total tetap $totalBalanceAfter pcs'
          : 'Total $totalBalanceBefore→$totalBalanceAfter pcs';
      return '$base • $total';
    }
    return base;
  }

  /// Nilai `movement_type` yang ditawarkan filter riwayat.
  static const List<String> knownMovementTypes = <String>[
    'transfer',
    'checklist_deduction',
    'quantity_edit',
    'stock_adjustment',
    'product_added',
    'product_deleted',
    'reservation_release',
    'order_cancelled',
    'sales_return',
    'return_received',
    'return_inspection_sellable',
    'return_inspection_unsellable',
    'initial_stock',
    'restock',
    'sale',
  ];

  /// Label Indonesia untuk `movement_type`, termasuk snake_case lama.
  /// Nilai yang belum dikenal diterjemahkan per kata, jadi hasil
  /// fungsi ini tidak pernah berupa snake_case mentah.
  static String labelForMovementType(String movementType) {
    final type = movementType.trim().toLowerCase();
    final known = _knownMovementLabels[type];
    if (known != null) return known;
    if (type.isEmpty) return 'Pergerakan Stok';
    return type
        .split(RegExp(r'[_\s-]+'))
        .where((token) => token.isNotEmpty)
        .map(
          (token) =>
              _movementTokenLabels[token] ??
              '${token[0].toUpperCase()}${token.substring(1)}',
        )
        .where((label) => label.isNotEmpty)
        .join(' ');
  }

  static const Map<String, String> _knownMovementLabels = <String, String>{
    'initial_stock': 'Stok Awal',
    'restock': 'Tambah Stok',
    'mark_unsellable': 'Tandai Tidak Layak Jual',
    'receive_unsellable': 'Terima Barang Tidak Layak',
    'restore_sellable': 'Kembalikan ke Layak Jual',
    'write_off_unsellable': 'Keluarkan Barang Tidak Layak',
    'stock_adjustment': 'Koreksi Stok Fisik',
    'sale': 'Penjualan',
    'sales': 'Penjualan',
    'transfer': 'Transfer Stok',
    'transfer_out': 'Transfer Keluar',
    'transfer_in': 'Transfer Masuk',
    'stock_transfer': 'Transfer Stok',
    'checklist_deduction': 'Pengurangan Checklist',
    'sale_checklist_deduction': 'Pengurangan Checklist',
    'quantity_edit': 'Edit Qty',
    'qty_edit': 'Edit Qty',
    'product_added': 'Barang Ditambahkan',
    'product_deleted': 'Barang Dihapus',
    'stock_deleted': 'Stok Dihapus',
    'order_cancelled': 'Pesanan Dibatalkan',
    'order_canceled': 'Pesanan Dibatalkan',
    'cancel_release': 'Batal/Release Reservasi',
    'reservation_release': 'Release Reservasi',
    'reservation_released': 'Release Reservasi',
    'sales_return': 'Retur Penjualan',
    'return': 'Retur',
    'return_received': 'Retur Diterima',
    'return_inspection_received': 'Retur Diterima untuk Pemeriksaan',
    'inspection_received': 'Retur Diterima untuk Pemeriksaan',
    'return_inspection_sellable': 'Retur Layak Jual',
    'return_inspection_unsellable': 'Retur Tidak Layak Jual',
    'return_sellable': 'Retur Layak Jual',
    'return_unsellable': 'Retur Tidak Layak Jual',
    'return_out': 'Retur Keluar',
    'return_inspection_out': 'Retur Keluar',
    'stock_receipt': 'Penerimaan Stok',
    'sales_order': 'Pesanan Penjualan',
    'order': 'Pesanan',
    'stock_movement': 'Pergerakan Stok',
  };

  static const Map<String, String> _movementTokenLabels = <String, String>{
    'return': 'Retur',
    'retur': 'Retur',
    'inspection': 'Pemeriksaan',
    'sellable': 'Layak Jual',
    'unsellable': 'Tidak Layak Jual',
    'out': 'Keluar',
    'in': 'Masuk',
    'received': 'Diterima',
    'receive': 'Terima',
    'sale': 'Penjualan',
    'sales': 'Penjualan',
    'order': 'Pesanan',
    'cancelled': 'Dibatalkan',
    'canceled': 'Dibatalkan',
    'cancel': 'Batal',
    'reservation': 'Reservasi',
    'release': 'Release',
    'released': 'Dilepas',
    'checklist': 'Checklist',
    'deduction': 'Pengurangan',
    'deducted': 'Dikurangi',
    'quantity': 'Qty',
    'qty': 'Qty',
    'edit': 'Edit',
    'edited': 'Diedit',
    'adjustment': 'Penyesuaian',
    'stock': 'Stok',
    'product': 'Barang',
    'added': 'Ditambahkan',
    'add': 'Tambah',
    'deleted': 'Dihapus',
    'delete': 'Hapus',
    'initial': 'Awal',
    'transfer': 'Transfer',
    'mark': 'Tandai',
    'restore': 'Kembalikan',
    'write': 'Keluarkan',
    'off': '',
    'damaged': 'Rusak',
    'expired': 'Kedaluwarsa',
    'manual': 'Manual',
    'correction': 'Koreksi',
    'physical': 'Fisik',
    'warehouse': 'Gudang',
    'external': 'Luar',
    'store': 'Store',
    'pending': 'Menunggu',
    'approved': 'Disetujui',
    'rejected': 'Ditolak',
    'completed': 'Selesai',
    'created': 'Dibuat',
    'updated': 'Diperbarui',
    'refund': 'Pengembalian Dana',
    'exchange': 'Tukar',
    'receipt': 'Penerimaan',
    'movement': 'Pergerakan',
  };

  String get movementTypeLabel => labelForMovementType(movementType);

  /// Gabungkan pasangan `transfer_out` + `transfer_in` dari API lama
  /// (referensi sama, barang sama, qty sama) menjadi satu baris
  /// transfer. Urutan daftar dipertahankan di posisi sisi pertama
  /// yang muncul; sisi tanpa pasangan dibiarkan apa adanya.
  static List<StockMovement> mergeLegacyTransferPairs(
    List<StockMovement> items,
  ) {
    final merged = <StockMovement>[];
    final pendingIndexByKey = <String, int>{};
    for (final item in items) {
      final isOut = item.movementType == 'transfer_out';
      final isIn = item.movementType == 'transfer_in';
      if (!isOut && !isIn) {
        merged.add(item);
        continue;
      }
      final key = item._transferPairKey;
      final pendingIndex = key == null ? null : pendingIndexByKey[key];
      if (key == null || pendingIndex == null) {
        if (key != null) pendingIndexByKey[key] = merged.length;
        merged.add(item);
        continue;
      }
      final first = merged[pendingIndex];
      // Pasangan hanya digabung bila sisi lawannya yang datang dan
      // qty-nya sama besar; selain itu baris dibiarkan terpisah.
      if (first.movementType == item.movementType ||
          first.quantityDelta.abs() != item.quantityDelta.abs()) {
        merged.add(item);
        continue;
      }
      final out = isOut ? item : first;
      final incoming = isIn ? item : first;
      merged[pendingIndex] = StockMovement._combinedTransfer(
        out: out,
        incoming: incoming,
      );
      pendingIndexByKey.remove(key);
    }
    return merged;
  }

  String? get _transferPairKey {
    final reference =
        pairGroupId ??
        referenceLabel ??
        (referenceType != null && referenceId != null
            ? '$referenceType#$referenceId'
            : null);
    if (reference == null || reference.trim().isEmpty) return null;
    final productKey = productId != 0 ? 'id:$productId' : 'code:$productCode';
    return '$productKey|${reference.trim()}';
  }

  factory StockMovement._combinedTransfer({
    required StockMovement out,
    required StockMovement incoming,
  }) {
    final fromLocation =
        out.fromLocation ?? out.location ?? incoming.fromLocation;
    final toLocation =
        incoming.toLocation ?? incoming.location ?? out.toLocation;
    final actor = out.actorLabel != '-' ? out : incoming;
    return StockMovement(
      id: out.id,
      productId: out.productId,
      productCode: out.productCode,
      productName: out.productName,
      movementType: 'transfer',
      quantityDelta: out.quantityDelta.abs(),
      balanceBefore: out.balanceBefore + incoming.balanceBefore,
      balanceAfter: out.balanceAfter + incoming.balanceAfter,
      referenceType: out.referenceType ?? incoming.referenceType,
      referenceId: out.referenceId ?? incoming.referenceId,
      actorName: actor.actorName,
      actorUsername: actor.actorUsername,
      notes: out.notes ?? incoming.notes,
      createdAt: out.createdAt ?? incoming.createdAt,
      stockBucket: out.stockBucket ?? incoming.stockBucket,
      pairGroupId: out.pairGroupId ?? incoming.pairGroupId,
      fromLocation: fromLocation,
      toLocation: toLocation,
      referenceLabel: out.referenceLabel ?? incoming.referenceLabel,
      reason: out.reason ?? incoming.reason,
      fromBalanceBefore: out.balanceBefore,
      fromBalanceAfter: out.balanceAfter,
      toBalanceBefore: incoming.balanceBefore,
      toBalanceAfter: incoming.balanceAfter,
      totalBalanceBefore: out.balanceBefore + incoming.balanceBefore,
      totalBalanceAfter: out.balanceAfter + incoming.balanceAfter,
      movementIds: <int>[out.id, incoming.id],
    );
  }

  factory StockMovement.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data movement stok tidak valid.',
      );
    }
    final product = json['product'];
    final productMap = product is Map<String, dynamic> ? product : null;
    final rawMovementType = _stringOrNull(
      json['movement_type'] ??
          json['type'] ??
          json['event_type'] ??
          json['event'],
    );
    if (rawMovementType == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Field movement stok tidak sesuai kontrak.',
      );
    }
    final movementType = rawMovementType.toLowerCase();
    final quantity = _intOrNull(json['quantity']);
    final quantityDelta =
        _intOrNull(json['quantity_delta'] ?? json['delta']) ?? quantity ?? 0;
    final fromBalanceBefore = _intOrNull(json['from_balance_before']);
    final fromBalanceAfter = _intOrNull(json['from_balance_after']);
    final toBalanceBefore = _intOrNull(json['to_balance_before']);
    final toBalanceAfter = _intOrNull(json['to_balance_after']);
    final totalBalanceBefore = _intOrNull(
      json['total_before'] ?? json['total_balance_before'],
    );
    final totalBalanceAfter = _intOrNull(
      json['total_after'] ?? json['total_balance_after'],
    );
    final locationBalanceBefore = _intOrNull(json['location_balance_before']);
    final locationBalanceAfter = _intOrNull(json['location_balance_after']);
    final balanceBefore =
        _intOrNull(json['balance_before']) ??
        locationBalanceBefore ??
        totalBalanceBefore ??
        fromBalanceBefore ??
        0;
    final balanceAfter =
        _intOrNull(json['balance_after']) ??
        locationBalanceAfter ??
        totalBalanceAfter ??
        fromBalanceAfter ??
        balanceBefore + quantityDelta;
    final referenceMap = json['reference'] is Map<String, dynamic>
        ? json['reference'] as Map<String, dynamic>
        : (json['transfer_reference'] is Map<String, dynamic>
              ? json['transfer_reference'] as Map<String, dynamic>
              : null);

    final productId = _intOrNull(json['product_id'] ?? productMap?['id']) ?? 0;
    final code =
        _stringOrNull(productMap?['item_code'] ?? productMap?['code']) ??
        _stringOrNull(
          json['item_code_snapshot'] ??
              json['product_code'] ??
              json['item_code'],
        ) ??
        '#$productId';
    final name =
        _stringOrNull(productMap?['name']) ??
        _stringOrNull(json['product_name_snapshot'] ?? json['product_name']) ??
        'Produk #$productId';

    final actor = json['actor'];
    final actorMap = actor is Map<String, dynamic> ? actor : null;
    final actorName =
        _stringOrNull(actorMap?['name'] ?? json['actor_name']) ?? '-';
    final actorUsername =
        _stringOrNull(actorMap?['username'] ?? json['actor_username']) ?? '-';

    final occurredAt = _stringOrNull(
      json['occurred_at'] ?? json['created_at'] ?? json['timestamp'],
    );

    return StockMovement(
      id: _intOrNull(json['id']) ?? 0,
      productId: productId,
      productCode: code,
      productName: name,
      movementType: movementType,
      quantityDelta: quantityDelta,
      balanceBefore: balanceBefore,
      balanceAfter: balanceAfter,
      referenceType: _stringOrNull(
        json['reference_type'] ?? referenceMap?['type'],
      ),
      referenceId: _intOrNull(json['reference_id'] ?? referenceMap?['id']),
      actorName: actorName,
      actorUsername: actorUsername,
      notes: _stringOrNull(json['notes']),
      createdAt: occurredAt == null ? null : DateTime.tryParse(occurredAt),
      stockBucket: StockBucket.tryFromApiValue(json['stock_bucket']),
      pairGroupId: _stringOrNull(
        json['pair_group_id'] ?? json['transfer_group_id'],
      ),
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
      referenceLabel: _referenceLabelFrom(json),
      reason: _stringOrNull(json['reason']),
      backendLabel: _stringOrNull(
        json['label'] ??
            json['movement_label'] ??
            json['type_label'] ??
            json['event_label'] ??
            json['title'],
      ),
      fromBalanceBefore: fromBalanceBefore,
      fromBalanceAfter: fromBalanceAfter,
      toBalanceBefore: toBalanceBefore,
      toBalanceAfter: toBalanceAfter,
      totalBalanceBefore: totalBalanceBefore,
      totalBalanceAfter: totalBalanceAfter,
      locationBalanceBefore: locationBalanceBefore,
      locationBalanceAfter: locationBalanceAfter,
      direction: _stringOrNull(json['direction']),
      movementIds: json['movement_ids'] is List
          ? (json['movement_ids'] as List)
                .map(_intOrNull)
                .whereType<int>()
                .toList()
          : const <int>[],
    );
  }
}

bool _looksLikeSnakeCase(String value) =>
    RegExp(r'^[a-z0-9]+(_[a-z0-9]+)+$').hasMatch(value.trim());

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

/// Referensi dari berbagai bentuk payload: label/number datar,
/// `reference`/`transfer_reference` berupa string atau map
/// `{label|number|code}`.
String? _referenceLabelFrom(Map<String, dynamic> json) {
  final flat = _stringOrNull(
    json['reference_label'] ??
        json['reference_number'] ??
        json['order_number'] ??
        json['sale_number'] ??
        json['return_number'] ??
        json['transfer_number'] ??
        json['transfer_reference'] ??
        json['reference'],
  );
  if (flat != null) return flat;
  for (final key in const ['reference', 'transfer_reference']) {
    final nested = json[key];
    if (nested is Map<String, dynamic>) {
      final label = _stringOrNull(
        nested['label'] ??
            nested['number'] ??
            nested['order_number'] ??
            nested['code'],
      );
      if (label != null) return label;
    }
  }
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
  // Kontrak baru boleh mengirim lokasi hanya `{name}` tanpa id/type.
  var parsedId = _intOrNull(id);
  var parsedName = _stringOrNull(name);
  var parsedType = type;
  if (nested is Map<String, dynamic>) {
    parsedId ??= _intOrNull(nested['id'] ?? nested['stock_location_id']);
    parsedName ??= _stringOrNull(nested['name'] ?? nested['location_name']);
    parsedType ??= nested['type'] ?? nested['location_type'];
  }
  if (parsedId == null && parsedName == null && parsedType == null) {
    return null;
  }
  final locationType = parsedType != null
      ? StockLocationType.fromApiValue(parsedType)
      : (parsedName != null &&
                parsedName.toLowerCase().startsWith('gudang luar')
            ? StockLocationType.external
            : StockLocationType.store);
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
      // API lama: pasangan transfer_out/transfer_in digabung satu
      // baris di sini agar semua pemakai (halaman riwayat, detail
      // barang) menampilkan transfer yang sama.
      items: StockMovement.mergeLegacyTransferPairs(
        rawItems.map(StockMovement.fromJson).toList(),
      ),
      pagination: PaginationMeta.fromJson(data['pagination']),
    );
  }
}
