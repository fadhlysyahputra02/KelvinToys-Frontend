import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef LeaveGuardCallback = Future<bool> Function();

/// Coordinates unsaved-changes and temporary-hold release prompts across
/// shell navigation, back buttons, and route transitions.
class NavigationGuardRegistry {
  LeaveGuardCallback? _activeGuard;

  VoidCallback register(LeaveGuardCallback guard) {
    _activeGuard = guard;
    return () {
      if (identical(_activeGuard, guard)) {
        _activeGuard = null;
      }
    };
  }

  Future<bool> confirmCanLeave() async {
    final guard = _activeGuard;
    if (guard == null) return true;
    return guard();
  }
}

final navigationGuardRegistryProvider = Provider<NavigationGuardRegistry>((
  ref,
) {
  return NavigationGuardRegistry();
});
