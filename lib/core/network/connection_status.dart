import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/connection/data/connection_repository.dart';
import '../realtime/reverb_client.dart';
import 'api_failure.dart';
import 'platform/platform_connection_monitor.dart';

enum ApiReachability { unknown, online, degraded, unreachable }

enum ApiOutcomeKind {
  success,
  httpResponseError,
  serverError,
  timeout,
  networkUnreachable,
}

class ApiNetworkOutcome {
  const ApiNetworkOutcome({required this.kind, this.message});

  final ApiOutcomeKind kind;
  final String? message;
}

enum ConnectionNoticeKind { disconnected, serviceDegraded, reconnected }

class ConnectionNoticeEvent {
  const ConnectionNoticeEvent({
    required this.kind,
    required this.message,
    required this.occurredAt,
  });

  final ConnectionNoticeKind kind;
  final String message;
  final DateTime occurredAt;
}

class ActiveFormSaveEntry {
  const ActiveFormSaveEntry({
    required this.hasDirtyChanges,
    required this.localSaveVerified,
    required this.localSaveFailed,
  });

  final bool hasDirtyChanges;
  final bool localSaveVerified;
  final bool localSaveFailed;
}

class ActiveFormSaveRegistry extends Notifier<Map<int, ActiveFormSaveEntry>> {
  @override
  Map<int, ActiveFormSaveEntry> build() => const <int, ActiveFormSaveEntry>{};

  void reportForm(int formId, ActiveFormSaveEntry entry) {
    final next = Map<int, ActiveFormSaveEntry>.from(state);
    next[formId] = entry;
    state = next;
  }

  void unregisterForm(int formId) {
    if (!state.containsKey(formId)) return;
    Future.microtask(() {
      if (!ref.mounted) return;
      if (!state.containsKey(formId)) return;
      final next = Map<int, ActiveFormSaveEntry>.from(state)..remove(formId);
      state = next;
    });
  }

  bool get hasVerifiedSavedDirtyForm {
    final dirty = state.values.where((e) => e.hasDirtyChanges).toList();
    if (dirty.isEmpty) return false;
    return dirty.every((e) => e.localSaveVerified && !e.localSaveFailed);
  }
}

final activeFormSaveRegistryProvider =
    NotifierProvider<ActiveFormSaveRegistry, Map<int, ActiveFormSaveEntry>>(
      ActiveFormSaveRegistry.new,
    );

final connectionClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

final connectionNoticeCooldownProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 6),
);

final connectionNoticeStreamProvider =
    Provider<StreamController<ConnectionNoticeEvent>>((ref) {
      final controller = StreamController<ConnectionNoticeEvent>.broadcast();
      ref.onDispose(controller.close);
      return controller;
    });

final apiNetworkOutcomeStreamProvider =
    Provider<StreamController<ApiNetworkOutcome>>((ref) {
      final controller = StreamController<ApiNetworkOutcome>.broadcast();
      ref.onDispose(controller.close);
      return controller;
    });

final platformConnectionMonitorProvider = Provider<PlatformConnectionMonitor>((
  ref,
) {
  final monitor = createPlatformConnectionMonitor();
  ref.onDispose(monitor.dispose);
  return monitor;
});

class AppConnectionStatus {
  const AppConnectionStatus({
    this.apiReachability = ApiReachability.unknown,
    this.realtimeState = ReverbConnectionState.disconnected,
    this.browserOfflineReported = false,
    this.isChecking = false,
    this.lastErrorMessage,
    this.lastCheckedAt,
  });

  final ApiReachability apiReachability;
  final ReverbConnectionState realtimeState;
  final bool browserOfflineReported;
  final bool isChecking;
  final String? lastErrorMessage;
  final DateTime? lastCheckedAt;

  bool get isApiUnknown => apiReachability == ApiReachability.unknown;
  bool get isApiOffline => apiReachability == ApiReachability.unreachable;
  bool get isApiDegraded => apiReachability == ApiReachability.degraded;
  bool get isApiHealthy => apiReachability == ApiReachability.online;

  bool get isRealtimeDisconnected =>
      realtimeState == ReverbConnectionState.disconnected ||
      realtimeState == ReverbConnectionState.error;

  bool get isRealtimeOnlyDisconnected =>
      (isApiHealthy || isApiUnknown) && isRealtimeDisconnected;

  String get statusLabel {
    return switch (apiReachability) {
      ApiReachability.unknown => 'Memeriksa koneksi',
      ApiReachability.unreachable => 'Koneksi terputus',
      ApiReachability.degraded => 'Layanan terganggu',
      ApiReachability.online =>
        isRealtimeDisconnected
            ? 'Pembaruan stok mungkin sedikit terlambat'
            : 'Online',
    };
  }

