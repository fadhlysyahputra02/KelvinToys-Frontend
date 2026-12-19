import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../domain/product_import.dart';

/// Repository import barang dari Excel/CSV.
///
/// Terpisah dari [ProductsRepository] agar kontrak lama tidak berubah.
/// Parsing dan validasi dilakukan backend (satu sumber kebenaran untuk
/// web dan Android, hemat memori untuk ribuan baris); aplikasi hanya
/// memilih file, menampilkan pratinjau, dan laporan hasil.
abstract interface class ProductImportRepository {
  /// Unduh bytes template Excel dari backend.
  Future<Uint8List> downloadTemplate();

  /// Pratinjau + validasi tanpa menyimpan.
  Future<ProductImportReport> preview({
    required String fileName,
    required Uint8List fileBytes,
    required ProductImportMode mode,
  });

  /// Eksekusi import. [idempotencyKey] per sesi mencegah klik ganda dan
  /// retry jaringan menggandakan barang/stok awal.
  Future<ProductImportReport> importProducts({
    required String fileName,
    required Uint8List fileBytes,
    required ProductImportMode mode,
    required String idempotencyKey,
  });
}

class ApiProductImportRepository implements ProductImportRepository {
  const ApiProductImportRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String templateEndpoint = '/admin/products/import/template';
  static const String previewEndpoint = '/admin/products/import/preview';
  static const String importEndpoint = '/admin/products/import';

  static const String templateFileName =
      'template-import-barang-kelvintoys.xlsx';

  /// Batas ukuran file sesuai backend (5 MB).
  static const int maxFileBytes = 5 * 1024 * 1024;

  final ApiClient _apiClient;

  @override
  Future<Uint8List> downloadTemplate() {
    return _apiClient.getBytes(
      templateEndpoint,
      receiveTimeout: const Duration(seconds: 30),
    );
  }

  @override
  Future<ProductImportReport> preview({
    required String fileName,
    required Uint8List fileBytes,
    required ProductImportMode mode,
  }) async {
    final json = await _apiClient.postMultipart(
      previewEndpoint,
      fileField: 'file',
      fileName: fileName,
      fileBytes: fileBytes,
      fields: <String, String>{'mode': mode.apiValue},
      receiveTimeout: const Duration(seconds: 60),
    );
    return ProductImportReport.fromJson(json);
  }

  @override
  Future<ProductImportReport> importProducts({
    required String fileName,
    required Uint8List fileBytes,
    required ProductImportMode mode,
    required String idempotencyKey,
  }) async {
    final json = await _apiClient.postMultipart(
      importEndpoint,
      fileField: 'file',
      fileName: fileName,
      fileBytes: fileBytes,
      fields: <String, String>{
        'mode': mode.apiValue,
        'idempotency_key': idempotencyKey,
      },
      // Ribuan baris dengan stok awal di VPS kecil bisa memakan waktu;
      // backend memproses per chunk dan idempotency key menjaga retry.
      receiveTimeout: const Duration(seconds: 240),
    );
    return ProductImportReport.fromJson(json);
  }
}

final productImportRepositoryProvider = Provider<ProductImportRepository>((
  ref,
) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiProductImportRepository(apiClient: apiClient);
});
