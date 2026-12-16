import 'dart:convert';

import '../../features/auth/domain/user_account.dart';
import '../recovery/recovery_repository.dart';

const int currentDraftSchemaVersion = 1;

enum DraftFormType {
  productUnifiedCreate('product_unified_create', 'Tambah Barang Terpadu'),
  productEdit('product_edit', 'Ubah Data Barang'),
  customerForm('customer_form', 'Form Pelanggan'),
  inventoryReceipt('inventory_receipt', 'Penerimaan Stok'),
  productInlineStockReceipt(
    'product_inline_stock_receipt',
    'Stok Awal / Restock',
  ),
  productCostAdjust('product_cost_adjust', 'Ubah Modal Barang'),
  productInlineCostAdjust('product_inline_cost_adjust', 'Ubah Modal Barang'),
  stockConditionOperation('stock_condition_operation', 'Operasi Kondisi Stok'),
  stockAdjustment('stock_adjustment', 'Koreksi Stok Fisik'),
  orderForm('order_form', 'Draft Pesanan'),
  orderFinalize('order_finalize', 'Finalisasi & Pembayaran'),
  returnCreate('return_create', 'Buat Retur Penjualan'),
  returnRefund('return_refund', 'Pengembalian Dana Retur'),
  returnInspect('return_inspect', 'Pemeriksaan Barang Retur');

  const DraftFormType(this.storageKey, this.displayLabel);

  final String storageKey;
  final String displayLabel;

  static DraftFormType? tryFromStorageKey(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    for (final value in values) {
      if (value.storageKey == trimmed) return value;
    }
    return null;
  }

  /// Resolves the canonical route to reopen this draft, respecting role rules.
  String resolveRoute({
    required UserRole role,
    int? resourceId,
    Map<String, dynamic> fields = const <String, dynamic>{},
  }) {
    final isAdmin = role == UserRole.administrator;
    return switch (this) {
      DraftFormType.productUnifiedCreate => '/admin/barang/tambah',
      DraftFormType.productEdit =>
        resourceId != null ? '/admin/barang/$resourceId/ubah' : '/admin/barang',
      DraftFormType.customerForm =>
        resourceId != null
            ? '/admin/pelanggan/$resourceId/ubah'
            : '/admin/pelanggan/tambah',
      DraftFormType.inventoryReceipt =>
        fields['receipt_type'] == 'initial_stock'
            ? '/admin/inventory/stok-awal'
            : '/admin/inventory/restock',
      DraftFormType.productInlineStockReceipt ||
      DraftFormType.productInlineCostAdjust ||
      DraftFormType.stockConditionOperation ||
      DraftFormType.stockAdjustment =>
        resourceId != null ? '/admin/barang/$resourceId' : '/admin/barang',
      DraftFormType.productCostAdjust =>
        resourceId != null
            ? '/admin/barang/$resourceId/modal'
            : '/admin/barang',
      DraftFormType.orderForm => () {
        final isRevise = fields['is_admin_revise'] == true;
        if (resourceId == null) {
          return isAdmin ? '/admin/pesanan/tambah' : '/sales/pesanan/tambah';
        }
        if (isRevise && isAdmin) {
          return '/admin/pesanan/$resourceId/revisi';
        }
        return isAdmin
            ? '/admin/pesanan/$resourceId/ubah'
            : '/sales/pesanan/$resourceId/ubah';
      }(),
      DraftFormType.orderFinalize =>
        resourceId != null
            ? '/admin/pesanan/$resourceId/finalisasi'
            : '/admin/pesanan',
      DraftFormType.returnCreate =>
        resourceId != null
            ? '/admin/riwayat-penjualan/$resourceId/retur'
            : '/admin/riwayat-penjualan',
      DraftFormType.returnRefund || DraftFormType.returnInspect =>
        resourceId != null ? '/admin/retur/$resourceId' : '/admin/retur',
    };
  }
}

enum PendingOperationStatus {
  none('none', 'Belum dikirim'),
  readyToSubmit('ready_to_submit', 'Menunggu pengiriman'),
  ambiguous('ambiguous', 'Hasil penyimpanan belum dapat dipastikan.'),
  succeededVerified('succeeded_verified', 'Sudah tersimpan'),
  resourceDeleted('resource_deleted', 'Data sudah dihapus sebelumnya'),
  expired('expired', 'Masa pemeriksaan sudah berakhir'),
  unknown('unknown', 'Hasil penyimpanan belum dapat dipastikan.'),
  rejected('rejected', 'Ditolak — silakan periksa isian');

