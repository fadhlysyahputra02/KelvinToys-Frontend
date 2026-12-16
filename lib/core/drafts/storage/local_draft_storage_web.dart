import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../local_draft_record.dart';
import 'local_draft_storage.dart';

LocalDraftStorage createPlatformDraftStorage() => _WebIndexedDbDraftStorage();

/// Browser IndexedDB implementation for local draft & operation recovery records.
///
/// Security notes:
/// - Does NOT use `localStorage` for drafts or tokens.
/// - Records contain only minimum non-secret business fields + operation keys
///   (never passwords, cookies, bearer tokens, or XSRF tokens).
/// - Client-side Web storage is accessible to same-origin scripts; XSS defense
///   relies on CSP, sanitization, and HttpOnly Sanctum session cookies rather
///   than client-held encryption keys stored alongside data.
class _WebIndexedDbDraftStorage implements LocalDraftStorage {
  static const String _dbName = 'kelvin_toys_local_drafts_v1';
  static const int _dbVersion = 1;
  static const String _storeName = 'draft_records';

  web.IDBDatabase? _db;
  Future<web.IDBDatabase>? _openingFuture;

  @override
  String get engineDescription => 'Web IndexedDB ($_dbName)';

  @override
  Future<void> init() async {
    await _ensureOpen();
  }

  Future<web.IDBDatabase> _ensureOpen() async {
    if (_db != null) return _db!;
    if (_openingFuture != null) return _openingFuture!;

    final future = _openDb();
    _openingFuture = future;
    try {
      final db = await future;
      _db = db;
      return db;
    } finally {
      _openingFuture = null;
    }
  }

  Future<web.IDBDatabase> _openDb() {
    final completer = Completer<web.IDBDatabase>();
    try {
      final rawIdb = (web.window as JSObject)['indexedDB'];
      if (rawIdb == null || rawIdb.isUndefinedOrNull) {
        completer.completeError(
          const LocalDraftStorageException(
            kind: LocalDraftStorageFailureKind.unavailable,
            message:
                'IndexedDB tidak tersedia pada browser atau mode privasi ini.',
          ),
        );
        return completer.future;
      }

      final idbFactory = web.window.indexedDB;
      final openReq = idbFactory.open(_dbName, _dbVersion);

      openReq.onupgradeneeded = ((web.IDBVersionChangeEvent _) {
        try {
          final db = openReq.result as web.IDBDatabase;
          if (!db.objectStoreNames.contains(_storeName)) {
            db.createObjectStore(
              _storeName,
              web.IDBObjectStoreParameters(keyPath: 'record_key'.toJS),
            );
          }
        } catch (err) {
          if (!completer.isCompleted) {
            completer.completeError(_mapDomError(err, isRead: false));
          }
        }
      }).toJS;

      openReq.onsuccess = ((web.Event _) {
        if (!completer.isCompleted) {
          completer.complete(openReq.result as web.IDBDatabase);
        }
      }).toJS;

      openReq.onerror = ((web.Event _) {
        if (!completer.isCompleted) {
          completer.completeError(_mapDomError(openReq.error, isRead: true));
        }
      }).toJS;

      openReq.onblocked = ((web.Event _) {
        if (!completer.isCompleted) {
          completer.completeError(
            const LocalDraftStorageException(
              kind: LocalDraftStorageFailureKind.unavailable,
              message:
                  'Penyimpanan browser sedang diblokir oleh tab lain. Tutup tab lama atau muat ulang.',
            ),
          );
        }
      }).toJS;
    } catch (err) {
      if (!completer.isCompleted) {
        completer.completeError(_mapDomError(err, isRead: true));
      }
    }
    return completer.future;
  }

