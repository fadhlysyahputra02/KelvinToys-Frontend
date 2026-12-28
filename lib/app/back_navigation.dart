import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/widgets/app_snackbar.dart';
import '../features/auth/domain/user_account.dart';
import 'routes.dart';

/// Injectable app exit callback so tests can verify double-back-to-exit
/// without killing the test VM.
final appExitActionProvider = Provider<Future<void> Function()>((ref) {
  return () => SystemNavigator.pop();
});

/// Injectable clock for double-back-to-exit window checks.
final backExitClockProvider = Provider<DateTime Function()>((ref) {
  return DateTime.now;
});

/// Tracks the two-step "press back again to exit" confirmation on root pages.
class DoubleBackExitTracker {
  DoubleBackExitTracker({this.window = const Duration(seconds: 2)});

  final Duration window;
  DateTime? _lastAttemptAt;

  void reset() {
    _lastAttemptAt = null;
  }

  /// Returns `true` if the user pressed back a second time inside [window] and
  /// triggers [onExit]; otherwise shows the Indonesian prompt snackbar.
  Future<bool> handleRootBack({
    required DateTime Function() now,
    required Future<void> Function() onExit,
  }) async {
    final current = now();
    final previous = _lastAttemptAt;
    if (previous != null && current.difference(previous) <= window) {
      _lastAttemptAt = null;
      await onExit();
      return true;
    }
    _lastAttemptAt = current;
    AppSnackBar.showInfo(
      'Tekan kembali sekali lagi untuk menutup aplikasi',
      dedupeKey: 'exit_app_prompt',
      cooldown: Duration.zero,
      duration: const Duration(seconds: 2),
      icon: Icons.exit_to_app_rounded,
    );
    return false;
  }
}

/// Maintains in-session route history so hardware/gesture Back navigates to the
/// previous visited page instead of terminating the app, even when pages use
/// `context.go(...)` across a flat `ShellRoute`.
class AppBackHistory {
  final List<String> _entries = <String>[];

  List<String> get entries => List<String>.unmodifiable(_entries);

  String? get current => _entries.isEmpty ? null : _entries.last;

  bool get hasPrevious => _entries.length > 1;

  void clear() {
    _entries.clear();
  }

  /// Synchronizes the stack when [uri] becomes active.
  ///
  /// - Entering the role's home route resets the stack so Home is always the
  ///   root ("halaman paling depan").
  /// - Returning to the immediately preceding route pops the top rather than
  ///   creating loops.
  /// - Query-only changes on the same base path replace the top entry cleanly.
  void recordVisit(Uri uri, {required UserRole? role}) {
    final path = uri.path;
    if (path.isEmpty ||
        path == AppRoutes.startup ||
        path == AppRoutes.login ||
        path == AppRoutes.connection) {
      return;
    }

    final fullUri = uri.toString();

    if (path == AppRoutes.adminHome ||
        path == AppRoutes.salesHome ||
        path == AppRoutes.warehouseHome ||
        path == AppRoutes.employeeHome) {
      _entries
        ..clear()
        ..add(path);
      return;
    }

    if (_entries.isNotEmpty) {
      final topUri = Uri.tryParse(_entries.last);
      if (topUri?.path == path) {
        _entries[_entries.length - 1] = fullUri;
        return;
      }
      if (_entries.length >= 2) {
        final prevUri = Uri.tryParse(_entries[_entries.length - 2]);
        if (prevUri?.path == path) {
          _entries.removeLast();
          _entries[_entries.length - 1] = fullUri;
          return;
        }
      }
    }

    _entries.add(fullUri);
    if (_entries.length > 40) {
      _entries.removeAt(0);
    }
  }

  /// Removes the current route and returns the route to return to, or resolves
  /// a safe parent route when entered via deep link.
  String popPrevious({required String currentPath, required UserRole? role}) {
    if (_entries.length > 1) {
      _entries.removeLast();
      return _entries.last;
    }
    return fallbackParentFor(currentPath, role: role);
  }

  /// Halaman paling depan: semua halaman utama shell (dashboard, barang,
  /// pelanggan, pesanan, dan destinasi sidebar/bottom nav lainnya untuk
  /// admin, sales, dan gudang) plus halaman login. Back di sini tidak
  /// langsung keluar aplikasi, melainkan meminta konfirmasi tekan
  /// kembali sekali lagi. Halaman dalam/detail/form bukan halaman
  /// depan, sehingga back tetap kembali ke halaman sebelumnya.
  static bool isFrontPage(String path) {
    return path == AppRoutes.login || AppRoutes.isTopLevelLocation(path);
  }

  static String fallbackParentFor(String path, {UserRole? role}) {
    if ((role?.isWarehouseArea ?? false) || path.startsWith('/gudang')) {
      if (path.startsWith('/gudang/checklist/')) {
        return AppRoutes.warehouseChecklists;
      }
      return AppRoutes.warehouseHome;
    }
    if (path.startsWith('/admin/checklist-gudang/')) {
      return AppRoutes.adminWarehouseChecklists;
    }
    final isSales = role == UserRole.sales || path.startsWith('/sales');
    final prefix = isSales ? '/sales' : '/admin';

    if (path.startsWith('$prefix/barang/') && path != '$prefix/barang') {
      return '$prefix/barang';
    }
    if (path.startsWith('$prefix/inventory/') && path != '$prefix/barang') {
      return '$prefix/barang';
    }
    if (path.startsWith('$prefix/pelanggan/') && path != '$prefix/pelanggan') {
      return '$prefix/pelanggan';
    }
    if (path.startsWith('$prefix/pesanan/') && path != '$prefix/pesanan') {
      return '$prefix/pesanan';
    }
    if (path.startsWith('$prefix/riwayat-penjualan/') &&
        path != '$prefix/riwayat-penjualan') {
      return '$prefix/riwayat-penjualan';
    }
    if (path.startsWith('$prefix/retur/') && path != '$prefix/retur') {
      return '$prefix/retur';
    }
    return isSales ? AppRoutes.salesHome : AppRoutes.adminHome;
  }
}
