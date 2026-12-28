import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/domain/user_account.dart';
import '../../features/auth/presentation/auth_controller.dart';
import '../config/app_config.dart';
import '../network/connection_status.dart';
import '../recovery/recovery_repository.dart';
import 'local_draft_record.dart';
import 'storage/local_draft_storage.dart';
import 'storage/local_draft_storage_factory.dart';

final localDraftStorageProvider = Provider<LocalDraftStorage>((ref) {
  return createLocalDraftStorage();
});

final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final draftAutosaveDebounceProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 500),
);

/// Extra invalidator hooks notified when sensitive drafts/operations should be
/// halted (e.g. explicit logout or security revocation).
final localDraftSecurityResetCountProvider =
    NotifierProvider<_SecurityResetCounter, int>(_SecurityResetCounter.new);

class _SecurityResetCounter extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}

class LocalDraftIndexState {
  const LocalDraftIndexState({
    required this.envNamespace,
    this.activeUserId,
    this.activeRoleApiValue,
    this.drafts = const <LocalDraftRecord>[],
    this.isLoading = false,
    this.storageAvailable = true,
    this.storageWarning,
  });

  final String envNamespace;
  final int? activeUserId;
  final String? activeRoleApiValue;
  final List<LocalDraftRecord> drafts;
  final bool isLoading;
  final bool storageAvailable;
  final String? storageWarning;

  bool get isAuthenticated => activeUserId != null;

  int get unfinishedCount => drafts.length;

  int get ambiguousCount =>
      drafts.where((d) => d.hasAmbiguousOrPendingOperation).length;

  LocalDraftIndexState copyWith({
    String? envNamespace,
    int? activeUserId,
    bool clearUser = false,
    String? activeRoleApiValue,
    List<LocalDraftRecord>? drafts,
    bool? isLoading,
    bool? storageAvailable,
    String? storageWarning,
    bool clearWarning = false,
  }) {
    return LocalDraftIndexState(
      envNamespace: envNamespace ?? this.envNamespace,
      activeUserId: clearUser ? null : (activeUserId ?? this.activeUserId),
      activeRoleApiValue: clearUser
          ? null
          : (activeRoleApiValue ?? this.activeRoleApiValue),
      drafts: drafts ?? this.drafts,
      isLoading: isLoading ?? this.isLoading,
      storageAvailable: storageAvailable ?? this.storageAvailable,
      storageWarning: clearWarning
          ? null
          : (storageWarning ?? this.storageWarning),
    );
  }
}

