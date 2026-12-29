import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../domain/warehouse_transfer_request.dart';

/// Pengajuan pindah stok Admin Gudang (gudang tugasnya -> Store)
/// dan persetujuannya oleh Admin Utama.
///
/// Repository terpisah dari [StockLocationsRepository] agar alur
/// persetujuan ini tidak mengubah kontrak transfer langsung Admin
/// Utama yang sudah berjalan. Endpoint persis kontrak backend
/// (di bawah prefix `/api/v1` dari ApiClient):
/// - `POST /warehouse-transfer-requests`
/// - `GET /warehouse-transfer-requests?status=`
/// - `POST /admin/warehouse-transfer-requests/{id}/approve`
/// - `POST /admin/warehouse-transfer-requests/{id}/reject`
abstract interface class WarehouseTransferRequestsRepository {
  /// Ajukan pindah [quantityPieces] pcs barang [productId] dari
  /// gudang tugas Admin Gudang yang login ke Store. Stok belum
  /// bergerak sampai Admin Utama menyetujui pengajuan ini.
  Future<WarehouseTransferRequestResult> createTransferRequest({
    required int productId,
    required int quantityPieces,
    String? reason,
  });

  /// Daftar pengajuan; [status] `null` berarti semua status.
  /// Admin Gudang menerima pengajuannya sendiri, Admin Utama
  /// menerima pengajuan tokonya (penyaringan di backend).
  Future<List<WarehouseTransferRequest>> fetchTransferRequests({
    WarehouseTransferRequestStatus? status,
  });

  /// Setujui pengajuan [id] (Admin Utama): stok berpindah dari
  /// gudang asal ke Store saat keputusan ini disimpan backend.
  Future<WarehouseTransferRequestResult> approveTransferRequest({
    required int id,
  });

  /// Tolak pengajuan [id] (Admin Utama) dengan alasan opsional;
  /// stok tidak berpindah.
  Future<WarehouseTransferRequestResult> rejectTransferRequest({
    required int id,
    String? reason,
  });
}

class ApiWarehouseTransferRequestsRepository
    implements WarehouseTransferRequestsRepository {
  const ApiWarehouseTransferRequestsRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<WarehouseTransferRequestResult> createTransferRequest({
    required int productId,
    required int quantityPieces,
    String? reason,
  }) async {
    final json = await _apiClient.post(
      '/warehouse-transfer-requests',
      data: <String, dynamic>{
        'product_id': productId,
        'quantity_pieces': quantityPieces,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    return _result(
      json,
      fallbackMessage:
          'Pengajuan pindah stok terkirim. Stok belum bergerak '
          'sebelum disetujui Admin Utama.',
    );
  }

  @override
  Future<List<WarehouseTransferRequest>> fetchTransferRequests({
    WarehouseTransferRequestStatus? status,
  }) async {
    final json = await _apiClient.get(
      '/warehouse-transfer-requests',
      queryParameters: <String, dynamic>{
        if (status != null) 'status': status.apiValue,
      },
    );
    final data = _data(json);
    // Kontrak: data adalah array pengajuan. Bentuk terbungkus
    // items/requests diterima juga agar tidak rapuh.
    final raw = data is List
        ? data
        : (data is Map<String, dynamic>
              ? (data['items'] ?? data['requests'] ?? data['data'])
              : null);
    if (raw is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Format daftar pengajuan perpindahan tidak sesuai kontrak.',
      );
    }
    return raw
        .map(WarehouseTransferRequest.tryFromJson)
        .whereType<WarehouseTransferRequest>()
        .toList();
  }

  @override
  Future<WarehouseTransferRequestResult> approveTransferRequest({
    required int id,
  }) async {
    final json = await _apiClient.post(
      '/admin/warehouse-transfer-requests/$id/approve',
    );
    return _result(
      json,
      fallbackMessage: 'Pengajuan disetujui dan stok sudah dipindahkan.',
    );
  }

  @override
  Future<WarehouseTransferRequestResult> rejectTransferRequest({
    required int id,
    String? reason,
  }) async {
    final json = await _apiClient.post(
      '/admin/warehouse-transfer-requests/$id/reject',
      data: <String, dynamic>{
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    return _result(
      json,
      fallbackMessage: 'Pengajuan ditolak. Stok tidak berpindah.',
    );
  }

  /// Respons aksi: `data` adalah pengajuan itu sendiri, boleh juga
  /// terbungkus `{request, message}`. Pesan backend ditampilkan apa
  /// adanya; [fallbackMessage] hanya bila backend tidak mengirim
  /// pesan.
  WarehouseTransferRequestResult _result(
    dynamic json, {
    required String fallbackMessage,
  }) {
    final data = _data(json);
    final dataMap = data is Map<String, dynamic> ? data : null;
    final request = WarehouseTransferRequest.tryFromJson(
      dataMap?['request'] ?? data,
    );
    var message = fallbackMessage;
    final rawMessage =
        dataMap?['message'] ??
        (json is Map<String, dynamic> ? json['message'] : null);
    if (rawMessage is String && rawMessage.trim().isNotEmpty) {
      message = rawMessage.trim();
    }
    return WarehouseTransferRequestResult(message: message, request: request);
  }

  dynamic _data(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons pengajuan perpindahan tidak sesuai kontrak.',
      );
    }
    return json['data'];
  }
}

final warehouseTransferRequestsRepositoryProvider =
    Provider<WarehouseTransferRequestsRepository>((ref) {
      final apiClient = ref.watch(apiClientProvider);
      return ApiWarehouseTransferRequestsRepository(apiClient: apiClient);
    });