  String get compactStatusLabel {
    return switch (apiReachability) {
      ApiReachability.unknown => 'Memeriksa',
      ApiReachability.unreachable => 'Terputus',
      ApiReachability.degraded => 'Terganggu',
      ApiReachability.online =>
        isRealtimeDisconnected ? 'Pembaruan lambat' : 'Online',
    };
  }

  IconData get statusIcon {
    return switch (apiReachability) {
      ApiReachability.unknown => Icons.cloud_queue_outlined,
      ApiReachability.unreachable => Icons.cloud_off_outlined,
      ApiReachability.degraded => Icons.warning_amber_rounded,
      ApiReachability.online =>
        isRealtimeDisconnected
            ? Icons.sync_problem_outlined
            : Icons.cloud_done_outlined,
    };
  }

  AppConnectionStatus copyWith({
    ApiReachability? apiReachability,
    ReverbConnectionState? realtimeState,
    bool? browserOfflineReported,
    bool? isChecking,
    String? lastErrorMessage,
    bool clearErrorMessage = false,
    DateTime? lastCheckedAt,
  }) {
    return AppConnectionStatus(
      apiReachability: apiReachability ?? this.apiReachability,
      realtimeState: realtimeState ?? this.realtimeState,
      browserOfflineReported:
          browserOfflineReported ?? this.browserOfflineReported,
      isChecking: isChecking ?? this.isChecking,
      lastErrorMessage: clearErrorMessage
          ? null
          : (lastErrorMessage ?? this.lastErrorMessage),
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
    );
  }
}

class ConnectionStatusNotifier extends Notifier<AppConnectionStatus> {
  StreamSubscription<ApiNetworkOutcome>? _apiOutcomeSub;
  StreamSubscription<ReverbConnectionState>? _reverbSub;
  StreamSubscription<bool>? _browserOnlineSub;

  ConnectionNoticeKind? _lastNoticeKind;
  String? _lastNoticeMessage;
  DateTime? _lastNoticeAt;

  @override
  AppConnectionStatus build() {
    _apiOutcomeSub?.cancel();
    _reverbSub?.cancel();
    _browserOnlineSub?.cancel();

    final monitor = ref.watch(platformConnectionMonitorProvider);
    final apiOutcomes = ref.watch(apiNetworkOutcomeStreamProvider);
    final reverb = ref.watch(reverbClientProvider);

    _apiOutcomeSub = apiOutcomes.stream.listen(_handleApiOutcome);
    _reverbSub = reverb.connectionStateStream.listen((nextReverb) {
      if (!ref.mounted) return;
      state = state.copyWith(realtimeState: nextReverb);
    });
    _browserOnlineSub = monitor.onlineEvents.listen(_handleBrowserOnlineEvent);

    ref.onDispose(() {
      _apiOutcomeSub?.cancel();
      _reverbSub?.cancel();
      _browserOnlineSub?.cancel();
    });

    final initialOffline = monitor.isBrowserOffline;
    if (initialOffline) {
      Future.microtask(() {
        if (ref.mounted) {
          probeHealth();
        }
      });
    }

    // Start in unknown state so no false "Koneksi terputus" banner/snackbar
    // appears before actual connection evidence is obtained.
    return AppConnectionStatus(
      apiReachability: ApiReachability.unknown,
      realtimeState: reverb.currentState,
      browserOfflineReported: initialOffline,
    );
  }

  DateTime _now() => ref.read(connectionClockProvider)();

  void _transitionReachability({
    required ApiReachability nextReachability,
    String? errorMessage,
    bool clearErrorMessage = false,
  }) {
    if (!ref.mounted) return;
    final previous = state.apiReachability;

    state = state.copyWith(
      apiReachability: nextReachability,
      lastErrorMessage: errorMessage,
      clearErrorMessage: clearErrorMessage,
      lastCheckedAt: _now(),
    );

    if (previous == nextReachability) return;

    if (nextReachability == ApiReachability.unreachable) {
      final savedCleanly = ref
          .read(activeFormSaveRegistryProvider.notifier)
          .hasVerifiedSavedDirtyForm;
      _emitNotice(
        kind: ConnectionNoticeKind.disconnected,
        message: savedCleanly
            ? 'Koneksi terputus. Isian tersimpan di perangkat.'
            : 'Koneksi terputus.',
      );
      return;
    }

    if (nextReachability == ApiReachability.degraded) {
      _emitNotice(
        kind: ConnectionNoticeKind.serviceDegraded,
        message: 'Layanan sedang mengalami gangguan.',
      );
      return;
    }

    if (nextReachability == ApiReachability.online &&
        (previous == ApiReachability.unreachable ||
            previous == ApiReachability.degraded)) {
      _emitNotice(
        kind: ConnectionNoticeKind.reconnected,
        message: 'Koneksi kembali tersedia.',
      );
    }
  }