  const PendingOperationStatus(this.apiValue, this.displayLabel);

  final String apiValue;
  final String displayLabel;

  bool get needsUserResolution =>
      this == PendingOperationStatus.ambiguous ||
      this == PendingOperationStatus.unknown ||
      this == PendingOperationStatus.readyToSubmit;

  static PendingOperationStatus fromApiValue(String? raw) {
    final trimmed = raw?.trim() ?? '';
    for (final value in values) {
      if (value.apiValue == trimmed) return value;
    }
    return PendingOperationStatus.none;
  }
}

/// Strips forbidden secret/credential keys and role-restricted cost fields
/// before any payload is written to local storage.
class DraftSecuritySanitizer {
  DraftSecuritySanitizer._();

  static final RegExp _forbiddenKeyPattern = RegExp(
    r'(password|passwd|secret|token|cookie|xsrf|csrf|authorization|bearer|pin)',
    caseSensitive: false,
  );

  static const Set<String> _adminOnlyCostKeys = <String>{
    'latest_cost_piece',
    'unit_cost_piece',
    'cost_total',
    'line_cost_total',
    'cost_reversal_total',
    'expected_box_cost',
    'gross_profit',
    'profit',
    'margin',
  };

  static Map<String, dynamic> sanitizeMap(
    Map<String, dynamic> input, {
    required String roleApiValue,
  }) {
    final isAdmin = roleApiValue == UserRole.administrator.apiValue;
    final sanitized = <String, dynamic>{};
    for (final entry in input.entries) {
      final key = entry.key;
      if (_forbiddenKeyPattern.hasMatch(key)) {
        continue;
      }
      if (!isAdmin && _adminOnlyCostKeys.contains(key.toLowerCase())) {
        continue;
      }
      sanitized[key] = _sanitizeValue(entry.value, isAdmin: isAdmin);
    }
    return sanitized;
  }

  static dynamic _sanitizeValue(dynamic value, {required bool isAdmin}) {
    if (value is Map) {
      final map = <String, dynamic>{};
      for (final entry in value.entries) {
        final key = entry.key.toString();
        if (_forbiddenKeyPattern.hasMatch(key)) continue;
        if (!isAdmin && _adminOnlyCostKeys.contains(key.toLowerCase())) {
          continue;
        }
        map[key] = _sanitizeValue(entry.value, isAdmin: isAdmin);
      }
      return map;
    }
    if (value is List) {
      return value
          .map((item) => _sanitizeValue(item, isAdmin: isAdmin))
          .toList(growable: false);
    }
    return value;
  }

  /// Computes a deterministic hex fingerprint of canonical JSON using dual
  /// 32-bit FNV-1a accumulators (exact across VM, Android, and dart2js).
  static String canonicalFingerprint(Map<String, dynamic> payload) {
    final canonicalJson = jsonEncode(_canonicalize(payload));
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b1;
    for (final byte in utf8.encode(canonicalJson)) {
      h1 = _fnv32Step(h1 ^ byte);
      h2 = _fnv32Step(h2 ^ ((byte + 0x5a) & 0xff));
    }
    final hex =
        '${h1.toRadixString(16).padLeft(8, '0')}'
        '${h2.toRadixString(16).padLeft(8, '0')}';
    return 'fnv1a-${canonicalJson.length}-$hex';
  }

  static int _fnv32Step(int value) {
    final lo = value & 0xffff;
    final hi = (value >> 16) & 0xffff;
    const prime = 0x01000193;
    final prodLo = lo * prime;
    final prodHi = ((hi * prime) & 0xffff) * 0x10000;
    return (prodLo + prodHi) & 0xffffffff;
  }

  static dynamic _canonicalize(dynamic value) {
    if (value is Map) {
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      return <String, dynamic>{
        for (final k in keys) k: _canonicalize(value[k]),
      };
    }
    if (value is List) {
      return value.map(_canonicalize).toList(growable: false);
    }
    return value;
  }
}

class PendingOperationRecord {
  const PendingOperationRecord({
    required this.operationName,
    required this.supportsRecoveryLookup,
    required this.supportsSafeIdempotentReplay,
    this.idempotencyKey,
    this.payloadFingerprint,
    this.canonicalPayload,
    this.status = PendingOperationStatus.none,
    this.attemptedAt,
    this.resourceVersionAtAttempt,
    this.lastErrorMessage,
    this.cashOrRefundHandedOverFlag = false,
  });

