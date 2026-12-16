import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/presentation/auth_controller.dart';
import '../config/app_config.dart';
import '../network/connection_status.dart';
import '../recovery/recovery_repository.dart';
import '../widgets/app_snackbar.dart';
import 'local_draft_manager.dart';
import 'local_draft_record.dart';
import 'storage/local_draft_storage.dart';

typedef DraftPayloadBuilder =
    ({
      Map<String, dynamic> fields,
      Map<String, dynamic>? versionSnapshot,
      String? summaryTitle,
    })
    Function();

enum LocalSaveIndicator { idle, saving, saved, failed, revisionConflict }

class SubmitPreparationResult {
  const SubmitPreparationResult._({
    required this.canProceed,
    this.blockedOffline = false,
    this.blockedMessage,
  });

  factory SubmitPreparationResult.proceed() =>
      const SubmitPreparationResult._(canProceed: true);

  factory SubmitPreparationResult.blockedOffline([
    String? message,
  ]) => SubmitPreparationResult._(
    canProceed: false,
    blockedOffline: true,
    blockedMessage:
        message ??
        'API tidak dapat dijangkau. Isian tetap dipertahankan di perangkat; '
            'periksa koneksi terlebih dahulu sebelum mengirim ke server.',
  );

  final bool canProceed;
  final bool blockedOffline;
  final String? blockedMessage;
}

/// Per-form coordinator for debounced local autosave, pre-submit flush,
/// offline guard, multi-tab revision check, snapshot revalidation, and
/// idempotent / manual recovery lookup.
class FormDraftCoordinator extends ChangeNotifier {
  FormDraftCoordinator({
    required ProviderContainer container,
    required this.formType,
    this.resourceId,
    String? preferredDraftId,
    String variantKey = 'default',
  }) : _container = container,
       _preferredDraftId = preferredDraftId {
    final tabId = _container
        .read(platformConnectionMonitorProvider)
        .tabInstanceId;
    _localDraftId = (preferredDraftId != null && preferredDraftId.isNotEmpty)
        ? preferredDraftId
        : (resourceId != null ? 'res-$resourceId' : 'new-$variantKey-$tabId');
    _securityResetSub = _container.listen<int>(
      localDraftSecurityResetCountProvider,
      (prev, next) {
        if (prev != next) {
          _handleSecurityReset();
        }
      },
    );
  }

  factory FormDraftCoordinator.of(
    BuildContext context, {
    required DraftFormType formType,
    int? resourceId,
    String? preferredDraftId,
    String variantKey = 'default',
  }) {
    return FormDraftCoordinator(
      container: ProviderScope.containerOf(context, listen: false),
      formType: formType,
      resourceId: resourceId,
      preferredDraftId: preferredDraftId,
      variantKey: variantKey,
    );
  }

  final ProviderContainer _container;
  final DraftFormType formType;
  final int? resourceId;
  final String? _preferredDraftId;
  late final String _localDraftId;
  late final ProviderSubscription<int> _securityResetSub;

  DraftPayloadBuilder? _payloadBuilder;
  Timer? _debounceTimer;
  bool _disposed = false;
  int? _ownerUserId;

  LocalDraftRecord? _activeRecord;
  LocalDraftRecord? _recoverablePromptRecord;
  bool _awaitingUserRestoreChoice = false;
  int? _expectedStoredRevision;

  LocalSaveIndicator _saveIndicator = LocalSaveIndicator.idle;
  String? _saveErrorMessage;
  bool _isRevisionConflict = false;
  DateTime? _lastSavedAt;

  List<String> _serverDriftWarnings = const <String>[];
  bool _serverDriftReviewed = false;
  bool _isLookingUpRecovery = false;
  RecoveryLookupResult? _lastRecoveryResult;
  String? _recoveryFeedbackMessage;

