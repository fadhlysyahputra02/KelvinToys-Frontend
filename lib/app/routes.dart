import '../features/auth/domain/user_account.dart';

/// Canonical URL paths and safe redirect helpers for Kelvin Toys.
class AppRoutes {
  AppRoutes._();

  static const String startup = '/startup';
  static const String login = '/masuk';
  static const String connection = '/koneksi';

  // Admin canonical paths
  static const String adminHome = '/admin/home';
  static const String adminProducts = '/admin/barang';
  static const String adminProductCreate = '/admin/barang/tambah';
  static const String adminProductImport = '/admin/barang/import';
  static String adminProductDetail(int id) => '/admin/barang/$id';
  static String adminProductEdit(int id) => '/admin/barang/$id/ubah';
  static String adminProductCost(int id) => '/admin/barang/$id/modal';
  static String adminProductCostHistory(int id) =>
      '/admin/barang/$id/riwayat-modal';

  static const String adminInitialStock = '/admin/inventory/stok-awal';
  static const String adminRestock = '/admin/inventory/restock';
  static const String adminReceipts = '/admin/inventory/penerimaan';
  static String adminReceiptDetail(int id) => '/admin/inventory/penerimaan/$id';
  static const String adminMovements = '/admin/inventory/pergerakan';

  static const String adminCustomers = '/admin/pelanggan';
  static const String adminCustomerCreate = '/admin/pelanggan/tambah';
  static String adminCustomerDetail(int id) => '/admin/pelanggan/$id';
  static String adminCustomerEdit(int id) => '/admin/pelanggan/$id/ubah';

  static const String adminOrders = '/admin/pesanan';
  static const String adminOrderCreate = '/admin/pesanan/tambah';
  static String adminOrderDetail(int id) => '/admin/pesanan/$id';
  static String adminOrderEdit(int id) => '/admin/pesanan/$id/ubah';
  static String adminOrderRevise(int id) => '/admin/pesanan/$id/revisi';
  static String adminOrderFinalize(int id) => '/admin/pesanan/$id/finalisasi';

  static const String adminTransactions = '/admin/riwayat-penjualan';
  static String adminSaleDetail(int id) => '/admin/riwayat-penjualan/$id';
  static String adminSaleInvoice(int id) =>
      '/admin/riwayat-penjualan/$id/struk';
  static String adminSaleReturnCreate(int id) =>
      '/admin/riwayat-penjualan/$id/retur';

  static const String adminReturns = '/admin/retur';
  static String adminReturnDetail(int id) => '/admin/retur/$id';
  static String adminReturnReceipt(int id) => '/admin/retur/$id/bukti';

  static const String adminNotifications = '/admin/notifikasi';
  static const String adminReports = '/admin/laporan';

  /// Satu halaman Akun Karyawan (Sales/Admin Gudang multi-akses)
  /// menggantikan halaman pengguna sales/gudang/admin gudang terpisah.
  static const String adminEmployees = '/admin/akun-karyawan';

  /// Path lama halaman akun terpisah; dialihkan ke [adminEmployees].
  static const String adminSalesUsers = '/admin/pengguna-sales';
  static const String adminWarehouseUsers = '/admin/pengguna-gudang';
  static const String adminStockLocations = '/admin/gudang-luar';

  /// Halaman Transfer Stok antar gudang (Admin Utama).
  static const String adminStockTransfer = '/admin/transfer-stok';
  static const String adminStockTransferCreateSupplier =
      '/admin/transfer-stok/kirim-ke-gudang-luar';
  static const String adminStockTransferCreateMutation =
      '/admin/transfer-stok/mutasi-ke-store';
  static const String adminStockTransferHistory =
      '/admin/transfer-stok/semua-riwayat';

  /// Persetujuan perubahan qty admin gudang (Admin Utama).
  static const String adminQtyApprovals = '/admin/persetujuan-qty';
  static const String adminWarehouseChecklists = '/admin/checklist-gudang';
  static String adminWarehouseChecklistDetail(int orderId) =>
      '/admin/checklist-gudang/$orderId';
  static const String adminPrinter = '/admin/printer';
  static const String adminSettings = '/admin/pengaturan';

  // Sales canonical paths
  static const String salesHome = '/sales/home';
  static const String salesProducts = '/sales/barang';
  static String salesProductDetail(int id) => '/sales/barang/$id';