class LocalDraftManager extends Notifier<LocalDraftIndexState> {
  @override
  LocalDraftIndexState build() {
    final config = ref.watch(appConfigProvider);
    final initialAuth = ref.read(authControllerProvider);

    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      unawaited(_handleAuthTransition(previous, next, config));
    });

    if (initialAuth is AuthAuthenticated) {
      Future.microtask(() {
        if (ref.mounted) {
          unawaited(refreshForAuthenticatedUser(initialAuth.user));
        }
      });
      return LocalDraftIndexState(
        envNamespace: config.envNamespace,
        activeUserId: initialAuth.user.id,
        activeRoleApiValue: initialAuth.user.role.apiValue,
        isLoading: true,
      );
    }

    return LocalDraftIndexState(envNamespace: config.envNamespace);
  }

  LocalDraftStorage get _storage => ref.read(localDraftStorageProvider);
  DateTime _now() => ref.read(clockProvider)();

  Future<void> _handleAuthTransition(
    AuthState? previous,
    AuthState next,
    AppConfig config,
  ) async {
    if (!ref.mounted) return;
    if (next is AuthAuthenticated) {
      await refreshForAuthenticatedUser(next.user);
      return;
    }

    if (next is AuthUnauthenticated) {
      final prevUser = previous is AuthAuthenticated ? previous.user : null;
      // Hide drafts immediately from UI before any storage I/O completes.
      state = LocalDraftIndexState(envNamespace: config.envNamespace);

      if ((next.isSessionReplaced || next.isAccountDisabled) &&
          prevUser != null) {
        ref.read(localDraftSecurityResetCountProvider.notifier).bump();
        try {
          await _storage.init();
          if (!ref.mounted) return;
          await _storage.deleteAllForUser(
            envNamespace: config.envNamespace,
            userId: prevUser.id,
          );
        } catch (_) {
          // Storage cleanup best effort; sensitive UI is already cleared.
        }
      }
      return;
    }

    state = LocalDraftIndexState(envNamespace: config.envNamespace);
  }

  /// Loads valid (non-expired, role-compatible) local drafts strictly scoped
  /// to the authenticated user and current environment namespace.
  Future<void> refreshForAuthenticatedUser(UserAccount user) async {
    if (!ref.mounted) return;
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated || auth.user.id != user.id) {
      state = LocalDraftIndexState(
        envNamespace: ref.read(appConfigProvider).envNamespace,
      );
      return;
    }

    final config = ref.read(appConfigProvider);
    final env = config.envNamespace;
    final now = _now();

    state = state.copyWith(
      envNamespace: env,
      activeUserId: user.id,
      activeRoleApiValue: user.role.apiValue,
      isLoading: true,
      clearWarning: true,
    );

    try {
      await _storage.init();
      await _storage.deleteExpired(now: now);
      final rawList = await _storage.listRecords(
        envNamespace: env,
        userId: user.id,
      );
      if (!ref.mounted) return;

      // Guard against stale async completion after user switched/logged out.
      final latestAuth = ref.read(authControllerProvider);
      if (latestAuth is! AuthAuthenticated || latestAuth.user.id != user.id) {
        state = LocalDraftIndexState(envNamespace: env);
        return;
      }

      final visible = <LocalDraftRecord>[];
      for (final record in rawList) {
        if (record.isExpiredAt(now)) {
          await _storage.deleteRecord(record.recordKey);
          if (!ref.mounted) return;
          continue;
        }
        if (!user.isAdministrator &&
            user.hasSalesAccess &&
            record.formType != DraftFormType.orderForm) {
          continue;
        }
        visible.add(record);
      }

      if (!ref.mounted) return;
      state = LocalDraftIndexState(
        envNamespace: env,
        activeUserId: user.id,
        activeRoleApiValue: user.role.apiValue,
        drafts: visible,
        isLoading: false,
        storageAvailable: true,
      );
    } on LocalDraftStorageException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        storageAvailable:
            error.kind != LocalDraftStorageFailureKind.unavailable,
        storageWarning: error.message,
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        storageAvailable: false,
        storageWarning: 'Penyimpanan draft lokal tidak dapat diakses.',
      );
    }
  }

  /// Purges all local drafts for the currently authenticated user upon
  /// explicit logout confirmation.
  Future<void> purgeCurrentUserDraftsOnExplicitLogout() async {
    final auth = ref.read(authControllerProvider);
    final config = ref.read(appConfigProvider);
    final userId = auth is AuthAuthenticated
        ? auth.user.id
        : state.activeUserId;
    ref.read(localDraftSecurityResetCountProvider.notifier).bump();
    state = LocalDraftIndexState(envNamespace: config.envNamespace);

    if (userId != null) {
      try {
        await _storage.init();
        await _storage.deleteAllForUser(
          envNamespace: config.envNamespace,
          userId: userId,
        );
      } catch (_) {
        // Best-effort purge; do not block user from signing out.
      }
    }
  }

  /// Persists or updates a local draft record for the active authenticated user.
  Future<LocalDraftRecord> saveDraft({
    required DraftFormType formType,
    int? resourceId,
    required String localDraftId,
    required Map<String, dynamic> fields,
    Map<String, dynamic>? versionSnapshot,
    PendingOperationRecord? pendingOperation,
    bool preserveExistingOperation = true,
    String? summaryTitle,
    int? expectedStoredRevision,
  }) async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated) {
      throw const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.unavailable,
        message: 'Sesi pengguna tidak aktif; draft tidak dapat disimpan.',
      );
    }

    final user = auth.user;
    final config = ref.read(appConfigProvider);
    final env = config.envNamespace;
    final monitor = ref.read(platformConnectionMonitorProvider);
    final now = _now();
    final expiresAt = now.add(config.localDraftTtl);

    final recordKey = LocalDraftRecord.buildRecordKey(
      envNamespace: env,
      userId: user.id,
      formType: formType,
      localDraftId: localDraftId,
      resourceId: resourceId,
    );

    await _storage.init();
    final existing = await _storage.getRecord(recordKey);
    final nextRevision = (existing?.localRevision ?? 0) + 1;

    final sanitizedFields = DraftSecuritySanitizer.sanitizeMap(
      fields,
      roleApiValue: user.role.apiValue,
    );
    final sanitizedSnapshot = versionSnapshot == null
        ? null
        : DraftSecuritySanitizer.sanitizeMap(
            versionSnapshot,
            roleApiValue: user.role.apiValue,
          );

    final effectivePendingOp =
        pendingOperation ??
        (preserveExistingOperation ? existing?.pendingOperation : null);

    final record = LocalDraftRecord(
      recordKey: recordKey,
      envNamespace: env,
      userId: user.id,
      roleApiValue: user.role.apiValue,
      formType: formType,
      resourceId: resourceId,
      localDraftId: localDraftId,
      tabInstanceId: monitor.tabInstanceId,
      localRevision: nextRevision,
      schemaVersion: currentDraftSchemaVersion,
      updatedAt: now,
      expiresAt: expiresAt,
      fields: sanitizedFields,
      versionSnapshot: sanitizedSnapshot,
      pendingOperation: effectivePendingOp,
      summaryTitle: summaryTitle,
    );

    await _storage.putRecord(
      record,
      expectedStoredRevision: expectedStoredRevision,
    );

    _upsertIndexRecord(record);
    return record;
  }

  Future<LocalDraftRecord?> findDraftForForm({
    required DraftFormType formType,
    int? resourceId,
    String? preferredLocalDraftId,
  }) async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated) return null;

    final config = ref.read(appConfigProvider);
    final now = _now();
    await _storage.init();
    await _storage.deleteExpired(now: now);

    if (preferredLocalDraftId != null && preferredLocalDraftId.isNotEmpty) {
      final exactKey = LocalDraftRecord.buildRecordKey(
        envNamespace: config.envNamespace,
        userId: auth.user.id,
        formType: formType,
        localDraftId: preferredLocalDraftId,
        resourceId: resourceId,
      );
      final exact = await _storage.getRecord(exactKey);
      if (exact != null && !exact.isExpiredAt(now)) {
        return exact;
      }
    }

    final list = await _storage.listRecords(
      envNamespace: config.envNamespace,
      userId: auth.user.id,
    );
    for (final candidate in list) {
      if (candidate.isExpiredAt(now)) continue;
      if (candidate.formType == formType &&
          candidate.resourceId == resourceId) {
        // For create forms without explicit draftId, prefer drafts created by
        // the current tab so concurrent tabs stay isolated.
        if (resourceId == null && preferredLocalDraftId == null) {
          final currentTab = ref
              .read(platformConnectionMonitorProvider)
              .tabInstanceId;
          if (candidate.tabInstanceId == currentTab) {
            return candidate;
          }
          continue;
        }
        return candidate;
      }
    }
    return null;
  }

  Future<void> deleteDraftByKey(String recordKey) async {
    try {
      await _storage.init();
      await _storage.deleteRecord(recordKey);
    } finally {
      state = state.copyWith(
        drafts: state.drafts
            .where((d) => d.recordKey != recordKey)
            .toList(growable: false),
      );
    }
  }

  Future<RecoveryLookupResult> lookupPendingOperation(
    LocalDraftRecord record,
  ) async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated || auth.user.id != record.userId) {
      throw StateError('Sesi pengguna tidak cocok dengan pemilik draft.');
    }
    final pending = record.pendingOperation;
    final opType = pending?.recoveryOperation;
    final key = pending?.idempotencyKey;
    if (opType == null || key == null || key.isEmpty) {
      throw StateError(
        'Operasi ini tidak memiliki idempotency_key untuk recovery lookup.',
      );
    }
    if (!opType.isAllowedForRole(auth.user.role)) {
      throw StateError(
        'Peran akun Anda tidak diizinkan memeriksa operasi ini.',
      );
    }

    final result = await ref
        .read(recoveryRepositoryProvider)
        .lookupOperation(operation: opType, idempotencyKey: key);

    final updatedOpStatus = switch (result.recoveryStatus) {
      RecoveryLookupStatus.succeeded =>
        PendingOperationStatus.succeededVerified,
      RecoveryLookupStatus.resourceDeleted =>
        PendingOperationStatus.resourceDeleted,
      RecoveryLookupStatus.expired => PendingOperationStatus.expired,
      RecoveryLookupStatus.unknown => PendingOperationStatus.unknown,
    };

    if (result.recoveryStatus != RecoveryLookupStatus.succeeded) {
      final updatedRecord = record.copyWith(
        pendingOperation: pending!.copyWith(
          status: updatedOpStatus,
          lastErrorMessage: switch (result.recoveryStatus) {
            RecoveryLookupStatus.resourceDeleted =>
              'Resource hasil operasi telah dihapus permanen di server. Jangan kirim ulang key lama.',
            RecoveryLookupStatus.expired =>
              'Jendela pemulihan idempotency telah kedaluwarsa. Periksa data terbaru di server sebelum mengirim operasi baru.',
            RecoveryLookupStatus.unknown =>
              'Key tidak ditemukan pada jendela pemulihan. Ini tidak membuktikan permintaan belum diproses; periksa daftar transaksi/data sebelum mengirim ulang.',
            RecoveryLookupStatus.succeeded => null,
          },
        ),
        updatedAt: _now(),
        localRevision: record.localRevision + 1,
      );
      try {
        await _storage.putRecord(updatedRecord);
        _upsertIndexRecord(updatedRecord);
      } catch (_) {}
    }

    return result;
  }

  void _upsertIndexRecord(LocalDraftRecord record) {
    final next = <LocalDraftRecord>[
      record,
      ...state.drafts.where((d) => d.recordKey != record.recordKey),
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    state = state.copyWith(
      drafts: next,
      storageAvailable: true,
      clearWarning: true,
    );
  }
}

final localDraftManagerProvider =
    NotifierProvider<LocalDraftManager, LocalDraftIndexState>(
      LocalDraftManager.new,
    );
