import '../../../core/network/api_failure.dart';

/// Mode penanganan kode barang yang sudah ada di toko.
enum ProductImportMode {
  skipDuplicates('skip_duplicates', 'Tambah saja (duplikat dilewati)'),
  updateExisting('update_existing', 'Perbarui barang yang sudah ada');

  const ProductImportMode(this.apiValue, this.label);

  final String apiValue;
  final String label;
}

enum ProductImportRowStatus {
  readyCreate,
  readyUpdate,
  created,
  updated,
  skipped,
  failed,
  unknown;

  static ProductImportRowStatus fromApi(String? value) {
    return switch (value) {
      'ready_create' => ProductImportRowStatus.readyCreate,
      'ready_update' => ProductImportRowStatus.readyUpdate,
      'created' => ProductImportRowStatus.created,
      'updated' => ProductImportRowStatus.updated,
      'skipped' => ProductImportRowStatus.skipped,
      'failed' => ProductImportRowStatus.failed,
      _ => ProductImportRowStatus.unknown,
    };
  }

  String get label {
    return switch (this) {
      ProductImportRowStatus.readyCreate => 'Siap dibuat',
      ProductImportRowStatus.readyUpdate => 'Siap diperbarui',
      ProductImportRowStatus.created => 'Dibuat',
      ProductImportRowStatus.updated => 'Diperbarui',
      ProductImportRowStatus.skipped => 'Dilewati',
      ProductImportRowStatus.failed => 'Gagal',
      ProductImportRowStatus.unknown => 'Tidak dikenal',
    };
  }

  bool get isReady =>
      this == ProductImportRowStatus.readyCreate ||
      this == ProductImportRowStatus.readyUpdate;
}

class ProductImportRowData {
  const ProductImportRowData({
    required this.piecesPerBox,
    required this.sellingPricePiece,
    required this.sellingPriceBox,
    required this.latestCostPiece,
    required this.initialStockPieces,
    required this.isActive,
  });

  final int piecesPerBox;
  final String sellingPricePiece;
  final String? sellingPriceBox;
  final String? latestCostPiece;
  final int initialStockPieces;
  final bool? isActive;

  factory ProductImportRowData.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Format data baris import tidak sesuai kontrak.',
      );
    }
    return ProductImportRowData(
      piecesPerBox: json['pieces_per_box'] is int
          ? json['pieces_per_box'] as int
          : 0,
      sellingPricePiece: json['selling_price_piece']?.toString() ?? '0',
      sellingPriceBox: json['selling_price_box']?.toString(),
      latestCostPiece: json['latest_cost_piece']?.toString(),
      initialStockPieces: json['initial_stock_pieces'] is int
          ? json['initial_stock_pieces'] as int
          : 0,
      isActive: json['is_active'] is bool ? json['is_active'] as bool : null,
    );
  }
}

class ProductImportRow {
  const ProductImportRow({
    required this.rowNumber,
    required this.itemCode,
    required this.name,
    required this.status,
    required this.messages,
    required this.warnings,
    required this.data,
  });

  /// Nomor baris Excel (1-based), sama seperti yang dilihat admin di file.
  final int rowNumber;
  final String? itemCode;
  final String? name;
  final ProductImportRowStatus status;
  final List<String> messages;
  final List<String> warnings;
  final ProductImportRowData? data;

  factory ProductImportRow.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Format baris laporan import tidak sesuai kontrak.',
      );
    }
    List<String> parseMessages(dynamic value) {
      if (value is! List) return const <String>[];
      return value
          .whereType<String>()
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }

    return ProductImportRow(
      rowNumber: json['row'] is int ? json['row'] as int : 0,
      itemCode: json['item_code'] is String
          ? (json['item_code'] as String).trim()
          : null,
      name: json['name'] is String ? (json['name'] as String).trim() : null,
      status: ProductImportRowStatus.fromApi(json['status'] as String?),
      messages: parseMessages(json['messages']),
      warnings: parseMessages(json['warnings']),
      data: json['data'] == null
          ? null
          : ProductImportRowData.fromJson(json['data']),
    );
  }
}

class ProductImportSummary {
  const ProductImportSummary({
    required this.totalRows,
    required this.create,
    required this.update,
    required this.skipped,
    required this.failed,
    required this.initialStockRows,
    required this.initialStockPieces,
  });

  final int totalRows;
  final int create;
  final int update;
  final int skipped;
  final int failed;
  final int initialStockRows;
  final int initialStockPieces;

  int get readyCount => create + update;

  factory ProductImportSummary.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Format ringkasan import tidak sesuai kontrak.',
      );
    }
    int value(String key) => json[key] is int ? json[key] as int : 0;
    return ProductImportSummary(
      totalRows: value('total_rows'),
      create: value('create'),
      update: value('update'),
      skipped: value('skipped'),
      failed: value('failed'),
      initialStockRows: value('initial_stock_rows'),
      initialStockPieces: value('initial_stock_pieces'),
    );
  }
}

/// Hasil pratinjau maupun laporan akhir import.
class ProductImportReport {
  const ProductImportReport({
    required this.mode,
    required this.fileName,
    required this.summary,
    required this.rows,
    this.importId,
    this.idempotentReplay = false,
  });

  final ProductImportMode mode;
  final String fileName;
  final ProductImportSummary summary;
  final List<ProductImportRow> rows;
  final int? importId;
  final bool idempotentReplay;

  factory ProductImportReport.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons import barang tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" import barang tidak valid.',
      );
    }

    final rawRows = data['rows'];
    return ProductImportReport(
      mode: data['mode'] == ProductImportMode.updateExisting.apiValue
          ? ProductImportMode.updateExisting
          : ProductImportMode.skipDuplicates,
      fileName: data['file_name'] is String
          ? (data['file_name'] as String).trim()
          : '',
      summary: ProductImportSummary.fromJson(data['summary']),
      rows: rawRows is List
          ? rawRows.map(ProductImportRow.fromJson).toList()
          : const <ProductImportRow>[],
      importId: data['import_id'] is int ? data['import_id'] as int : null,
      idempotentReplay: data['idempotent_replay'] == true,
    );
  }
}
