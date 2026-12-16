import 'dart:async';

import '../../utils/idempotency_key.dart';
import 'platform_connection_monitor.dart';

PlatformConnectionMonitor createConnectionMonitor() =>
    _IoPlatformConnectionMonitor();

class _IoPlatformConnectionMonitor implements PlatformConnectionMonitor {
  _IoPlatformConnectionMonitor()
    : tabInstanceId = IdempotencyKey.generateUuidV4();

  final _controller = StreamController<bool>.broadcast();

  @override
  bool get isBrowserOffline => false;

  @override
  Stream<bool> get onlineEvents => _controller.stream;

  @override
  final String tabInstanceId;

  @override
  void dispose() {
    _controller.close();
  }
}