  LocalDraftRecord? get activeRecord => _activeRecord;
  LocalDraftRecord? get recoverablePromptRecord => _recoverablePromptRecord;
  bool get awaitingUserRestoreChoice => _awaitingUserRestoreChoice;
  LocalSaveIndicator get saveIndicator => _saveIndicator;
  String? get saveErrorMessage => _saveErrorMessage;
  bool get isRevisionConflict => _isRevisionConflict;
  bool get lastSaveSucceeded =>
      _saveIndicator == LocalSaveIndicator.saved && _activeRecord != null;
  DateTime? get lastSavedAt => _lastSavedAt;
  List<String> get serverDriftWarnings => _serverDriftWarnings;
  bool get hasUnreviewedServerDrift =>
      _serverDriftWarnings.isNotEmpty && !_serverDriftReviewed;
  bool get isLookingUpRecovery => _isLookingUpRecovery;
  RecoveryLookupResult? get lastRecoveryResult => _lastRecoveryResult;
  String? get recoveryFeedbackMessage => _recoveryFeedbackMessage;
  PendingOperationRecord? get pendingOperation =>
      (_recoverablePromptRecord ?? _activeRecord)?.pendingOperation;

  String get localDraftId => _localDraftId;

  void attachPayloadBuilder(DraftPayloadBuilder builder) {
    _payloadBuilder = builder;
  }

  void _syncActiveFormEntry({bool dirtyHint = false}) {
    if (_disposed) return;
    final hasDirty =
        dirtyHint ||
        _activeRecord != null ||
        _debounceTimer?.isActive == true ||
        _saveIndicator == LocalSaveIndicator.saving ||
        _saveIndicator == LocalSaveIndicator.saved ||
        _saveIndicator == LocalSaveIndicator.failed ||
        _saveIndicator == LocalSaveIndicator.revisionConflict;
    final isVerifiedSaved =
        !dirtyHint &&
        _debounceTimer?.isActive != true &&
        _saveIndicator == LocalSaveIndicator.saved &&
        _activeRecord != null;
    final isFailed =
        _saveIndicator == LocalSaveIndicator.failed ||
        _saveIndicator == LocalSaveIndicator.revisionConflict;

    _container
        .read(activeFormSaveRegistryProvider.notifier)
        .reportForm(
          identityHashCode(this),
          ActiveFormSaveEntry(
            hasDirtyChanges: hasDirty,
            localSaveVerified: isVerifiedSaved,
            localSaveFailed: isFailed,
          ),
        );
  }

  void _handleSecurityReset() {
    _debounceTimer?.cancel();
    _activeRecord = null;
    _recoverablePromptRecord = null;
    _awaitingUserRestoreChoice = false;
    _expectedStoredRevision = null;
    _saveIndicator = LocalSaveIndicator.idle;
    _saveErrorMessage = null;
    _serverDriftWarnings = const <String>[];
    _serverDriftReviewed = false;
    _lastRecoveryResult = null;
    _recoveryFeedbackMessage = null;
    _container
        .read(activeFormSaveRegistryProvider.notifier)
        .unregisterForm(identityHashCode(this));
    if (!_disposed) notifyListeners();
  }

  /// Checks indexed storage for an existing recoverable draft belonging to the
  /// current authenticated user & environment.
  Future<LocalDraftRecord?> checkForRecoverableDraft() async {
    final auth = _container.read(authControllerProvider);
    if (auth is! AuthAuthenticated) return null;
    _ownerUserId = auth.user.id;

    try {
      final found = await _container
          .read(localDraftManagerProvider.notifier)
          .findDraftForForm(
            formType: formType,
            resourceId: resourceId,
            preferredLocalDraftId:
                _preferredDraftId ??
                (resourceId == null ? _localDraftId : null),
          );
      if (_disposed) return null;
      if (found != null) {
        _recoverablePromptRecord = found;
        _activeRecord = found;
        _expectedStoredRevision = found.localRevision;
        _awaitingUserRestoreChoice = true;
        _lastSavedAt = found.updatedAt;
        notifyListeners();
      }
      return found;
    } on LocalDraftStorageException catch (err) {
      if (_disposed) return null;
      _saveIndicator = LocalSaveIndicator.failed;
      _saveErrorMessage = err.message;
      notifyListeners();
      return null;
    }
  }