  static const String salesCustomers = '/sales/pelanggan';
  static String salesCustomerDetail(int id) => '/sales/pelanggan/$id';

  static const String salesOrders = '/sales/pesanan';
  static const String salesOrderCreate = '/sales/pesanan/tambah';
  static String salesOrderDetail(int id) => '/sales/pesanan/$id';
  static String salesOrderEdit(int id) => '/sales/pesanan/$id/ubah';

  static const String salesTransactions = '/sales/riwayat-penjualan';
  static String salesSaleDetail(int id) => '/sales/riwayat-penjualan/$id';

  static const String salesNotifications = '/sales/notifikasi';
  static const String salesReturns = '/sales/retur';
  static String salesReturnDetail(int id) => '/sales/retur/$id';

  // Area Admin Gudang canonical paths. Area gudang store lama sudah
  // dihapus; path barang lama ber-query `area=store`/`area=luar`
  // dialihkan router ke [warehouseProducts].
  static const String warehouseHome = '/gudang/home';
  static const String warehouseChecklists = '/gudang/checklist';
  static String warehouseChecklistDetail(int orderId) =>
      '/gudang/checklist/$orderId';

  /// Barang & qty gudang luar yang ditugaskan ke Admin Gudang.
  static const String warehouseProducts = '/gudang/barang';

  /// Halaman Transfer Stok gudang tugas (Admin Gudang).
  static const String warehouseStockTransfer = '/gudang/transfer-stok';

  /// Form Mutasi ke Store Admin Gudang dari gudang tugasnya sendiri.
  static const String warehouseStockTransferCreateMutation =
      '/gudang/transfer-stok/mutasi-ke-store';
  static const String warehouseStockTransferHistory =
      '/gudang/transfer-stok/semua-riwayat';

  /// Status pengajuan perubahan qty admin gudang sendiri.
  static const String warehouseQtyApprovals = '/gudang/persetujuan-qty';
  static const String warehouseStockMovements = '/gudang/riwayat-stok';
  static const String warehouseNotifications = '/gudang/notifikasi';

  /// Beranda gabungan karyawan multi-akses (menu/jalan pintas semua akses).
  static const String employeeHome = '/beranda';

  // Role-aware helpers
  static String homeFor(UserRole role) => switch (role) {
    UserRole.administrator => adminHome,
    UserRole.sales => salesHome,
    UserRole.warehouseAdmin => warehouseHome,
  };

  static String productsFor(UserRole role) => switch (role) {
    UserRole.administrator => adminProducts,
    UserRole.sales => salesProducts,
    UserRole.warehouseAdmin => warehouseProducts,
  };

  static String productDetailFor(UserRole role, int id) =>
      role == UserRole.administrator
      ? adminProductDetail(id)
      : salesProductDetail(id);

  static String customersFor(UserRole role) =>
      role == UserRole.administrator ? adminCustomers : salesCustomers;

  static String customerDetailFor(UserRole role, int id) =>
      role == UserRole.administrator
      ? adminCustomerDetail(id)
      : salesCustomerDetail(id);

  static String ordersFor(UserRole role) =>
      role == UserRole.administrator ? adminOrders : salesOrders;

  static String orderCreateFor(UserRole role) =>
      role == UserRole.administrator ? adminOrderCreate : salesOrderCreate;

  static String orderDetailFor(UserRole role, int id) =>
      role == UserRole.administrator
      ? adminOrderDetail(id)
      : salesOrderDetail(id);

  static String orderEditFor(UserRole role, int id) =>
      role == UserRole.administrator ? adminOrderEdit(id) : salesOrderEdit(id);

  static String transactionsFor(UserRole role) =>
      role == UserRole.administrator ? adminTransactions : salesTransactions;

  static String saleDetailFor(UserRole role, int id) =>
      role == UserRole.administrator
      ? adminSaleDetail(id)
      : salesSaleDetail(id);

  static String notificationsFor(UserRole role) => switch (role) {
    UserRole.administrator => adminNotifications,
    UserRole.sales => salesNotifications,
    UserRole.warehouseAdmin => warehouseNotifications,
  };

  static String returnsFor(UserRole role) =>
      role == UserRole.administrator ? adminReturns : salesReturns;

