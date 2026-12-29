import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../features/auth/presentation/auth_controller.dart';
import '../../features/notifications/domain/app_notification.dart';
import '../config/app_config.dart';
import '../network/api_client.dart';
import '../network/api_failure.dart';

enum ReverbConnectionState {
  disabled,
  disconnected,
  connecting,
  connected,
  error,
}

class InventoryAvailabilityEvent {
  const InventoryAvailabilityEvent({
    required this.productId,
    required this.inventoryRevision,
    required this.reason,
    this.serverTime,
  });

  final int productId;
  final int inventoryRevision;
  final String reason;
  final DateTime? serverTime;

  static InventoryAvailabilityEvent? tryFromPusherData(dynamic rawData) {
    dynamic decoded = rawData;
    if (rawData is String) {
      try {
        decoded = jsonDecode(rawData);
      } catch (_) {
        return null;
      }
    }
    if (decoded is! Map<String, dynamic>) return null;
    final productId = decoded['product_id'];
    final rev = decoded['inventory_revision'];
    final reason = decoded['reason'];
    if (productId is! int || rev is! int) return null;
    return InventoryAvailabilityEvent(
      productId: productId,
      inventoryRevision: rev,
      reason: reason is String ? reason.trim() : 'unknown',
      serverTime: decoded['server_time'] is String
          ? DateTime.tryParse((decoded['server_time'] as String).trim())
          : null,
    );
  }
}

/// Event broadcast `notification.created` pada channel privat per pengguna.
class NotificationCreatedEvent {
  const NotificationCreatedEvent({
    required this.notification,
    this.unreadCount,
  });

  final AppNotification notification;

  /// Jumlah belum dibaca menurut server, bila disertakan pada payload.
  final int? unreadCount;

  static NotificationCreatedEvent? tryFromPusherData(dynamic rawData) {
    dynamic decoded = rawData;
    if (rawData is String) {
      try {
        decoded = jsonDecode(rawData);
      } catch (_) {
        return null;
      }
    }
    if (decoded is! Map<String, dynamic>) return null;

    // Payload kontrak: field item notifikasi + unread_count. Toleran juga
    // terhadap bentuk bersarang {notification: {...}} / {item: {...}}.
    Map<String, dynamic> itemJson = decoded;
    final nested = decoded['notification'] ?? decoded['item'];
    if (nested is Map<String, dynamic>) {
      itemJson = nested;
    }

    final notification = AppNotification.tryFromJson(itemJson);
    if (notification == null) return null;

    final rawCount = decoded['unread_count'] ?? itemJson['unread_count'];
    final unreadCount = rawCount is int
        ? rawCount
        : (rawCount is num
              ? rawCount.toInt()
              : (rawCount is String ? int.tryParse(rawCount.trim()) : null));

    return NotificationCreatedEvent(
      notification: notification,
      unreadCount: unreadCount,
    );
  }
}

abstract interface class ReverbClient {
  static String inventoryUpdatesChannel(int storeId) =>
      'private-store.$storeId.inventory.updates';

  static String productChannel(int storeId, int productId) =>
      'private-store.$storeId.inventory.product.$productId';

  static String userNotificationsChannel(int userId) =>
      'private-user.$userId.notifications';

  ReverbConnectionState get currentState;
  String? get lastError;
  Stream<ReverbConnectionState> get connectionStateStream;
  Stream<InventoryAvailabilityEvent> get availabilityEvents;
  Stream<NotificationCreatedEvent> get notificationEvents;

  Future<void> connect();
  Future<void> disconnect();
  Future<void> subscribe(String channel);
  Future<void> unsubscribe(String channel);
  void dispose();
}

typedef WebSocketChannelFactory = WebSocketChannel Function(Uri uri);

class WebSocketReverbClient implements ReverbClient {
  WebSocketReverbClient({
    required AppConfig config,
    required ApiClient apiClient,
    WebSocketChannelFactory? channelFactory,
    int? storeId,
    int? userId,
  }) : _config = config,
       _apiClient = apiClient,
       _channelFactory = channelFactory ?? WebSocketChannel.connect,
       _storeId = storeId,
       _userId = userId;

  final AppConfig _config;
  final int? _storeId;
  final int? _userId;
  final ApiClient _apiClient;
  final WebSocketChannelFactory _channelFactory;

  final _stateController = StreamController<ReverbConnectionState>.broadcast();
  final _eventsController =
      StreamController<InventoryAvailabilityEvent>.broadcast();
  final _notificationEventsController =
      StreamController<NotificationCreatedEvent>.broadcast();

  ReverbConnectionState _state = ReverbConnectionState.disconnected;
  String? _lastError;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  String? _socketId;
  bool _shouldStayConnected = false;
  bool _disposed = false;

  /// Key Reverb terbaru hasil `GET /realtime-config`; dipakai lagi sebagai
  /// cadangan reconnect bila endpoint sesaat tidak terjangkau.
  String? _cachedReverbAppKey;
  int _reconnectAttempt = 0;
  int _generation = 0;
  late final Set<String> _desiredChannels = <String>{
    if (_storeId != null) ReverbClient.inventoryUpdatesChannel(_storeId),
    if (_userId != null) ReverbClient.userNotificationsChannel(_userId),
  };
  final Set<String> _subscribedChannels = <String>{};

