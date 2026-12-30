import 'dart:async';

import 'package:flutter/material.dart';

/// Handler muat ulang data halaman yang sedang dibuka.
///
/// Satu handler yang sama dipakai dua pemicu:
/// - tarik ke bawah (pull-to-refresh) di aplikasi mobile/APK, dan
/// - ikon refresh di app bar paling atas pada web.
///
/// Handler wajib aman terhadap isian form: halaman form hanya memuat
/// ulang data referensi/server yang tidak menimpa ketikan pengguna,
/// atau menunda muat ulang penuh selama ada perubahan belum tersimpan.
typedef PageRefreshHandler = Future<void> Function();

class _PageRefreshRegistration {
  _PageRefreshRegistration(this.token, this.handler);

  final Object token;
  PageRefreshHandler handler;
}

/// Registry handler refresh halaman aktif.
///
/// Halaman mendaftarkan handler-nya lewat
/// `ResponsiveCenterContainer.onRefresh`; pendaftaran terakhir yang
/// masih terpasang adalah halaman teratas (halaman yang sedang dibuka),
/// sehingga halaman di bawahnya pada tumpukan navigasi tidak ikut
/// ter-refresh. Saat halaman teratas ditutup, handler halaman di
/// bawahnya otomatis menjadi aktif lagi.
class PageRefreshRegistry extends ChangeNotifier {
  final List<_PageRefreshRegistration> _registrations =
      <_PageRefreshRegistration>[];
  bool _isRefreshing = false;
  bool _notifyScheduled = false;
  bool _disposed = false;

  /// Ada halaman aktif yang bisa di-refresh dari app bar.
  bool get hasHandler => _registrations.isNotEmpty;

  /// Refresh (dari tarikan maupun ikon app bar) sedang berjalan.
  bool get isRefreshing => _isRefreshing;

  Object register(PageRefreshHandler handler) {
    final token = Object();
    _registrations.add(_PageRefreshRegistration(token, handler));
    _scheduleNotify();
    return token;
  }

  void update(Object token, PageRefreshHandler handler) {
    for (final registration in _registrations) {
      if (identical(registration.token, token)) {
        registration.handler = handler;
        return;
      }
    }
  }

  void unregister(Object token) {
    _registrations.removeWhere(
      (registration) => identical(registration.token, token),
    );
    _scheduleNotify();
  }

  /// Jalankan handler halaman aktif (ikon refresh app bar web).
  Future<void> refreshCurrentPage() async {
    if (_registrations.isEmpty) return;
    await runHandler(_registrations.last.handler);
  }

  /// Jalankan satu handler dengan penjagaan anti-dobel: tarikan dan
  /// ikon app bar yang bersamaan hanya memicu satu muat ulang.
  ///
  /// Kegagalan handler tidak dilempar ulang: halaman menampilkan
  /// keadaan error-nya sendiri, dan pemicu dari app bar tidak boleh
  /// menjadi async error tanpa penanganan.
  Future<void> runHandler(PageRefreshHandler handler) async {
    if (_isRefreshing) return;
    _isRefreshing = true;
    _notifyNow();
    try {
      await handler();
    } catch (error, stackTrace) {
      debugPrint('Refresh halaman gagal: $error\n$stackTrace');
    } finally {
      _isRefreshing = false;
      _notifyNow();
    }
  }

  // Pendaftaran terjadi saat halaman dibangun/dibongkar, jadi
  // pemberitahuan ke app bar ditunda satu microtask agar tidak ada
  // setState di tengah fase build.
  void _scheduleNotify() {
    if (_disposed || _notifyScheduled) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      _notifyNow();
    });
  }

  void _notifyNow() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Menyediakan [PageRefreshRegistry] untuk shell aplikasi.
///
/// App bar dan halaman di bawahnya berbagi registry yang sama.
/// Halaman di luar scope (mis. login) tetap bisa pull-to-refresh,
/// hanya tidak terdaftar ke ikon app bar.
class PageRefreshScope extends StatefulWidget {
  const PageRefreshScope({required this.child, this.registry, super.key});

  final Widget child;

  /// Registry dari luar, terutama untuk pengujian.
  final PageRefreshRegistry? registry;

  static PageRefreshRegistry? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_PageRefreshInherited>()
        ?.registry;
  }

  @override
  State<PageRefreshScope> createState() => _PageRefreshScopeState();
}

class _PageRefreshScopeState extends State<PageRefreshScope> {
  late final PageRefreshRegistry _registry =
      widget.registry ?? PageRefreshRegistry();

  @override
  void dispose() {
    if (widget.registry == null) {
      _registry.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _PageRefreshInherited(registry: _registry, child: widget.child);
  }
}

class _PageRefreshInherited extends InheritedWidget {
  const _PageRefreshInherited({required this.registry, required super.child});

  final PageRefreshRegistry registry;

  @override
  bool updateShouldNotify(_PageRefreshInherited oldWidget) {
    return registry != oldWidget.registry;
  }
}
