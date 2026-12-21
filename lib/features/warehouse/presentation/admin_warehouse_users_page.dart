import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/user_account_card.dart';
import '../../auth/domain/user_account.dart';
import '../data/warehouse_repository.dart';

/// Pengelolaan akun gudang oleh admin toko yang sama (pola akun sales).
class AdminWarehouseUsersPage extends ConsumerStatefulWidget {
  const AdminWarehouseUsersPage({super.key});

  @override
  ConsumerState<AdminWarehouseUsersPage> createState() =>
      _AdminWarehouseUsersPageState();
}

class _AdminWarehouseUsersPageState
    extends ConsumerState<AdminWarehouseUsersPage> {
  final TextEditingController _searchController = TextEditingController();
  bool? _statusFilter;
  bool _isLoading = true;
  bool _isSubmitting = false;
  ApiFailure? _error;
  List<UserAccount> _items = const <UserAccount>[];
  int _page = 1;
  int _lastPage = 1;
  int _total = 0;
  bool _hasPagination = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({int page = 1}) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(warehouseRepositoryProvider)
          .fetchWarehouseUsers(
            search: _searchController.text,
            isActive: _statusFilter,
            page: page,
          );
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _page = result.pagination.currentPage;
        _lastPage = result.pagination.lastPage;
        _total = result.pagination.total;
        _hasPagination = true;
        _isLoading = false;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _error = failure;
        _isLoading = false;
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await action();
    } on ApiFailure catch (failure) {
      AppSnackBar.showError(failure.message);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _create() async {
    final result = await showDialog<_WarehouseUserFormResult>(
      context: context,
      builder: (context) => const _WarehouseUserFormDialog(),
    );
    if (result == null) return;
    await _run(() async {
      await ref
          .read(warehouseRepositoryProvider)
          .createWarehouseUser(
            name: result.name,
            username: result.username,
            password: result.password,
            isActive: result.isActive,
          );
      AppSnackBar.showSuccess('Akun gudang ${result.name} dibuat.');
      await _load();
    });
  }

  Future<void> _editName(UserAccount user) async {
    final controller = TextEditingController(text: user.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ubah Nama Akun Gudang'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nama Lengkap',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || name == user.name) return;
    await _run(() async {
      await ref
          .read(warehouseRepositoryProvider)
          .updateWarehouseUserName(id: user.id, name: name);
      AppSnackBar.showSuccess('Nama akun gudang diperbarui.');
      await _load(page: _page);
    });
  }

  Future<void> _toggleStatus(UserAccount user) async {
    final nextActive = !user.isActive;
    final actionLabel = nextActive ? 'Aktifkan' : 'Nonaktifkan';
    final confirmed = await _confirm(
      title: '$actionLabel Akun Gudang?',
      message: nextActive
          ? 'Akun "${user.name}" (${user.username}) akan diaktifkan '
                'kembali agar dapat login.'
          : 'Akun "${user.name}" (${user.username}) akan dinonaktifkan '
                'dan seluruh sesi aktifnya akan dicabut.',
      actionLabel: actionLabel,
    );
    if (!confirmed) return;
    await _run(() async {
      await ref
          .read(warehouseRepositoryProvider)
          .updateWarehouseUserStatus(id: user.id, isActive: nextActive);
      AppSnackBar.showSuccess(
        nextActive
            ? 'Akun gudang ${user.name} diaktifkan.'
            : 'Akun gudang ${user.name} dinonaktifkan.',
      );
      await _load(page: _page);
    });
  }

  Future<void> _resetPassword(UserAccount user) async {
    final password = await showDialog<String>(
      context: context,
      builder: (context) => _ResetPasswordDialog(user: user),
    );
    if (password == null) return;
    await _run(() async {
      final message = await ref
          .read(warehouseRepositoryProvider)
          .resetWarehouseUserPassword(id: user.id, password: password);
      AppSnackBar.showSuccess(message);
    });
  }

  Future<void> _delete(UserAccount user) async {
    final confirmed = await _confirm(
      title: 'Hapus Akun Gudang?',
      message:
          'Akun "${user.name}" (${user.username}) akan dihapus.\n\n'
          'Bila akun belum memiliki riwayat checklist/penyesuaian stok, '
          'akun dihapus permanen. Bila sudah memiliki riwayat, akun tidak '
          'dihapus permanen agar riwayat tetap utuh: akun dinonaktifkan '
          'dan seluruh sesi aktifnya dicabut.',
      actionLabel: 'Hapus',
      destructive: true,
    );
    if (!confirmed) return;
    await _run(() async {
      final message = await ref
          .read(warehouseRepositoryProvider)
          .deleteWarehouseUser(id: user.id);
      AppSnackBar.showSuccess(message);
      await _load(page: _page);
      if (_items.isEmpty && _page > 1) await _load(page: _page - 1);
    });
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String actionLabel,
    bool destructive = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  )
                : null,
            child: Text(actionLabel),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final isCompactViewport =
        ResponsiveBreakpoints.of(context) == ScreenSizeClass.compact;

    return Scaffold(
      floatingActionButton: isCompactViewport
          ? FloatingActionButton.extended(
              onPressed: _isSubmitting ? null : _create,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Tambah Gudang'),
            )
          : null,
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: () => _load(page: _page),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Pengguna Gudang',
                subtitle: 'Kelola akun dan status akses gudang.',
                onBack: () => context.go(AppRoutes.adminHome),
                backTooltip: 'Kembali ke Beranda Admin',
                actions: [
                  if (!isCompactViewport)
                    FilledButton.icon(
                      onPressed: _isSubmitting ? null : _create,
                      icon: const Icon(Icons.person_add_alt_1, size: 18),
                      label: const Text('Tambah Gudang'),
                    ),
                ],
              ),
              AppFilterBar(
                search: AppSearchField(
                  controller: _searchController,
                  hintText: 'Cari nama atau username...',
                  onSubmitted: (_) => _load(),
                  onClear: () => _load(),
                ),
                filters: [
                  AppFilterDropdown<bool?>(
                    label: 'Status Pengguna',
                    options: const [
                      AppFilterOption<bool?>(value: null, label: 'Semua'),
                      AppFilterOption<bool?>(value: true, label: 'Aktif'),
                      AppFilterOption<bool?>(value: false, label: 'Nonaktif'),
                    ],
                    value: _statusFilter,
                    onChanged: (value) {
                      setState(() => _statusFilter = value);
                      _load();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_isLoading)
                const UserAccountListLoading(
                  message: 'Memuat daftar akun gudang...',
                )
              else if (_error != null)
                UserAccountListError(
                  title: _error!.title,
                  message: _error!.message,
                  onRetry: () => _load(page: _page),
                )
              else if (_items.isEmpty)
                const AppEmptyState(
                  icon: Icons.badge_outlined,
                  title: 'Belum ada akun gudang yang sesuai filter.',
                  message: 'Coba ubah kata kunci pencarian atau filter status.',
                )
              else ...[
                ..._items.map(
                  (user) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: UserAccountCard(
                      account: user,
                      isBusy: _isSubmitting,
                      onEditName: () => _editName(user),
                      onToggleStatus: () => _toggleStatus(user),
                      onResetPassword: () => _resetPassword(user),
                      onDelete: () => _delete(user),
                    ),
                  ),
                ),
                if (_hasPagination)
                  UserAccountPaginationBar(
                    currentPage: _page,
                    lastPage: _lastPage,
                    total: _total,
                    hasPreviousPage: _page > 1,
                    hasNextPage: _page < _lastPage,
                    isLoading: _isLoading,
                    onPrevious: () => _load(page: _page - 1),
                    onNext: () => _load(page: _page + 1),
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

class _WarehouseUserFormResult {
  const _WarehouseUserFormResult({
    required this.name,
    required this.username,
    required this.password,
    required this.isActive,
  });

  final String name;
  final String username;
  final String password;
  final bool isActive;
}

class _WarehouseUserFormDialog extends StatefulWidget {
  const _WarehouseUserFormDialog();

  @override
  State<_WarehouseUserFormDialog> createState() =>
      _WarehouseUserFormDialogState();
}

class _WarehouseUserFormDialogState extends State<_WarehouseUserFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isActive = true;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tambah Akun Gudang'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                TextFormField(
                  controller: _usernameController,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.length < 3) return 'Username minimal 3 karakter.';
                    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(text)) {
                      return 'Username hanya huruf, angka, strip, underscore.';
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
        FilledButton(
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? false)) return;
            Navigator.of(context).pop(
              _WarehouseUserFormResult(
                name: _nameController.text.trim(),
                username: _usernameController.text.trim(),
                password: _passwordController.text,
                isActive: _isActive,
              ),
            );
          },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}

class _ResetPasswordDialog extends StatefulWidget {
  const _ResetPasswordDialog({required this.user});

  final UserAccount user;

  @override
  State<_ResetPasswordDialog> createState() => _ResetPasswordDialogState();
}

class _ResetPasswordDialogState extends State<_ResetPasswordDialog> {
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
      title: Text('Reset Password — ${widget.user.name}'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Masukkan password baru. Seluruh sesi aktif akun gudang ini '
                'akan dicabut setelah reset.',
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