  static String returnDetailFor(UserRole role, int id) =>
      role == UserRole.administrator
      ? adminReturnDetail(id)
      : salesReturnDetail(id);

  // --- Helper berbasis akun (multi-akses) ---

  /// Beranda akun: admin ke dashboard admin, karyawan multi-akses ke
  /// beranda gabungan, karyawan satu akses ke beranda areanya.
  static String homeForUser(UserAccount user) {
    if (user.isAdministrator) return adminHome;
    if (user.isMultiAccess) return employeeHome;
    if (user.hasSalesAccess) return salesHome;
    if (user.hasWarehouseAreaAccess) return warehouseHome;
    return homeFor(user.role);
  }

  /// Prefix area yang boleh dimasuki akun sesuai aksesnya.
  static bool canAccessPath(UserAccount user, String path) {
    if (user.isAdministrator) {
      return path == '/admin' || path.startsWith('/admin/');
    }
    if (path == employeeHome) return true;
    if (path == '/sales' || path.startsWith('/sales/')) {
      return user.hasSalesAccess;
    }
    if (path == '/gudang' || path.startsWith('/gudang/')) {
      return user.hasWarehouseAreaAccess;
    }
    if (path == '/admin' || path.startsWith('/admin/')) return false;
    return true;
  }

  /// Halaman notifikasi akun; mengikuti area yang sedang dibuka bila
  /// akun punya akses ke area itu, selain itu area akses pertamanya.
  static String notificationsForUser(
    UserAccount user, {
    String? currentLocation,
  }) {
    if (user.isAdministrator) return adminNotifications;
    if (currentLocation != null &&
        currentLocation.startsWith('/gudang') &&
        user.hasWarehouseAreaAccess) {
      return warehouseNotifications;
    }
    if (currentLocation != null &&
        currentLocation.startsWith('/sales') &&
        user.hasSalesAccess) {
      return salesNotifications;
    }
    if (user.hasSalesAccess) return salesNotifications;
    if (user.hasWarehouseAreaAccess) return warehouseNotifications;
    return notificationsFor(user.role);
  }

  static bool isTopLevelLocation(String path) {
    return path == adminHome ||
        path == adminProducts ||
        path == adminCustomers ||
        path == adminOrders ||
        path == adminTransactions ||
        path == adminReturns ||
        path == adminReports ||
        path == adminEmployees ||
        path == adminSalesUsers ||
        path == adminWarehouseUsers ||
        path == adminStockLocations ||
        path == adminStockTransfer ||
        path == adminQtyApprovals ||
        path == adminWarehouseChecklists ||
        path == adminPrinter ||
        path == adminSettings ||
        path == adminNotifications ||
        path == salesNotifications ||
        path == salesHome ||
        path == salesProducts ||
        path == salesCustomers ||
        path == salesOrders ||
        path == salesTransactions ||
        path == salesReturns ||
        path == warehouseHome ||
        path == warehouseChecklists ||
        path == warehouseProducts ||
        path == warehouseStockTransfer ||
        path == warehouseQtyApprovals ||
        path == warehouseStockMovements ||
        path == warehouseNotifications ||
        path == employeeHome;
  }