  /// Accepts the recoverable draft so the UI can apply `fields` into
  /// controllers while keeping revision metadata intact.
  LocalDraftRecord? acceptRecoverableDraft() {
    final rec = _recoverablePromptRecord;
    if (rec == null) return null;
    _awaitingUserRestoreChoice = false;
    _activeRecord = rec;
    _expectedStoredRevision = rec.localRevision;
    _saveIndicator = LocalSaveIndicator.saved;
    _saveErrorMessage = null;
    _lastSavedAt = rec.updatedAt;
    notifyListeners();
    return rec;
  }

  /// Discards ONLY this form's recoverable/active draft record.
  Future<void> discardDraft() async {
    _debounceTimer?.cancel();
    final targetKey =
        _recoverablePromptRecord?.recordKey ?? _activeRecord?.recordKey;
    _recoverablePromptRecord = null;
    _awaitingUserRestoreChoice = false;
    _activeRecord = null;
    _expectedStoredRevision = null;
    _serverDriftWarnings = const <String>[];
    _serverDriftReviewed = false;
    _lastRecoveryResult = null;
    _recoveryFeedbackMessage = null;
    _saveIndicator = LocalSaveIndicator.idle;
    _saveErrorMessage = null;
    _container
        .read(activeFormSaveRegistryProvider.notifier)
        .unregisterForm(identityHashCode(this));

    if (targetKey != null) {
      await _container
          .read(localDraftManagerProvider.notifier)
          .deleteDraftByKey(targetKey);
    }
    if (!_disposed) notifyListeners();
  }

  /// Compares saved local version/price/cost/piecesPerBox snapshot against
  /// freshly fetched server snapshot and records user-facing drift warnings.
  void evaluateServerSnapshotDrift({
    required Map<String, dynamic>? savedSnapshot,
    required Map<String, dynamic> latestServerSnapshot,
  }) {
    if (savedSnapshot == null) {
      _serverDriftWarnings = const <String>[];
      _serverDriftReviewed = true;
      return;
    }

    final diffs = <String>[];
    void checkField(String key, String label) {
      final oldVal = savedSnapshot[key];
      final newVal = latestServerSnapshot[key];
      if (oldVal != null && newVal != null && '$oldVal' != '$newVal') {
        diffs.add('$label berubah di server ($oldVal → $newVal).');
      }
    }

    checkField('version', 'Versi data');
    checkField('selling_price_piece', 'Harga jual pcs');
    checkField('selling_price_box', 'Harga jual dus');
    checkField('latest_cost_piece', 'Modal terbaru pcs');
    checkField('pieces_per_box', 'Isi per dus');
    checkField('is_active', 'Status aktif');
    checkField('preview_fingerprint', 'Preview transaksi');

    _serverDriftWarnings = diffs;
    _serverDriftReviewed = diffs.isEmpty;
    if (!_disposed) notifyListeners();
  }

  void markServerDriftReviewed() {
    _serverDriftReviewed = true;
    if (!_disposed) notifyListeners();
  }

  /// Schedules debounced local autosave when user edits any protected field.
  void scheduleAutosave() {
    if (_disposed || _awaitingUserRestoreChoice) return;
    _debounceTimer?.cancel();
    _syncActiveFormEntry(dirtyHint: true);
    final delay = _container.read(draftAutosaveDebounceProvider);
    _debounceTimer = Timer(delay, () {
      if (!_disposed) {
        flushSaveNow();
      }
    });
  }