  bool get _hasAnyReverbKey =>
      _config.hasReverbConfig || (_cachedReverbAppKey?.isNotEmpty ?? false);

  @override
  ReverbConnectionState get currentState =>
      _hasAnyReverbKey ? _state : ReverbConnectionState.disabled;

  @override
  String? get lastError => _lastError;

  @override
  Stream<ReverbConnectionState> get connectionStateStream =>
      _stateController.stream;

  @override
  Stream<InventoryAvailabilityEvent> get availabilityEvents =>
      _eventsController.stream;

  @override
  Stream<NotificationCreatedEvent> get notificationEvents =>
      _notificationEventsController.stream;

  void _setState(ReverbConnectionState next) {
    if (_disposed || _state == next) return;
    _state = next;
    _stateController.add(next);
  }

  /// Ambil key Reverb terbaru dari server agar pindah server/ganti key
  /// tidak membuat WebSocket ditolak key tertanam yang sudah basi.
  /// Kegagalan endpoint (belum ter-deploy, jaringan, format tak dikenal)
  /// tidak fatal: pakai key hasil fetch sebelumnya, lalu key tertanam.
  Future<String> _resolveReverbAppKey() async {
    try {
      final response = await _apiClient.get(
        '/realtime-config',
        notifyAuthFailure: false,
      );
      final key = _parseReverbAppKey(response);
      if (key != null) {
        _cachedReverbAppKey = key;
        return key;
      }
    } catch (_) {
      // Fallback di bawah; polling notifikasi tetap jalan.
    }
    return _cachedReverbAppKey ?? _config.reverbAppKey;
  }

  static String? _parseReverbAppKey(dynamic response) {
    if (response is! Map<String, dynamic>) return null;
    final data = response['data'];
    final raw = data is Map<String, dynamic>
        ? data['reverb_app_key']
        : response['reverb_app_key'];
    if (raw is! String) return null;
    final key = raw.trim();
    return key.isEmpty ? null : key;
  }

  @override
  Future<void> connect() async {
    if (_disposed) return;
    if (!_config.isValid) {
      _setState(ReverbConnectionState.disabled);
      return;
    }
    if (_state == ReverbConnectionState.connecting ||
        _state == ReverbConnectionState.connected) {
      return;
    }

    _shouldStayConnected = true;
    _lastError = null;
    _reconnectTimer?.cancel();
    final generation = ++_generation;
    _setState(ReverbConnectionState.connecting);

    final appKey = await _resolveReverbAppKey();
    // Logout/disconnect/dispose saat fetch berjalan membatalkan connect ini.
    if (_disposed || generation != _generation || !_shouldStayConnected) {
      return;
    }
    final wsUri = _config.reverbWebSocketUriWithKey(appKey);
    if (wsUri == null) {
      _shouldStayConnected = false;
      _setState(ReverbConnectionState.disabled);
      return;
    }

    try {
      final channel = _channelFactory(wsUri);
      _channel = channel;
      unawaited(
        channel.ready.catchError((Object error, StackTrace _) {
          _handleDisconnect(
            isError: true,
            generation: generation,
            error: error,
          );
        }),
      );
      _subscription = channel.stream.listen(
        _handleMessage,
        onError: (Object error) => _handleDisconnect(
          isError: true,
          generation: generation,
          error: error,
        ),
        onDone: () => _handleDisconnect(isError: false, generation: generation),
        cancelOnError: true,
      );
    } catch (error) {
      _handleDisconnect(isError: true, generation: generation, error: error);
    }
  }

  Future<void> _handleMessage(dynamic raw) async {
    if (_disposed || raw is! String) return;
    Map<String, dynamic> msg;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      msg = decoded;
    } catch (_) {
      return;
    }