  @override
  Future<void> putRecord(
    LocalDraftRecord record, {
    int? expectedStoredRevision,
  }) async {
    final db = await _ensureOpen();
    final completer = Completer<void>();

    try {
      final tx = db.transaction(_storeName.toJS, 'readwrite');
      final store = tx.objectStore(_storeName);

      tx.oncomplete = ((web.Event _) {
        if (!completer.isCompleted) completer.complete();
      }).toJS;
      tx.onerror = ((web.Event _) {
        if (!completer.isCompleted) {
          completer.completeError(_mapDomError(tx.error, isRead: false));
        }
      }).toJS;
      tx.onabort = ((web.Event _) {
        if (!completer.isCompleted) {
          completer.completeError(_mapDomError(tx.error, isRead: false));
        }
      }).toJS;

      void writeEntry() {
        final encoded = <String, dynamic>{
          'record_key': record.recordKey,
          'env_namespace': record.envNamespace,
          'user_id': record.userId,
          'local_revision': record.localRevision,
          'tab_instance_id': record.tabInstanceId,
          'expires_at_ms': record.expiresAt.millisecondsSinceEpoch,
          'payload_json': jsonEncode(record.toJson()),
        };
        store.put(encoded.jsify());
      }

      if (expectedStoredRevision != null) {
        final getReq = store.get(record.recordKey.toJS);
        getReq.onsuccess = ((web.Event _) {
          final existingParsed = _parseStoredEntry(getReq.result);
          if (existingParsed != null &&
              existingParsed.localRevision > expectedStoredRevision &&
              existingParsed.tabInstanceId != record.tabInstanceId) {
            if (!completer.isCompleted) {
              completer.completeError(
                const LocalDraftStorageException(
                  kind: LocalDraftStorageFailureKind.revisionConflict,
                  message:
                      'Draft ini sudah diperbarui di tab browser lain. Muat ulang sebelum menimpa.',
                ),
              );
            }
            try {
              tx.abort();
            } catch (_) {}
            return;
          }
          writeEntry();
        }).toJS;
      } else {
        writeEntry();
      }
    } catch (err) {
      if (!completer.isCompleted) {
        completer.completeError(_mapDomError(err, isRead: false));
      }
    }

    return completer.future;
  }

  @override
  Future<LocalDraftRecord?> getRecord(String recordKey) async {
    final db = await _ensureOpen();
    final completer = Completer<LocalDraftRecord?>();
    try {
      final tx = db.transaction(_storeName.toJS, 'readonly');
      final store = tx.objectStore(_storeName);
      final req = store.get(recordKey.toJS);
      req.onsuccess = ((web.Event _) {
        if (!completer.isCompleted) {
          completer.complete(_parseStoredEntry(req.result));
        }
      }).toJS;
      req.onerror = ((web.Event _) {
        if (!completer.isCompleted) {
          completer.completeError(_mapDomError(req.error, isRead: true));
        }
      }).toJS;
    } catch (err) {
      if (!completer.isCompleted) {
        completer.completeError(_mapDomError(err, isRead: true));
      }
    }
    return completer.future;
  }

