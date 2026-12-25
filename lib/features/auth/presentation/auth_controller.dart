import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../data/auth_repository.dart';
import '../data/last_username_store.dart';
import '../domain/user_account.dart';

/// Optional hooks registered by feature controllers to clear user-scoped caches
/// on login, logout, or account switch.
final userCacheInvalidatorsProvider = Provider<List<void Function()>>((ref) {
  return <void Function()>[];
});

sealed class AuthState {
  const AuthState();
}

final class AuthInitializing extends AuthState {
  const AuthInitializing();
}

final class AuthRestoreFailed extends AuthState {
  const AuthRestoreFailed(this.failure);

  final ApiFailure failure;
}

final class AuthAuthenticated extends AuthState {
  const AuthAuthenticated(this.user);

  final UserAccount user;
}

final class AuthUnauthenticated extends AuthState {
  const AuthUnauthenticated({
    this.noticeMessage,
    this.isSessionReplaced = false,
    this.isAccountDisabled = false,
    this.isExplicitLogout = false,
  });

  final String? noticeMessage;
  final bool isSessionReplaced;
  final bool isAccountDisabled;
  final bool isExplicitLogout;
}

class AuthController extends Notifier<AuthState> {
  static const Duration idleCheckInterval = Duration(seconds: 60);

  bool _initialized = false;
  bool _isCheckingSession = false;
  bool _isMutatingAuth = false;
  bool _isAppActive = true;
  Timer? _idleTimer;
  StreamSubscription<ApiFailure>? _authFailureSubscription;

  @override
  AuthState build() {
    _authFailureSubscription?.cancel();
    final authEvents = ref.watch(authFailureEventsProvider);
    _authFailureSubscription = authEvents.stream.listen(
      _handleAuthFailureEvent,
    );

    ref.onDispose(() {
      _idleTimer?.cancel();
      _authFailureSubscription?.cancel();
    });

    if (!_initialized) {
      _initialized = true;
      Future.microtask(restoreSession);
    }

    return const AuthInitializing();
  }

  /// Restores session on app startup by checking `AppConfig` and `/auth/me`.
  Future<void> restoreSession() async {
    final config = ref.read(appConfigProvider);
    if (!config.isValid) {
      state = AuthRestoreFailed(
        ConfigurationFailure(
          message:
              config.validationError ??
              'API_BASE_URL belum dikonfigurasi dengan benar.',
        ),
      );
      return;
    }

    state = const AuthInitializing();
    _stopIdleTimer();

    try {
      final user = await ref.read(authRepositoryProvider).restoreSession();
      if (user == null) {
        _clearUserCaches();
        state = const AuthUnauthenticated();
        return;
      }

      _clearUserCaches();
      state = AuthAuthenticated(user);
      _syncIdleTimer();
      unawaited(_rememberUsername(user.username));
    } on SessionReplacedFailure catch (failure) {
      _clearUserCaches();
      state = AuthUnauthenticated(
        noticeMessage: failure.message,
        isSessionReplaced: true,
      );
    } on AccountDisabledFailure catch (failure) {
      _clearUserCaches();
      state = AuthUnauthenticated(
        noticeMessage: failure.message,
        isAccountDisabled: true,
      );
    } on ApiFailure catch (failure) {
      // Network or 5xx errors must NOT log the user out or allow access.
      state = AuthRestoreFailed(failure);
    } catch (_) {
      state = const AuthRestoreFailed(
        InvalidResponseFormatFailure(
          message: 'Gagal memverifikasi sesi pengguna.',
        ),
      );
    }
  }

  /// Logs in using platform-appropriate endpoint (Web cookie vs Mobile Bearer).
  /// Throws [ApiFailure] on failure so the login form can display field/general errors.
  Future<void> login({
    required String username,
    required String password,
  }) async {
    if (_isMutatingAuth) return;
    _isMutatingAuth = true;
    try {
      _clearUserCaches();
      final user = await ref
          .read(authRepositoryProvider)
          .login(username: username, password: password);
      state = AuthAuthenticated(user);
      _syncIdleTimer();
      unawaited(_rememberUsername(user.username));
    } finally {
      _isMutatingAuth = false;
    }
  }

