import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../domain/health_status.dart';

/// Contract for checking backend health status.
abstract interface class ConnectionRepository {
  Future<HealthStatus> checkHealth();
}

/// Default implementation that queries `/health` via [ApiClient].
class ApiConnectionRepository implements ConnectionRepository {
  const ApiConnectionRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String healthEndpoint = '/health';

  final ApiClient _apiClient;

  @override
  Future<HealthStatus> checkHealth() async {
    final json = await _apiClient.get(healthEndpoint);
    return HealthStatus.fromJson(json);
  }
}

final connectionRepositoryProvider = Provider<ConnectionRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiConnectionRepository(apiClient: apiClient);
});
