import 'dart:collection';

import '../local_draft_record.dart';

enum LocalDraftStorageFailureKind {
  unavailable,
  quotaExceeded,
  revisionConflict,
  readFailed,
  writeFailed,
}

class LocalDraftStorageException implements Exception {
  const LocalDraftStorageException({required this.kind, required this.message});

  final LocalDraftStorageFailureKind kind;
  final String message;

  @override
  String toString() => 'LocalDraftStorageException($kind): $message';
}

/// Cross-platform structured draft storage contract.
///
/// Implementations:
/// - Web: browser IndexedDB (`local_draft_storage_web.dart`)
/// - Android: SQLite + Android Keystore AES-256-GCM (`local_draft_storage_io.dart`)
/// - Tests / VM fallback: `MemoryLocalDraftStorage`
abstract interface class LocalDraftStorage {
  String get engineDescription;

  Future<void> init();

  /// Inserts or replaces [record]. If [expectedStoredRevision] is provided and
  /// an existing record has a higher `localRevision`, throws
  /// [LocalDraftStorageException] with [LocalDraftStorageFailureKind.revisionConflict]
  /// so another tab cannot silently clobber newer edits.
  Future<void> putRecord(
    LocalDraftRecord record, {
    int? expectedStoredRevision,
  });

  Future<LocalDraftRecord?> getRecord(String recordKey);

  Future<List<LocalDraftRecord>> listRecords({
    required String envNamespace,
    required int userId,
  });

  Future<void> deleteRecord(String recordKey);

  Future<int> deleteAllForUser({
    required String envNamespace,
    required int userId,
  });

  Future<int> deleteExpired({required DateTime now});
}

/// Deterministic in-memory [LocalDraftStorage] supporting shared backing maps
/// (to simulate app restarts) and failure injection for automated tests.
class MemoryLocalDraftStorage implements LocalDraftStorage {
  MemoryLocalDraftStorage({Map<String, Map<String, dynamic>>? backingMap})
    : _records = backingMap ?? HashMap<String, Map<String, dynamic>>();

  final Map<String, Map<String, dynamic>> _records;

  bool simulateUnavailable = false;
  bool simulateQuotaExceeded = false;
  bool simulateReadFailure = false;
  bool simulateWriteFailure = false;

  @override
  String get engineDescription => 'In-Memory Store (VM/Test)';

  Map<String, Map<String, dynamic>> get rawRecordsView =>
      UnmodifiableMapView<String, Map<String, dynamic>>(_records);

  void _checkAvailable() {
    if (simulateUnavailable) {
      throw const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.unavailable,
        message: 'Penyimpanan lokal tidak tersedia pada perangkat ini.',
      );
    }
  }

  @override
  Future<void> init() async {
    _checkAvailable();
  }

  @override
  Future<void> putRecord(
    LocalDraftRecord record, {
    int? expectedStoredRevision,
  }) async {
    _checkAvailable();
    if (simulateQuotaExceeded) {
      throw const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.quotaExceeded,
        message: 'Kuota penyimpanan lokal penuh.',
      );
    }
    if (simulateWriteFailure) {
      throw const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.writeFailed,
        message: 'Gagal menulis draft ke penyimpanan lokal.',
      );
    }

    final existingRaw = _records[record.recordKey];
    if (existingRaw != null && expectedStoredRevision != null) {
      final existing = LocalDraftRecord.tryFromJson(existingRaw);
      if (existing != null &&
          existing.localRevision > expectedStoredRevision &&
          existing.tabInstanceId != record.tabInstanceId) {
        throw const LocalDraftStorageException(
          kind: LocalDraftStorageFailureKind.revisionConflict,
          message:
              'Draft ini telah diubah dari tab atau sesi lain dengan revisi lebih baru.',
        );
      }
    }

    _records[record.recordKey] = record.toJson();
  }

  @override
  Future<LocalDraftRecord?> getRecord(String recordKey) async {
    _checkAvailable();
    if (simulateReadFailure) {
      throw const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.readFailed,
        message: 'Gagal membaca draft lokal.',
      );
    }
    final raw = _records[recordKey];
    if (raw == null) return null;
    return LocalDraftRecord.tryFromJson(raw);
  }

  @override
  Future<List<LocalDraftRecord>> listRecords({
    required String envNamespace,
    required int userId,
  }) async {
    _checkAvailable();
    if (simulateReadFailure) {
      throw const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.readFailed,
        message: 'Gagal memuat daftar draft lokal.',
      );
    }
    final normalizedEnv = envNamespace.trim().toLowerCase();
    final results = <LocalDraftRecord>[];
    for (final raw in _records.values) {
      final parsed = LocalDraftRecord.tryFromJson(raw);
      if (parsed != null &&
          parsed.envNamespace == normalizedEnv &&
          parsed.userId == userId) {
        results.add(parsed);
      }
    }
    results.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return results;
  }

  @override
  Future<void> deleteRecord(String recordKey) async {
    _checkAvailable();
    _records.remove(recordKey);
  }

  @override
  Future<int> deleteAllForUser({
    required String envNamespace,
    required int userId,
  }) async {
    _checkAvailable();
    final normalizedEnv = envNamespace.trim().toLowerCase();
    final keysToRemove = <String>[];
    for (final entry in _records.entries) {
      final parsed = LocalDraftRecord.tryFromJson(entry.value);
      if (parsed == null ||
          (parsed.envNamespace == normalizedEnv && parsed.userId == userId)) {
        if (parsed != null) keysToRemove.add(entry.key);
      }
    }
    for (final key in keysToRemove) {
      _records.remove(key);
    }
    return keysToRemove.length;
  }

  @override
  Future<int> deleteExpired({required DateTime now}) async {
    _checkAvailable();
    final keysToRemove = <String>[];
    for (final entry in _records.entries) {
      final parsed = LocalDraftRecord.tryFromJson(entry.value);
      if (parsed == null || parsed.isExpiredAt(now)) {
        keysToRemove.add(entry.key);
      }
    }
    for (final key in keysToRemove) {
      _records.remove(key);
    }
    return keysToRemove.length;
  }
}