  /// Maps legacy paths to canonical paths, optionally scoped to [role].
  /// Returns `null` if [path] is not a known legacy path.
  static String? mapLegacyPath(String path, {UserRole? role}) {
    if (path == '/login') return login;
    if (path == '/connection') return connection;
    if (path == '/admin') return adminHome;
    if (path == '/sales') return salesHome;
    if (path == '/gudang') return warehouseHome;

    if (path == '/notifikasi' || path == '/notifications') {
      if (role == null) return null;
      return notificationsFor(role);
    }
    // Halaman akun terpisah lama diganti satu halaman Akun Karyawan.
    if (path == adminSalesUsers || path == adminWarehouseUsers) {
      return adminEmployees;
    }
    // Alur lama Persetujuan/Pengajuan Perpindahan, Transfer Langsung,
    // dan Riwayat Transfer sudah dihapus. Semua path lamanya (termasuk
    // subpath dari bookmark/notifikasi lama) dialihkan ke Transfer Stok.
    const legacyAdminTransferPaths = <String>[
      '/admin/persetujuan-perpindahan',
      '/admin/pengajuan-pindah-stok',
      '/admin/transfer-langsung',
      '/admin/riwayat-transfer',
    ];
    if (legacyAdminTransferPaths.any(
      (legacy) => path == legacy || path.startsWith('$legacy/'),
    )) {
      return adminStockTransfer;
    }
    const legacyWarehouseTransferPaths = <String>[
      '/gudang/pengajuan-perpindahan',
      '/gudang/pengajuan-pindah-stok',
      '/gudang/transfer-langsung',
      '/gudang/riwayat-transfer',
    ];
    if (legacyWarehouseTransferPaths.any(
      (legacy) => path == legacy || path.startsWith('$legacy/'),
    )) {
      return warehouseStockTransfer;
    }
    if (RegExp(r'^/riwayat-transfer(?:/\d+)?$').hasMatch(path)) {
      return role != null && role.isWarehouseArea
          ? warehouseStockTransfer
          : adminStockTransfer;
    }
    if (path == '/admin/sales') return adminEmployees;
    if (path == '/admin/reports') return adminReports;
    if (path == '/admin/products/new') return adminProductCreate;
    if (path == '/admin/customers/new') return adminCustomerCreate;
    if (path == '/admin/inventory/initial-stock') return adminInitialStock;
    if (path == '/admin/inventory/receipts') return adminReceipts;
    if (path == '/admin/inventory/movements') return adminMovements;

    final adminProductEditMatch = RegExp(
      r'^/admin/products/([^/]+)/edit$',
    ).firstMatch(path);
    if (adminProductEditMatch != null) {
      return '/admin/barang/${adminProductEditMatch.group(1)}/ubah';
    }

    final adminProductCostMatch = RegExp(
      r'^/admin/products/([^/]+)/cost$',
    ).firstMatch(path);
    if (adminProductCostMatch != null) {
      return '/admin/barang/${adminProductCostMatch.group(1)}/modal';
    }

    final adminProductCostHistoryMatch = RegExp(
      r'^/admin/products/([^/]+)/cost-history$',
    ).firstMatch(path);
    if (adminProductCostHistoryMatch != null) {
      return '/admin/barang/${adminProductCostHistoryMatch.group(1)}/riwayat-modal';
    }

    final adminCustomerEditMatch = RegExp(
      r'^/admin/customers/([^/]+)/edit$',
    ).firstMatch(path);
    if (adminCustomerEditMatch != null) {
      return '/admin/pelanggan/${adminCustomerEditMatch.group(1)}/ubah';
    }

    final receiptDetailMatch = RegExp(
      r'^/admin/inventory/receipts/([^/]+)$',
    ).firstMatch(path);
    if (receiptDetailMatch != null) {
      return '/admin/inventory/penerimaan/${receiptDetailMatch.group(1)}';
    }

    final orderReviseMatch = RegExp(
      r'^/admin/orders/([^/]+)/revise$',
    ).firstMatch(path);
    if (orderReviseMatch != null) {
      return '/admin/pesanan/${orderReviseMatch.group(1)}/revisi';
    }

    final orderFinalizeMatch = RegExp(
      r'^/admin/orders/([^/]+)/finalize$',
    ).firstMatch(path);
    if (orderFinalizeMatch != null) {
      return '/admin/pesanan/${orderFinalizeMatch.group(1)}/finalisasi';
    }

    final saleInvoiceMatch = RegExp(
      r'^/admin/sales/([^/]+)/invoice$',
    ).firstMatch(path);
    if (saleInvoiceMatch != null) {
      return '/admin/riwayat-penjualan/${saleInvoiceMatch.group(1)}/struk';
    }

    final saleReturnMatch = RegExp(
      r'^/admin/sales/([^/]+)/return$',
    ).firstMatch(path);
    if (saleReturnMatch != null) {
      return '/admin/riwayat-penjualan/${saleReturnMatch.group(1)}/retur';
    }

    final returnReceiptMatch = RegExp(
      r'^/admin/returns/([^/]+)/receipt$',
    ).firstMatch(path);
    if (returnReceiptMatch != null) {
      return '/admin/retur/${returnReceiptMatch.group(1)}/bukti';
    }

    if (role == null || role.isWarehouseArea) return null;
    final prefix = role == UserRole.administrator ? '/admin' : '/sales';

    if (path == '/products' || path == '/inventory') {
      return '$prefix/barang';
    }
    final sharedProductMatch = RegExp(
      r'^/(?:products|inventory)/([^/]+)$',
    ).firstMatch(path);
    if (sharedProductMatch != null) {
      return '$prefix/barang/${sharedProductMatch.group(1)}';
    }

    if (path == '/customers') return '$prefix/pelanggan';
    final sharedCustomerMatch = RegExp(
      r'^/customers/([^/]+)$',
    ).firstMatch(path);
    if (sharedCustomerMatch != null) {
      return '$prefix/pelanggan/${sharedCustomerMatch.group(1)}';
    }

    if (path == '/orders') return '$prefix/pesanan';
    if (path == '/orders/new') return '$prefix/pesanan/tambah';
    final sharedOrderEditMatch = RegExp(
      r'^/orders/([^/]+)/edit$',
    ).firstMatch(path);
    if (sharedOrderEditMatch != null) {
      return '$prefix/pesanan/${sharedOrderEditMatch.group(1)}/ubah';
    }
    final sharedOrderMatch = RegExp(r'^/orders/([^/]+)$').firstMatch(path);
    if (sharedOrderMatch != null) {
      return '$prefix/pesanan/${sharedOrderMatch.group(1)}';
    }

    if (path == '/transactions') return '$prefix/riwayat-penjualan';
    final sharedTxMatch = RegExp(r'^/transactions/([^/]+)$').firstMatch(path);
    if (sharedTxMatch != null) {
      return '$prefix/riwayat-penjualan/${sharedTxMatch.group(1)}';
    }

    if (path == '/returns') return '$prefix/retur';
    final sharedReturnMatch = RegExp(r'^/returns/([^/]+)$').firstMatch(path);
    if (sharedReturnMatch != null) {
      return '$prefix/retur/${sharedReturnMatch.group(1)}';
    }

    return null;
  }

