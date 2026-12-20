import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/realtime/reverb_client.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/notifications_repository.dart';
import '../domain/app_notification.dart';

class NotificationsState {
  const NotificationsState({
    this.items = const <AppNotification>[],
    this.unreadCount = 0,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.isMarkingAllRead = false,
    this.hasMore = false,
    this.currentPage = 1,
    this.error,
    this.toastQueue = const <AppNotification>[],
  });

  final List<AppNotification> items;
  final int unreadCount;
  final bool isLoading;
  final bool isLoadingMore;
  final bool isMarkingAllRead;
  final bool hasMore;
  final int currentPage;
  final ApiFailure? error;

  /// Antrian toast in-app; elemen pertama adalah yang sedang tampil.
  final List<AppNotification> toastQueue;

  AppNotification? get activeToast =>
      toastQueue.isEmpty ? null : toastQueue.first;

  NotificationsState copyWith({
    List<AppNotification>? items,
    int? unreadCount,
    bool? isLoading,
    bool? isLoadingMore,
    bool? isMarkingAllRead,
    bool? hasMore,
    int? currentPage,
    ApiFailure? error,
    bool clearError = false,
    List<AppNotification>? toastQueue,
  }) {
    return NotificationsState(
      items: items ?? this.items,
      unreadCount: unreadCount ?? this.unreadCount,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isMarkingAllRead: isMarkingAllRead ?? this.isMarkingAllRead,
      hasMore: hasMore ?? this.hasMore,
      currentPage: currentPage ?? this.currentPage,
      error: clearError ? null : (error ?? this.error),
      toastQueue: toastQueue ?? this.toastQueue,
    );
  }
}

/// State notifikasi per pengguna yang sedang masuk.
///
/// - Muat awal otomatis setelah login/restore sesi.
/// - Event realtime `notification.created` menambah item, menaikkan badge,
///   dan mengantrikan toast geser dari kanan.
/// - Logout / ganti pengguna / ganti toko: state ter-reset (build ulang
///   karena identitas pengguna yang di-watch berubah), langganan channel
///   dilepas, dan hasil request lama yang terlambat dibuang agar data
///   pengguna sebelumnya tidak bocor ke pengguna berikutnya.
class NotificationsController extends Notifier<NotificationsState> {
  static const int pageSize = 20;
  static const int maxQueuedToasts = 5;

  int? _ownerUserId;
  bool _disposed = false;
  StreamSubscription<NotificationCreatedEvent>? _realtimeSub;
  ReverbClient? _subscribedClient;
  String? _subscribedChannel;
  final Set<int> _toastedIds = <int>{};

  @override
  NotificationsState build() {
    _disposed = false;

    final identity = ref.watch(
      authControllerProvider.select(
        (s) => s is AuthAuthenticated
            ? (s.user.id, s.user.role, s.user.storeId)
            : null,
      ),
    );
    final userId = identity?.$1;

    if (_ownerUserId != userId) {
      // Pengguna berubah (login/logout/ganti akun/toko): lepas langganan
      // channel pengguna lama dan lupakan toast yang pernah tampil.
      _unsubscribeTracked();
      _toastedIds.clear();
      _ownerUserId = userId;
    }

    _realtimeSub?.cancel();
    _realtimeSub = null;
    if (userId != null) {
      final client = ref.watch(reverbClientProvider);
      _realtimeSub = client.notificationEvents.listen(
        (event) => _onRealtimeEvent(userId, event),
      );
      final channel = ReverbClient.userNotificationsChannel(userId);
      _subscribedClient = client;
      _subscribedChannel = channel;
      unawaited(client.subscribe(channel));
      // Muat awal setelah login; kegagalan (mis. endpoint belum ter-deploy)
      // hanya mengisi state error, tidak mengganggu aplikasi.
      Future.microtask(() {
        if (!_disposed && _ownerUserId == userId) {
          unawaited(refresh());
        }
      });
    }

    ref.onDispose(() {
      _disposed = true;
      _realtimeSub?.cancel();
      _realtimeSub = null;
    });

    return const NotificationsState();
  }