  void _emitNotice({
    required ConnectionNoticeKind kind,
    required String message,
  }) {
    final now = _now();
    final cooldown = ref.read(connectionNoticeCooldownProvider);
    if (_lastNoticeKind == kind &&
        _lastNoticeMessage == message &&
        _lastNoticeAt != null &&
        now.difference(_lastNoticeAt!) < cooldown) {
      return;
    }
    _lastNoticeKind = kind;
    _lastNoticeMessage = message;
    _lastNoticeAt = now;

    final stream = ref.read(connectionNoticeStreamProvider);
    if (!stream.isClosed) {
      stream.add(
        ConnectionNoticeEvent(kind: kind, message: message, occurredAt: now),
      );
    }
  }

  void _handleApiOutcome(ApiNetworkOutcome outcome) {
    if (!ref.mounted) return;
    switch (outcome.kind) {
      case ApiOutcomeKind.success:
      case ApiOutcomeKind.httpResponseError:
        // HTTP 401/403/404/409/422 mean the API server responded cleanly.
        _transitionReachability(
          nextReachability: ApiReachability.online,
          clearErrorMessage: true,
        );
      case ApiOutcomeKind.serverError:
      case ApiOutcomeKind.timeout:
        _transitionReachability(
          nextReachability: ApiReachability.degraded,
          errorMessage: outcome.message ?? 'Layanan sedang mengalami gangguan.',
        );
      case ApiOutcomeKind.networkUnreachable:
        _transitionReachability(
          nextReachability: ApiReachability.unreachable,
          errorMessage: outcome.message ?? 'Koneksi terputus.',
        );
    }
  }

  void _handleBrowserOnlineEvent(bool browserOnline) {
    if (!ref.mounted) return;
    if (!browserOnline) {
      state = state.copyWith(browserOfflineReported: true);
      _transitionReachability(
        nextReachability: ApiReachability.unreachable,
        errorMessage: 'Koneksi terputus.',
      );
      return;
    }

    // Active Wi-Fi/browser online is NOT sufficient to mark API healthy;
    // verify actual API reachability via /health first.
    state = state.copyWith(browserOfflineReported: false);
    Future.microtask(probeHealth);
  }

  /// Explicitly probes backend `/health` to confirm API reachability.
  Future<bool> probeHealth() async {
    if (!ref.mounted) return false;
    if (state.isChecking) return state.isApiHealthy;
    state = state.copyWith(isChecking: true);
    try {
      await ref.read(connectionRepositoryProvider).checkHealth();
      if (!ref.mounted) return true;
      state = state.copyWith(isChecking: false);
      _transitionReachability(
        nextReachability: ApiReachability.online,
        clearErrorMessage: true,
      );
      return true;
    } on NetworkConnectionFailure catch (failure) {
      if (!ref.mounted) return false;
      state = state.copyWith(isChecking: false);
      _transitionReachability(
        nextReachability: failure.isTimeout
            ? ApiReachability.degraded
            : ApiReachability.unreachable,
        errorMessage: failure.message,
      );
      return false;
    } on ServerErrorFailure catch (failure) {
      if (!ref.mounted) return false;
      state = state.copyWith(isChecking: false);
      _transitionReachability(
        nextReachability: ApiReachability.degraded,
        errorMessage: failure.message,
      );
      return false;
    } on ApiFailure catch (failure) {
      if (!ref.mounted) return false;
      // HTTP 4xx or config error: mark accordingly.
      final reachedServer = failure is! ConfigurationFailure;
      state = state.copyWith(isChecking: false);
      _transitionReachability(
        nextReachability: reachedServer
            ? ApiReachability.online
            : ApiReachability.unreachable,
        errorMessage: reachedServer ? null : failure.message,
        clearErrorMessage: reachedServer,
      );
      return reachedServer;
    } catch (_) {
      if (!ref.mounted) return false;
      state = state.copyWith(isChecking: false);
      _transitionReachability(
        nextReachability: ApiReachability.degraded,
        errorMessage: 'Layanan sedang mengalami gangguan.',
      );
      return false;
    }
  }
}

final connectionStatusProvider =
    NotifierProvider<ConnectionStatusNotifier, AppConnectionStatus>(
      ConnectionStatusNotifier.new,
    );
