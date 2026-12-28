import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/network/connection_status.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/user_account_card.dart';
import '../../auth/domain/user_account.dart';
import '../../stock_locations/domain/stock_location.dart';
import 'employees_controller.dart';

/// Satu halaman Akun Karyawan untuk admin utama.
///
/// Menggantikan halaman create Sales/Gudang/Admin Gudang terpisah:
/// daftar semua akun karyawan beserta label aksesnya, satu form
/// nama/username/password + checklist akses Sales/Gudang/Admin Gudang
/// (Admin Gudang wajib memilih gudang luar), edit tambah/kurangi
/// akses, reset password, aktif/nonaktif, dan hapus.
class EmployeesPage extends ConsumerStatefulWidget {
  const EmployeesPage({
    this.queryParameters = const <String, String>{},
    super.key,
  });

  final Map<String, String> queryParameters;

  @override
  ConsumerState<EmployeesPage> createState() => _EmployeesPageState();
}

class _EmployeesPageState extends ConsumerState<EmployeesPage> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        final page = int.tryParse(widget.queryParameters['page'] ?? '') ?? 1;
        final rawStatus = widget.queryParameters['status']?.toLowerCase();
        final statusFilter = switch (rawStatus) {
          'aktif' => true,
          'nonaktif' => false,
          _ => null,
        };
        ref
            .read(employeesControllerProvider.notifier)
            .loadEmployees(
              page: page < 1 ? 1 : page,
              statusFilter: statusFilter,
              updateStatusFilter: true,
            );
      }
    });
  }

  void _syncUrlQuery(int page, bool? statusFilter) {
    final params = <String, String>{};
    if (statusFilter != null) {
      params['status'] = statusFilter ? 'aktif' : 'nonaktif';
    }
    if (page > 1) {
      params['page'] = '$page';
    }
    final uri = Uri(
      path: AppRoutes.adminEmployees,
      queryParameters: params.isEmpty ? null : params,
    );
    context.go(uri.toString());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _isOffline => ref.read(connectionStatusProvider).isApiOffline;

  Future<void> _openCreateDialog() async {
    final state = ref.read(employeesControllerProvider);
    final result = await showDialog<_EmployeeFormResult>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _EmployeeFormDialog(
        locations: state.externalLocations,
        locationsError: state.locationsError,
      ),
    );
    if (result == null || !mounted) return;
    try {
      await ref
          .read(employeesControllerProvider.notifier)
          .createEmployee(
            name: result.name,
            username: result.username!,
            password: result.password!,
            accesses: result.accesses,
            isActive: result.isActive,
            stockLocationId: result.stockLocationId,
          );
      if (!mounted) return;
      AppSnackBar.showSuccess(
        'Akun karyawan ${result.name} berhasil ditambahkan.',
        context: context,
      );
    } on NetworkConnectionFailure catch (failure) {
      if (!mounted) return;
      AppSnackBar.showError(
        '${failure.message} Hasil belum dapat dipastikan (password '
        'tidak disimpan di outbox lokal). Muat ulang daftar Akun '
        'Karyawan untuk memeriksa apakah akun sudah terbuat sebelum '
        'mencoba lagi.',
        context: context,
      );
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      AppSnackBar.showError(failure.message, context: context);
    }
  }

  Future<void> _openEditDialog(UserAccount account) async {
    final state = ref.read(employeesControllerProvider);
    final result = await showDialog<_EmployeeFormResult>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _EmployeeFormDialog(
        account: account,
        locations: state.externalLocations,
        locationsError: state.locationsError,
      ),
    );
    if (result == null || !mounted) return;
    try {
      await ref
          .read(employeesControllerProvider.notifier)
          .updateEmployee(
            id: account.id,
            name: result.name,
            accesses: result.accesses,
            isActive: result.isActive,
            stockLocationId: result.stockLocationId,
          );
      if (!mounted) return;
      AppSnackBar.showSuccess(
        'Akun karyawan ${result.name} berhasil diperbarui.',
        context: context,
      );
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      AppSnackBar.showError(failure.message, context: context);
    }
  }

  Future<void> _confirmToggleStatus(UserAccount account) async {
    if (_isOffline) {
      AppSnackBar.showError(
        'API tidak dapat dijangkau. Periksa koneksi terlebih dahulu '
        'sebelum mengubah status akun.',
        context: context,
      );
      return;
    }
    final nextActive = !account.isActive;
    final actionLabel = nextActive ? 'Aktifkan' : 'Nonaktifkan';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$actionLabel Akun Karyawan?'),
        content: Text(
          nextActive
              ? 'Akun "${account.name}" (${account.username}) akan '
                    'diaktifkan kembali agar dapat login.'
              : 'Akun "${account.name}" (${account.username}) akan '
                    'dinonaktifkan dan seluruh sesi aktifnya akan dicabut.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref
          .read(employeesControllerProvider.notifier)
          .updateEmployeeStatus(id: account.id, isActive: nextActive);
      if (!mounted) return;
      AppSnackBar.showSuccess(
        nextActive
            ? 'Akun karyawan berhasil diaktifkan.'
            : 'Akun karyawan berhasil dinonaktifkan.',
        context: context,
      );
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      AppSnackBar.showError(failure.message, context: context);
    }
  }

  Future<void> _confirmDelete(UserAccount account) async {
    if (_isOffline) {
      AppSnackBar.showError(
        'API tidak dapat dijangkau. Periksa koneksi terlebih dahulu '
        'sebelum menghapus akun.',
        context: context,
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus Akun Karyawan?'),
        content: Text(
          'Akun "${account.name}" (${account.username}) dengan akses '
          '${account.accessDisplayLabel} akan dihapus.\n\n'
          'Bila akun belum memiliki riwayat, akun dihapus permanen. '
          'Bila sudah memiliki riwayat, akun dinonaktifkan agar '
          'riwayat tetap utuh dan seluruh sesi aktifnya dicabut.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final message = await ref
          .read(employeesControllerProvider.notifier)
          .deleteEmployee(id: account.id);
      if (!mounted || message == null) return;
      AppSnackBar.showSuccess(message, context: context);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      AppSnackBar.showError(failure.message, context: context);
    }
  }

  Future<void> _openResetPasswordDialog(UserAccount account) async {
    final password = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _ResetEmployeePasswordDialog(account: account),
    );
    if (password == null || !mounted) return;
    try {
      final message = await ref
          .read(employeesControllerProvider.notifier)
          .resetEmployeePassword(id: account.id, password: password);
      if (!mounted) return;
      AppSnackBar.showSuccess(message, context: context);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      AppSnackBar.showError(failure.message, context: context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(employeesControllerProvider);
    final controller = ref.read(employeesControllerProvider.notifier);
    final isCompactViewport =
        ResponsiveBreakpoints.of(context) == ScreenSizeClass.compact;

    return Scaffold(
      floatingActionButton: isCompactViewport
          ? FloatingActionButton.extended(
              onPressed: state.isSubmitting ? null : _openCreateDialog,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Tambah Karyawan'),
            )
          : null,
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: () => controller.loadEmployees(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Akun Karyawan',
                subtitle:
                    'Satu akun bisa punya akses Sales, Gudang, dan/atau '
                    'Admin Gudang sekaligus.',
                onBack: () => context.go(AppRoutes.adminHome),
                backTooltip: 'Kembali ke Beranda Admin',
                actions: [
                  if (!isCompactViewport)
                    FilledButton.icon(
                      onPressed: state.isSubmitting ? null : _openCreateDialog,
                      icon: const Icon(Icons.person_add_alt_1, size: 18),
                      label: const Text('Tambah Karyawan'),
                    ),
                ],
              ),
              AppFilterBar(
                search: AppSearchField(
                  controller: _searchController,
                  hintText: 'Cari nama atau username...',
                  onSubmitted: (value) =>
                      controller.loadEmployees(page: 1, searchQuery: value),
                  onClear: () =>
                      controller.loadEmployees(page: 1, searchQuery: ''),
                ),
                filters: [
                  AppFilterDropdown<bool?>(
                    label: 'Status Pengguna',
                    options: const [
                      AppFilterOption<bool?>(value: null, label: 'Semua'),
                      AppFilterOption<bool?>(value: true, label: 'Aktif'),
                      AppFilterOption<bool?>(value: false, label: 'Nonaktif'),
                    ],
                    value: state.statusFilter,
                    onChanged: (nextStatus) {
                      controller.loadEmployees(
                        page: 1,
                        statusFilter: nextStatus,
                        updateStatusFilter: true,
                      );
                      _syncUrlQuery(1, nextStatus);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (state.isLoading)
                const UserAccountListLoading(
                  message: 'Memuat daftar akun karyawan...',
                )
              else if (state.error != null)
                UserAccountListError(
                  title: state.error!.title,
                  message: state.error!.message,
                  onRetry: () => controller.loadEmployees(),
                )
              else if (state.items.isEmpty)
                const AppEmptyState(
                  icon: Icons.badge_outlined,
                  title: 'Belum ada akun karyawan yang sesuai filter.',
                  message: 'Coba ubah kata kunci pencarian atau filter status.',
                )
              else ...[
                ...state.items.map(
                  (account) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: UserAccountCard(
                      account: account,
                      isBusy: state.isSubmitting,
                      editLabel: 'Ubah Akun',
                      showAccesses: true,
                      onEditName: () => _openEditDialog(account),
                      onToggleStatus: () => _confirmToggleStatus(account),
                      onResetPassword: () => _openResetPasswordDialog(account),
                      onDelete: () => _confirmDelete(account),
                    ),
                  ),
                ),
                if (state.pagination != null)
                  UserAccountPaginationBar(
                    currentPage: state.pagination!.currentPage,
                    lastPage: state.pagination!.lastPage,
                    total: state.pagination!.total,
                    hasPreviousPage: state.pagination!.hasPreviousPage,
                    hasNextPage: state.pagination!.hasNextPage,
                    isLoading: state.isLoading,
                    onPrevious: () {
                      final target = state.pagination!.currentPage - 1;
                      controller.loadEmployees(page: target);
                      _syncUrlQuery(target, state.statusFilter);
                    },
                    onNext: () {
                      final target = state.pagination!.currentPage + 1;
                      controller.loadEmployees(page: target);
                      _syncUrlQuery(target, state.statusFilter);
                    },
                  ),
              ],
              const SizedBox(height: 72),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmployeeFormResult {
  const _EmployeeFormResult({
    required this.name,
    required this.accesses,
    required this.isActive,
    this.username,
    this.password,
    this.stockLocationId,
  });

  final String name;
  final String? username;
  final String? password;
  final Set<UserAccess> accesses;
  final bool isActive;
  final int? stockLocationId;
}

/// Form tambah/ubah akun karyawan: nama (+username/password saat
/// tambah) dan checklist akses. Admin Gudang dicentang memunculkan
/// pilihan gudang luar yang wajib diisi.
class _EmployeeFormDialog extends StatefulWidget {
  const _EmployeeFormDialog({
    required this.locations,
    this.account,
    this.locationsError,
  });

  /// Null saat tambah akun baru.
  final UserAccount? account;
  final List<StockLocation> locations;
  final String? locationsError;

  @override
  State<_EmployeeFormDialog> createState() => _EmployeeFormDialogState();
}

class _EmployeeFormDialogState extends State<_EmployeeFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController = TextEditingController(
    text: widget.account?.name ?? '',
  );
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  late final Set<UserAccess> _accesses = <UserAccess>{
    ...?widget.account?.accesses,
  };
  late bool _isActive = widget.account?.isActive ?? true;
  late int? _stockLocationId = widget.account?.stockLocationId;
  bool _obscurePassword = true;
  String? _accessError;
  String? _locationError;

  bool get _isEdit => widget.account != null;

  /// Gudang luar aktif yang boleh dipilih; gudang terikat saat ini
  /// tetap ditampilkan meski nonaktif agar edit tidak memaksa pindah.
  List<StockLocation> get _locationOptions => widget.locations
      .where((l) => l.isActive || l.id == widget.account?.stockLocationId)
      .toList();

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _toggleAccess(UserAccess access, bool? checked) {
    setState(() {
      if (checked ?? false) {
        _accesses.add(access);
      } else {
        _accesses.remove(access);
        if (access == UserAccess.warehouseAdmin) {
          _locationError = null;
        }
      }
      if (_accesses.isNotEmpty) _accessError = null;
    });
  }

  void _submit() {
    final formValid = _formKey.currentState?.validate() ?? false;
    String? accessError;
    String? locationError;
    if (_accesses.isEmpty) {
      accessError = 'Pilih minimal satu akses.';
    }
    if (_accesses.contains(UserAccess.warehouseAdmin) &&
        _stockLocationId == null) {
      locationError = 'Pilih gudang luar untuk akses Admin Gudang.';
    }
    setState(() {
      _accessError = accessError;
      _locationError = locationError;
    });
    if (!formValid || accessError != null || locationError != null) return;

    Navigator.of(context).pop(
      _EmployeeFormResult(
        name: _nameController.text.trim(),
        username: _isEdit ? null : _usernameController.text.trim(),
        password: _isEdit ? null : _passwordController.text,
        accesses: Set<UserAccess>.of(_accesses),
        isActive: _isActive,
        stockLocationId: _accesses.contains(UserAccess.warehouseAdmin)
            ? _stockLocationId
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showLocationPicker = _accesses.contains(UserAccess.warehouseAdmin);

    return AlertDialog(
      title: Text(_isEdit ? 'Ubah Akun Karyawan' : 'Tambah Akun Karyawan'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _nameController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Nama Lengkap',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Nama wajib diisi.'
                      : null,
                ),
                const SizedBox(height: 12),
                if (_isEdit)
                  InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Username',
                      border: OutlineInputBorder(),
                    ),
                    child: Text(widget.account!.username),
                  )
                else ...[
                  TextFormField(
                    controller: _usernameController,
                    decoration: const InputDecoration(
                      labelText: 'Username',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.length < 3) {
                        return 'Username minimal 3 karakter.';
                      }
                      if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(text)) {
                        return 'Username hanya huruf, angka, strip, '
                            'underscore.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Password Awal',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (value) => value == null || value.length < 8
                        ? 'Password minimal 8 karakter.'
                        : null,
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  'Akses Karyawan',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Bisa pilih lebih dari satu akses untuk satu akun.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                CheckboxListTile(
                  key: const ValueKey('employee-access-sales'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Sales'),
                  subtitle: const Text('Pesanan, pelanggan, penjualan'),
                  value: _accesses.contains(UserAccess.sales),
                  onChanged: (checked) =>
                      _toggleAccess(UserAccess.sales, checked),
                ),
                CheckboxListTile(
                  key: const ValueKey('employee-access-warehouse'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Gudang'),
                  subtitle: const Text('Checklist dan qty gudang store'),
                  value: _accesses.contains(UserAccess.warehouse),
                  onChanged: (checked) =>
                      _toggleAccess(UserAccess.warehouse, checked),
                ),
                CheckboxListTile(
                  key: const ValueKey('employee-access-admin-gudang'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Admin Gudang'),
                  subtitle: const Text(
                    'Qty stok dan checklist satu gudang luar',
                  ),
                  value: _accesses.contains(UserAccess.warehouseAdmin),
                  onChanged: (checked) =>
                      _toggleAccess(UserAccess.warehouseAdmin, checked),
                ),
                if (_accessError != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, top: 2),
                    child: Text(
                      _accessError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                if (showLocationPicker) ...[
                  const SizedBox(height: 12),
                  if (_locationOptions.isEmpty)
                    Text(
                      widget.locationsError ??
                          'Belum ada gudang luar aktif. Tambah/aktifkan '
                              'gudang luar dulu di menu Gudang Luar.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    )
                  else
                    DropdownButtonFormField<int>(
                      key: const ValueKey('employee-stock-location'),
                      initialValue:
                          _locationOptions.any((l) => l.id == _stockLocationId)
                          ? _stockLocationId
                          : null,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Gudang Luar (wajib)',
                        border: const OutlineInputBorder(),
                        errorText: _locationError,
                      ),
                      hint: const Text('Pilih gudang luar'),
                      items: [
                        for (final location in _locationOptions)
                          DropdownMenuItem<int>(
                            value: location.id,
                            child: Text(
                              location.isActive
                                  ? location.displayLabel
                                  : '${location.displayLabel} (nonaktif)',
                            ),
                          ),
                      ],
                      onChanged: (value) => setState(() {
                        _stockLocationId = value;
                        if (value != null) _locationError = null;
                      }),
                    ),
                  if (_locationOptions.isEmpty && _locationError != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 4, top: 6),
                      child: Text(
                        _locationError!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Akun Aktif'),
                  value: _isActive,
                  onChanged: (value) => setState(() => _isActive = value),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Simpan')),
      ],
    );
  }
}

class _ResetEmployeePasswordDialog extends StatefulWidget {
  const _ResetEmployeePasswordDialog({required this.account});

  final UserAccount account;

  @override
  State<_ResetEmployeePasswordDialog> createState() =>
      _ResetEmployeePasswordDialogState();
}

class _ResetEmployeePasswordDialogState
    extends State<_ResetEmployeePasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Reset Password — ${widget.account.name}'),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Password akun "${widget.account.username}" akan diganti '
                'dan seluruh sesi aktifnya dicabut.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _passwordController,
                autofocus: true,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: 'Password Baru',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                validator: (value) => value == null || value.length < 8
                    ? 'Password minimal 8 karakter.'
                    : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? false)) return;
            Navigator.of(context).pop(_passwordController.text);
          },
          child: const Text('Reset Password'),
        ),
      ],
    );
  }
}