  final String operationName;
  final bool supportsRecoveryLookup;
  final bool supportsSafeIdempotentReplay;
  final String? idempotencyKey;
  final String? payloadFingerprint;
  final Map<String, dynamic>? canonicalPayload;
  final PendingOperationStatus status;
  final DateTime? attemptedAt;
  final int? resourceVersionAtAttempt;
  final String? lastErrorMessage;

  /// True once the user has confirmed physical cash/refund handover before
  /// submitting an API mutation whose outcome became ambiguous.
  final bool cashOrRefundHandedOverFlag;

  RecoveryOperationType? get recoveryOperation =>
      RecoveryOperationType.tryFromApiValue(operationName);

  PendingOperationRecord copyWith({
    PendingOperationStatus? status,
    DateTime? attemptedAt,
    String? lastErrorMessage,
    bool clearErrorMessage = false,
    bool? cashOrRefundHandedOverFlag,
  }) {
    return PendingOperationRecord(
      operationName: operationName,
      supportsRecoveryLookup: supportsRecoveryLookup,
      supportsSafeIdempotentReplay: supportsSafeIdempotentReplay,
      idempotencyKey: idempotencyKey,
      payloadFingerprint: payloadFingerprint,
      canonicalPayload: canonicalPayload,
      status: status ?? this.status,
      attemptedAt: attemptedAt ?? this.attemptedAt,
      resourceVersionAtAttempt: resourceVersionAtAttempt,
      lastErrorMessage: clearErrorMessage
          ? null
          : (lastErrorMessage ?? this.lastErrorMessage),
      cashOrRefundHandedOverFlag:
          cashOrRefundHandedOverFlag ?? this.cashOrRefundHandedOverFlag,
    );
  }

  Map<String, dynamic> toJson({required String roleApiValue}) {
    return <String, dynamic>{
      'operation_name': operationName,
      'supports_recovery_lookup': supportsRecoveryLookup,
      'supports_safe_idempotent_replay': supportsSafeIdempotentReplay,
      if (idempotencyKey != null) 'idempotency_key': idempotencyKey,
      if (payloadFingerprint != null) 'payload_fingerprint': payloadFingerprint,
      if (canonicalPayload != null)
        'canonical_payload': DraftSecuritySanitizer.sanitizeMap(
          canonicalPayload!,
          roleApiValue: roleApiValue,
        ),
      'status': status.apiValue,
      if (attemptedAt != null) 'attempted_at': attemptedAt!.toIso8601String(),
      if (resourceVersionAtAttempt != null)
        'resource_version_at_attempt': resourceVersionAtAttempt,
      if (lastErrorMessage != null) 'last_error_message': lastErrorMessage,
      'cash_or_refund_handed_over': cashOrRefundHandedOverFlag,
    };
  }

  static PendingOperationRecord? tryFromJson(
    dynamic raw, {
    required String roleApiValue,
  }) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final opName = map['operation_name'];
    if (opName is! String || opName.trim().isEmpty) return null;

    final rawPayload = map['canonical_payload'];
    final sanitizedPayload = rawPayload is Map
        ? DraftSecuritySanitizer.sanitizeMap(
            Map<String, dynamic>.from(rawPayload),
            roleApiValue: roleApiValue,
          )
        : null;

    return PendingOperationRecord(
      operationName: opName.trim(),
      supportsRecoveryLookup: map['supports_recovery_lookup'] == true,
      supportsSafeIdempotentReplay:
          map['supports_safe_idempotent_replay'] == true,
      idempotencyKey: map['idempotency_key'] is String
          ? (map['idempotency_key'] as String).trim()
          : null,
      payloadFingerprint: map['payload_fingerprint'] is String
          ? (map['payload_fingerprint'] as String).trim()
          : null,
      canonicalPayload: sanitizedPayload,
      status: PendingOperationStatus.fromApiValue(
        map['status'] is String ? map['status'] as String : null,
      ),
      attemptedAt: map['attempted_at'] is String
          ? DateTime.tryParse((map['attempted_at'] as String).trim())
          : null,
      resourceVersionAtAttempt: map['resource_version_at_attempt'] is int
          ? map['resource_version_at_attempt'] as int
          : int.tryParse('${map['resource_version_at_attempt'] ?? ''}'),
      lastErrorMessage: map['last_error_message'] is String
          ? (map['last_error_message'] as String).trim()
          : null,
      cashOrRefundHandedOverFlag: map['cash_or_refund_handed_over'] == true,
    );
  }
}