  /// Seperti [mapLegacyPath], tetapi untuk akun multi-akses: path
  /// bersama (mis. `/orders`) diarahkan ke area Sales bila akun punya
  /// akses Sales, dan notifikasi mengikuti akses akun.
  static String? mapLegacyPathForUser(
    String path, {
    required UserAccount user,
  }) {
    if (path == '/notifikasi' || path == '/notifications') {
      return notificationsForUser(user);
    }
    final effectiveRole = user.isAdministrator
        ? UserRole.administrator
        : user.hasSalesAccess
        ? UserRole.sales
        : user.hasWarehouseAreaAccess
        ? UserRole.warehouseAdmin
        : user.role;
    return mapLegacyPath(path, role: effectiveRole);
  }

  /// Validates and normalizes an internal redirect target for [role].
  ///
  /// Rejects external URLs, protocol-relative (`//`) paths, auth/utility
  /// paths, and paths outside the user's permitted role prefix.
  static String? sanitizeInternalRedirect(
    String? raw, {
    required UserRole role,
  }) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (!trimmed.startsWith('/') || trimmed.startsWith('//')) return null;
    if (trimmed.contains('\\') ||
        trimmed.contains('\r') ||
        trimmed.contains('\n')) {
      return null;
    }

    final parsed = Uri.tryParse(trimmed);
    if (parsed == null || parsed.hasScheme || parsed.hasAuthority) return null;

    var path = parsed.path;
    if (path.isEmpty || path == '/') return null;
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    if (path == startup ||
        path == login ||
        path == '/login' ||
        path == connection ||
        path == '/connection') {
      return null;
    }

    final mapped = mapLegacyPath(path, role: role);
    if (mapped != null) {
      path = mapped;
    }

    final allowedPrefix = switch (role) {
      UserRole.administrator => '/admin/',
      UserRole.sales => '/sales/',
      UserRole.warehouseAdmin => '/gudang/',
    };
    if (!path.startsWith(allowedPrefix)) {
      return null;
    }

    if (!_matchesKnownRolePath(path, role)) {
      return null;
    }

