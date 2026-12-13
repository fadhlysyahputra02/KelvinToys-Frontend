import '../../../core/network/api_failure.dart';
import '../../sales_management/domain/sales_page_result.dart';

class Customer {
  const Customer({
    required this.id,
    required this.name,
    required this.isActive,
    required this.version,
    this.createdAt,
    this.updatedAt,
  });

  final int id;
  final String name;
  final bool isActive;
  final int version;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory Customer.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data customer pada respons server tidak valid.',
      );
    }

    final id = json['id'];
    final name = json['name'];
    final isActive = json['is_active'];
    final version = json['version'];

    if (id is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "id" customer tidak valid.',
      );
    }
    if (name is! String || name.trim().isEmpty) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "name" customer tidak valid.',
      );
    }
    if (isActive is! bool) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "is_active" customer tidak valid.',
      );
    }
    if (version is! int || version < 1) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "version" customer tidak valid.',
      );
    }

    return Customer(
      id: id,
      name: name.trim(),
      isActive: isActive,
      version: version,
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }

  static DateTime? _parseDateTime(dynamic value) {
    if (value is! String || value.trim().isEmpty) return null;
    return DateTime.tryParse(value.trim());
  }
}

class CustomerPageResult {
  const CustomerPageResult({required this.items, required this.pagination});

  final List<Customer> items;
  final PaginationMeta pagination;

  factory CustomerPageResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons daftar customer tidak sesuai kontrak.',
      );
    }

    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" daftar customer tidak valid.',
      );
    }

    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "items" daftar customer tidak valid.',
      );
    }

    return CustomerPageResult(
      items: rawItems.map(Customer.fromJson).toList(),
      pagination: PaginationMeta.fromJson(data['pagination']),
    );
  }
}