  Future<bool> flushSaveNow({bool allowOverwriteConflict = false}) async {
    _debounceTimer?.cancel();
    if (_disposed || _awaitingUserRestoreChoice) return false;
    final builder = _payloadBuilder;
    if (builder == null) return false;

    final auth = _container.read(authControllerProvider);
    if (auth is! AuthAuthenticated) return false;
    if (_ownerUserId != null && _ownerUserId != auth.user.id) {
      return false;
    }
    _ownerUserId = auth.user.id;

    final payload = builder();
    _saveIndicator = LocalSaveIndicator.saving;
    _saveErrorMessage = null;
    if (!_disposed) notifyListeners();

    try {
      final saved = await _container
          .read(localDraftManagerProvider.notifier)
          .saveDraft(
            formType: formType,
            resourceId: resourceId,
            localDraftId: _localDraftId,
            fields: payload.fields,
            versionSnapshot: payload.versionSnapshot,
            summaryTitle: payload.summaryTitle,
            expectedStoredRevision: allowOverwriteConflict
                ? null
                : _expectedStoredRevision,
          );
      if (_disposed) return true;
      _activeRecord = saved;
      _expectedStoredRevision = saved.localRevision;
      _lastSavedAt = saved.updatedAt;
      _saveIndicator = LocalSaveIndicator.saved;
      _saveErrorMessage = null;
      _isRevisionConflict = false;
      _syncActiveFormEntry();
      notifyListeners();
      return true;
    } on LocalDraftStorageException catch (err) {
      if (_disposed) return false;
      if (err.kind == LocalDraftStorageFailureKind.revisionConflict) {
        _saveIndicator = LocalSaveIndicator.revisionConflict;
        _isRevisionConflict = true;
      } else {
        _saveIndicator = LocalSaveIndicator.failed;
      }
      _saveErrorMessage = err.message;
      _syncActiveFormEntry();
      notifyListeners();
      return false;
    } catch (_) {
      if (_disposed) return false;
      _saveIndicator = LocalSaveIndicator.failed;
      _saveErrorMessage =
          'Isian belum tersimpan di perangkat. Jangan tutup halaman.';
      _syncActiveFormEntry();
      notifyListeners();
      return false;
    }
  }

  Future<LocalDraftRecord?> reloadNewestFromOtherTab() async {
    final config = _container.read(appConfigProvider);
    final auth = _container.read(authControllerProvider);
    final userId =
        _ownerUserId ?? (auth is AuthAuthenticated ? auth.user.id : 0);
    if (userId <= 0) return null;

    final key =
        _activeRecord?.recordKey ??
        LocalDraftRecord.buildRecordKey(
          envNamespace: config.envNamespace,
          userId: userId,
          formType: formType,
          localDraftId: _localDraftId,
          resourceId: resourceId,
        );
    try {
      final storage = _container.read(localDraftStorageProvider);
      await storage.init();
      final latest = await storage.getRecord(key);
      if (_disposed || latest == null) return null;
      _activeRecord = latest;
      _recoverablePromptRecord = latest;
      _expectedStoredRevision = latest.localRevision;
      _isRevisionConflict = false;
      _saveIndicator = LocalSaveIndicator.saved;
      _saveErrorMessage = null;
      notifyListeners();
      return latest;
    } catch (_) {
      return null;
    }
  }

