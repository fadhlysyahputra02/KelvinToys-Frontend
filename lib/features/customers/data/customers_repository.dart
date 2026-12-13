import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_failure.dart';
import '../domain/customer.dart';

abstract interface class CustomersRepository {
  Future<CustomerPageResult> fetchCustomers({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  });

  Future<Customer> fetchCustomerDetail(int id);

  Future<Customer> createCustomer({
    required String name,
    required bool isActive,
    bool acknowledgeSimilarName = false,
  });

  Future<Customer> updateCustomerName({
    required int id,
    required String name,
    required int version,
    bool acknowledgeSimilarName = false,
  });

  Future<Customer> updateCustomerStatus({
    required int id,
    required bool isActive,
    required int version,
  });
}

class ApiCustomersRepository implements CustomersRepository {
  const ApiCustomersRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String baseEndpoint = '/customers';
  static const String adminEndpoint = '/admin/customers';

  final ApiClient _apiClient;

  @override
  Future<CustomerPageResult> fetchCustomers({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) async {
    final query = <String, dynamic>{
      'page': page,
      'per_page': perPage,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      if (isActive != null) 'is_active': isActive ? '1' : '0',
      if (sortBy != null && sortBy.isNotEmpty) 'sort_by': sortBy,
      if (sortDir != null && sortDir.isNotEmpty) 'sort_dir': sortDir,
    };

    final json = await _apiClient.get(baseEndpoint, queryParameters: query);
    return CustomerPageResult.fromJson(json);
  }

  @override
  Future<Customer> fetchCustomerDetail(int id) async {
    final json = await _apiClient.get('$baseEndpoint/$id');
    return _extractCustomer(json);
  }

  @override
  Future<Customer> createCustomer({
    required String name,
    required bool isActive,
    bool acknowledgeSimilarName = false,
  }) async {
    final json = await _apiClient.post(
      adminEndpoint,
      data: <String, dynamic>{
        'name': name.trim(),
        'is_active': isActive,
        if (acknowledgeSimilarName) 'acknowledge_similar_name': true,
      },
    );
    return _extractCustomer(json);
  }

  @override
  Future<Customer> updateCustomerName({
    required int id,
    required String name,
    required int version,
    bool acknowledgeSimilarName = false,
  }) async {
    final json = await _apiClient.patch(
      '$adminEndpoint/$id',
      data: <String, dynamic>{
        'name': name.trim(),
        'version': version,
        if (acknowledgeSimilarName) 'acknowledge_similar_name': true,
      },
    );
    return _extractCustomer(json);
  }

  @override
  Future<Customer> updateCustomerStatus({
    required int id,
    required bool isActive,
    required int version,
  }) async {
    final json = await _apiClient.patch(
      '$adminEndpoint/$id/status',
      data: <String, dynamic>{'is_active': isActive, 'version': version},
    );
    return _extractCustomer(json);
  }

  Customer _extractCustomer(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons data customer tidak sesuai kontrak.',
      );
    }

    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" customer tidak valid.',
      );
    }

    final customerJson = data['customer'] ?? data;
    return Customer.fromJson(customerJson);
  }
}

final customersRepositoryProvider = Provider<CustomersRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiCustomersRepository(apiClient: apiClient);
});
