import '../../../core/network/api_failure.dart';

enum UserRole {
  administrator,
  sales,
  warehouse,

  /// Admin gudang luar: hanya stok + checklist gudang luarnya sendiri,
  /// tanpa harga/modal/menu lain.
  warehouseAdmin;

  String get apiValue => switch (this) {
    UserRole.administrator => 'administrator',
    UserRole.sales => 'sales',
    UserRole.warehouse => 'warehouse',
    UserRole.warehouseAdmin => 'admin_gudang',
  };

  String get displayLabel => switch (this) {
    UserRole.administrator => 'Administrator',
    UserRole.sales => 'Sales',
    UserRole.warehouse => 'Gudang',
    UserRole.warehouseAdmin => 'Admin Gudang Luar',
  };

  /// Role gudang (store maupun luar) memakai area `/gudang`.
  bool get isWarehouseArea =>
      this == UserRole.warehouse || this == UserRole.warehouseAdmin;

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
      'admin_gudang' => UserRole.warehouseAdmin,
      _ => throw const InvalidResponseFormatFailure(
        message: 'Role pengguna tidak dikenali oleh aplikasi.',
      ),
    };
  }
}

/// Akses karyawan yang bisa digabung dalam satu akun.
///
/// Satu akun karyawan dapat memiliki lebih dari satu akses (mis. Sales +
/// Gudang) tanpa memilih role saat login; menu dan routing mengikuti
/// gabungan aksesnya. Administrator utama bukan akses karyawan.
enum UserAccess {
  sales,
  warehouse,
  warehouseAdmin;

  String get apiValue => switch (this) {
    UserAccess.sales => 'sales',
    UserAccess.warehouse => 'warehouse',
    UserAccess.warehouseAdmin => 'admin_gudang',
  };

  String get displayLabel => switch (this) {
    UserAccess.sales => 'Sales',
    UserAccess.warehouse => 'Gudang',
    UserAccess.warehouseAdmin => 'Admin Gudang',
  };

  /// Akses gudang (store maupun luar) memakai area `/gudang`.
  bool get isWarehouseArea =>
      this == UserAccess.warehouse || this == UserAccess.warehouseAdmin;

  static UserAccess? tryFromApiValue(dynamic value) {
    if (value is! String) return null;
    return switch (value.trim()) {
      'sales' => UserAccess.sales,
      'warehouse' => UserAccess.warehouse,
      'admin_gudang' => UserAccess.warehouseAdmin,
      _ => null,
    };
  }

  /// Akses turunan dari role lama (akun satu role / respons lama tanpa
  /// field `accesses`). Administrator tidak punya akses karyawan.
  static Set<UserAccess> fromRole(UserRole role) => switch (role) {
    UserRole.administrator => const <UserAccess>{},
    UserRole.sales => const <UserAccess>{UserAccess.sales},
    UserRole.warehouse => const <UserAccess>{UserAccess.warehouse},
    UserRole.warehouseAdmin => const <UserAccess>{UserAccess.warehouseAdmin},
  };

  /// Parse field `accesses` backend secara toleran.
  ///
  /// Mengembalikan `null` bila field absen/bukan daftar/tidak ada nilai
  /// yang dikenali, supaya pemanggil menurunkan akses dari `role` lama.
  static Set<UserAccess>? tryParseList(dynamic value) {
    if (value is! List) return null;
    final parsed = <UserAccess>{};
    for (final entry in value) {
      final access = tryFromApiValue(entry);
      if (access != null) parsed.add(access);
    }
    return parsed.isEmpty ? null : parsed;
  }
}

class UserAccount {
  const UserAccount({
    required this.id,
    required this.name,
    required this.username,
    required this.role,
    required this.isActive,
    Set<UserAccess>? accesses,
    this.storeId,
    this.storeName,
    this.stockLocationId,
    this.stockLocationName,
    this.stockLocationType,
    this.createdAt,
    this.updatedAt,
  }) : _accesses = accesses;

  final int id;
  final String name;
  final String username;

  /// Role utama lama dari backend; tetap ada untuk kompatibilitas.
  /// Hak menu/routing karyawan ditentukan [accesses], bukan role ini.
  final UserRole role;
  final bool isActive;