  /// Flushes local draft, enforces online guard, and persists canonical
  /// operation identity + payload fingerprint BEFORE firing a network mutation.
  Future<SubmitPreparationResult> prepareMutation({
    required String operationName,
    required bool supportsRecoveryLookup,
    required bool supportsSafeIdempotentReplay,
    String? idempotencyKey,
    required Map<String, dynamic> canonicalPayload,
    int? resourceVersionAtAttempt,
    bool cashOrRefundHandedOverFlag = false,
  }) async {
    _debounceTimer?.cancel();

    final auth = _container.read(authControllerProvider);
    if (auth is! AuthAuthenticated) {
      return SubmitPreparationResult.blockedOffline(
        'Sesi login tidak aktif. Silakan masuk kembali sebelum mengirim.',
      );
    }
    if (_ownerUserId != null && _ownerUserId != auth.user.id) {
      return SubmitPreparationResult.blockedOffline(
        'Draft ini bukan milik sesi pengguna aktif.',
      );
    }

    final conn = _container.read(connectionStatusProvider);
    if (conn.isApiOffline) {
      final saved = await flushSaveNow();
      final msg = saved
          ? 'Koneksi terputus. Isian tersimpan di perangkat. Menunggu koneksi untuk menyimpan.'
          : 'Koneksi terputus. Menunggu koneksi untuk menyimpan.';
      AppSnackBar.showWarning(
        msg,
        dedupeKey: 'offline-submit:${formType.storageKey}',
        cooldown: _container.read(connectionNoticeCooldownProvider),
        icon: Icons.cloud_off_outlined,
      );
      return SubmitPreparationResult.blockedOffline(msg);
    }

    final payload = _payloadBuilder?.call();
    final fingerprint = DraftSecuritySanitizer.canonicalFingerprint(
      canonicalPayload,
    );
    final op = PendingOperationRecord(
      operationName: operationName,
      supportsRecoveryLookup: supportsRecoveryLookup,
      supportsSafeIdempotentReplay: supportsSafeIdempotentReplay,
      idempotencyKey: idempotencyKey,
      payloadFingerprint: fingerprint,
      canonicalPayload: canonicalPayload,
      status: PendingOperationStatus.readyToSubmit,
      attemptedAt: _container.read(clockProvider)(),
      resourceVersionAtAttempt: resourceVersionAtAttempt,
      cashOrRefundHandedOverFlag: cashOrRefundHandedOverFlag,
    );

    try {
      final saved = await _container
          .read(localDraftManagerProvider.notifier)
          .saveDraft(
            formType: formType,
            resourceId: resourceId,
            localDraftId: _localDraftId,
            fields: payload?.fields ?? _activeRecord?.fields ?? const {},
            versionSnapshot:
                payload?.versionSnapshot ?? _activeRecord?.versionSnapshot,
            pendingOperation: op,
            preserveExistingOperation: false,
            summaryTitle: payload?.summaryTitle ?? _activeRecord?.summaryTitle,
            expectedStoredRevision: null,
          );
      if (!_disposed) {
        _activeRecord = saved;
        _expectedStoredRevision = saved.localRevision;
        _lastSavedAt = saved.updatedAt;
        _saveIndicator = LocalSaveIndicator.saved;
        notifyListeners();
      }
    } on LocalDraftStorageException catch (err) {
      if (!_disposed) {
        _saveIndicator = LocalSaveIndicator.failed;
        _saveErrorMessage = err.message;
        notifyListeners();
      }
    }

    return SubmitPreparationResult.proceed();
  }

