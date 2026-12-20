import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../domain/app_notification.dart';

abstract interface class NotificationsRepository {
  Future<NotificationPageResult> fetchNotifications({
    int page = 1,
    int perPage = 20,
    bool unreadOnly = false,
  });

  Future<int> fetchUnreadCount();

  /// Tandai satu notifikasi dibaca. Mengembalikan `unread_count` terbaru
  /// bila server menyertakannya, atau `null` bila tidak.
  Future<int?> markRead(int id);

  /// Tandai semua notifikasi dibaca. Mengembalikan `unread_count` terbaru
  /// bila server menyertakannya, atau `null` bila tidak.
  Future<int?> markAllRead();
}

class ApiNotificationsRepository implements NotificationsRepository {
  const ApiNotificationsRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String baseEndpoint = '/notifications';

  final ApiClient _apiClient;

  // Semua panggilan notifikasi bersifat latar/non-kritis: kegagalan auth di
  // sini tidak boleh memaksa logout (endpoint bisa saja belum ter-deploy di
  // suatu environment). Sesi yang benar-benar berakhir tetap ditangani
  // panggilan API utama lain.
  @override
  Future<NotificationPageResult> fetchNotifications({
    int page = 1,
    int perPage = 20,
    bool unreadOnly = false,
  }) async {
    final json = await _apiClient.get(
      baseEndpoint,
      queryParameters: <String, dynamic>{
        'page': page,
        'per_page': perPage,
        if (unreadOnly) 'unread_only': '1',
      },
      notifyAuthFailure: false,
    );

    final data = _extractData(json);
    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Format daftar notifikasi tidak sesuai kontrak.',
      );
    }

    final items = <AppNotification>[];
    for (final raw in rawItems) {
      final item = AppNotification.tryFromJson(raw);
      if (item != null) items.add(item);
    }

    final unreadCount =
        _asInt(data['unread_count']) ??
        items.where((item) => item.isUnread).length;

    // Metadata pagination bersifat opsional pada kontrak; bila tidak ada,
    // halaman penuh dianggap pertanda mungkin masih ada halaman berikutnya.
    final meta = data['meta'] is Map<String, dynamic>
        ? data['meta'] as Map<String, dynamic>
        : data;
    final currentPage = _asInt(meta['current_page']) ?? page;
    final lastPage = _asInt(meta['last_page']);
    final hasMore = lastPage != null
        ? currentPage < lastPage
        : items.length >= perPage;

    return NotificationPageResult(
      items: items,
      unreadCount: unreadCount < 0 ? 0 : unreadCount,
      currentPage: currentPage,
      hasMore: hasMore,
    );
  }

  @override
  Future<int> fetchUnreadCount() async {
    final json = await _apiClient.get(
      '$baseEndpoint/unread-count',
      notifyAuthFailure: false,
    );
    final count = _extractUnreadCount(json);
    if (count == null) {
      throw const InvalidResponseFormatFailure(
        message: 'Format jumlah notifikasi belum dibaca tidak sesuai kontrak.',
      );
    }
    return count < 0 ? 0 : count;
  }

  @override
  Future<int?> markRead(int id) async {
    final json = await _apiClient.post(
      '$baseEndpoint/$id/read',
      notifyAuthFailure: false,
    );
    return _extractUnreadCount(json);
  }

  @override
  Future<int?> markAllRead() async {
    final json = await _apiClient.post(
      '$baseEndpoint/read-all',
      notifyAuthFailure: false,
    );
    return _extractUnreadCount(json);
  }

  /// Ambil map `data` dari envelope `{success, data}`; toleran bila server
  /// mengirim payload langsung tanpa envelope.
  Map<String, dynamic> _extractData(dynamic json) {
    if (json is Map<String, dynamic>) {
      final data = json['data'];
      if (data is Map<String, dynamic>) return data;
      if (json.containsKey('items') || json.containsKey('unread_count')) {
        return json;
      }
    }
    throw const InvalidResponseFormatFailure(
      message: 'Format respons notifikasi tidak sesuai kontrak.',
    );
  }

  int? _extractUnreadCount(dynamic json) {
    if (json is! Map<String, dynamic>) return null;
    final direct = _asInt(json['unread_count']);
    if (direct != null) return direct;
    final data = json['data'];
    if (data is Map<String, dynamic>) {
      return _asInt(data['unread_count']);
    }
    return null;
  }

  static int? _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }
}

final notificationsRepositoryProvider = Provider<NotificationsRepository>((
  ref,
) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiNotificationsRepository(apiClient: apiClient);
});