    final eventName = msg['event'];
    if (eventName == 'pusher:connection_established') {
      dynamic data = msg['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {
          data = null;
        }
      }
      if (data is Map<String, dynamic> && data['socket_id'] is String) {
        _socketId = data['socket_id'] as String;
        _reconnectAttempt = 0;
        _lastError = null;
        _setState(ReverbConnectionState.connected);
        for (final ch in _desiredChannels.toList()) {
          await _authorizeAndSubscribe(ch);
        }
      }
      return;
    }

    if (eventName == 'pusher:ping') {
      _sendRaw(<String, dynamic>{'event': 'pusher:pong', 'data': const {}});
      return;
    }

    if (eventName == 'inventory.availability_changed' ||
        eventName == '.inventory.availability_changed') {
      final parsed = InventoryAvailabilityEvent.tryFromPusherData(msg['data']);
      if (parsed != null && !_disposed) {
        _eventsController.add(parsed);
      }
      return;
    }

    if (eventName == 'notification.created' ||
        eventName == '.notification.created') {
      final parsed = NotificationCreatedEvent.tryFromPusherData(msg['data']);
      if (parsed != null && !_disposed) {
        _notificationEventsController.add(parsed);
      }
    }
  }

  Future<void> _authorizeAndSubscribe(String channelName) async {
    final socketId = _socketId;
    if (_disposed ||
        socketId == null ||
        _subscribedChannels.contains(channelName)) {
      return;
    }
    try {
      final authResponse = await _apiClient.postRoot(
        '/broadcasting/auth',
        data: <String, dynamic>{
          'socket_id': socketId,
          'channel_name': channelName,
        },
      );
      if (_disposed || _socketId != socketId) return;
      if (authResponse is Map<String, dynamic> &&
          authResponse['auth'] is String) {
        _subscribedChannels.add(channelName);
        _sendRaw(<String, dynamic>{
          'event': 'pusher:subscribe',
          'data': <String, dynamic>{
            'channel': channelName,
            'auth': authResponse['auth'],
          },
        });
      }
    } on ApiFailure catch (failure) {
      _lastError = failure.message;
      if (failure is SessionReplacedFailure ||
          failure is UnauthenticatedFailure ||
          failure is AccountDisabledFailure) {
        await disconnect();
      }
    } catch (error) {
      // Leave unsubscribed; fallback polling remains active if needed.
      _lastError = _sanitizeError(error);
    }
  }

  @override
  Future<void> subscribe(String channel) async {
    _desiredChannels.add(channel);
    if (_state == ReverbConnectionState.connected && _socketId != null) {
      await _authorizeAndSubscribe(channel);
    }
  }

  @override
  Future<void> unsubscribe(String channel) async {
    _desiredChannels.remove(channel);
    if (_subscribedChannels.remove(channel) &&
        _state == ReverbConnectionState.connected) {
      _sendRaw(<String, dynamic>{
        'event': 'pusher:unsubscribe',
        'data': <String, dynamic>{'channel': channel},
      });
    }
  }

  void _sendRaw(Map<String, dynamic> payload) {
    try {
      _channel?.sink.add(jsonEncode(payload));
    } catch (_) {
      // Ignore send errors on closing socket.
    }
  }

  String _sanitizeError(Object error) {
    final text = error.toString().trim();
    return text.isEmpty ? 'Koneksi WebSocket Reverb gagal.' : text;
  }

  void _handleDisconnect({
    required bool isError,
    required int generation,
    Object? error,
  }) {
    if (_disposed || generation != _generation) return;
    _generation++;

    _subscription?.cancel();
    _subscription = null;
    _channel = null;
    _socketId = null;
    _subscribedChannels.clear();

    if (isError && error != null) {
      _lastError = _sanitizeError(error);
    }

    _setState(
      isError
          ? ReverbConnectionState.error
          : ReverbConnectionState.disconnected,
    );

    if (_shouldStayConnected) {
      _reconnectAttempt++;
      final seconds = (_reconnectAttempt <= 1)
          ? 2
          : (_reconnectAttempt == 2 ? 4 : (_reconnectAttempt == 3 ? 8 : 15));
      _reconnectTimer?.cancel();
      _reconnectTimer = Timer(Duration(seconds: seconds), () {
        if (_shouldStayConnected && !_disposed) {
          connect();
        }
      });
    }
  }

  @override
  Future<void> disconnect() async {
    final generation = ++_generation;
    _shouldStayConnected = false;
    _lastError = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _socketId = null;
    _subscribedChannels.clear();
    final subscription = _subscription;
    final channel = _channel;
    _subscription = null;
    _channel = null;
    await subscription?.cancel();
    try {
      await channel?.sink.close();
    } catch (_) {
      // Ignore close errors.
    }
    if (_disposed || generation != _generation) return;
    _setState(
      _hasAnyReverbKey
          ? ReverbConnectionState.disconnected
          : ReverbConnectionState.disabled,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _shouldStayConnected = false;
    _reconnectTimer?.cancel();
    _subscription?.cancel();
    _channel?.sink.close();
    _stateController.close();
    _eventsController.close();
    _notificationEventsController.close();
  }
}

final webSocketChannelFactoryProvider = Provider<WebSocketChannelFactory>(
  (ref) => WebSocketChannel.connect,
);

final reverbClientProvider = Provider<ReverbClient>((ref) {
  final config = ref.watch(appConfigProvider);
  final apiClient = ref.watch(apiClientProvider);
  final channelFactory = ref.watch(webSocketChannelFactoryProvider);
  final storeId = ref.watch(
    authControllerProvider.select(
      (state) => state is AuthAuthenticated ? state.user.storeId : null,
    ),
  );
  final userId = ref.watch(
    authControllerProvider.select(
      (state) => state is AuthAuthenticated ? state.user.id : null,
    ),
  );
  final client = WebSocketReverbClient(
    config: config,
    apiClient: apiClient,
    channelFactory: channelFactory,
    storeId: storeId,
    userId: userId,
  );

  ref.listen<AuthState>(authControllerProvider, (previous, next) {
    if (next is AuthAuthenticated) {
      if (previous is AuthAuthenticated && previous.user.id != next.user.id) {
        client.disconnect().then((_) => client.connect());
      } else {
        client.connect();
      }
    } else {
      client.disconnect();
    }
  }, fireImmediately: true);

  ref.onDispose(client.dispose);
  return client;
});
