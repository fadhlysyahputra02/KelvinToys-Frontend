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
    this.orderId,
    this.orderNumber,
    this.checklistId,
    this.transferId,
    this.actorRole,
    this.backendNarrative,
    this.transferDirection,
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

  /// Pesanan terkait (checklist/penjualan) bila payload menyediakannya.
  final int? orderId;
  final String? orderNumber;

  /// ID checklist/transfer terkait bila payload menyediakannya.
  final int? checklistId;
  final int? transferId;

  /// Role pelaku bila payload menyediakannya (`administrator` /
  /// `admin_gudang` / `sales`); `null` pada payload lama yang hanya
  /// mengirim nama + username aktor.
  final String? actorRole;

  /// Narasi manusia siap tampil dari backend (`narrative`), mis.
  /// kalimat transfer dua arah lengkap dengan sisa tiap lokasi dan
  /// tanggal + jam WIB. Bila ada, narasi inilah yang ditampilkan
  /// (label lokasinya dibersihkan jadi `Gudang [nama]` tanpa kata
  /// "Luar"); narasi susunan frontend hanya cadangan payload lama.
  final String? backendNarrative;

  /// Arah transfer backend (`transfer_direction`:
  /// `store_to_warehouse` / `warehouse_to_store`), `null` untuk
  /// event bukan transfer atau payload lama.
  final String? transferDirection;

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

  /// Nama lokasi yang enak dibaca: `Store`, `Gudang CC-02`.
  /// Kata `Luar` tidak ditampilkan di riwayat pergerakan; nama
  /// backend `Gudang Luar CC-02` dipendekkan jadi `Gudang CC-02`,
  /// nama pendek (`CC-02`) dilengkapi jadi `Gudang CC-02`.
  static String displayLocationName(StockLocation location) {
    final name = location.name.trim();
    if (location.type == StockLocationType.store) {
      if (name.isEmpty || name.toLowerCase() == 'store') return 'Store';
      return name;
    }
    if (name.isEmpty) return 'Gudang';
    final lower = name.toLowerCase();
    if (lower == 'gudang luar') return 'Gudang';
    if (lower.startsWith('gudang luar ')) {
      return 'Gudang ${name.substring('gudang luar '.length).trim()}';
    }
    if (lower.startsWith('gudang ')) return name;
    return 'Gudang $name';
  }

  String? get fromLocationLabel =>
      fromLocation == null ? null : displayLocationName(fromLocation!);

  String? get toLocationLabel =>
      toLocation == null ? null : displayLocationName(toLocation!);

  /// `Store → Gudang 1`, atau lokasi tunggal.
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

  /// Nama pendek pelaku untuk narasi: username lebih dulu
  /// (mis. `gudang1`), lalu nama tampil.
  String get actorShortLabel {
    final username = actorUsername.trim();
    if (username.isNotEmpty && username != '-') return username;
    final name = actorName.trim();
    if (name.isNotEmpty && name != '-') return name;
    return '-';
  }

  bool get isChecklistDeduction =>
      category == StockMovementCategory.checklistDeduction;

  /// Transfer balik gudang luar ke Store: admin_gudang menurunkan
  /// qty gudang luarnya, selisihnya kembali ke Store.
  bool get isReturnToStoreTransfer =>
      isTransfer &&
      fromLocation?.type == StockLocationType.external &&
      toLocation?.type == StockLocationType.store;

  /// Pelaku Admin Utama menarik stok gudang ke Store lewat form
  /// transfer. Hanya diketahui bila backend mengirim role aktor;
  /// payload lama tanpa role tetap dibaca sebagai turun qty Admin
  /// Gudang (narasi lama yang berlaku).
  bool get isAdminPullToStoreTransfer =>
      isReturnToStoreTransfer && actorRole == 'administrator';

  /// Hapus baris stok gudang luar: qty baris itu kembali ke Store.
  /// Dibedakan dari turun qty biasa lewat catatan/label backend
  /// (`notes`/`reason`/`label` memuat "hapus"); bila backend tidak
  /// mengirim penanda itu, event tetap tampil jelas sebagai turun
  /// qty kembali ke Store dengan sisa lokasi asal.
  bool get isExternalStockRowDeletion {
    if (!isReturnToStoreTransfer) return false;
    final marker = <String?>[
      reason,
      notes,
      backendLabel,
      referenceLabel,
    ].whereType<String>().join(' ').toLowerCase();
    return marker.contains('hapus') ||
        marker.contains('delete') ||
        marker.contains('removed');
  }

  /// Qty yang benar-benar berpindah/berkurang pada event ini.
  ///
  /// Transfer gabungan tanpa filter lokasi dikirim backend dengan
  /// `quantity_delta: 0` (total tidak berubah) dan qty pindahan di
  /// `quantity`; nilai itu yang dipakai, tidak pernah tampil `+0`.
  int get eventQuantity {
    if (isTransfer) {
      if (quantityDelta != 0) return quantityDelta.abs();
      if (fromBalanceBefore != null && fromBalanceAfter != null) {
        return (fromBalanceBefore! - fromBalanceAfter!).abs();
      }
      if (toBalanceBefore != null && toBalanceAfter != null) {
        return (toBalanceAfter! - toBalanceBefore!).abs();
      }
      return 0;
    }
    return quantityDelta.abs();
  }

  /// Saldo lokasi event setelah kejadian (sisi lokasi terkait,
  /// bukan total), defensif terhadap field yang belum dikirim.
  int? get locationBalanceAfterResolved =>
      locationBalanceAfter ??
      fromBalanceAfter ??
      toBalanceAfter ??
      balanceAfter;

  /// Narasi satu kalimat yang menjelaskan event ini, sama jelasnya
  /// untuk semua jenis pergerakan.
  ///
  /// Transfer: `gudang1 memindahkan sebanyak 10 pcs dari Store ke
  /// Gudang 1, sisa Store 10 pcs, Gudang 1 jadi 10 pcs.`
  /// Turun qty/hapus baris gudang luar: `gudang1 menurunkan qty
  /// Gudang 1 sebanyak 4 pcs dan memindahkan kembali ke Store,
  /// sisa Gudang 1 6 pcs, Store jadi 14 pcs.`
  /// Checklist: `gudang1 menyelesaikan checklist pesanan ORD-001 di
  /// Gudang 1: stok berkurang 5 pcs, sisa Gudang 1 4 pcs.`
  /// Event lain: label Indonesia + arah perubahan + sisa lokasi.
  /// Bagian yang datanya tidak dikirim backend dilewati, tidak
  /// dikarang.
  String get narrativeLabel {
    final backend = backendNarrative?.trim();
    if (backend != null && backend.isNotEmpty) {
      return cleanBackendNarrative(backend);
    }
    final actor = actorShortLabel;
    if (isTransfer) {
      final qty = eventQuantity;
      final from = fromLocationLabel;
      final to = toLocationLabel;
      final StringBuffer buffer;
      if (isExternalStockRowDeletion && from != null && to != null) {
        // Hapus baris stok gudang luar, qty-nya kembali ke Store.
        buffer = StringBuffer(
          actor == '-'
              ? 'Baris stok $from dihapus dan sebanyak $qty pcs '
                    'dipindahkan kembali ke $to'
              : '$actor menghapus baris stok $from dan memindahkan '
                    'kembali sebanyak $qty pcs ke $to',
        );
      } else if (isReturnToStoreTransfer &&
          !isAdminPullToStoreTransfer &&
          from != null &&
          to != null) {
        // Admin gudang menurunkan qty gudang luarnya; selisihnya
        // dipindahkan kembali ke Store. Admin Utama yang menarik
        // stok gudang ke Store jatuh ke narasi transfer biasa di
        // bawah: memindahkan sebanyak qty dari Gudang [nama] ke
        // Store, sisa tiap lokasi tetap disebut.
        buffer = StringBuffer(
          actor == '-'
              ? 'Qty $from diturunkan sebanyak $qty pcs dan '
                    'dipindahkan kembali ke $to'
              : '$actor menurunkan qty $from sebanyak $qty pcs dan '
                    'memindahkan kembali ke $to',
        );
      } else {
        buffer = StringBuffer(
          actor == '-'
              ? 'Stok dipindahkan sebanyak $qty pcs'
              : '$actor memindahkan sebanyak $qty pcs',
        );
        if (from != null && to != null) {
          buffer.write(' dari $from ke $to');
        } else if (to != null) {
          buffer.write(' ke $to');
        } else if (from != null) {
          buffer.write(' dari $from');
        }
      }
      if (from != null && fromBalanceAfter != null) {
        buffer.write(', sisa $from $fromBalanceAfter pcs');
      }
      if (to != null && toBalanceAfter != null) {
        buffer.write(', $to jadi $toBalanceAfter pcs');
      }
      buffer.write('.');
      return buffer.toString();
    }
    final location = locationLabel;
    final after = locationBalanceAfterResolved;
    if (isChecklistDeduction) {
      final order = orderNumber?.trim();
      final buffer = StringBuffer(
        actor == '-'
            ? 'Checklist pesanan selesai'
            : '$actor menyelesaikan checklist pesanan',
      );
      if (order != null && order.isNotEmpty) buffer.write(' $order');
      if (location != null) buffer.write(' di $location');
      buffer.write(': stok berkurang $eventQuantity pcs');
      if (after != null) {
        buffer.write(
          location != null
              ? ', sisa $location $after pcs'
              : ', sisa $after pcs',
        );
      }
      buffer.write('.');
      return buffer.toString();
    }
    final buffer = StringBuffer(headlineLabel);
    if (quantityDelta > 0) {
      buffer.write(': stok bertambah $eventQuantity pcs');
    } else if (quantityDelta < 0) {
      buffer.write(': stok berkurang $eventQuantity pcs');
    } else {
      buffer.write(': tidak ada perubahan qty');
    }
    if (location != null) buffer.write(' di $location');
    if (after != null) {
      buffer.write(
        location != null ? ', sisa $location $after pcs' : ', sisa $after pcs',
      );
    }
    buffer.write('.');
    return buffer.toString();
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
  /// Transfer gabungan: `Dipindahkan 9 pcs dari Store ke Gudang 1`.
  /// Event lain: label Indonesia backend, atau hasil pemetaan
  /// snake_case lama — tidak pernah label mentah.
  String get headlineLabel {
    if (isCombinedTransfer) {
      final qty = eventQuantity;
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
  /// Transfer gabungan: `Store 69→60 pcs • Gudang 1 0→9 pcs •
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
      orderId: out.orderId ?? incoming.orderId,
      orderNumber: out.orderNumber ?? incoming.orderNumber,
      checklistId: out.checklistId ?? incoming.checklistId,
      transferId: out.transferId ?? incoming.transferId,
      actorRole: actor.actorRole ?? out.actorRole ?? incoming.actorRole,
      backendNarrative: out.backendNarrative ?? incoming.backendNarrative,
      transferDirection: out.transferDirection ?? incoming.transferDirection,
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
    final rawDelta = _intOrNull(json['quantity_delta'] ?? json['delta']);
    // Event transfer gabungan: `quantity` adalah qty yang
    // dipindahkan, sedangkan `quantity_delta` 0 tanpa filter lokasi
    // (total tetap) atau bertanda sisi filter. Utamakan `quantity`
    // agar tidak pernah tampil `+0 pcs`.
    final isTransferType = movementType.contains('transfer');
    final quantityDelta = isTransferType
        ? (quantity?.abs() ?? rawDelta?.abs() ?? 0)
        : (rawDelta ?? quantity ?? 0);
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
    final actorRole = _stringOrNull(
      actorMap?['role'] ?? json['actor_role'],
    )?.toLowerCase();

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
      orderId: _intOrNull(json['order_id'] ?? referenceMap?['order_id']),
      orderNumber: _stringOrNull(
        json['order_number'] ?? referenceMap?['order_number'],
      ),
      checklistId: _intOrNull(json['checklist_id']),
      transferId: _intOrNull(json['transfer_id']),
      actorRole: actorRole,
      backendNarrative: _stringOrNull(json['narrative']),
      transferDirection: _stringOrNull(json['transfer_direction']),
    );
  }
}

/// Bersihkan label lokasi di narasi backend agar tampil
/// `Gudang [nama]` / `Store` tanpa kata "Luar", tanpa mengubah
/// isi kalimat lainnya (pelaku, qty, sisa lokasi, tanggal + jam
/// WIB tetap persis dari backend).
String cleanBackendNarrative(String narrative) {
  var result = narrative.trim();
  result = result.replaceAll(
    RegExp(r'Stock Gudang Luar Gudang\s+', caseSensitive: false),
    'Gudang ',
  );
  result = result.replaceAll(
    RegExp(r'\bGudang Luar Gudang\s+', caseSensitive: false),
    'Gudang ',
  );
  result = result.replaceAll(
    RegExp(r'Stock Gudang Luar\s+', caseSensitive: false),
    'Gudang ',
  );
  result = result.replaceAll(
    RegExp(r'\bGudang Luar\s+', caseSensitive: false),
    'Gudang ',
  );
  result = result.replaceAll(
    RegExp(r'Stock Gudang Store\b', caseSensitive: false),
    'Store',
  );
  return result;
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
        (locationType == StockLocationType.store ? 'Store' : 'Gudang'),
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