class LocalDraftRecord {
  const LocalDraftRecord({
    required this.recordKey,
    required this.envNamespace,
    required this.userId,
    required this.roleApiValue,
    required this.formType,
    this.resourceId,
    required this.localDraftId,
    required this.tabInstanceId,
    required this.localRevision,
    required this.schemaVersion,
    required this.updatedAt,
    required this.expiresAt,
    required this.fields,
    this.versionSnapshot,
    this.pendingOperation,
    this.summaryTitle,
    this.isSensitive = true,
  });

  final String recordKey;
  final String envNamespace;
  final int userId;
  final String roleApiValue;
  final DraftFormType formType;
  final int? resourceId;
  final String localDraftId;
  final String tabInstanceId;
  final int localRevision;
  final int schemaVersion;
  final DateTime updatedAt;
  final DateTime expiresAt;
  final Map<String, dynamic> fields;
  final Map<String, dynamic>? versionSnapshot;
  final PendingOperationRecord? pendingOperation;
  final String? summaryTitle;
  final bool isSensitive;

  static String buildRecordKey({
    required String envNamespace,
    required int userId,
    required DraftFormType formType,
    required String localDraftId,
    int? resourceId,
  }) {
    final normalizedEnv = envNamespace.trim().toLowerCase();
    final target = resourceId != null ? 'res-$resourceId' : 'new';
    return '$normalizedEnv|u$userId|${formType.storageKey}|$target|$localDraftId';
  }

  bool isExpiredAt(DateTime now) => !expiresAt.isAfter(now);

  UserRole get role => roleApiValue == UserRole.administrator.apiValue
      ? UserRole.administrator
      : UserRole.sales;

  bool get hasAmbiguousOrPendingOperation =>
      pendingOperation?.status.needsUserResolution ?? false;

  LocalDraftRecord copyWith({
    String? tabInstanceId,
    int? localRevision,
    DateTime? updatedAt,
    DateTime? expiresAt,
    Map<String, dynamic>? fields,
    Map<String, dynamic>? versionSnapshot,
    bool clearVersionSnapshot = false,
    PendingOperationRecord? pendingOperation,
    bool clearPendingOperation = false,
    String? summaryTitle,
  }) {
    return LocalDraftRecord(
      recordKey: recordKey,
      envNamespace: envNamespace,
      userId: userId,
      roleApiValue: roleApiValue,
      formType: formType,
      resourceId: resourceId,
      localDraftId: localDraftId,
      tabInstanceId: tabInstanceId ?? this.tabInstanceId,
      localRevision: localRevision ?? this.localRevision,
      schemaVersion: schemaVersion,
      updatedAt: updatedAt ?? this.updatedAt,
      expiresAt: expiresAt ?? this.expiresAt,
      fields: fields ?? this.fields,
      versionSnapshot: clearVersionSnapshot
          ? null
          : (versionSnapshot ?? this.versionSnapshot),
      pendingOperation: clearPendingOperation
          ? null
          : (pendingOperation ?? this.pendingOperation),
      summaryTitle: summaryTitle ?? this.summaryTitle,
      isSensitive: isSensitive,
    );
  }

  Map<String, dynamic> toJson() {
    final sanitizedFields = DraftSecuritySanitizer.sanitizeMap(
      fields,
      roleApiValue: roleApiValue,
    );
    final sanitizedSnapshot = versionSnapshot == null
        ? null
        : DraftSecuritySanitizer.sanitizeMap(
            versionSnapshot!,
            roleApiValue: roleApiValue,
          );
    return <String, dynamic>{
      'record_key': recordKey,
      'env_namespace': envNamespace,
      'user_id': userId,
      'role': roleApiValue,
      'form_type': formType.storageKey,
      if (resourceId != null) 'resource_id': resourceId,
      'local_draft_id': localDraftId,
      'tab_instance_id': tabInstanceId,
      'local_revision': localRevision,
      'schema_version': schemaVersion,
      'updated_at': updatedAt.toIso8601String(),
      'expires_at': expiresAt.toIso8601String(),
      'fields': sanitizedFields,
      if (sanitizedSnapshot != null) 'version_snapshot': sanitizedSnapshot,
      if (pendingOperation != null)
        'pending_operation': pendingOperation!.toJson(
          roleApiValue: roleApiValue,
        ),
      if (summaryTitle != null && summaryTitle!.trim().isNotEmpty)
        'summary_title': summaryTitle!.trim(),
      'is_sensitive': isSensitive,
    };
  }

