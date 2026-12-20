import '../../../core/network/api_failure.dart';

enum UserRole {
  administrator,
  sales,
  warehouse;

  String get apiValue => switch (this) {
    UserRole.administrator => 'administrator',
    UserRole.sales => 'sales',
    UserRole.warehouse => 'warehouse',
  };

  String get displayLabel => switch (this) {
    UserRole.administrator => 'Administrator',
    UserRole.sales => 'Sales',
    UserRole.warehouse => 'Gudang',
  };

  static UserRole fromApiValue(dynamic value) {
    if (value is! String) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "role" pengguna tidak valid.',
      );
    }
    return switch (value.trim()) {
      'administrator' => UserRole.administrator,
      'sales' => UserRole.sales,
      'warehouse' => UserRole.warehouse,
      _ => throw const InvalidResponseFormatFailure(
        message: 'Role pengguna tidak dikenali oleh aplikasi.',
      ),
    };
  }
}

class UserAccount {
  const UserAccount({
    required this.id,
    required this.name,
    required this.username,
    required this.role,
    required this.isActive,
    this.storeId,
    this.storeName,
    this.createdAt,
    this.updatedAt,
  });

  final int id;
  final String name;
  final String username;
  final UserRole role;
  final bool isActive;
  final int? storeId;
  final String? storeName;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory UserAccount.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Data pengguna pada respons server tidak valid.',
      );
    }

    final id = json['id'];
    final name = json['name'];
    final username = json['username'];
    final isActive = json['is_active'];

    if (id is! int) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "id" pengguna tidak valid.',
      );
    }
    if (name is! String || name.trim().isEmpty) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "name" pengguna tidak valid.',
      );
    }
    if (username is! String || username.trim().isEmpty) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "username" pengguna tidak valid.',
      );
    }
    if (isActive is! bool) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "is_active" pengguna tidak valid.',
      );
    }

    final role = UserRole.fromApiValue(json['role']);
    final store = json['store'];
    final storeId = json['store_id'] is int
        ? json['store_id'] as int
        : (store is Map<String, dynamic> && store['id'] is int
              ? store['id'] as int
              : null);
    final storeName =
        store is Map<String, dynamic> &&
            store['name'] is String &&
            (store['name'] as String).trim().isNotEmpty
        ? (store['name'] as String).trim()
        : null;

    return UserAccount(
      id: id,
      name: name.trim(),
      username: username.trim(),
      role: role,
      isActive: isActive,
      storeId: storeId,
      storeName: storeName,
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }

  static DateTime? _parseDateTime(dynamic value) {
    if (value is! String || value.trim().isEmpty) return null;
    return DateTime.tryParse(value.trim());
  }

  UserAccount copyWith({
    int? id,
    String? name,
    String? username,
    UserRole? role,
    bool? isActive,
    int? storeId,
    String? storeName,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserAccount(
      id: id ?? this.id,
      name: name ?? this.name,
      username: username ?? this.username,
      role: role ?? this.role,
      isActive: isActive ?? this.isActive,
      storeId: storeId ?? this.storeId,
      storeName: storeName ?? this.storeName,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is UserAccount &&
        other.id == id &&
        other.name == name &&
        other.username == username &&
        other.role == role &&
        other.isActive == isActive &&
        other.storeId == storeId &&
        other.storeName == storeName;
  }

  @override
  int get hashCode =>
      Object.hash(id, name, username, role, isActive, storeId, storeName);
}
