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
/// Satu-satunya sumber state notifikasi: halaman daftar, badge lonceng,
/// dan antrian toast semuanya menonton provider ini, jadi ketiganya
/// selalu sinkron tanpa reload/fetch terpisah.
///
/// - Muat awal otomatis setelah login/restore sesi.
/// - Event realtime `notification.created` menambah item (terbaru di
///   atas, dedupe per id), menaikkan badge, dan mengantrikan toast geser
///   dari kanan; halaman yang sedang terbuka langsung ikut berubah.
/// - Refresh/polling menggabungkan halaman pertama dari server dengan
///   item yang sudah termuat (halaman berikutnya + kedatangan realtime
///   selama request berjalan), bukan menimpanya, lalu mengurutkan
///   terbaru-dulu dan dedupe per id.
/// - Cadangan bila realtime mati (mis. WebSocket ditolak): polling berkala
///   selama login; refresh setelah muat awal yang menemukan notifikasi
///   belum dibaca yang baru mengantrikan toast yang sama, tanpa dobel
///   dengan event realtime. Muat awal tidak men-toast notifikasi lama.
/// - Logout / ganti pengguna / ganti toko: state ter-reset (build ulang
///   karena identitas pengguna yang di-watch berubah), langganan channel
///   dilepas, dan hasil request lama yang terlambat dibuang agar data
///   pengguna sebelumnya tidak bocor ke pengguna berikutnya.
class NotificationsController extends Notifier<NotificationsState> {
  static const int pageSize = 20;
  static const int maxQueuedToasts = 5;

  /// Jeda polling cadangan selama pengguna login.
  static const Duration pollingInterval = Duration(seconds: 15);

  int? _ownerUserId;
  bool _disposed = false;
  StreamSubscription<NotificationCreatedEvent>? _realtimeSub;
  ReverbClient? _subscribedClient;
  String? _subscribedChannel;
  final Set<int> _toastedIds = <int>{};
  Timer? _pollingTimer;

  /// Id yang sudah ditandai dibaca secara lokal (optimistis) beserta
  /// waktunya. Dipakai agar snapshot server yang lebih lama (refresh
  /// yang dimulai sebelum tandai-dibaca, atau event realtime duplikat)
  /// tidak menghidupkan lagi status belum dibaca/badge/toast item itu.
  final Map<int, DateTime> _localReadAt = <int, DateTime>{};