  /// Marks the in-flight operation as ambiguous ("Hasil belum dapat
  /// dipastikan") while preserving the exact idempotencyKey and payload.
  Future<void> markMutationAmbiguous({
    String? errorMessage,
    bool? cashOrRefundHandedOverFlag,
  }) async {
    final rec = _activeRecord;
    final op = rec?.pendingOperation;
    if (rec == null || op == null) return;
    final updatedOp = op.copyWith(
      status: PendingOperationStatus.ambiguous,
      attemptedAt: _container.read(clockProvider)(),
      lastErrorMessage: errorMessage ?? 'Hasil belum dapat dipastikan.',
      cashOrRefundHandedOverFlag:
          cashOrRefundHandedOverFlag ?? op.cashOrRefundHandedOverFlag,
    );
    try {
      final saved = await _container
          .read(localDraftManagerProvider.notifier)
          .saveDraft(
            formType: formType,
            resourceId: resourceId,
            localDraftId: _localDraftId,
            fields: rec.fields,
            versionSnapshot: rec.versionSnapshot,
            pendingOperation: updatedOp,
            preserveExistingOperation: false,
            summaryTitle: rec.summaryTitle,
          );
      if (!_disposed) {
        _activeRecord = saved;
        _expectedStoredRevision = saved.localRevision;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> markMutationRejected(String message) async {
    final rec = _activeRecord;
    final op = rec?.pendingOperation;
    if (rec == null || op == null) return;
    final updatedOp = op.copyWith(
      status: PendingOperationStatus.rejected,
      lastErrorMessage: message,
    );
    try {
      final saved = await _container
          .read(localDraftManagerProvider.notifier)
          .saveDraft(
            formType: formType,
            resourceId: resourceId,
            localDraftId: _localDraftId,
            fields: rec.fields,
            versionSnapshot: rec.versionSnapshot,
            pendingOperation: updatedOp,
            preserveExistingOperation: false,
            summaryTitle: rec.summaryTitle,
          );
      if (!_disposed) {
        _activeRecord = saved;
        _expectedStoredRevision = saved.localRevision;
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Deletes ONLY this form's local draft record after backend confirmation.
  Future<void> markSubmitSucceededAndClearDraft() async {
    _debounceTimer?.cancel();
    final key = _activeRecord?.recordKey ?? _recoverablePromptRecord?.recordKey;
    _activeRecord = null;
    _recoverablePromptRecord = null;
    _awaitingUserRestoreChoice = false;
    _expectedStoredRevision = null;
    _lastRecoveryResult = null;
    _recoveryFeedbackMessage = null;
    _saveIndicator = LocalSaveIndicator.idle;
    _saveErrorMessage = null;
    _container
        .read(activeFormSaveRegistryProvider.notifier)
        .unregisterForm(identityHashCode(this));
    if (key != null) {
      await _container
          .read(localDraftManagerProvider.notifier)
          .deleteDraftByKey(key);
    }
    if (!_disposed) notifyListeners();
  }

  /// Queries `GET /api/v1/recovery/operations` ONLY upon explicit user action.
  Future<RecoveryLookupResult?> runRecoveryLookup() async {
    final rec = _activeRecord ?? _recoverablePromptRecord;
    final op = rec?.pendingOperation;
    if (rec == null ||
        op == null ||
        !op.supportsRecoveryLookup ||
        op.idempotencyKey == null) {
      return null;
    }

    if (_isLookingUpRecovery) return null;
    _isLookingUpRecovery = true;
    _recoveryFeedbackMessage = null;
    notifyListeners();

    try {
      final result = await _container
          .read(localDraftManagerProvider.notifier)
          .lookupPendingOperation(rec);
      if (_disposed) return result;
      _lastRecoveryResult = result;
      _isLookingUpRecovery = false;
      _recoveryFeedbackMessage = switch (result.recoveryStatus) {
        RecoveryLookupStatus.succeeded =>
          'Operasi sudah berhasil diproses dan tersimpan di server.',
        RecoveryLookupStatus.resourceDeleted =>
          'Resource hasil operasi ini telah dihapus permanen oleh admin. Jangan replay key lama.',
        RecoveryLookupStatus.expired =>
          'Jendela pemulihan idempotency telah kedaluwarsa. Periksa daftar data terbaru sebelum mengirim operasi baru.',
        RecoveryLookupStatus.unknown =>
          'Hasil belum dapat dipastikan: key tidak ditemukan di server. Ini belum membuktikan permintaan gagal.',
      };
      final updatedFromIndex = _container
          .read(localDraftManagerProvider)
          .drafts
          .where((d) => d.recordKey == rec.recordKey)
          .firstOrNull;
      if (updatedFromIndex != null) {
        _activeRecord = updatedFromIndex;
      }
      notifyListeners();
      return result;
    } catch (err) {
      if (!_disposed) {
        _isLookingUpRecovery = false;
        _recoveryFeedbackMessage = err.toString();
        notifyListeners();
      }
      return null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    final id = identityHashCode(this);
    Future.microtask(() {
      try {
        _container
            .read(activeFormSaveRegistryProvider.notifier)
            .unregisterForm(id);
      } catch (_) {
        // Container may already be disposed in tests.
      }
    });
    _securityResetSub.close();
    super.dispose();
  }
}
