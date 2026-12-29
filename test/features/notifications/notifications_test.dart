import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kelvin_toys/app/routes.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_client.dart';
import 'package:kelvin_toys/core/realtime/reverb_client.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/notifications/data/notifications_repository.dart';
import 'package:kelvin_toys/features/notifications/domain/app_notification.dart';
import 'package:kelvin_toys/features/notifications/presentation/notification_bell_button.dart';
import 'package:kelvin_toys/features/notifications/presentation/notification_toast_overlay.dart';
import 'package:kelvin_toys/features/notifications/presentation/notification_ui_helpers.dart';
import 'package:kelvin_toys/features/notifications/presentation/notifications_controller.dart';
import 'package:kelvin_toys/features/notifications/presentation/notifications_page.dart';

const _admin = UserAccount(
  id: 1,
  name: 'Admin Toko',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
  storeId: 1,
  storeName: 'Kelvin Toys',
);

const _sales = UserAccount(
  id: 2,
  name: 'Budi Sales',
  username: 'budi',
  role: UserRole.sales,
  isActive: true,
  storeId: 1,
  storeName: 'Kelvin Toys',
);

const _warehouseAdmin = UserAccount(
  id: 3,
  name: 'Gudang Luar',
  username: 'gudang',
  role: UserRole.warehouseAdmin,
  isActive: true,
  storeId: 1,
  storeName: 'Kelvin Toys',
  stockLocationId: 7,
);

AppNotification _notif(
  int id, {
  String? title,
  bool read = false,
  String? targetPath = '/admin/pesanan/5',
  DateTime? createdAt,
}) {
  return AppNotification(
    id: id,
    type: 'order_created',
    title: title ?? 'Pesanan baru #$id',
    body: 'Pesanan dari pelanggan masuk.',
    targetType: 'order',
    targetId: 5,
    targetPath: targetPath,
    readAt: read ? DateTime(2026, 12, 20, 10) : null,
    createdAt: createdAt ?? DateTime.now().subtract(const Duration(minutes: 5)),
  );
}

class _FakeAuthRepo implements AuthRepository {
  _FakeAuthRepo(this.user);

  UserAccount? user;

  @override
  Future<UserAccount?> restoreSession() async => user;

  @override
  Future<UserAccount> fetchMe() async => user!;

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) async => user!;

  @override
  Future<void> logout() async {
    user = null;
  }
}

class _FakeNotificationsRepo implements NotificationsRepository {
  _FakeNotificationsRepo(List<AppNotification> seed)
    : items = List<AppNotification>.of(seed);

  List<AppNotification> items;
  final List<int> markedRead = <int>[];
  int markAllCalls = 0;
  int fetchCalls = 0;

  /// Bila diisi, fetch berikutnya menahan responsnya (snapshot diambil
  /// saat request dimulai) sampai completer ini diselesaikan; untuk
  /// mensimulasikan snapshot server yang lebih tua dari event realtime
  /// atau tandai-dibaca yang terjadi selama request berjalan.
  Completer<void>? fetchGate;

  int get _unread => items.where((item) => item.isUnread).length;

  @override
  Future<NotificationPageResult> fetchNotifications({
    int page = 1,
    int perPage = 20,
    bool unreadOnly = false,
  }) async {
    fetchCalls++;
    final source = unreadOnly
        ? items.where((item) => item.isUnread).toList()
        : items;
    final start = (page - 1) * perPage;
    final slice = start >= source.length
        ? <AppNotification>[]
        : source.sublist(
            start,
            (start + perPage) > source.length ? source.length : start + perPage,
          );
    final result = NotificationPageResult(
      items: slice,
      unreadCount: _unread,
      currentPage: page,
      hasMore: start + slice.length < source.length,
    );
    final gate = fetchGate;
    if (gate != null) {
      fetchGate = null;
      await gate.future;
    }
    return result;
  }

  @override
  Future<int> fetchUnreadCount() async => _unread;

  @override
  Future<int?> markRead(int id) async {
    markedRead.add(id);
    items = items
        .map(
          (item) => item.id == id && item.isUnread
              ? item.copyWith(readAt: DateTime.now())
              : item,
        )
        .toList();
    return _unread;
  }

  @override
  Future<int?> markAllRead() async {
    markAllCalls++;
    items = items
        .map(
          (item) =>
              item.isUnread ? item.copyWith(readAt: DateTime.now()) : item,
        )
        .toList();
    return 0;
  }
}

class _FakeReverbClient implements ReverbClient {
  final _stateController = StreamController<ReverbConnectionState>.broadcast();
  final _eventsController =
      StreamController<InventoryAvailabilityEvent>.broadcast();
  final _notificationController =
      StreamController<NotificationCreatedEvent>.broadcast();

  final List<String> subscribed = <String>[];
  final List<String> unsubscribed = <String>[];

  @override
  ReverbConnectionState get currentState => ReverbConnectionState.connected;