  /// Resilient parser with forward/backward schema tolerance so stale or
  /// malformed local drafts never crash the UI.
  static LocalDraftRecord? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    try {
      final map = Map<String, dynamic>.from(raw);
      final schemaVersion = map['schema_version'] is int
          ? map['schema_version'] as int
          : int.tryParse('${map['schema_version'] ?? 1}') ?? 0;

      // Ignore incompatible future schemas rather than crashing.
      if (schemaVersion > currentDraftSchemaVersion) {
        return null;
      }

      final envNamespace = (map['env_namespace'] as String?)?.trim();
      final userId = map['user_id'] is int
          ? map['user_id'] as int
          : int.tryParse('${map['user_id'] ?? ''}');
      final rawRole = (map['role'] as String?)?.trim();
      final roleApiValue = rawRole == UserRole.administrator.apiValue
          ? UserRole.administrator.apiValue
          : (rawRole == UserRole.sales.apiValue
                ? UserRole.sales.apiValue
                : null);
      final formType = DraftFormType.tryFromStorageKey(
        map['form_type'] as String?,
      );
      if (envNamespace == null ||
          envNamespace.isEmpty ||
          userId == null ||
          userId <= 0 ||
          roleApiValue == null ||
          formType == null) {
        return null;
      }

      final resourceId = map['resource_id'] is int
          ? map['resource_id'] as int
          : int.tryParse('${map['resource_id'] ?? ''}');
      final localDraftId =
          (map['local_draft_id'] as String?)?.trim().isNotEmpty == true
          ? (map['local_draft_id'] as String).trim()
          : 'legacy';
      final tabInstanceId =
          (map['tab_instance_id'] as String?)?.trim().isNotEmpty == true
          ? (map['tab_instance_id'] as String).trim()
          : 'legacy-tab';
      final localRevision = map['local_revision'] is int
          ? (map['local_revision'] as int)
          : (int.tryParse('${map['local_revision'] ?? ''}') ?? 1);

      final updatedAt = map['updated_at'] is String
          ? DateTime.tryParse((map['updated_at'] as String).trim())
          : null;
      final expiresAt = map['expires_at'] is String
          ? DateTime.tryParse((map['expires_at'] as String).trim())
          : null;
      if (updatedAt == null || expiresAt == null) {
        return null;
      }

      final rawFields = map['fields'];
      final fields = rawFields is Map
          ? DraftSecuritySanitizer.sanitizeMap(
              Map<String, dynamic>.from(rawFields),
              roleApiValue: roleApiValue,
            )
          : <String, dynamic>{};

      final rawSnapshot = map['version_snapshot'];
      final versionSnapshot = rawSnapshot is Map
          ? DraftSecuritySanitizer.sanitizeMap(
              Map<String, dynamic>.from(rawSnapshot),
              roleApiValue: roleApiValue,
            )
          : null;

      final recordKey =
          (map['record_key'] as String?)?.trim().isNotEmpty == true
          ? (map['record_key'] as String).trim()
          : buildRecordKey(
              envNamespace: envNamespace,
              userId: userId,
              formType: formType,
              localDraftId: localDraftId,
              resourceId: resourceId,
            );

      return LocalDraftRecord(
        recordKey: recordKey,
        envNamespace: envNamespace,
        userId: userId,
        roleApiValue: roleApiValue,
        formType: formType,
        resourceId: resourceId,
        localDraftId: localDraftId,
        tabInstanceId: tabInstanceId,
        localRevision: localRevision < 1 ? 1 : localRevision,
        schemaVersion: currentDraftSchemaVersion,
        updatedAt: updatedAt,
        expiresAt: expiresAt,
        fields: fields,
        versionSnapshot: versionSnapshot,
        pendingOperation: PendingOperationRecord.tryFromJson(
          map['pending_operation'],
          roleApiValue: roleApiValue,
        ),
        summaryTitle: map['summary_title'] is String
            ? (map['summary_title'] as String).trim()
            : null,
        isSensitive: map['is_sensitive'] != false,
      );
    } catch (_) {
      return null;
    }
  }
}