  void _unsubscribeTracked() {
    final client = _subscribedClient;
    final channel = _subscribedChannel;
    _subscribedClient = null;
    _subscribedChannel = null;
    if (client != null && channel != null) {
      unawaited(client.unsubscribe(channel));
    }
  }

  bool _isCurrentOwner(int userId) {
    if (_disposed || _ownerUserId != userId) return false;
    final auth = ref.read(authControllerProvider);
    return auth is AuthAuthenticated && auth.user.id == userId;
  }

  int? get _currentUserId {
    final auth = ref.read(authControllerProvider);
    return auth is AuthAuthenticated ? auth.user.id : null;
  }

  Future<void> refresh() async {
    final userId = _currentUserId;
    if (userId == null || state.isLoading) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final result = await ref
          .read(notificationsRepositoryProvider)
          .fetchNotifications(page: 1, perPage: pageSize);
      if (!_isCurrentOwner(userId)) return;
      state = state.copyWith(
        isLoading: false,
        items: _preserveLocalReadState(result.items),
        unreadCount: result.unreadCount,
        currentPage: result.currentPage,
        hasMore: result.hasMore,
        clearError: true,
      );
    } on ApiFailure catch (failure) {
      if (!_isCurrentOwner(userId)) return;
      state = state.copyWith(isLoading: false, error: failure);
    } catch (_) {
      if (!_isCurrentOwner(userId)) return;
      state = state.copyWith(
        isLoading: false,
        error: const InvalidResponseFormatFailure(
          message: 'Gagal memuat notifikasi. Silakan coba lagi.',
        ),
      );
    }
  }

  Future<void> loadMore() async {
    final userId = _currentUserId;
    if (userId == null ||
        state.isLoading ||
        state.isLoadingMore ||
        !state.hasMore) {
      return;
    }
    final nextPage = state.currentPage + 1;
    state = state.copyWith(isLoadingMore: true, clearError: true);
    try {
      final result = await ref
          .read(notificationsRepositoryProvider)
          .fetchNotifications(page: nextPage, perPage: pageSize);
      if (!_isCurrentOwner(userId)) return;
      final knownIds = state.items.map((item) => item.id).toSet();
      final merged = <AppNotification>[
        ...state.items,
        ..._preserveLocalReadState(
          result.items,
        ).where((item) => !knownIds.contains(item.id)),
      ];
      state = state.copyWith(
        isLoadingMore: false,
        items: merged,
        unreadCount: result.unreadCount,
        currentPage: result.currentPage,
        hasMore: result.hasMore && result.items.isNotEmpty,
        clearError: true,
      );
    } on ApiFailure catch (failure) {
      if (!_isCurrentOwner(userId)) return;
      state = state.copyWith(isLoadingMore: false, error: failure);
    } catch (_) {
      if (!_isCurrentOwner(userId)) return;
      state = state.copyWith(
        isLoadingMore: false,
        error: const InvalidResponseFormatFailure(
          message: 'Gagal memuat notifikasi berikutnya. Silakan coba lagi.',
        ),
      );
    }
  }

  /// Tandai satu notifikasi dibaca (optimistis, dibatalkan bila server
  /// menolak). Mengembalikan `true` bila berhasil/sudah dibaca.
  Future<bool> markRead(int id) async {
    final userId = _currentUserId;
    if (userId == null) return false;

    AppNotification? previous;
    for (final item in state.items) {
      if (item.id == id) {
        previous = item;
        break;
      }
    }
    final wasUnread = previous?.isUnread ?? true;
    final previousCount = state.unreadCount;

    state = state.copyWith(
      items: state.items
          .map(
            (item) => item.id == id && item.isUnread
                ? item.copyWith(readAt: DateTime.now())
                : item,
          )
          .toList(growable: false),
      unreadCount: wasUnread && previousCount > 0
          ? previousCount - 1
          : previousCount,
      toastQueue: state.toastQueue
          .where((toast) => toast.id != id)
          .toList(growable: false),
    );

    if (!wasUnread) return true;

    try {
      final serverCount = await ref
          .read(notificationsRepositoryProvider)
          .markRead(id);
      if (!_isCurrentOwner(userId)) return true;
      if (serverCount != null) {
        state = state.copyWith(unreadCount: serverCount < 0 ? 0 : serverCount);
      }
      return true;
    } catch (_) {
      if (!_isCurrentOwner(userId)) return false;
      state = state.copyWith(
        items: state.items
            .map((item) => item.id == id && previous != null ? previous : item)
            .toList(growable: false),
        unreadCount: previousCount,
      );
      return false;
    }
  }

  /// Tandai semua notifikasi dibaca (optimistis, dibatalkan bila gagal).
  Future<bool> markAllRead() async {
    final userId = _currentUserId;
    if (userId == null || state.isMarkingAllRead) return false;
    if (state.unreadCount == 0 && state.items.every((item) => !item.isUnread)) {
      return true;
    }

    final previousItems = state.items;
    final previousCount = state.unreadCount;
    final now = DateTime.now();
    state = state.copyWith(
      isMarkingAllRead: true,
      items: state.items
          .map((item) => item.isUnread ? item.copyWith(readAt: now) : item)
          .toList(growable: false),
      unreadCount: 0,
      toastQueue: const <AppNotification>[],
    );

    try {
      final serverCount = await ref
          .read(notificationsRepositoryProvider)
          .markAllRead();
      if (!_isCurrentOwner(userId)) return true;
      state = state.copyWith(
        isMarkingAllRead: false,
        unreadCount: serverCount == null
            ? 0
            : (serverCount < 0 ? 0 : serverCount),
      );
      return true;
    } catch (_) {
      if (!_isCurrentOwner(userId)) return false;
      state = state.copyWith(
        isMarkingAllRead: false,
        items: previousItems,
        unreadCount: previousCount,
      );
      return false;
    }
  }

  void dismissToast(int id) {
    if (!state.toastQueue.any((toast) => toast.id == id)) return;
    state = state.copyWith(
      toastQueue: state.toastQueue
          .where((toast) => toast.id != id)
          .toList(growable: false),
    );
  }

  void clearToasts() {
    if (state.toastQueue.isEmpty) return;
    state = state.copyWith(toastQueue: const <AppNotification>[]);
  }

  void _onRealtimeEvent(int userId, NotificationCreatedEvent event) {
    if (!_isCurrentOwner(userId)) return;
    final incoming = event.notification;
    final existingIndex = state.items.indexWhere(
      (item) => item.id == incoming.id,
    );
    final isNew = existingIndex < 0;

    final items = isNew
        ? <AppNotification>[incoming, ...state.items]
        : state.items
              .map((item) => item.id == incoming.id ? incoming : item)
              .toList(growable: false);

    final unreadCount =
        event.unreadCount ??
        (isNew && incoming.isUnread
            ? state.unreadCount + 1
            : state.unreadCount);

    var queue = state.toastQueue;
    if (incoming.isUnread && !_toastedIds.contains(incoming.id)) {
      _toastedIds.add(incoming.id);
      queue = <AppNotification>[...queue, incoming];
      if (queue.length > maxQueuedToasts) {
        queue = queue.sublist(queue.length - maxQueuedToasts);
      }
    }

    state = state.copyWith(
      items: items,
      unreadCount: unreadCount < 0 ? 0 : unreadCount,
      toastQueue: queue,
    );
  }

  /// Pertahankan status dibaca lokal (optimistis) bila server masih
  /// mengembalikan item yang sama sebagai belum dibaca.
  List<AppNotification> _preserveLocalReadState(
    List<AppNotification> incoming,
  ) {
    final localById = <int, AppNotification>{
      for (final item in state.items) item.id: item,
    };
    return incoming
        .map((item) {
          final local = localById[item.id];
          if (item.isUnread && local != null && !local.isUnread) {
            return item.copyWith(readAt: local.readAt);
          }
          return item;
        })
        .toList(growable: false);
  }
}

final notificationsControllerProvider =
    NotifierProvider<NotificationsController, NotificationsState>(
      NotificationsController.new,
    );