  @override
  String? get lastError => null;

  @override
  Stream<ReverbConnectionState> get connectionStateStream =>
      _stateController.stream;

  @override
  Stream<InventoryAvailabilityEvent> get availabilityEvents =>
      _eventsController.stream;

  @override
  Stream<NotificationCreatedEvent> get notificationEvents =>
      _notificationController.stream;

  void emitNotification(AppNotification notification, {int? unreadCount}) {
    _notificationController.add(
      NotificationCreatedEvent(
        notification: notification,
        unreadCount: unreadCount,
      ),
    );
  }

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> subscribe(String channel) async {
    subscribed.add(channel);
  }

  @override
  Future<void> unsubscribe(String channel) async {
    unsubscribed.add(channel);
  }

  @override
  void dispose() {
    _stateController.close();
    _eventsController.close();
    _notificationController.close();
  }
}

class _CapturingApiClient extends ApiClient {
  _CapturingApiClient()
    : super(config: AppConfig.fromRaw('http://localhost:8000/api/v1'));

  final List<String> calls = <String>[];
  Map<String, dynamic>? lastQuery;

  @override
  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParameters,
    bool notifyAuthFailure = true,
  }) async {
    calls.add('GET $endpoint');
    lastQuery = queryParameters;
    if (endpoint.endsWith('/unread-count')) {
      return <String, dynamic>{
        'success': true,
        'data': <String, dynamic>{'unread_count': 7},
      };
    }
    return <String, dynamic>{
      'success': true,
      'data': <String, dynamic>{
        'items': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 11,
            'type': 'low_stock',
            'title': 'Stok menipis',
            'body': 'Sisa 2 pcs.',
            'target_type': 'product',
            'target_id': 42,
            'target_path': '/admin/barang/42',
            'read_at': null,
            'created_at': '2026-12-20T05:00:00.000Z',
          },
        ],
        'unread_count': 3,
        'current_page': 1,
        'last_page': 2,
      },
    };
  }

  @override
  Future<dynamic> post(
    String endpoint, {
    Object? data,
    bool notifyAuthFailure = true,
  }) async {
    calls.add('POST $endpoint');
    return <String, dynamic>{
      'success': true,
      'data': <String, dynamic>{'unread_count': 2},
    };
  }
}

