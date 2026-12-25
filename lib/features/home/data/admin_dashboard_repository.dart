import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../domain/admin_dashboard.dart';

final adminDashboardRepositoryProvider = Provider<AdminDashboardRepository>((
  ref,
) {
  return DioAdminDashboardRepository(apiClient: ref.watch(apiClientProvider));
});

/// Data dashboard admin; di-invalidate saat pull-to-refresh / tombol refresh.
final adminDashboardProvider = FutureProvider<AdminDashboardData>(
  (ref) => ref.watch(adminDashboardRepositoryProvider).fetchDashboard(),
  // Error ditampilkan dengan tombol Coba Lagi, bukan retry diam-diam.
  retry: (retryCount, error) => null,
);

abstract class AdminDashboardRepository {
  Future<AdminDashboardData> fetchDashboard();
}

class DioAdminDashboardRepository implements AdminDashboardRepository {
  DioAdminDashboardRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<AdminDashboardData> fetchDashboard() async {
    final envelope = await _apiClient.get('/admin/dashboard');
    final data = envelope['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Payload data dashboard dari server tidak valid.',
      );
    }
    return AdminDashboardData.fromJson(data);
  }
}