    return parsed.hasQuery ? '$path?${parsed.query}' : path;
  }

  /// Seperti [sanitizeInternalRedirect], tetapi menerima semua area
  /// yang sesuai akses akun (mis. `/sales/...` dan `/gudang/...` untuk
  /// akun Sales + Admin Gudang) dan menolak area tanpa akses.
  static String? sanitizeInternalRedirectForUser(
    String? raw, {
    required UserAccount user,
  }) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (!trimmed.startsWith('/') || trimmed.startsWith('//')) return null;
    if (trimmed.contains('\\') ||
        trimmed.contains('\r') ||
        trimmed.contains('\n')) {
      return null;
    }

    final parsed = Uri.tryParse(trimmed);
    if (parsed == null || parsed.hasScheme || parsed.hasAuthority) return null;

    var path = parsed.path;
    if (path.isEmpty || path == '/') return null;
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    if (path == startup ||
        path == login ||
        path == '/login' ||
        path == connection ||
        path == '/connection') {
      return null;
    }

    final mapped = mapLegacyPathForUser(path, user: user);
    if (mapped != null) {
      path = mapped;
    }

    if (!canAccessPath(user, path)) return null;
    if (!_matchesKnownUserPath(path, user)) return null;

    return parsed.hasQuery ? '$path?${parsed.query}' : path;
  }

  static bool _matchesKnownUserPath(String path, UserAccount user) {
    if (user.isAdministrator) {
      return _matchesKnownRolePath(path, UserRole.administrator);
    }
    if (path == employeeHome) return true;
    if (user.hasSalesAccess && _matchesKnownRolePath(path, UserRole.sales)) {
      return true;
    }
    if (user.hasWarehouseAreaAccess &&
        _matchesKnownRolePath(path, UserRole.warehouseAdmin)) {
      return true;
    }
    return false;
  }

  static bool _matchesKnownRolePath(String path, UserRole role) {
    if (role == UserRole.administrator) {
      const staticPaths = <String>{
        adminHome,
        adminProducts,
        adminProductCreate,
        adminProductImport,
        adminInitialStock,
        adminRestock,
        adminReceipts,
        adminMovements,
        adminCustomers,
        adminCustomerCreate,
        adminOrders,
        adminOrderCreate,
        adminTransactions,
        adminReturns,
        adminReports,
        adminEmployees,
        adminStockLocations,
        adminStockTransfer,
        adminStockTransferCreateSupplier,
        adminStockTransferCreateMutation,
        adminStockTransferHistory,
        adminQtyApprovals,
        adminWarehouseChecklists,
        adminPrinter,
        adminSettings,
        adminNotifications,
      };
      if (staticPaths.contains(path)) return true;

      return RegExp(
            r'^/admin/barang/\d+(?:/(?:ubah|modal|riwayat-modal))?$',
          ).hasMatch(path) ||
          RegExp(r'^/admin/inventory/penerimaan/\d+$').hasMatch(path) ||
          RegExp(r'^/admin/pelanggan/\d+(?:/ubah)?$').hasMatch(path) ||
          RegExp(
            r'^/admin/pesanan/\d+(?:/(?:ubah|revisi|finalisasi))?$',
          ).hasMatch(path) ||
          RegExp(
            r'^/admin/riwayat-penjualan/\d+(?:/(?:struk|retur))?$',
          ).hasMatch(path) ||
          RegExp(r'^/admin/retur/\d+(?:/bukti)?$').hasMatch(path) ||
          RegExp(r'^/admin/checklist-gudang/\d+$').hasMatch(path);
    }

    if (role.isWarehouseArea) {
      const warehouseStaticPaths = <String>{
        warehouseHome,
        warehouseChecklists,
        warehouseProducts,
        warehouseStockTransfer,
        warehouseStockTransferCreateMutation,
        warehouseStockTransferHistory,
        warehouseQtyApprovals,
        warehouseStockMovements,
        warehouseNotifications,
      };
      if (warehouseStaticPaths.contains(path)) return true;

      return RegExp(r'^/gudang/checklist/\d+$').hasMatch(path);
    }

    const salesStaticPaths = <String>{
      salesHome,
      salesProducts,
      salesCustomers,
      salesOrders,
      salesOrderCreate,
      salesTransactions,
      salesReturns,
      salesNotifications,
    };
    if (salesStaticPaths.contains(path)) return true;

    return RegExp(r'^/sales/barang/\d+$').hasMatch(path) ||
        RegExp(r'^/sales/pelanggan/\d+$').hasMatch(path) ||
        RegExp(r'^/sales/pesanan/\d+(?:/ubah)?$').hasMatch(path) ||
        RegExp(r'^/sales/riwayat-penjualan/\d+$').hasMatch(path) ||
        RegExp(r'^/sales/retur/\d+$').hasMatch(path);
  }
}
