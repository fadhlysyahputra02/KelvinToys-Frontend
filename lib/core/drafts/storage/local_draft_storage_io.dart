import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../local_draft_record.dart';
import 'local_draft_storage.dart';

LocalDraftStorage createPlatformDraftStorage() {
  if (Platform.isAndroid) {
    return _AndroidKeystoreSqliteDraftStorage();
  }
  return MemoryLocalDraftStorage();
}

/// Android SQLite + Android Keystore AES-256-GCM local draft store.
///
/// The AES-256 master key lives exclusively inside AndroidKeyStore (hardware/OS
/// backed when available) and is NEVER stored in plaintext alongside SQLite.
class _AndroidKeystoreSqliteDraftStorage implements LocalDraftStorage {
  static const MethodChannel _channel = MethodChannel(
    'kelvin_toys/local_draft_db',
  );

  @override
  String get engineDescription => 'Android SQLite + Keystore AES-GCM';

  @override
  Future<void> init() async {
    try {
      await _channel.invokeMethod<void>('init');
    } on PlatformException catch (error) {
      throw _mapPlatformException(error, isRead: true);
    } on MissingPluginException {
      throw const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.unavailable,
        message: 'Plugin penyimpanan lokal Android belum siap.',
      );
    }
  }

  @override
  Future<void> putRecord(
    LocalDraftRecord record, {
    int? expectedStoredRevision,
  }) async {
    try {
      await _channel.invokeMethod<void>('putRecord', <String, dynamic>{
        'record_key': record.recordKey,
        'env_namespace': record.envNamespace,
        'user_id': record.userId,
        'local_revision': record.localRevision,
        'tab_instance_id': record.tabInstanceId,
        'expires_at_ms': record.expiresAt.millisecondsSinceEpoch,
        'updated_at_ms': record.updatedAt.millisecondsSinceEpoch,
        'expected_stored_revision': expectedStoredRevision,
        'payload_json': jsonEncode(record.toJson()),
      });
    } on PlatformException catch (error) {
      throw _mapPlatformException(error, isRead: false);
    } on MissingPluginException {
      throw const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.unavailable,
        message: 'Penyimpanan lokal Android tidak tersedia.',
      );
    }
  }

  @override
  Future<LocalDraftRecord?> getRecord(String recordKey) async {
    try {
      final rawJson = await _channel.invokeMethod<String>(
        'getRecord',
        <String, dynamic>{'record_key': recordKey},
      );
      if (rawJson == null || rawJson.trim().isEmpty) return null;
      return LocalDraftRecord.tryFromJson(jsonDecode(rawJson));
    } on PlatformException catch (error) {
      throw _mapPlatformException(error, isRead: true);
    } on MissingPluginException {
      throw const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.unavailable,
        message: 'Penyimpanan lokal Android tidak tersedia.',
      );
    }
  }

  @override
  Future<List<LocalDraftRecord>> listRecords({
    required String envNamespace,
    required int userId,
  }) async {
    try {
      final rawList = await _channel.invokeListMethod<String>(
        'listRecords',
        <String, dynamic>{
          'env_namespace': envNamespace.trim().toLowerCase(),
          'user_id': userId,
        },
      );
      final results = <LocalDraftRecord>[];
      for (final item in rawList ?? const <String>[]) {
        try {
          final parsed = LocalDraftRecord.tryFromJson(jsonDecode(item));
          if (parsed != null) results.add(parsed);
        } catch (_) {}
      }
      results.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return results;
    } on PlatformException catch (error) {
      throw _mapPlatformException(error, isRead: true);
    } on MissingPluginException {
      throw const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.unavailable,
        message: 'Penyimpanan lokal Android tidak tersedia.',
      );
    }
  }

  @override
  Future<void> deleteRecord(String recordKey) async {
    try {
      await _channel.invokeMethod<void>('deleteRecord', <String, dynamic>{
        'record_key': recordKey,
      });
    } on PlatformException catch (error) {
      throw _mapPlatformException(error, isRead: false);
    } on MissingPluginException {
      throw const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.unavailable,
        message: 'Penyimpanan lokal Android tidak tersedia.',
      );
    }
  }

  @override
  Future<int> deleteAllForUser({
    required String envNamespace,
    required int userId,
  }) async {
    try {
      final count = await _channel.invokeMethod<int>(
        'deleteAllForUser',
        <String, dynamic>{
          'env_namespace': envNamespace.trim().toLowerCase(),
          'user_id': userId,
        },
      );
      return count ?? 0;
    } on PlatformException catch (error) {
      throw _mapPlatformException(error, isRead: false);
    } on MissingPluginException {
      throw const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.unavailable,
        message: 'Penyimpanan lokal Android tidak tersedia.',
      );
    }
  }

  @override
  Future<int> deleteExpired({required DateTime now}) async {
    try {
      final count = await _channel.invokeMethod<int>(
        'deleteExpired',
        <String, dynamic>{'now_ms': now.millisecondsSinceEpoch},
      );
      return count ?? 0;
    } on PlatformException catch (error) {
      throw _mapPlatformException(error, isRead: false);
    } on MissingPluginException {
      throw const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.unavailable,
        message: 'Penyimpanan lokal Android tidak tersedia.',
      );
    }
  }

  LocalDraftStorageException _mapPlatformException(
    PlatformException error, {
    required bool isRead,
  }) {
    return switch (error.code) {
      'QUOTA_EXCEEDED' => LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.quotaExceeded,
        message: error.message ?? 'Ruang penyimpanan perangkat penuh.',
      ),
      'REVISION_CONFLICT' => LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.revisionConflict,
        message:
            error.message ?? 'Draft lokal telah diperbarui oleh sesi lain.',
      ),
      'UNAVAILABLE' => LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.unavailable,
        message:
            error.message ?? 'Penyimpanan terenkripsi Android tidak tersedia.',
      ),
      _ => LocalDraftStorageException(
        kind: isRead
            ? LocalDraftStorageFailureKind.readFailed
            : LocalDraftStorageFailureKind.writeFailed,
        message:
            error.message ??
            (isRead
                ? 'Gagal membaca draft lokal terenkripsi.'
                : 'Gagal menyimpan draft lokal terenkripsi.'),
      ),
    };
  }
}