  final Set<UserAccess>? _accesses;

  /// Gabungan akses karyawan akun ini.
  ///
  /// Bila backend belum mengirim `accesses` (akun/respons lama satu
  /// role), akses diturunkan dari [role] agar akun lama tetap jalan.
  Set<UserAccess> get accesses => _accesses ?? UserAccess.fromRole(role);

  bool get isAdministrator => role == UserRole.administrator;

  bool hasAccess(UserAccess access) => accesses.contains(access);

  bool get hasSalesAccess => hasAccess(UserAccess.sales);
  bool get hasWarehouseAccess => hasAccess(UserAccess.warehouse);
  bool get hasWarehouseAdminAccess => hasAccess(UserAccess.warehouseAdmin);

  /// Punya akses area gudang (`/gudang`): Gudang dan/atau Admin Gudang.
  bool get hasWarehouseAreaAccess =>
      hasWarehouseAccess || hasWarehouseAdminAccess;

  bool get isMultiAccess => accesses.length > 1;

  /// Label akses terurut tetap Sales, Gudang, Admin Gudang.
  List<String> get accessLabels => <String>[
    for (final access in UserAccess.values)
      if (accesses.contains(access)) access.displayLabel,
  ];

  /// `Sales + Gudang`; administrator tampil `Administrator`.
  String get accessDisplayLabel =>
      isAdministrator ? 'Administrator' : accessLabels.join(' + ');
  final int? storeId;
  final String? storeName;

  /// Gudang luar yang dikelola role `admin_gudang` (null untuk role lain).
  final int? stockLocationId;
  final String? stockLocationName;
  final String? stockLocationType;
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

    final stockLocation = json['stock_location'];
    final stockLocationMap = stockLocation is Map<String, dynamic>
        ? stockLocation
        : null;
    final stockLocationId = json['stock_location_id'] is int
        ? json['stock_location_id'] as int
        : (stockLocationMap?['id'] is int
              ? stockLocationMap!['id'] as int
              : null);
    final rawLocationName =
        json['stock_location_name'] ?? stockLocationMap?['name'];
    final rawLocationType =
        json['stock_location_type'] ?? stockLocationMap?['type'];

    return UserAccount(
      id: id,
      name: name.trim(),
      username: username.trim(),
      role: role,
      isActive: isActive,
      // Field baru multi-akses; absen/kosong pada respons lama berarti
      // akses diturunkan dari role (lihat getter `accesses`).
      accesses: UserAccess.tryParseList(json['accesses']),
      storeId: storeId,
      storeName: storeName,
      stockLocationId: stockLocationId,
      stockLocationName:
          rawLocationName is String && rawLocationName.trim().isNotEmpty
          ? rawLocationName.trim()
          : null,
      stockLocationType:
          rawLocationType is String && rawLocationType.trim().isNotEmpty
          ? rawLocationType.trim()
          : null,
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
    Set<UserAccess>? accesses,
    int? storeId,
    String? storeName,
    int? stockLocationId,
    String? stockLocationName,
    String? stockLocationType,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserAccount(
      id: id ?? this.id,
      name: name ?? this.name,
      username: username ?? this.username,
      role: role ?? this.role,
      isActive: isActive ?? this.isActive,
      accesses: accesses ?? _accesses,
      storeId: storeId ?? this.storeId,
      storeName: storeName ?? this.storeName,
      stockLocationId: stockLocationId ?? this.stockLocationId,
      stockLocationName: stockLocationName ?? this.stockLocationName,
      stockLocationType: stockLocationType ?? this.stockLocationType,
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
        other.accesses.length == accesses.length &&
        other.accesses.containsAll(accesses) &&
        other.storeId == storeId &&
        other.storeName == storeName &&
        other.stockLocationId == stockLocationId &&
        other.stockLocationName == stockLocationName;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    username,
    role,
    isActive,
    Object.hashAll(UserAccess.values.where(accesses.contains)),
    storeId,
    storeName,
    stockLocationId,
    stockLocationName,
  );
}