  @override
  Future<List<LocalDraftRecord>> listRecords({
    required String envNamespace,
    required int userId,
  }) async {
    final db = await _ensureOpen();
    final rawRows = await _getAllRaw(db);
    final normalizedEnv = envNamespace.trim().toLowerCase();
    final results = <LocalDraftRecord>[];
    for (final raw in rawRows) {
      final parsed = _parseStoredEntry(raw);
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
    final db = await _ensureOpen();
    final completer = Completer<void>();
    try {
      final tx = db.transaction(_storeName.toJS, 'readwrite');
      final store = tx.objectStore(_storeName);
      store.delete(recordKey.toJS);
      tx.oncomplete = ((web.Event _) {
        if (!completer.isCompleted) completer.complete();
      }).toJS;
      tx.onerror = ((web.Event _) {
        if (!completer.isCompleted) {
          completer.completeError(_mapDomError(tx.error, isRead: false));
        }
      }).toJS;
    } catch (err) {
      if (!completer.isCompleted) {
        completer.completeError(_mapDomError(err, isRead: false));
      }
    }
    return completer.future;
  }

  @override
  Future<int> deleteAllForUser({
    required String envNamespace,
    required int userId,
  }) async {
    final db = await _ensureOpen();
    final rawRows = await _getAllRaw(db);
    final normalizedEnv = envNamespace.trim().toLowerCase();
    final keys = <String>[];
    for (final raw in rawRows) {
      final parsed = _parseStoredEntry(raw);
      if (parsed != null &&
          parsed.envNamespace == normalizedEnv &&
          parsed.userId == userId) {
        keys.add(parsed.recordKey);
      }
    }
    await _deleteKeys(db, keys);
    return keys.length;
  }

  @override
  Future<int> deleteExpired({required DateTime now}) async {
    final db = await _ensureOpen();
    final rawRows = await _getAllRaw(db);
    final keys = <String>[];
    for (final raw in rawRows) {
      final dartMap = _toDartMap(raw);
      if (dartMap == null) continue;
      final key = dartMap['record_key'];
      final parsed = _parseStoredEntry(raw);
      if (parsed == null || parsed.isExpiredAt(now)) {
        if (key is String && key.isNotEmpty) {
          keys.add(key);
        }
      }
    }
    await _deleteKeys(db, keys);
    return keys.length;
  }

  Future<List<JSAny?>> _getAllRaw(web.IDBDatabase db) {
    final completer = Completer<List<JSAny?>>();
    try {
      final tx = db.transaction(_storeName.toJS, 'readonly');
      final store = tx.objectStore(_storeName);
      final req = store.getAll();
      req.onsuccess = ((web.Event _) {
        if (completer.isCompleted) return;
        final result = req.result;
        if (result == null || result.isUndefinedOrNull) {
          completer.complete(const <JSAny?>[]);
          return;
        }
        final arr = result as JSArray<JSAny?>;
        completer.complete(arr.toDart);
      }).toJS;
      req.onerror = ((web.Event _) {
        if (!completer.isCompleted) {
          completer.completeError(_mapDomError(req.error, isRead: true));
        }
      }).toJS;
    } catch (err) {
      if (!completer.isCompleted) {
        completer.completeError(_mapDomError(err, isRead: true));
      }
    }
    return completer.future;
  }

  Future<void> _deleteKeys(web.IDBDatabase db, List<String> keys) {
    if (keys.isEmpty) return Future<void>.value();
    final completer = Completer<void>();
    try {
      final tx = db.transaction(_storeName.toJS, 'readwrite');
      final store = tx.objectStore(_storeName);
      for (final key in keys) {
        store.delete(key.toJS);
      }
      tx.oncomplete = ((web.Event _) {
        if (!completer.isCompleted) completer.complete();
      }).toJS;
      tx.onerror = ((web.Event _) {
        if (!completer.isCompleted) {
          completer.completeError(_mapDomError(tx.error, isRead: false));
        }
      }).toJS;
    } catch (err) {
      if (!completer.isCompleted) {
        completer.completeError(_mapDomError(err, isRead: false));
      }
    }
    return completer.future;
  }

  Map<String, dynamic>? _toDartMap(JSAny? raw) {
    if (raw == null || raw.isUndefinedOrNull) return null;
    try {
      final converted = raw.dartify();
      if (converted is Map) {
        return Map<String, dynamic>.from(converted);
      }
    } catch (_) {}
    return null;
  }

  LocalDraftRecord? _parseStoredEntry(JSAny? raw) {
    final map = _toDartMap(raw);
    if (map == null) return null;
    final payloadJson = map['payload_json'];
    if (payloadJson is String && payloadJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(payloadJson);
        return LocalDraftRecord.tryFromJson(decoded);
      } catch (_) {
        return null;
      }
    }
    return LocalDraftRecord.tryFromJson(map);
  }

  LocalDraftStorageException _mapDomError(
    Object? error, {
    required bool isRead,
  }) {
    final text = error?.toString() ?? '';
    final lower = text.toLowerCase();
    if (lower.contains('quotaexceeded') || lower.contains('quota')) {
      return const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.quotaExceeded,
        message: 'Kuota penyimpanan browser penuh.',
      );
    }
    if (lower.contains('securityerror') ||
        lower.contains('invalidstateerror') ||
        lower.contains('unknownerror')) {
      return const LocalDraftStorageException(
        kind: LocalDraftStorageFailureKind.unavailable,
        message:
            'Penyimpanan browser diblokir atau tidak tersedia (misal mode privasi).',
      );
    }
    return LocalDraftStorageException(
      kind: isRead
          ? LocalDraftStorageFailureKind.readFailed
          : LocalDraftStorageFailureKind.writeFailed,
      message: isRead
          ? 'Gagal membaca draft dari IndexedDB.'
          : 'Gagal menyimpan draft ke IndexedDB.',
    );
  }
}