ProviderContainer _container({
  required _FakeAuthRepo authRepo,
  required _FakeNotificationsRepo notificationsRepo,
  required _FakeReverbClient reverb,
}) {
  final container = ProviderContainer(
    overrides: [
      appConfigProvider.overrideWithValue(
        AppConfig.fromRaw('http://localhost:8000/api/v1'),
      ),
      authRepositoryProvider.overrideWithValue(authRepo),
      notificationsRepositoryProvider.overrideWithValue(notificationsRepo),
      reverbClientProvider.overrideWithValue(reverb),
    ],
  );
  addTearDown(container.dispose);
  // Seperti di aplikasi: provider dijaga hidup oleh root yang menontonnya.
  container.listen(authControllerProvider, (_, _) {});
  container.listen(notificationsControllerProvider, (_, _) {});
  return container;
}

Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('Kontrak API & parsing', () {
    test('jam notifikasi tampil dalam WIB (Asia/Jakarta)', () {
      expect(
        notificationJakartaTimeLabel(DateTime.utc(2026, 12, 25, 13, 14)),
        '25 Des 2026 • 20.14 WIB',
      );
      expect(
        notificationJakartaTimeLabel(DateTime.utc(2026, 12, 25, 17, 5)),
        '26 Des 2026 • 00.05 WIB',
      );
      expect(notificationJakartaTimeLabel(null), '');
    });

    test('payload created_at jam Jakarta tampil apa adanya, tidak +7 dobel '
        'untuk semua bentuk akhiran', () {
      // Notifikasi dibuat 13.36 WIB. Backend menulis angka jam Jakarta
      // dengan akhiran yang tidak konsisten; semuanya harus tampil
      // 13.36 WIB (regresi 2026-12-29: tampil 20.36/17.40, melesat +7).
      const forms = <String>[
        '2026-12-29T13:36:00+07:00',
        '2026-12-29T13:36:00.000Z',
        '2026-12-29T13:36:00+00:00',
        '2026-12-29T13:36:00',
        '2026-12-29 13:36:00',
      ];
      for (final createdAt in forms) {
        final notification = AppNotification.fromJson(<String, dynamic>{
          'id': 1,
          'type': 'order_created',
          'title': 'Pesanan baru',
          'body': 'Masuk',
          'read_at': null,
          'created_at': createdAt,
        });
        expect(
          notification.createdAt,
          DateTime.utc(2026, 12, 29, 6, 36),
          reason: createdAt,
        );
        expect(
          notificationJakartaTimeLabel(notification.createdAt),
          '29 Des 2026 • 13.36 WIB',
          reason: createdAt,
        );
      }
    });

    test('offset eksplisit bukan nol tetap dihormati sebagai instant', () {
      final notification = AppNotification.fromJson(<String, dynamic>{
        'id': 1,
        'type': 'order_created',
        'title': 'Pesanan baru',
        'body': 'Masuk',
        'read_at': '2026-12-29T15:40:00+09:00',
        // 15.36 di UTC+9 = 13.36 WIB.
        'created_at': '2026-12-29T15:36:00+09:00',
      });
      expect(notification.createdAt, DateTime.utc(2026, 12, 29, 6, 36));
      expect(
        notificationJakartaTimeLabel(notification.createdAt),
        '29 Des 2026 • 13.36 WIB',
      );
      expect(notification.readAt, DateTime.utc(2026, 12, 29, 6, 40));
    });

    test(
      'repository membaca envelope daftar, unread-count, dan mark read',
      () async {
        final api = _CapturingApiClient();
        final repo = ApiNotificationsRepository(apiClient: api);

        final page = await repo.fetchNotifications(perPage: 20);
        expect(page.items, hasLength(1));
        expect(page.items.first.id, 11);
        expect(page.items.first.targetPath, '/admin/barang/42');
        expect(page.items.first.isUnread, isTrue);
        expect(page.unreadCount, 3);
        expect(page.hasMore, isTrue);
        expect(api.lastQuery?['per_page'], 20);

        expect(await repo.fetchUnreadCount(), 7);
        expect(await repo.markRead(11), 2);
        expect(await repo.markAllRead(), 2);
        expect(api.calls, <String>[
          'GET /notifications',
          'GET /notifications/unread-count',
          'POST /notifications/11/read',
          'POST /notifications/read-all',
        ]);
      },
    );

    test('channel realtime per pengguna dan parsing event broadcast', () {
      expect(
        ReverbClient.userNotificationsChannel(9),
        'private-user.9.notifications',
      );

      final flat = NotificationCreatedEvent.tryFromPusherData(
        '{"id":5,"type":"order_created","title":"Pesanan baru",'
        '"body":"Masuk","target_type":"order","target_id":8,'
        '"target_path":"/admin/pesanan/8","read_at":null,'
        '"created_at":"2026-12-20T05:00:00.000Z","unread_count":4}',
      );
      expect(flat?.notification.id, 5);
      expect(flat?.unreadCount, 4);

      final nested = NotificationCreatedEvent.tryFromPusherData(
        <String, dynamic>{
          'notification': <String, dynamic>{
            'id': 6,
            'type': 'low_stock',
            'title': 'Stok menipis',
            'body': '',
          },
          'unread_count': 1,
        },
      );
      expect(nested?.notification.id, 6);
      expect(NotificationCreatedEvent.tryFromPusherData('bukan json'), isNull);
    });

    test('target_path divalidasi aman per role', () {
      expect(
        resolveNotificationTarget(_notif(1), role: UserRole.administrator),
        '/admin/pesanan/5',
      );
      expect(
        resolveNotificationTarget(_notif(1), role: UserRole.sales),
        isNull,
      );
      expect(
        resolveNotificationTarget(
          _notif(1, targetPath: '/notifikasi'),
          role: UserRole.sales,
        ),
        AppRoutes.salesNotifications,
      );
      expect(
        resolveNotificationTarget(
          _notif(1, targetPath: 'https://evil.example/steal'),
          role: UserRole.administrator,
        ),
        isNull,
      );
    });
  });

  group('Controller', () {
    test('muat awal setelah login, realtime menambah item+badge+antrian toast, '
        'mark read dan mark all bekerja', () async {
      final authRepo = _FakeAuthRepo(_admin);
      final repo = _FakeNotificationsRepo([_notif(1), _notif(2, read: true)]);
      final reverb = _FakeReverbClient();
      final container = _container(
        authRepo: authRepo,
        notificationsRepo: repo,
        reverb: reverb,
      );

      container.read(notificationsControllerProvider);
      await _settle();

      var state = container.read(notificationsControllerProvider);
      expect(state.items, hasLength(2));
      expect(state.unreadCount, 1);
      expect(state.toastQueue, isEmpty);
      expect(reverb.subscribed, contains('private-user.1.notifications'));

      reverb.emitNotification(_notif(3), unreadCount: 2);
      await _settle();
      state = container.read(notificationsControllerProvider);
      expect(state.items.first.id, 3);
      expect(state.unreadCount, 2);
      expect(state.activeToast?.id, 3);

      // Event duplikat tidak mengantrikan toast kedua.
      reverb.emitNotification(_notif(3), unreadCount: 2);
      await _settle();
      state = container.read(notificationsControllerProvider);
      expect(state.toastQueue, hasLength(1));
      expect(state.items.where((item) => item.id == 3), hasLength(1));

      expect(
        await container
            .read(notificationsControllerProvider.notifier)
            .markRead(3),
        isTrue,
      );
      state = container.read(notificationsControllerProvider);
      expect(state.unreadCount, 1);
      expect(state.toastQueue, isEmpty);
      expect(repo.markedRead, [3]);

      expect(
        await container
            .read(notificationsControllerProvider.notifier)
            .markAllRead(),
        isTrue,
      );
      state = container.read(notificationsControllerProvider);
      expect(state.unreadCount, 0);
      expect(state.items.every((item) => !item.isUnread), isTrue);
      expect(repo.markAllCalls, 1);
    });

    test('polling/refresh setelah muat awal men-toast notifikasi unread '
        'baru sekali saja; muat awal tidak men-toast yang lama', () async {
      final repo = _FakeNotificationsRepo([_notif(1), _notif(2)]);
      final reverb = _FakeReverbClient();
      final container = _container(
        authRepo: _FakeAuthRepo(_admin),
        notificationsRepo: repo,
        reverb: reverb,
      );

      container.read(notificationsControllerProvider);
      await _settle();
      var state = container.read(notificationsControllerProvider);
      // Muat awal: dua unread lama tidak jadi pop-up.
      expect(state.unreadCount, 2);
      expect(state.toastQueue, isEmpty);

      // Realtime mati; notifikasi baru hanya ketahuan lewat polling.
      repo.items = [_notif(3), ...repo.items];
      await container
          .read(notificationsControllerProvider.notifier)
          .refresh(silent: true);
      state = container.read(notificationsControllerProvider);
      expect(state.items.first.id, 3);
      expect(state.unreadCount, 3);
      expect(state.activeToast?.id, 3);

      // Polling berikutnya tidak men-toast ulang item yang sama.
      await container
          .read(notificationsControllerProvider.notifier)
          .refresh(silent: true);
      state = container.read(notificationsControllerProvider);
      expect(state.toastQueue, hasLength(1));

      // Event realtime duplikat untuk item yang sama juga tidak dobel.
      reverb.emitNotification(_notif(3), unreadCount: 3);
      await _settle();
      state = container.read(notificationsControllerProvider);
      expect(state.toastQueue, hasLength(1));

      // Item yang sudah di-toast realtime tidak di-toast lagi oleh polling.
      reverb.emitNotification(_notif(4), unreadCount: 4);
      await _settle();
      repo.items = [_notif(4), ...repo.items];
      await container
          .read(notificationsControllerProvider.notifier)
          .refresh(silent: true);
      state = container.read(notificationsControllerProvider);
      expect(state.toastQueue.map((toast) => toast.id), [3, 4]);
    });

    test('pagination sederhana memuat halaman berikutnya', () async {
      final repo = _FakeNotificationsRepo([
        for (var i = 1; i <= 25; i++) _notif(i, read: true),
      ]);
      final container = _container(
        authRepo: _FakeAuthRepo(_admin),
        notificationsRepo: repo,
        reverb: _FakeReverbClient(),
      );

      container.read(notificationsControllerProvider);
      await _settle();
      var state = container.read(notificationsControllerProvider);
      expect(state.items, hasLength(20));
      expect(state.hasMore, isTrue);

      await container.read(notificationsControllerProvider.notifier).loadMore();
      state = container.read(notificationsControllerProvider);
      expect(state.items, hasLength(25));
      expect(state.hasMore, isFalse);
    });

    test('refresh/polling menggabungkan, bukan menimpa: halaman yang '
        'sudah dimuat dan urutan terbaru-dulu dipertahankan', () async {
      final repo = _FakeNotificationsRepo([
        for (var i = 1; i <= 25; i++) _notif(i, read: true),
      ]);
      final container = _container(
        authRepo: _FakeAuthRepo(_admin),
        notificationsRepo: repo,
        reverb: _FakeReverbClient(),
      );

      container.read(notificationsControllerProvider);
      await _settle();
      await container.read(notificationsControllerProvider.notifier).loadMore();
      expect(
        container.read(notificationsControllerProvider).items,
        hasLength(25),
      );

      // Notifikasi baru masuk; polling hanya mengambil halaman pertama,
      // tetapi 5 item halaman kedua tidak boleh hilang dari daftar.
      repo.items = [_notif(26), ...repo.items];
      await container
          .read(notificationsControllerProvider.notifier)
          .refresh(silent: true);
      final state = container.read(notificationsControllerProvider);
      expect(state.items, hasLength(26));
      expect(state.items.first.id, 26);
      expect(state.items.map((item) => item.id).toSet(), hasLength(26));
      expect(state.unreadCount, 1);
      expect(state.currentPage, 2);
      expect(state.hasMore, isFalse);
    });

    test('event realtime selama refresh berjalan tidak hilang ditimpa '
        'snapshot server yang lebih tua, dan tidak dobel', () async {
      final repo = _FakeNotificationsRepo([_notif(1)]);
      final reverb = _FakeReverbClient();
      final container = _container(
        authRepo: _FakeAuthRepo(_admin),
        notificationsRepo: repo,
        reverb: reverb,
      );

      container.read(notificationsControllerProvider);
      await _settle();
      expect(container.read(notificationsControllerProvider).unreadCount, 1);

      // Polling mulai; snapshot-nya belum memuat notifikasi 99.
      final gate = Completer<void>();
      repo.fetchGate = gate;
      final refreshing = container
          .read(notificationsControllerProvider.notifier)
          .refresh(silent: true);
      await _settle();

      // Event realtime 99 sampai dan langsung tampil sebelum polling
      // selesai.
      reverb.emitNotification(_notif(99), unreadCount: 2);
      await _settle();
      var state = container.read(notificationsControllerProvider);
      expect(state.items.first.id, 99);
      expect(state.unreadCount, 2);
      expect(state.toastQueue.map((toast) => toast.id), [99]);

      // Snapshot lama selesai: 99 tetap ada, badge tetap 2, toast tetap
      // satu.
      gate.complete();
      await refreshing;
      state = container.read(notificationsControllerProvider);
      expect(state.items.map((item) => item.id), [99, 1]);
      expect(state.unreadCount, 2);
      expect(state.toastQueue, hasLength(1));

      // Polling berikutnya yang sudah memuat 99 juga tidak mendobelkan
      // daftar maupun toast.
      repo.items = [_notif(99), ...repo.items];
      await container
          .read(notificationsControllerProvider.notifier)
          .refresh(silent: true);
      state = container.read(notificationsControllerProvider);
      expect(state.items.where((item) => item.id == 99), hasLength(1));
      expect(state.unreadCount, 2);
      expect(state.toastQueue, hasLength(1));
    });

    test('tandai dibaca selama refresh berjalan tidak dihidupkan lagi '
        'oleh snapshot lama; badge tetap sinkron', () async {
      final repo = _FakeNotificationsRepo([_notif(1), _notif(2)]);
      final container = _container(
        authRepo: _FakeAuthRepo(_admin),
        notificationsRepo: repo,
        reverb: _FakeReverbClient(),
      );

      container.read(notificationsControllerProvider);
      await _settle();
      expect(container.read(notificationsControllerProvider).unreadCount, 2);

      final gate = Completer<void>();
      repo.fetchGate = gate;
      final refreshing = container
          .read(notificationsControllerProvider.notifier)
          .refresh(silent: true);
      await _settle();

      expect(
        await container
            .read(notificationsControllerProvider.notifier)
            .markRead(1),
        isTrue,
      );
      var state = container.read(notificationsControllerProvider);
      expect(state.unreadCount, 1);

      // Snapshot refresh masih menganggap item 1 belum dibaca.
      gate.complete();
      await refreshing;
      state = container.read(notificationsControllerProvider);
      expect(state.items.firstWhere((item) => item.id == 1).isUnread, isFalse);
      expect(state.unreadCount, 1);
    });

    test('event duplikat setelah item dibaca tidak menghidupkan lagi '
        'badge/toast, dan urutan mengikuti created_at', () async {
      final repo = _FakeNotificationsRepo([
        _notif(1, createdAt: DateTime(2026, 12, 29, 9)),
      ]);
      final reverb = _FakeReverbClient();
      final container = _container(
        authRepo: _FakeAuthRepo(_admin),
        notificationsRepo: repo,
        reverb: reverb,
      );

      container.read(notificationsControllerProvider);
      await _settle();
      await container
          .read(notificationsControllerProvider.notifier)
          .markRead(1);
      expect(container.read(notificationsControllerProvider).unreadCount, 0);

      // Payload event lama (masih unread) datang terlambat.
      reverb.emitNotification(
        _notif(1, createdAt: DateTime(2026, 12, 29, 9)),
        unreadCount: 1,
      );
      await _settle();
      var state = container.read(notificationsControllerProvider);
      expect(state.items.single.isUnread, isFalse);
      expect(state.unreadCount, 0);
      expect(state.toastQueue, isEmpty);

      // Event yang created_at-nya lebih tua menyisip di bawah yang
      // lebih baru, bukan asal menumpuk di atas.
      reverb.emitNotification(
        _notif(2, createdAt: DateTime(2026, 12, 29, 10)),
        unreadCount: 1,
      );
      reverb.emitNotification(
        _notif(3, createdAt: DateTime(2026, 12, 29, 9, 30)),
        unreadCount: 2,
      );
      await _settle();
      state = container.read(notificationsControllerProvider);
      expect(state.items.map((item) => item.id), [2, 3, 1]);
      expect(state.unreadCount, 2);
    });

    test('logout membersihkan state dan melepas langganan; ganti user '
        'tidak membocorkan data lama', () async {
      final authRepo = _FakeAuthRepo(_admin);
      final repo = _FakeNotificationsRepo([_notif(1), _notif(2)]);
      final reverb = _FakeReverbClient();
      final container = _container(
        authRepo: authRepo,
        notificationsRepo: repo,
        reverb: reverb,
      );

      container.read(notificationsControllerProvider);
      await _settle();
      expect(container.read(notificationsControllerProvider).unreadCount, 2);

      await container.read(authControllerProvider.notifier).logout();
      await _settle();
      var state = container.read(notificationsControllerProvider);
      expect(state.items, isEmpty);
      expect(state.unreadCount, 0);
      expect(state.toastQueue, isEmpty);
      expect(reverb.unsubscribed, contains('private-user.1.notifications'));

      // Pengguna lain masuk: data admin sebelumnya tidak tampil.
      repo.items = [
        _notif(99, title: 'Untuk sales', targetPath: '/sales/pesanan/5'),
      ];
      authRepo.user = _sales;
      await container
          .read(authControllerProvider.notifier)
          .login(username: 'budi', password: 'rahasia');
      await _settle();
      state = container.read(notificationsControllerProvider);
      expect(state.items.map((item) => item.id), [99]);
      expect(state.unreadCount, 1);
      expect(reverb.subscribed, contains('private-user.2.notifications'));
    });
  });

  group('Widget', () {
    Widget harness({
      required _FakeAuthRepo authRepo,
      required _FakeNotificationsRepo repo,
      required _FakeReverbClient reverb,
      required Widget child,
    }) {
      return ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(
            AppConfig.fromRaw('http://localhost:8000/api/v1'),
          ),
          authRepositoryProvider.overrideWithValue(authRepo),
          notificationsRepositoryProvider.overrideWithValue(repo),
          reverbClientProvider.overrideWithValue(reverb),
        ],
        child: MaterialApp(home: Scaffold(body: child)),
      );
    }

    testWidgets('lonceng menampilkan badge jumlah belum dibaca', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(
          authRepo: _FakeAuthRepo(_admin),
          repo: _FakeNotificationsRepo([_notif(1), _notif(2), _notif(3)]),
          reverb: _FakeReverbClient(),
          child: NotificationBellButton(onTap: () {}),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('notification-bell')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('notification-badge')),
        findsOneWidget,
      );
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('toast meluncur dari kanan, bertahan, lalu keluar ke kanan; '
        'antrian tampil bergantian', (tester) async {
      final reverb = _FakeReverbClient();
      await tester.pumpWidget(
        harness(
          authRepo: _FakeAuthRepo(_admin),
          repo: _FakeNotificationsRepo(const []),
          reverb: reverb,
          child: const Stack(
            children: [SizedBox.expand(), NotificationToastOverlay()],
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump();

      reverb.emitNotification(_notif(10, title: 'Toast pertama'));
      reverb.emitNotification(_notif(11, title: 'Toast kedua'));
      await tester.pump();
      await tester.pump();

      expect(find.text('Toast pertama'), findsOneWidget);
      expect(find.text('Toast kedua'), findsNothing);

      // Awal animasi: masih bergeser ke kanan dari posisi akhir.
      // .first = SlideTransition toast itu sendiri, bukan transisi rute.
      final slide = tester.widget<SlideTransition>(
        find
            .ancestor(
              of: find.byKey(const ValueKey<String>('notification-toast')),
              matching: find.byType(SlideTransition),
            )
            .first,
      );
      expect(slide.position.value.dx, greaterThan(0));

      await tester.pump(const Duration(milliseconds: 450));
      expect(slide.position.value.dx, 0);

      // Tahan 5 detik lalu meluncur keluar; toast kedua mengambil alih.
      await tester.pump(notificationToastHoldDuration);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text('Toast pertama'), findsNothing);
      expect(find.text('Toast kedua'), findsOneWidget);

      await tester.pump(notificationToastHoldDuration);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text('Toast kedua'), findsNothing);
    });

    testWidgets('polling berkala memunculkan toast tanpa event realtime', (
      tester,
    ) async {
      final repo = _FakeNotificationsRepo([_notif(1, title: 'Lama')]);
      await tester.pumpWidget(
        harness(
          authRepo: _FakeAuthRepo(_admin),
          repo: repo,
          reverb: _FakeReverbClient(),
          child: const Stack(
            children: [SizedBox.expand(), NotificationToastOverlay()],
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      // Muat awal tidak memunculkan pop-up untuk notifikasi lama.
      expect(find.text('Lama'), findsNothing);
      final fetchCallsAfterInitial = repo.fetchCalls;

      repo.items = [_notif(2, title: 'Dari polling'), ...repo.items];
      await tester.pump(NotificationsController.pollingInterval);
      await tester.pump();
      await tester.pump();

      expect(repo.fetchCalls, greaterThan(fetchCallsAfterInitial));
      expect(find.text('Dari polling'), findsOneWidget);
    });

    testWidgets('klik toast menandai dibaca dan membuka target_path', (
      tester,
    ) async {
      final repo = _FakeNotificationsRepo(const []);
      final reverb = _FakeReverbClient();
      final router = GoRouter(
        initialLocation: '/admin/home',
        routes: [
          GoRoute(
            path: '/admin/home',
            builder: (context, state) => const Scaffold(
              body: Stack(
                children: [SizedBox.expand(), NotificationToastOverlay()],
              ),
            ),
          ),
          GoRoute(
            path: '/admin/pesanan/5',
            builder: (context, state) =>
                const Scaffold(body: Text('Detail pesanan 5')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin)),
            notificationsRepositoryProvider.overrideWithValue(repo),
            reverbClientProvider.overrideWithValue(reverb),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump();

      reverb.emitNotification(_notif(20, title: 'Pesanan masuk'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Pesanan masuk'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('notification-toast')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Detail pesanan 5'), findsOneWidget);
      expect(repo.markedRead, [20]);
    });

    testWidgets('halaman daftar: penanda belum dibaca, klik membuka target, '
        'tandai semua dibaca', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _FakeNotificationsRepo([
        _notif(
          1,
          title: 'Belum dibaca satu',
          createdAt: DateTime.utc(2026, 12, 25, 13, 14),
        ),
        _notif(2, title: 'Sudah dibaca', read: true),
      ]);
      final router = GoRouter(
        initialLocation: AppRoutes.adminNotifications,
        routes: [
          GoRoute(
            path: AppRoutes.adminNotifications,
            builder: (context, state) => const NotificationsPage(),
          ),
          GoRoute(
            path: '/admin/pesanan/5',
            builder: (context, state) =>
                const Scaffold(body: Text('Detail pesanan 5')),
          ),
          GoRoute(
            path: AppRoutes.adminHome,
            builder: (context, state) => const Scaffold(body: Text('Beranda')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin)),
            notificationsRepositoryProvider.overrideWithValue(repo),
            reverbClientProvider.overrideWithValue(_FakeReverbClient()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Notifikasi'), findsWidgets);
      expect(find.text('Belum dibaca satu'), findsOneWidget);
      expect(find.text('Belum dibaca'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('notification-unread-dot-1')),
        findsOneWidget,
      );
      expect(find.text('1 notifikasi belum dibaca.'), findsOneWidget);
      // Tiap card menampilkan jam WIB.
      expect(find.text('25 Des 2026 • 20.14 WIB'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('notification-time-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('notification-time-2')),
        findsOneWidget,
      );
      // Tombol tandai semua di mobile selebar konten dan simetris:
      // jarak kiri sama dengan jarak kanan, sejajar card di bawahnya.
      final buttonRect = tester.getRect(
        find.byKey(const ValueKey<String>('notifications-mark-all-read')),
      );
      final cardRect = tester.getRect(
        find.byKey(const ValueKey<String>('notification-item-1')),
      );
      expect(buttonRect.left, cardRect.left);
      expect(buttonRect.right, cardRect.right);
      expect(buttonRect.height, greaterThanOrEqualTo(48));

      await tester.tap(
        find.byKey(const ValueKey<String>('notifications-mark-all-read')),
      );
      await tester.pump();
      await tester.pump();
      expect(repo.markAllCalls, 1);
      expect(find.text('Semua notifikasi sudah dibaca.'), findsOneWidget);
      expect(find.text('Belum dibaca'), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('notification-item-1')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Detail pesanan 5'), findsOneWidget);
    });

    testWidgets('card halaman Notifikasi: payload jam Jakarta berlabel Z '
        'tampil 13.36 WIB, bukan melesat +7 jam', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // Bentuk payload nyata backend 2026-12-29: angka jam Jakarta
      // (13.36 WIB) tetapi berlabel Z, yang sebelumnya tampil 20.36 WIB.
      final fromApi = AppNotification.fromJson(<String, dynamic>{
        'id': 7,
        'type': 'order_created',
        'title': 'Pesanan baru pagi',
        'body': 'Pesanan dari pelanggan masuk.',
        'target_type': 'order',
        'target_id': 5,
        'target_path': '/admin/pesanan/5',
        'read_at': null,
        'created_at': '2026-12-29T13:36:00.000Z',
      });
      await tester.pumpWidget(
        harness(
          authRepo: _FakeAuthRepo(_admin),
          repo: _FakeNotificationsRepo([fromApi]),
          reverb: _FakeReverbClient(),
          child: const NotificationsPage(),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Pesanan baru pagi'), findsOneWidget);
      expect(find.text('29 Des 2026 • 13.36 WIB'), findsOneWidget);
      expect(find.text('29 Des 2026 • 20.36 WIB'), findsNothing);
    });

    testWidgets('halaman Notifikasi terbuka: event realtime langsung '
        'tampil di atas tanpa reload, badge sinkron, tidak dobel dengan '
        'polling, tandai dibaca sinkron', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _FakeNotificationsRepo([
        _notif(1, title: 'Lama belum dibaca', targetPath: null),
      ]);
      final reverb = _FakeReverbClient();
      await tester.pumpWidget(
        harness(
          authRepo: _FakeAuthRepo(_admin),
          repo: repo,
          reverb: reverb,
          child: Column(
            children: [
              NotificationBellButton(onTap: () {}),
              const Expanded(child: NotificationsPage()),
            ],
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(find.text('Lama belum dibaca'), findsOneWidget);
      expect(find.text('1'), findsOneWidget); // badge lonceng
      expect(find.text('1 notifikasi belum dibaca.'), findsOneWidget);

      // Event realtime masuk saat halaman sedang terbuka.
      reverb.emitNotification(
        _notif(2, title: 'Baru realtime', targetPath: null),
        unreadCount: 2,
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Baru realtime'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Baru realtime')).dy,
        lessThan(tester.getTopLeft(find.text('Lama belum dibaca')).dy),
      );
      expect(find.text('2'), findsOneWidget); // badge ikut naik
      expect(find.text('2 notifikasi belum dibaca.'), findsOneWidget);
      expect(find.text('Belum dibaca'), findsNWidgets(2));

      // Polling menemukan item yang sama + event duplikat: tetap satu.
      repo.items = [
        _notif(2, title: 'Baru realtime', targetPath: null),
        ...repo.items,
      ];
      await tester.pump(NotificationsController.pollingInterval);
      await tester.pump();
      await tester.pump();
      reverb.emitNotification(
        _notif(2, title: 'Baru realtime', targetPath: null),
        unreadCount: 2,
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Baru realtime'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('notification-tile-2')),
        findsOneWidget,
      );
      expect(find.text('2'), findsOneWidget);

      // Klik item: titik belum dibaca hilang, badge dan subtitle turun.
      await tester.tap(
        find.byKey(const ValueKey<String>('notification-item-2')),
      );
      await tester.pump();
      await tester.pump();
      expect(repo.markedRead, [2]);
      expect(
        find.byKey(const ValueKey<String>('notification-unread-dot-2')),
        findsNothing,
      );
      expect(find.text('1'), findsOneWidget);
      expect(find.text('1 notifikasi belum dibaca.'), findsOneWidget);

      // Tandai semua: badge hilang, tidak ada label belum dibaca.
      await tester.tap(
        find.byKey(const ValueKey<String>('notifications-mark-all-read')),
      );
      await tester.pump();
      await tester.pump();
      expect(repo.markAllCalls, 1);
      expect(
        find.byKey(const ValueKey<String>('notification-badge')),
        findsNothing,
      );
      expect(find.text('Semua notifikasi sudah dibaca.'), findsOneWidget);
      expect(find.text('Belum dibaca'), findsNothing);
    });

    testWidgets('halaman Notifikasi admin gudang terbuka: polling '
        'menemukan notifikasi baru langsung tampil, event duplikat '
        'tidak mendobelkan', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _FakeNotificationsRepo([
        _notif(1, title: 'Sudah dibaca', read: true, targetPath: null),
      ]);
      final reverb = _FakeReverbClient();
      await tester.pumpWidget(
        harness(
          authRepo: _FakeAuthRepo(_warehouseAdmin),
          repo: repo,
          reverb: reverb,
          child: Column(
            children: [
              NotificationBellButton(onTap: () {}),
              const Expanded(child: NotificationsPage()),
            ],
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(find.text('Sudah dibaca'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('notification-badge')),
        findsNothing,
      );
      expect(reverb.subscribed, contains('private-user.3.notifications'));

      // Realtime mati; notifikasi baru hanya ketahuan lewat polling,
      // halaman yang terbuka langsung menampilkannya di atas.
      repo.items = [
        _notif(2, title: 'Checklist gudang luar', targetPath: null),
        ...repo.items,
      ];
      await tester.pump(NotificationsController.pollingInterval);
      await tester.pump();
      await tester.pump();

      expect(find.text('Checklist gudang luar'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Checklist gudang luar')).dy,
        lessThan(tester.getTopLeft(find.text('Sudah dibaca')).dy),
      );
      expect(find.text('1'), findsOneWidget); // badge lonceng
      expect(find.text('1 notifikasi belum dibaca.'), findsOneWidget);

      // Event realtime untuk item yang sama datang belakangan: tetap
      // satu tile, badge tetap 1.
      reverb.emitNotification(
        _notif(2, title: 'Checklist gudang luar', targetPath: null),
        unreadCount: 1,
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Checklist gudang luar'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('notification-tile-2')),
        findsOneWidget,
      );
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('halaman daftar kosong menampilkan empty state ramah', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(
          authRepo: _FakeAuthRepo(_sales),
          repo: _FakeNotificationsRepo(const []),
          reverb: _FakeReverbClient(),
          child: const NotificationsPage(),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Belum ada notifikasi'), findsOneWidget);
      expect(find.textContaining('Santai dulu'), findsOneWidget);
    });
  });
}
