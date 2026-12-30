import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/back_navigation.dart';
import '../../app/routes.dart';
import '../../features/app_update/presentation/app_update_gate.dart';
import '../../features/auth/domain/user_account.dart';
import '../../features/auth/presentation/auth_controller.dart';
import '../../features/notifications/presentation/notification_bell_button.dart';
import '../../features/notifications/presentation/notification_toast_overlay.dart';
import '../../features/notifications/presentation/notification_ui_helpers.dart';
import '../../features/notifications/presentation/notifications_controller.dart';
import '../config/app_config.dart';
import '../drafts/local_draft_manager.dart';
import '../drafts/widgets/form_draft_banner.dart';
import '../navigation/navigation_guard.dart';
import '../network/connection_status.dart';
import '../theme/app_theme.dart';
import 'brand_logo.dart';
import 'page_refresh.dart';
import 'responsive_layout.dart';
import 'status_badge.dart';

class _ShellDestination {
  const _ShellDestination({
    required this.label,
    required this.route,
    required this.icon,
    required this.selectedIcon,
    required this.matchesPrefixes,
    this.isNotifications = false,
  });

  final String label;
  final String route;
  final IconData icon;
  final IconData selectedIcon;
  final List<String> matchesPrefixes;

  /// Destinasi notifikasi menampilkan badge jumlah belum dibaca.
  final bool isNotifications;

  bool matches(String location, {Uri? uri}) {
    for (final prefix in matchesPrefixes) {
      if (location == prefix || location.startsWith('$prefix/')) {
        return true;
      }
    }
    return false;
  }
}

const List<_ShellDestination> _adminDestinations = <_ShellDestination>[
  _ShellDestination(
    label: 'Beranda',
    route: AppRoutes.adminHome,
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
    matchesPrefixes: <String>[AppRoutes.adminHome],
  ),
  _ShellDestination(
    label: 'Barang & Stok',
    route: AppRoutes.adminProducts,
    icon: Icons.inventory_2_outlined,
    selectedIcon: Icons.inventory_2,
    matchesPrefixes: <String>[AppRoutes.adminProducts, '/admin/inventory'],
  ),
  _ShellDestination(
    label: 'Pelanggan',
    route: AppRoutes.adminCustomers,
    icon: Icons.store_mall_directory_outlined,
    selectedIcon: Icons.store_mall_directory,
    matchesPrefixes: <String>[AppRoutes.adminCustomers],
  ),
  _ShellDestination(
    label: 'Pesanan',
    route: AppRoutes.adminOrders,
    icon: Icons.receipt_long_outlined,
    selectedIcon: Icons.receipt_long,
    matchesPrefixes: <String>[AppRoutes.adminOrders],
  ),
  _ShellDestination(
    label: 'Riwayat Penjualan',
    route: AppRoutes.adminTransactions,
    icon: Icons.point_of_sale_outlined,
    selectedIcon: Icons.point_of_sale,
    matchesPrefixes: <String>[AppRoutes.adminTransactions],
  ),
  _ShellDestination(
    label: 'Retur',
    route: AppRoutes.adminReturns,
    icon: Icons.assignment_return_outlined,
    selectedIcon: Icons.assignment_return,
    matchesPrefixes: <String>[AppRoutes.adminReturns],
  ),
  _ShellDestination(
    label: 'Laporan',
    route: AppRoutes.adminReports,
    icon: Icons.bar_chart_outlined,
    selectedIcon: Icons.bar_chart,
    matchesPrefixes: <String>[AppRoutes.adminReports],
  ),
  _ShellDestination(
    label: 'Akun Karyawan',
    route: AppRoutes.adminEmployees,
    icon: Icons.group_outlined,
    selectedIcon: Icons.group,
    matchesPrefixes: <String>[AppRoutes.adminEmployees],
  ),
  _ShellDestination(
    label: 'Gudang Luar',
    route: AppRoutes.adminStockLocations,
    icon: Icons.warehouse_outlined,
    selectedIcon: Icons.warehouse,
    matchesPrefixes: <String>[AppRoutes.adminStockLocations],
  ),
  _ShellDestination(
    label: 'Transfer Stok',
    route: AppRoutes.adminStockTransfer,
    icon: Icons.swap_horiz_outlined,
    selectedIcon: Icons.swap_horiz,
    matchesPrefixes: <String>[AppRoutes.adminStockTransfer],
  ),
  _ShellDestination(
    label: 'Persetujuan Qty',
    route: AppRoutes.adminQtyApprovals,
    icon: Icons.fact_check_outlined,
    selectedIcon: Icons.fact_check,
    matchesPrefixes: <String>[AppRoutes.adminQtyApprovals],
  ),
  _ShellDestination(
    label: 'Checklist Gudang',
    route: AppRoutes.adminWarehouseChecklists,
    icon: Icons.checklist_rounded,
    selectedIcon: Icons.checklist_rounded,
    matchesPrefixes: <String>[AppRoutes.adminWarehouseChecklists],
  ),
  _ShellDestination(
    label: 'Notifikasi',
    route: AppRoutes.adminNotifications,
    icon: Icons.notifications_outlined,
    selectedIcon: Icons.notifications_rounded,
    matchesPrefixes: <String>[AppRoutes.adminNotifications],
    isNotifications: true,
  ),
  _ShellDestination(
    label: 'Printer',
    route: AppRoutes.adminPrinter,
    icon: Icons.print_outlined,
    selectedIcon: Icons.print,
    matchesPrefixes: <String>[AppRoutes.adminPrinter],
  ),
  _ShellDestination(
    label: 'Pengaturan',
    route: AppRoutes.adminSettings,
    icon: Icons.settings_outlined,
    selectedIcon: Icons.settings,
    matchesPrefixes: <String>[AppRoutes.adminSettings],
  ),
];

