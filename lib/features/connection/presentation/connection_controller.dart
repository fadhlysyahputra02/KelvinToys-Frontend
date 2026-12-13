import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_failure.dart';
import '../data/connection_repository.dart';
import '../domain/health_status.dart';

/// State for the initial backend connection check screen.
sealed class ConnectionCheckState {
  const ConnectionCheckState();
}

final class ConnectionCheckInitial extends ConnectionCheckState {
  const ConnectionCheckInitial();
}

final class ConnectionCheckLoading extends ConnectionCheckState {
  const ConnectionCheckLoading();
}

final class ConnectionCheckSuccess extends ConnectionCheckState {
  const ConnectionCheckSuccess(this.healthStatus);

  final HealthStatus healthStatus;
}

final class ConnectionCheckFailure extends ConnectionCheckState {
  const ConnectionCheckFailure(this.failure);

  final ApiFailure failure;
}

class ConnectionController extends Notifier<ConnectionCheckState> {
  @override
  ConnectionCheckState build() {
    final config = ref.watch(appConfigProvider);
    if (!config.isValid) {
      return ConnectionCheckFailure(
        ConfigurationFailure(
          message:
              config.validationError ??
              'API_BASE_URL belum dikonfigurasi dengan benar.',
        ),
      );
    }
    return const ConnectionCheckInitial();
  }

  Future<void> checkConnection() async {
    if (state is ConnectionCheckLoading) {
      return;
    }

    final config = ref.read(appConfigProvider);
    if (!config.isValid) {
      state = ConnectionCheckFailure(
        ConfigurationFailure(
          message:
              config.validationError ??
              'API_BASE_URL belum dikonfigurasi dengan benar.',
        ),
      );
      return;
    }

    state = const ConnectionCheckLoading();

    try {
      final repository = ref.read(connectionRepositoryProvider);
      final result = await repository.checkHealth();
      state = ConnectionCheckSuccess(result);
    } on ApiFailure catch (failure) {
      state = ConnectionCheckFailure(failure);
    } catch (_) {
      state = const ConnectionCheckFailure(
        InvalidResponseFormatFailure(
          message:
              'Terjadi kesalahan tak terduga saat memproses respons server.',
        ),
      );
    }
  }
}

final connectionControllerProvider =
    NotifierProvider<ConnectionController, ConnectionCheckState>(
      ConnectionController.new,
    );
