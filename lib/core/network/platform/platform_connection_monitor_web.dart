import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../utils/idempotency_key.dart';
import 'platform_connection_monitor.dart';

PlatformConnectionMonitor createConnectionMonitor() =>
    _WebPlatformConnectionMonitor();

class _WebPlatformConnectionMonitor implements PlatformConnectionMonitor {
  _WebPlatformConnectionMonitor() : tabInstanceId = _resolveOrCreateTabId() {
    _onOnlineJs = ((web.Event _) {
      if (!_controller.isClosed) _controller.add(true);
    }).toJS;
    _onOfflineJs = ((web.Event _) {
      if (!_controller.isClosed) _controller.add(false);
    }).toJS;
    web.window.addEventListener('online', _onOnlineJs);
    web.window.addEventListener('offline', _onOfflineJs);
  }

  static const String _tabIdSessionKey = 'kelvin_toys_tab_instance_id';

  final _controller = StreamController<bool>.broadcast();
  late final web.EventListener _onOnlineJs;
  late final web.EventListener _onOfflineJs;

  static String _resolveOrCreateTabId() {
    // Only a random opaque per-tab identifier (never tokens/secrets/drafts) is
    // kept in sessionStorage so F5 refresh in the same tab keeps its identity
    // while another browser tab gets a distinct ID.
    try {
      final storage = web.window.sessionStorage;
      final existing = storage.getItem(_tabIdSessionKey);
      if (existing != null && existing.trim().isNotEmpty) {
        return existing.trim();
      }
      final created = IdempotencyKey.generateUuidV4();
      storage.setItem(_tabIdSessionKey, created);
      return created;
    } catch (_) {
      return IdempotencyKey.generateUuidV4();
    }
  }

  @override
  bool get isBrowserOffline {
    try {
      return !web.window.navigator.onLine;
    } catch (_) {
      return false;
    }
  }

  @override
  Stream<bool> get onlineEvents => _controller.stream;

  @override
  final String tabInstanceId;

  @override
  void dispose() {
    web.window.removeEventListener('online', _onOnlineJs);
    web.window.removeEventListener('offline', _onOfflineJs);
    _controller.close();
  }
}