const List<_ShellDestination> _salesDestinations = <_ShellDestination>[
  _ShellDestination(
    label: 'Beranda',
    route: AppRoutes.salesHome,
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
    matchesPrefixes: <String>[AppRoutes.salesHome],
  ),
  _ShellDestination(
    label: 'Barang & Stok',
    route: AppRoutes.salesProducts,
    icon: Icons.inventory_2_outlined,
    selectedIcon: Icons.inventory_2,
    matchesPrefixes: <String>[AppRoutes.salesProducts],
  ),
  _ShellDestination(
    label: 'Pelanggan',
    route: AppRoutes.salesCustomers,
    icon: Icons.store_mall_directory_outlined,
    selectedIcon: Icons.store_mall_directory,
    matchesPrefixes: <String>[AppRoutes.salesCustomers],
  ),
  _ShellDestination(
    label: 'Pesanan',
    route: AppRoutes.salesOrders,
    icon: Icons.receipt_long_outlined,
    selectedIcon: Icons.receipt_long,
    matchesPrefixes: <String>[AppRoutes.salesOrders],
  ),
  _ShellDestination(
    label: 'Riwayat Penjualan',
    route: AppRoutes.salesTransactions,
    icon: Icons.point_of_sale_outlined,
    selectedIcon: Icons.point_of_sale,
    matchesPrefixes: <String>[AppRoutes.salesTransactions],
  ),
  _ShellDestination(
    label: 'Retur',
    route: AppRoutes.salesReturns,
    icon: Icons.assignment_return_outlined,
    selectedIcon: Icons.assignment_return,
    matchesPrefixes: <String>[AppRoutes.salesReturns],
  ),
  _ShellDestination(
    label: 'Notifikasi',
    route: AppRoutes.salesNotifications,
    icon: Icons.notifications_outlined,
    selectedIcon: Icons.notifications_rounded,
    matchesPrefixes: <String>[AppRoutes.salesNotifications],
    isNotifications: true,
  ),
];

