import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../domain/qty_approval.dart';

abstract interface class QtyApprovalsRepository {
  Future<List<QtyApproval>> fetchApprovals({String? status, int perPage = 50});
  Future<QtyApproval> approve({required int id, String? note});
  Future<QtyApproval> reject({required int id, String? note});
}

class ApiQtyApprovalsRepository implements QtyApprovalsRepository {
  const ApiQtyApprovalsRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  dynamic _data(dynamic j) => j is Map<String, dynamic> ? (j['data'] ?? j) : j;

  QtyApproval _one(dynamic j) {
    final data = _data(j);
    final raw = data is Map<String, dynamic>
        ? (data['qty_approval'] ?? data)
        : data;
    final approval = QtyApproval.tryFromJson(raw);
    if (approval == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Format persetujuan qty tidak sesuai kontrak.',
      );
    }
    return approval;
  }

  @override
  Future<List<QtyApproval>> fetchApprovals({
    String? status,
    int perPage = 50,
  }) async {
    final j = await _apiClient.get(
      '/qty-approvals',
      queryParameters: {
        'per_page': perPage,
        if (status != null) 'status': status,
      },
    );
    final data = _data(j);
    final raw = data is Map<String, dynamic> ? data['items'] : data;
    if (raw is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Format daftar persetujuan qty tidak sesuai kontrak.',
      );
    }
    return raw.map(QtyApproval.tryFromJson).whereType<QtyApproval>().toList();
  }

  @override
  Future<QtyApproval> approve({required int id, String? note}) async => _one(
    await _apiClient.post(
      '/admin/qty-approvals/$id/approve',
      data: {if (note != null && note.trim().isNotEmpty) 'note': note.trim()},
    ),
  );

  @override
  Future<QtyApproval> reject({required int id, String? note}) async => _one(
    await _apiClient.post(
      '/admin/qty-approvals/$id/reject',
      data: {if (note != null && note.trim().isNotEmpty) 'note': note.trim()},
    ),
  );
}

final qtyApprovalsRepositoryProvider = Provider<QtyApprovalsRepository>(
  (ref) => ApiQtyApprovalsRepository(apiClient: ref.watch(apiClientProvider)),
);
