import '../../../core/network/api_failure.dart';
import '../../auth/domain/user_account.dart';

class PaginationMeta {
  const PaginationMeta({
    required this.currentPage,
    required this.perPage,
    required this.total,
    required this.lastPage,
  });

  final int currentPage;
  final int perPage;
  final int total;
  final int lastPage;

  bool get hasPreviousPage => currentPage > 1;
  bool get hasNextPage => currentPage < lastPage;

  factory PaginationMeta.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Metadata pagination tidak valid.',
      );
    }

    final currentPage = json['current_page'];
    final perPage = json['per_page'];
    final total = json['total'];
    final lastPage = json['last_page'];

    if (currentPage is! int ||
        perPage is! int ||
        total is! int ||
        lastPage is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Field pagination pada respons server tidak valid.',
      );
    }

    return PaginationMeta(
      currentPage: currentPage,
      perPage: perPage,
      total: total,
      lastPage: lastPage,
    );
  }
}

class SalesPageResult {
  const SalesPageResult({required this.items, required this.pagination});

  final List<UserAccount> items;
  final PaginationMeta pagination;

  factory SalesPageResult.fromJson(dynamic json) {
    if (json is! Map<String, dynamic> || json['success'] != true) {
      throw const InvalidResponseFormatFailure(
        message: 'Format respons daftar sales tidak sesuai kontrak.',
      );
    }

    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data" daftar sales tidak valid.',
      );
    }

    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "items" daftar sales tidak valid.',
      );
    }

    final items = rawItems.map(UserAccount.fromJson).toList();
    final pagination = PaginationMeta.fromJson(data['pagination']);

    return SalesPageResult(items: items, pagination: pagination);
  }
}
