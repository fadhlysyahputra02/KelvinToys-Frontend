import 'platform_connection_monitor_stub.dart'
    if (dart.library.js_interop) 'platform_connection_monitor_web.dart'
    if (dart.library.io) 'platform_connection_monitor_io.dart';

/// Platform abstraction for passive browser/app connectivity hints and
/// per-tab identity on Web.
abstract interface class PlatformConnectionMonitor {
  bool get isBrowserOffline;
  Stream<bool> get onlineEvents;
  String get tabInstanceId;
  void dispose();
}

PlatformConnectionMonitor createPlatformConnectionMonitor() =>
    createConnectionMonitor();
