import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/domain/user_account.dart';
import '../network/api_client.dart';
import '../network/api_failure.dart';

/// All idempotent mutation operations supported by `GET /api/v1/recovery/operations`.
enum RecoveryOperationType {
  unifiedProductCreate('admin.products.unified_create', adminOnly: true),
  inventoryInitialStock('inventory.initial_stock', adminOnly: true),
  inventoryRestock('inventory.restock', adminOnly: true),
  inventoryMarkUnsellable('inventory.mark_unsellable', adminOnly: true),
  inventoryReceiveUnsellable('inventory.receive_unsellable', adminOnly: true),
  inventoryRestoreSellable('inventory.restore_sellable', adminOnly: true),
  inventoryWriteOffUnsellable(
    'inventory.write_off_unsellable',
    adminOnly: true,
  ),
  inventoryAdjust('inventory.adjust', adminOnly: true),
  ordersCreate('orders.create', adminOnly: false),
  ordersHoldLine('orders.hold_line', adminOnly: false),
  ordersHoldReacquire('orders.hold_reacquire', adminOnly: false),
  ordersConfirm('orders.confirm', adminOnly: false),
  ordersRevise('orders.revise', adminOnly: true),
  ordersCancel('orders.cancel', adminOnly: true),
  ordersFinalize('orders.finalize', adminOnly: true),
  returnsCreate('returns.create', adminOnly: true),
  returnsRefund('returns.refund', adminOnly: true),
  returnsInspect('returns.inspect', adminOnly: true);

  const RecoveryOperationType(this.apiValue, {required this.adminOnly});

  final String apiValue;
  final bool adminOnly;

  bool isAllowedForRole(UserRole role) =>
      !adminOnly || role == UserRole.administrator;

  static RecoveryOperationType? tryFromApiValue(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final value = raw.trim();
    for (final op in values) {
      if (op.apiValue == value) return op;
    }
    return null;
  }
}

enum RecoveryLookupStatus {
  succeeded('succeeded'),
  resourceDeleted('resource_deleted'),
  expired('expired'),
  unknown('unknown');

  const RecoveryLookupStatus(this.apiValue);

  final String apiValue;

  static RecoveryLookupStatus fromApiValue(dynamic raw) {
    final val = raw is String ? raw.trim().toLowerCase() : '';
    for (final status in values) {
      if (status.apiValue == val) return status;
    }
    return RecoveryLookupStatus.unknown;
  }
}

class RecoveryLookupResult {
  const RecoveryLookupResult({
    required this.found,
    required this.recoveryStatus,
    required this.safeToRetrySameKey,
    required this.safeToAssumeNotProcessed,
    this.resourceType,
    this.resourceId,
    this.recordedAt,
    this.resource,
  });

  final bool found;
  final RecoveryLookupStatus recoveryStatus;
  final bool safeToRetrySameKey;
  final bool safeToAssumeNotProcessed;
  final String? resourceType;
  final int? resourceId;
  final DateTime? recordedAt;
  final Map<String, dynamic>? resource;

  factory RecoveryLookupResult.fromEnvelope(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons pemulihan operasi tidak sesuai kontrak.',
      );
    }
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" pemulihan operasi tidak valid.',
      );
    }
    final rawResourceId = data['resource_id'];
    final rawResource = data['resource'];
    final rawRecordedAt = data['recorded_at'];

    return RecoveryLookupResult(
      found: data['found'] == true,
      recoveryStatus: RecoveryLookupStatus.fromApiValue(
        data['recovery_status'],
      ),
      safeToRetrySameKey: data['safe_to_retry_same_key'] == true,
      safeToAssumeNotProcessed: data['safe_to_assume_not_processed'] == true,
      resourceType: data['resource_type'] is String
          ? (data['resource_type'] as String).trim()
          : null,
      resourceId: rawResourceId is int
          ? rawResourceId
          : int.tryParse('${rawResourceId ?? ''}'),
      recordedAt: rawRecordedAt is String
          ? DateTime.tryParse(rawRecordedAt.trim())
          : null,
      resource: rawResource is Map<String, dynamic> ? rawResource : null,
    );
  }
}

abstract interface class RecoveryRepository {
  Future<RecoveryLookupResult> lookupOperation({
    required RecoveryOperationType operation,
    required String idempotencyKey,
  });
}

class ApiRecoveryRepository implements RecoveryRepository {
  const ApiRecoveryRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String endpoint = '/recovery/operations';

  final ApiClient _apiClient;

  @override
  Future<RecoveryLookupResult> lookupOperation({
    required RecoveryOperationType operation,
    required String idempotencyKey,
  }) async {
    final json = await _apiClient.get(
      endpoint,
      queryParameters: <String, dynamic>{
        'operation': operation.apiValue,
        'idempotency_key': idempotencyKey.trim(),
      },
    );
    return RecoveryLookupResult.fromEnvelope(json);
  }
}

final recoveryRepositoryProvider = Provider<RecoveryRepository>((ref) {
  return ApiRecoveryRepository(apiClient: ref.watch(apiClientProvider));
});