  /// Muat awal (sukses pertama) untuk pemilik saat ini sudah selesai;
  /// sebelum itu refresh tidak men-toast agar notifikasi lama tidak
  /// bermunculan sebagai pop-up saat baru login.
  bool _initialLoadCompleted = false;
  Future<void>? _refreshInFlight;
  int? _refreshInFlightUserId;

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
      _localReadAt.clear();
      _initialLoadCompleted = false;
      _ownerUserId = userId;
    }

    _realtimeSub?.cancel();
    _realtimeSub = null;
    _pollingTimer?.cancel();
    _pollingTimer = null;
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
      // Polling cadangan: toast tetap muncul walau realtime mati.
      // Timer dimatikan saat logout/ganti pengguna (build ulang) dan
      // saat provider dibuang.
      _pollingTimer = Timer.periodic(pollingInterval, (_) {
        if (!_disposed && _ownerUserId == userId) {
          unawaited(refresh(silent: true));
        }
      });
    }

    ref.onDispose(() {
      _disposed = true;
      _realtimeSub?.cancel();
      _realtimeSub = null;
      _pollingTimer?.cancel();
      _pollingTimer = null;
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

  /// Muat ulang halaman pertama. Refresh yang tumpang tindih (polling,
  /// muat awal, tarik-untuk-refresh) digabung menjadi satu request.
  ///
  /// [silent] untuk polling berkala: tanpa indikator loading dan tanpa
  /// menimpa error yang tampil bila request gagal.
  ///
  /// Setelah muat awal selesai, notifikasi belum dibaca yang baru
  /// ditemukan dan belum pernah di-toast diantrikan sebagai toast
  /// (cadangan bila event realtime tidak sampai); muat awal sendiri
  /// tidak men-toast notifikasi lama.
  Future<void> refresh({bool silent = false}) {
    final userId = _currentUserId;
    final inFlight = _refreshInFlight;
    // Request pengguna sebelumnya yang masih berjalan tidak menghalangi
    // muat awal pengguna baru; hasilnya dibuang oleh cek pemilik.
    if (inFlight != null && _refreshInFlightUserId == userId) {
      return inFlight;
    }
    final future = _refresh(silent: silent);
    _refreshInFlight = future;
    _refreshInFlightUserId = userId;
    return future.whenComplete(() {
      if (identical(_refreshInFlight, future)) {
        _refreshInFlight = null;
        _refreshInFlightUserId = null;
      }
    });
  }

  Future<void> _refresh({required bool silent}) async {
    final userId = _currentUserId;
    if (userId == null) return;
    final isInitialLoad = !_initialLoadCompleted;
    final knownIds = state.items.map((item) => item.id).toSet();
    if (!silent) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    try {
      final result = await ref
          .read(notificationsRepositoryProvider)
          .fetchNotifications(page: 1, perPage: pageSize);
      if (!_isCurrentOwner(userId)) return;
      final fetched = _preserveLocalReadState(result.items);
      final fetchedIds = fetched.map((item) => item.id).toSet();
      // Gabung, jangan timpa: item yang sudah termuat dari halaman
      // berikutnya dan kedatangan realtime selama request ini berjalan
      // (snapshot server bisa lebih tua dari event yang sudah tampil)
      // tetap ada di daftar halaman yang sedang terbuka.
      final preserved = state.items
          .where((item) => !fetchedIds.contains(item.id))
          .toList(growable: false);
      final items = _sortedNewestFirst(<AppNotification>[
        ...fetched,
        ...preserved,
      ]);
      var queue = state.toastQueue;
      if (!isInitialLoad) {
        // Item datang terbaru-dulu; antre yang paling lama lebih dulu
        // agar urutan toast sama seperti event realtime. Item yang
        // sudah datang lewat realtime selama request berjalan sudah
        // ada di _toastedIds, jadi tidak dobel.
        final newUnread = fetched
            .where(
              (item) =>
                  item.isUnread &&
                  !knownIds.contains(item.id) &&
                  !_toastedIds.contains(item.id),
            )
            .toList(growable: false)
            .reversed;
        for (final item in newUnread) {
          _toastedIds.add(item.id);
          queue = <AppNotification>[...queue, item];
        }
        if (queue.length > maxQueuedToasts) {
          queue = queue.sublist(queue.length - maxQueuedToasts);
        }
      }
      // Badge diselaraskan dengan daftar hasil gabungan: kurangi item
      // yang di server masih belum dibaca tetapi sudah ditandai dibaca
      // lokal, tambahkan kedatangan realtime selama request berjalan
      // yang belum masuk snapshot server.
      var unreadCount = result.unreadCount;
      for (final item in result.items) {
        if (item.isUnread && _localReadAt.containsKey(item.id)) {
          unreadCount--;
        }
      }
      for (final item in preserved) {
        if (item.isUnread &&
            !knownIds.contains(item.id) &&
            !_localReadAt.containsKey(item.id)) {
          unreadCount++;
        }
      }
      _initialLoadCompleted = true;
      state = state.copyWith(
        isLoading: false,
        items: items,
        unreadCount: unreadCount < 0 ? 0 : unreadCount,
        // Halaman berikutnya yang sudah dimuat tidak hilang gara-gara
        // polling; posisi pagination dipertahankan.
        currentPage: state.currentPage > result.currentPage
            ? state.currentPage
            : result.currentPage,
        hasMore: state.currentPage > result.currentPage
            ? state.hasMore
            : result.hasMore,
        clearError: true,
        toastQueue: queue,
      );
    } on ApiFailure catch (failure) {
      if (!_isCurrentOwner(userId) || silent) return;
      state = state.copyWith(isLoading: false, error: failure);
    } catch (_) {
      if (!_isCurrentOwner(userId) || silent) return;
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
        _refreshInFlight != null ||
        !state.hasMore) {
      return;
    }
    final nextPage = state.currentPage + 1;
    final unreadAtStart = state.unreadCount;
    state = state.copyWith(isLoadingMore: true, clearError: true);
    try {
      final result = await ref
          .read(notificationsRepositoryProvider)
          .fetchNotifications(page: nextPage, perPage: pageSize);
      if (!_isCurrentOwner(userId)) return;
      final knownIds = state.items.map((item) => item.id).toSet();
      final merged = _sortedNewestFirst(<AppNotification>[
        ...state.items,
        ..._preserveLocalReadState(
          result.items,
        ).where((item) => !knownIds.contains(item.id)),
      ]);
      state = state.copyWith(
        isLoadingMore: false,
        items: merged,
        // Kedatangan realtime/tandai-dibaca selama request berjalan
        // tidak ditimpa hitungan snapshot halaman ini.
        unreadCount: _clampUnread(
          result.unreadCount + (state.unreadCount - unreadAtStart),
        ),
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
    final decremented = wasUnread && previousCount > 0;
    final readAt = DateTime.now();
    if (wasUnread) _localReadAt[id] = readAt;

    state = state.copyWith(
      items: state.items
          .map(
            (item) => item.id == id && item.isUnread
                ? item.copyWith(readAt: readAt)
                : item,
          )
          .toList(growable: false),
      unreadCount: decremented ? previousCount - 1 : previousCount,
      toastQueue: state.toastQueue
          .where((toast) => toast.id != id)
          .toList(growable: false),
    );
    final optimisticCount = state.unreadCount;

    if (!wasUnread) return true;

    try {
      final serverCount = await ref
          .read(notificationsRepositoryProvider)
          .markRead(id);
      if (!_isCurrentOwner(userId)) return true;
      if (serverCount != null) {
        // Pertahankan perubahan badge selama request berjalan (mis.
        // notifikasi baru masuk) di atas hitungan server.
        state = state.copyWith(
          unreadCount: _clampUnread(
            serverCount + (state.unreadCount - optimisticCount),
          ),
        );
      }
      return true;
    } catch (_) {
      if (!_isCurrentOwner(userId)) return false;
      _localReadAt.remove(id);
      state = state.copyWith(
        items: state.items
            .map((item) => item.id == id && previous != null ? previous : item)
            .toList(growable: false),
        unreadCount: decremented ? state.unreadCount + 1 : state.unreadCount,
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

    final previousUnreadIds = state.items
        .where((item) => item.isUnread)
        .map((item) => item.id)
        .toSet();
    final now = DateTime.now();
    for (final id in previousUnreadIds) {
      _localReadAt[id] = now;
    }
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
        // Notifikasi yang masuk selama request berjalan tetap belum
        // dibaca di daftar, jadi badge-nya tidak ikut nol.
        unreadCount: _clampUnread((serverCount ?? 0) + state.unreadCount),
      );
      return true;
    } catch (_) {
      if (!_isCurrentOwner(userId)) return false;
      // Kembalikan hanya item yang tadi ditandai; kedatangan baru
      // selama request berjalan tidak ikut terhapus/berubah.
      var restored = 0;
      final items = state.items
          .map((item) {
            if (previousUnreadIds.contains(item.id) && !item.isUnread) {
              restored++;
              return item.copyWith(clearReadAt: true);
            }
            return item;
          })
          .toList(growable: false);
      for (final id in previousUnreadIds) {
        _localReadAt.remove(id);
      }
      state = state.copyWith(
        isMarkingAllRead: false,
        items: items,
        unreadCount: state.unreadCount + restored,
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
    AppNotification? existing;
    for (final item in state.items) {
      if (item.id == incoming.id) {
        existing = item;
        break;
      }
    }
    final isNew = existing == null;

    // Event duplikat yang datang setelah item ditandai dibaca (mis.
    // polling menemukan item itu lebih dulu lalu pengguna membacanya)
    // tidak menghidupkan lagi status belum dibaca/badge/toast-nya.
    final localReadAt = existing?.readAt ?? _localReadAt[incoming.id];
    final preservedRead = incoming.isUnread && localReadAt != null;
    final effective = preservedRead
        ? incoming.copyWith(readAt: localReadAt)
        : incoming;

    final items = _sortedNewestFirst(
      isNew
          ? <AppNotification>[effective, ...state.items]
          : state.items
                .map((item) => item.id == effective.id ? effective : item)
                .toList(growable: false),
    );

    final wasUnread = existing?.isUnread ?? false;
    final delta = (effective.isUnread ? 1 : 0) - (wasUnread ? 1 : 0);
    final unreadCount = event.unreadCount != null
        ? event.unreadCount! - (preservedRead ? 1 : 0)
        : state.unreadCount + delta;

    var queue = state.toastQueue;
    if (effective.isUnread && !_toastedIds.contains(effective.id)) {
      _toastedIds.add(effective.id);
      queue = <AppNotification>[...queue, effective];
      if (queue.length > maxQueuedToasts) {
        queue = queue.sublist(queue.length - maxQueuedToasts);
      }
    } else if (!effective.isUnread) {
      queue = queue
          .where((toast) => toast.id != effective.id)
          .toList(growable: false);
    }

    state = state.copyWith(
      items: items,
      unreadCount: _clampUnread(unreadCount),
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
          if (!item.isUnread) {
            // Server sudah mengonfirmasi dibaca; catatan lokal selesai.
            _localReadAt.remove(item.id);
            return item;
          }
          final localReadAt =
              localById[item.id]?.readAt ?? _localReadAt[item.id];
          if (localReadAt != null) {
            return item.copyWith(readAt: localReadAt);
          }
          return item;
        })
        .toList(growable: false);
  }

  /// Urutan daftar yang berlaku: terbaru di atas. `created_at` lebih
  /// dulu; id yang lebih besar (dibuat belakangan) memecah seri dan
  /// menjadi patokan bila `created_at` tidak ada.
  List<AppNotification> _sortedNewestFirst(List<AppNotification> items) {
    final sorted = List<AppNotification>.of(items);
    sorted.sort((a, b) {
      final aCreated = a.createdAt;
      final bCreated = b.createdAt;
      if (aCreated != null && bCreated != null) {
        final byCreated = bCreated.compareTo(aCreated);
        if (byCreated != 0) return byCreated;
      }
      return b.id.compareTo(a.id);
    });
    return sorted;
  }

  int _clampUnread(int count) => count < 0 ? 0 : count;
}

final notificationsControllerProvider =
    NotifierProvider<NotificationsController, NotificationsState>(
      NotificationsController.new,
    );