  /// Ingat username terakhir untuk prefill halaman login setelah logout.
  /// Kegagalan penyimpanan lokal tidak boleh mengganggu alur auth.
  Future<void> _rememberUsername(String username) async {
    try {
      await ref.read(lastUsernameStoreProvider).saveLastUsername(username);
    } catch (_) {
      // Abaikan: prefill hanya kenyamanan, bukan syarat login.
    }
  }

  /// Logs out current session and clears all user-scoped state.
  Future<void> logout() async {
    if (_isMutatingAuth) return;
    _isMutatingAuth = true;
    _stopIdleTimer();
    final current = state;
    if (current is AuthAuthenticated) {
      unawaited(_rememberUsername(current.user.username));
    }

    try {
      await ref.read(authRepositoryProvider).logout();
    } on ApiFailure {
      // Even if network fails during logout, clear local session state.
    } finally {
      _clearUserCaches();
      state = const AuthUnauthenticated(isExplicitLogout: true);
      _isMutatingAuth = false;
    }
  }

  /// Called by lifecycle observer when app moves between foreground/background.
  void setAppActive(bool isActive) {
    _isAppActive = isActive;
    if (isActive) {
      _syncIdleTimer();
      if (state is AuthAuthenticated) {
        checkActiveSession();
      }
    } else {
      _stopIdleTimer();
    }
  }

  /// Lightweight session verification via `/auth/me` when authenticated.
  /// Network/5xx errors are ignored so temporary outages do not force logout.
  Future<void> checkActiveSession() async {
    if (state is! AuthAuthenticated || _isCheckingSession || _isMutatingAuth) {
      return;
    }
    _isCheckingSession = true;
    try {
      final user = await ref.read(authRepositoryProvider).fetchMe();
      final current = state;
      if (current is AuthAuthenticated) {
        if (!user.isActive) {
          _stopIdleTimer();
          unawaited(ref.read(apiClientProvider).platformDelegate.clearToken());
          _clearUserCaches();
          state = const AuthUnauthenticated(
            noticeMessage: 'Akun Anda telah dinonaktifkan oleh administrator.',
            isAccountDisabled: true,
          );
          return;
        }
        if (current.user != user) {
          state = AuthAuthenticated(user);
        }
      }
    } on ApiFailure {
      // Auth invalidation events (401/SESSION_REPLACED/ACCOUNT_DISABLED) are
      // handled via `_handleAuthFailureEvent`; network/5xx errors keep session.
    } finally {
      _isCheckingSession = false;
    }
  }

  void clearNotice() {
    final current = state;
    if (current is AuthUnauthenticated && current.noticeMessage != null) {
      state = const AuthUnauthenticated();
    }
  }

  void _handleAuthFailureEvent(ApiFailure failure) {
    if (state is! AuthAuthenticated) {
      return;
    }

    _stopIdleTimer();
    unawaited(ref.read(apiClientProvider).platformDelegate.clearToken());
    _clearUserCaches();

    if (failure is SessionReplacedFailure) {
      state = AuthUnauthenticated(
        noticeMessage: failure.message,
        isSessionReplaced: true,
      );
      return;
    }

    if (failure is AccountDisabledFailure) {
      state = AuthUnauthenticated(
        noticeMessage: failure.message,
        isAccountDisabled: true,
      );
      return;
    }

    if (failure is UnauthenticatedFailure) {
      state = AuthUnauthenticated(noticeMessage: failure.message);
    }
  }

  void _syncIdleTimer() {
    _stopIdleTimer();
    if (!_isAppActive || state is! AuthAuthenticated) {
      return;
    }
    _idleTimer = Timer.periodic(idleCheckInterval, (_) {
      checkActiveSession();
    });
  }

  void _stopIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  void _clearUserCaches() {
    final invalidators = ref.read(userCacheInvalidatorsProvider);
    for (final invalidate in invalidators) {
      invalidate();
    }
  }
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);