const List<_ShellDestination> _warehouseDestinations = <_ShellDestination>[
  _ShellDestination(
    label: 'Beranda',
    route: AppRoutes.warehouseHome,
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
    matchesPrefixes: <String>[AppRoutes.warehouseHome],
  ),
  _ShellDestination(
    label: 'Checklist',
    route: AppRoutes.warehouseChecklists,
    icon: Icons.checklist_rounded,
    selectedIcon: Icons.checklist_rounded,
    matchesPrefixes: <String>[AppRoutes.warehouseChecklists],
  ),
  _ShellDestination(
    label: 'Barang Gudang Luar',
    route: AppRoutes.warehouseProducts,
    icon: Icons.inventory_2_outlined,
    selectedIcon: Icons.inventory_2,
    matchesPrefixes: <String>[AppRoutes.warehouseProducts],
  ),
  _ShellDestination(
    label: 'Transfer Stok',
    route: AppRoutes.warehouseStockTransfer,
    icon: Icons.swap_horiz_outlined,
    selectedIcon: Icons.swap_horiz,
    matchesPrefixes: <String>[AppRoutes.warehouseStockTransfer],
  ),
  _ShellDestination(
    label: 'Persetujuan Qty',
    route: AppRoutes.warehouseQtyApprovals,
    icon: Icons.fact_check_outlined,
    selectedIcon: Icons.fact_check,
    matchesPrefixes: <String>[AppRoutes.warehouseQtyApprovals],
  ),
  _ShellDestination(
    label: 'Riwayat Stok',
    route: AppRoutes.warehouseStockMovements,
    icon: Icons.swap_vert_circle_outlined,
    selectedIcon: Icons.swap_vert_circle,
    matchesPrefixes: <String>[AppRoutes.warehouseStockMovements],
  ),
  _ShellDestination(
    label: 'Notifikasi',
    route: AppRoutes.warehouseNotifications,
    icon: Icons.notifications_outlined,
    selectedIcon: Icons.notifications_rounded,
    matchesPrefixes: <String>[AppRoutes.warehouseNotifications],
    isNotifications: true,
  ),
];

/// Menu gabungan karyawan multi-akses: destinasi Sales dan/atau
/// Admin Gudang sesuai akses akun, tanpa memilih role.
List<_ShellDestination> _employeeDestinations(UserAccount user) {
  if (!user.isMultiAccess) {
    if (user.hasWarehouseAreaAccess) return _warehouseDestinations;
    return _salesDestinations;
  }

  final destinations = <_ShellDestination>[
    const _ShellDestination(
      label: 'Beranda',
      route: AppRoutes.employeeHome,
      icon: Icons.home_outlined,
      selectedIcon: Icons.home,
      matchesPrefixes: <String>[AppRoutes.employeeHome],
    ),
  ];

  if (user.hasSalesAccess) {
    destinations.addAll(const <_ShellDestination>[
      _ShellDestination(
        label: 'Barang & Stok',
        route: AppRoutes.salesProducts,
        icon: Icons.inventory_2_outlined,
        selectedIcon: Icons.inventory_2,
        matchesPrefixes: <String>[AppRoutes.salesProducts],
      ),
      _ShellDestination(
        label: 'Pelanggan',
        route: AppRoutes.salesCustomers,
        icon: Icons.store_mall_directory_outlined,
        selectedIcon: Icons.store_mall_directory,
        matchesPrefixes: <String>[AppRoutes.salesCustomers],
      ),
      _ShellDestination(
        label: 'Pesanan',
        route: AppRoutes.salesOrders,
        icon: Icons.receipt_long_outlined,
        selectedIcon: Icons.receipt_long,
        matchesPrefixes: <String>[AppRoutes.salesOrders],
      ),
      _ShellDestination(
        label: 'Riwayat Penjualan',
        route: AppRoutes.salesTransactions,
        icon: Icons.point_of_sale_outlined,
        selectedIcon: Icons.point_of_sale,
        matchesPrefixes: <String>[AppRoutes.salesTransactions],
      ),
      _ShellDestination(
        label: 'Retur',
        route: AppRoutes.salesReturns,
        icon: Icons.assignment_return_outlined,
        selectedIcon: Icons.assignment_return,
        matchesPrefixes: <String>[AppRoutes.salesReturns],
      ),
    ]);
  }

  if (user.hasWarehouseAreaAccess) {
    destinations.add(
      const _ShellDestination(
        label: 'Checklist Gudang',
        route: AppRoutes.warehouseChecklists,
        icon: Icons.checklist_rounded,
        selectedIcon: Icons.checklist_rounded,
        matchesPrefixes: <String>[AppRoutes.warehouseChecklists],
      ),
    );
  }
  if (user.hasWarehouseAdminAccess) {
    destinations.addAll(const <_ShellDestination>[
      _ShellDestination(
        label: 'Barang Gudang Luar',
        route: AppRoutes.warehouseProducts,
        icon: Icons.warehouse_outlined,
        selectedIcon: Icons.warehouse,
        matchesPrefixes: <String>[AppRoutes.warehouseProducts],
      ),
      _ShellDestination(
        label: 'Transfer Stok',
        route: AppRoutes.warehouseStockTransfer,
        icon: Icons.swap_horiz_outlined,
        selectedIcon: Icons.swap_horiz,
        matchesPrefixes: <String>[AppRoutes.warehouseStockTransfer],
      ),
      _ShellDestination(
        label: 'Persetujuan Qty',
        route: AppRoutes.warehouseQtyApprovals,
        icon: Icons.fact_check_outlined,
        selectedIcon: Icons.fact_check,
        matchesPrefixes: <String>[AppRoutes.warehouseQtyApprovals],
      ),
      _ShellDestination(
        label: 'Riwayat Stok Gudang',
        route: AppRoutes.warehouseStockMovements,
        icon: Icons.swap_vert_circle_outlined,
        selectedIcon: Icons.swap_vert_circle,
        matchesPrefixes: <String>[AppRoutes.warehouseStockMovements],
      ),
    ]);
  }

  destinations.add(
    _ShellDestination(
      label: 'Notifikasi',
      route: AppRoutes.notificationsForUser(user),
      icon: Icons.notifications_outlined,
      selectedIcon: Icons.notifications_rounded,
      matchesPrefixes: const <String>[
        AppRoutes.salesNotifications,
        AppRoutes.warehouseNotifications,
      ],
      isNotifications: true,
    ),
  );

  return destinations;
}

/// Persistent responsive navigation shell for authenticated routes.
///
/// Breakpoints are computed strictly from layout width so narrow browser
/// windows receive the same mobile layout as phones.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({
    required this.location,
    required this.child,
    this.uri,
    this.showPageRefreshButton = kIsWeb,
    super.key,
  });

  final String location;
  final Uri? uri;
  final Widget child;

  /// Ikon refresh halaman aktif di app bar paling atas, di sebelah
  /// keterangan role. Hanya web: di APK/mobile refresh dilakukan
  /// dengan menarik halaman ke bawah, jadi ikon ini tidak tampil.
  /// Dapat dioverride untuk pengujian.
  final bool showPageRefreshButton;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final AppBackHistory _backHistory = AppBackHistory();
  final DoubleBackExitTracker _doubleBackTracker = DoubleBackExitTracker();
  int? _lastUserId;
  bool _isLoggingOut = false;

  @override
  void initState() {
    super.initState();
    _syncNavigationHistory();
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location != widget.location ||
        oldWidget.uri.toString() != widget.uri.toString()) {
      _doubleBackTracker.reset();
      _syncNavigationHistory();
    }
  }

  void _syncNavigationHistory() {
    final authState = ref.read(authControllerProvider);
    final user = authState is AuthAuthenticated ? authState.user : null;
    if (user?.id != _lastUserId) {
      _lastUserId = user?.id;
      _backHistory.clear();
      _doubleBackTracker.reset();
    }
    _backHistory.recordVisit(
      widget.uri ?? Uri.parse(widget.location),
      role: user?.role,
    );
  }

  Future<void> _handleShellSystemBack(bool didPop) async {
    if (didPop) return;
    final authState = ref.read(authControllerProvider);
    if (ref.read(appUpdatePromptProvider).isVisibleForAuth(authState)) {
      return;
    }
    final role = authState is AuthAuthenticated ? authState.user.role : null;

    if (AppBackHistory.isFrontPage(widget.location)) {
      await _doubleBackTracker.handleRootBack(
        now: ref.read(backExitClockProvider),
        onExit: ref.read(appExitActionProvider),
      );
      return;
    }

    final canLeave = await ref
        .read(navigationGuardRegistryProvider)
        .confirmCanLeave();
    if (!canLeave || !mounted) return;

    final target = _backHistory.popPrevious(
      currentPath: widget.location,
      role: role,
    );
    context.go(target);
  }

  Future<void> _navigateWithGuard(String targetRoute) async {
    if (widget.location == targetRoute) return;
    final canLeave = await ref
        .read(navigationGuardRegistryProvider)
        .confirmCanLeave();
    if (!canLeave || !mounted) return;
    context.go(targetRoute);
  }

  Future<void> _logout() async {
    if (_isLoggingOut) return;
    final canLeave = await ref
        .read(navigationGuardRegistryProvider)
        .confirmCanLeave();
    if (!canLeave || !mounted) return;

    final unfinishedCount = ref.read(localDraftManagerProvider).unfinishedCount;
    if (unfinishedCount > 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Keluar & Hapus Draft Lokal?'),
          content: Text(
            'Anda memiliki $unfinishedCount isian belum selesai pada akun ini. '
            'Keluar atau berganti akun akan menghapus draft lokal sensitif di perangkat ini.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Keluar & Hapus Draft'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _isLoggingOut = true);
    try {
      await ref
          .read(localDraftManagerProvider.notifier)
          .purgeCurrentUserDraftsOnExplicitLogout();
      await ref.read(authControllerProvider.notifier).logout();
    } finally {
      if (mounted) {
        setState(() => _isLoggingOut = false);
      }
    }
  }

  Future<void> _openMoreSheet(
    List<_ShellDestination> overflowDestinations,
    String currentLocation,
    int unreadCount,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final colorScheme = theme.colorScheme;
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Text(
                    'Menu Lainnya',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                ...overflowDestinations.map((dest) {
                  final selected = dest.matches(
                    currentLocation,
                    uri: widget.uri,
                  );
                  return ListTile(
                    leading: _destinationIcon(
                      dest,
                      selected: selected,
                      unreadCount: unreadCount,
                      color: selected
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    title: Text(
                      dest.label,
                      style: TextStyle(
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: selected ? colorScheme.primary : null,
                      ),
                    ),
                    selected: selected,
                    selectedTileColor: AppTheme.orangeSoftTint,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _navigateWithGuard(dest.route);
                    },
                  );
                }),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final user = authState is AuthAuthenticated ? authState.user : null;
    final destinations = user == null
        ? _salesDestinations
        : user.isAdministrator
        ? _adminDestinations
        : _employeeDestinations(user);
    final unreadCount = ref.watch(
      notificationsControllerProvider.select((state) => state.unreadCount),
    );

    final activeIndex = destinations.indexWhere(
      (d) => d.matches(widget.location, uri: widget.uri),
    );

    _syncNavigationHistory();

    return PageRefreshScope(
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) => _handleShellSystemBack(didPop),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final sizeClass = ResponsiveBreakpoints.ofWidth(
              constraints.maxWidth,
            );
            final showMobileBottomNav =
                sizeClass == ScreenSizeClass.compact &&
                AppRoutes.isTopLevelLocation(widget.location);

            return Scaffold(
              bottomNavigationBar: showMobileBottomNav
                  ? _buildMobileBottomNav(
                      destinations,
                      activeIndex,
                      unreadCount,
                    )
                  : null,
              body: Stack(
                children: [
                  Row(
                    children: [
                      if (sizeClass == ScreenSizeClass.expanded)
                        _DesktopSidebar(
                          destinations: destinations,
                          activeIndex: activeIndex,
                          user: user,
                          unreadCount: unreadCount,
                          onSelect: _navigateWithGuard,
                        )
                      else if (sizeClass == ScreenSizeClass.medium)
                        _MediumNavigationRail(
                          destinations: destinations,
                          activeIndex: activeIndex,
                          unreadCount: unreadCount,
                          onSelect: _navigateWithGuard,
                        ),
                      Expanded(
                        child: Column(
                          children: [
                            _ShellTopBar(
                              user: user,
                              showPageRefreshButton:
                                  widget.showPageRefreshButton,
                              isCompact: sizeClass == ScreenSizeClass.compact,
                              isLoggingOut: _isLoggingOut,
                              onLogout: _logout,
                              isNotificationsSelected:
                                  widget.location ==
                                      AppRoutes.salesNotifications ||
                                  widget.location ==
                                      AppRoutes.warehouseNotifications ||
                                  widget.location ==
                                      AppRoutes.adminNotifications,
                              onOpenNotifications: () => _navigateWithGuard(
                                user == null
                                    ? AppRoutes.salesNotifications
                                    : AppRoutes.notificationsForUser(
                                        user,
                                        currentLocation: widget.location,
                                      ),
                              ),
                            ),
                            const _ShellStatusNoticeBar(),
                            Expanded(
                              child: Builder(
                                builder: (bodyContext) {
                                  final media = MediaQuery.of(bodyContext);
                                  return MediaQuery(
                                    data: media
                                        .removePadding(removeTop: true)
                                        .removeViewInsets(removeBottom: true),
                                    child: widget.child,
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const NotificationToastOverlay(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildMobileBottomNav(
    List<_ShellDestination> destinations,
    int activeIndex,
    int unreadCount,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    const primaryCount = 4;
    final primaryDestinations = destinations.take(primaryCount).toList();
    final overflowDestinations = destinations.skip(primaryCount).toList();

    final selectedBottomIndex = activeIndex < 0
        ? 0
        : (activeIndex < primaryCount ? activeIndex : primaryCount);

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A1C1917),
            blurRadius: 10,
            offset: Offset(0, -2),
          ),
        ],
      ),
      child: NavigationBar(
        selectedIndex: selectedBottomIndex,
        onDestinationSelected: (idx) {
          if (idx < primaryDestinations.length) {
            _navigateWithGuard(primaryDestinations[idx].route);
          } else {
            _openMoreSheet(overflowDestinations, widget.location, unreadCount);
          }
        },
        destinations: [
          ...primaryDestinations.map(
            (d) => NavigationDestination(
              icon: _destinationIcon(
                d,
                selected: false,
                unreadCount: unreadCount,
              ),
              selectedIcon: _destinationIcon(
                d,
                selected: true,
                unreadCount: unreadCount,
              ),
              label: switch (d.label) {
                'Barang & Stok' => 'Barang',
                'Barang Gudang Luar' => 'Gudang Luar',
                'Checklist Gudang' => 'Checklist',
                'Transfer Stok' => 'Transfer',
                _ => d.label,
              },
            ),
          ),
          if (overflowDestinations.isNotEmpty)
            const NavigationDestination(
              icon: Icon(Icons.menu_outlined),
              selectedIcon: Icon(Icons.menu),
              label: 'Lainnya',
            ),
        ],
      ),
    );
  }
}

/// Ikon destinasi shell; destinasi notifikasi mendapat badge belum dibaca.
Widget _destinationIcon(
  _ShellDestination destination, {
  required bool selected,
  required int unreadCount,
  Color? color,
  double size = 24,
}) {
  final icon = Icon(
    selected ? destination.selectedIcon : destination.icon,
    size: size,
    color: color,
  );
  if (!destination.isNotifications || unreadCount <= 0) return icon;
  return Badge(
    label: Text(notificationBadgeLabel(unreadCount)),
    backgroundColor: AppTheme.primaryOrange,
    textColor: Colors.white,
    child: icon,
  );
}

class _ShellTopBar extends ConsumerWidget {
  const _ShellTopBar({
    required this.user,
    required this.showPageRefreshButton,
    required this.isCompact,
    required this.isLoggingOut,
    required this.onLogout,
    required this.isNotificationsSelected,
    required this.onOpenNotifications,
  });

  final UserAccount? user;
  final bool showPageRefreshButton;
  final bool isCompact;
  final bool isLoggingOut;
  final VoidCallback onLogout;
  final bool isNotificationsSelected;
  final VoidCallback onOpenNotifications;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isAdmin = user?.role == UserRole.administrator;
    final isExpanded =
        ResponsiveBreakpoints.of(context) == ScreenSizeClass.expanded;
    final config = ref.watch(appConfigProvider);
    final connection = ref.watch(connectionStatusProvider);
    final draftsIndex = ref.watch(localDraftManagerProvider);
    final unfinishedCount = draftsIndex.unfinishedCount;

    final showApiWarning = connection.isApiOffline || connection.isApiDegraded;
    final showRealtimeHint =
        config.hasReverbConfig &&
        !showApiWarning &&
        connection.isRealtimeOnlyDisconnected;

    final (connBg, connFg) = connection.isApiOffline
        ? (colorScheme.errorContainer, colorScheme.onErrorContainer)
        : (colorScheme.secondaryContainer, colorScheme.onSecondaryContainer);

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x081C1917),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        left: false,
        right: false,
        child: Container(
          height: 58,
          padding: EdgeInsets.symmetric(horizontal: isCompact ? 14 : 20),
          child: Row(
            children: [
              if (isCompact) ...[
                const BrandLogo(size: 36, borderRadius: 10, padding: 3),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  isExpanded
                      ? '${user?.storeName ?? 'Kelvin Toys'} · Kasir & Persediaan'
                      : (user?.storeName ?? 'Kelvin Toys'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              if (showApiWarning && !isCompact) ...[
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: connection.isChecking
                      ? null
                      : () => ref
                            .read(connectionStatusProvider.notifier)
                            .probeHealth(),
                  child: StatusBadge(
                    label: isExpanded
                        ? connection.statusLabel
                        : connection.compactStatusLabel,
                    icon: connection.statusIcon,
                    backgroundColor: connBg,
                    foregroundColor: connFg,
                  ),
                ),
                const SizedBox(width: 8),
              ] else if (showRealtimeHint) ...[
                Tooltip(
                  message: 'Pembaruan stok mungkin sedikit terlambat.',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(
                      Icons.sync_problem_outlined,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
              if (unfinishedCount > 0) ...[
                TextButton.icon(
                  onPressed: () => showUnfinishedDraftsSheet(context),
                  icon: const Icon(Icons.edit_note_outlined, size: 18),
                  label: Text(
                    isCompact ? '$unfinishedCount' : 'Isian ($unfinishedCount)',
                  ),
                ),
                const SizedBox(width: 4),
              ],
              if (!isCompact && user != null) ...[
                StatusBadge(
                  label: user!.isAdministrator
                      ? 'Admin'
                      : user!.accessDisplayLabel,
                  icon: user!.isAdministrator
                      ? Icons.admin_panel_settings_outlined
                      : user!.hasWarehouseAdminAccess && !user!.hasSalesAccess
                      ? Icons.warehouse_outlined
                      : Icons.badge_outlined,
                  backgroundColor: isAdmin
                      ? AppTheme.orangeSoftTint
                      : colorScheme.surfaceContainerLow,
                  foregroundColor: isAdmin
                      ? AppTheme.deepOrange
                      : colorScheme.onSurface,
                  borderColor: isAdmin
                      ? AppTheme.orangeBorderTint
                      : colorScheme.outlineVariant,
                ),
                if (isExpanded) ...[
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Text(
                      user!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 8),
              ],
              if (showPageRefreshButton) ...[
                const _AppBarPageRefreshButton(),
                const SizedBox(width: 4),
              ],
              NotificationBellButton(
                isSelected: isNotificationsSelected,
                onTap: onOpenNotifications,
              ),
              const SizedBox(width: 4),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  side: BorderSide(color: colorScheme.outlineVariant),
                ),
                onPressed: isLoggingOut ? null : onLogout,
                icon: isLoggingOut
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.logout_rounded, size: 16),
                label: const Text('Keluar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ikon refresh di app bar paling atas (web saja), di sebelah
/// keterangan role. Memuat ulang data halaman yang sedang dibuka
/// lewat handler yang didaftarkan halaman itu sendiri; di
/// APK/mobile ikon ini tidak tampil karena refresh dilakukan
/// dengan menarik halaman ke bawah.
class _AppBarPageRefreshButton extends StatelessWidget {
  const _AppBarPageRefreshButton();

  @override
  Widget build(BuildContext context) {
    final registry = PageRefreshScope.maybeOf(context);
    if (registry == null) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: registry,
      builder: (context, _) {
        final enabled = registry.hasHandler && !registry.isRefreshing;
        return Tooltip(
          message: 'Muat ulang halaman ini',
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const ValueKey<String>('appbar-refresh-button'),
              borderRadius: BorderRadius.circular(12),
              onTap: enabled ? registry.refreshCurrentPage : null,
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: registry.isRefreshing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          Icons.refresh_rounded,
                          size: 20,
                          color: enabled
                              ? colorScheme.onSurfaceVariant
                              : colorScheme.onSurfaceVariant.withValues(
                                  alpha: 0.4,
                                ),
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ShellStatusNoticeBar extends ConsumerWidget {
  const _ShellStatusNoticeBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connection = ref.watch(connectionStatusProvider);
    final draftsIndex = ref.watch(localDraftManagerProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final isCompact =
        ResponsiveBreakpoints.of(context) == ScreenSizeClass.compact;

    final showConnIssue =
        connection.isApiOffline ||
        connection.isApiDegraded ||
        draftsIndex.storageWarning != null;

    if (!showConnIssue) {
      return const SizedBox.shrink();
    }

    final isOffline = connection.isApiOffline;
    final bg = isOffline || draftsIndex.storageWarning != null
        ? colorScheme.errorContainer
        : colorScheme.surfaceContainerLow;
    final fg = isOffline || draftsIndex.storageWarning != null
        ? colorScheme.onErrorContainer
        : colorScheme.onSurface;

    final message = draftsIndex.storageWarning != null
        ? draftsIndex.storageWarning!
        : isOffline
        ? 'Koneksi terputus. Isian yang sudah disimpan tetap aman di perangkat.'
        : 'Layanan sedang mengalami gangguan. Periksa hasil sebelum mengirim ulang.';

    return Material(
      color: bg,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: isCompact ? 12 : 20,
          vertical: 6,
        ),
        child: Row(
          children: [
            Icon(connection.statusIcon, size: 18, color: fg),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (isOffline || connection.isApiDegraded)
              TextButton(
                onPressed: connection.isChecking
                    ? null
                    : () => ref
                          .read(connectionStatusProvider.notifier)
                          .probeHealth(),
                child: Text(
                  connection.isChecking ? 'Memeriksa...' : 'Periksa Koneksi',
                  style: TextStyle(color: fg, fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.destinations,
    required this.activeIndex,
    required this.user,
    required this.unreadCount,
    required this.onSelect,
  });

  final List<_ShellDestination> destinations;
  final int activeIndex;
  final UserAccount? user;
  final int unreadCount;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      width: 248,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(right: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: SafeArea(
        bottom: false,
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 58,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  const BrandLogo(size: 38, borderRadius: 10, padding: 3),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.storeName ?? 'Kelvin Toys',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Kasir & Persediaan',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 14,
                ),
                itemCount: destinations.length,
                itemBuilder: (context, index) {
                  final dest = destinations[index];
                  final isSelected = index == activeIndex;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Material(
                      color: isSelected
                          ? AppTheme.orangeSoftTint
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => onSelect(dest.route),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 3,
                                height: 18,
                                margin: const EdgeInsets.only(right: 10),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? AppTheme.primaryOrange
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
                              _destinationIcon(
                                dest,
                                selected: isSelected,
                                unreadCount: unreadCount,
                                size: 20,
                                color: isSelected
                                    ? AppTheme.deepOrange
                                    : colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  dest.label,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: isSelected
                                        ? AppTheme.deepOrange
                                        : colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (user != null)
              Container(
                margin: const EdgeInsets.all(12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 17,
                      backgroundColor: AppTheme.orangeSoftPill,
                      child: Text(
                        user!.name.isNotEmpty
                            ? user!.name[0].toUpperCase()
                            : 'K',
                        style: const TextStyle(
                          color: AppTheme.deepOrange,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user!.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '@${user!.username}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MediumNavigationRail extends StatelessWidget {
  const _MediumNavigationRail({
    required this.destinations,
    required this.activeIndex,
    required this.unreadCount,
    required this.onSelect,
  });

  final List<_ShellDestination> destinations;
  final int activeIndex;
  final int unreadCount;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(right: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: SafeArea(
        bottom: false,
        right: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: NavigationRail(
                    selectedIndex: activeIndex >= 0 ? activeIndex : null,
                    labelType: NavigationRailLabelType.none,
                    onDestinationSelected: (idx) =>
                        onSelect(destinations[idx].route),
                    leading: const Padding(
                      padding: EdgeInsets.only(top: 10, bottom: 8),
                      child: BrandLogo(size: 40, borderRadius: 11, padding: 3),
                    ),
                    destinations: destinations
                        .map(
                          (d) => NavigationRailDestination(
                            icon: Tooltip(
                              message: d.label,
                              child: _destinationIcon(
                                d,
                                selected: false,
                                unreadCount: unreadCount,
                              ),
                            ),
                            selectedIcon: Tooltip(
                              message: d.label,
                              child: _destinationIcon(
                                d,
                                selected: true,
                                unreadCount: unreadCount,
                              ),
                            ),
                            label: Semantics(
                              label: d.label,
                              child: const SizedBox.shrink(),
                            ),
                          ),
                        )
                        .toList(growable: false),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
