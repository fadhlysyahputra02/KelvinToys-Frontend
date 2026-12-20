import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/status_badge.dart';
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
  Timer? _debounce;
  bool? _statusFilter;
  bool _isLoading = true;
  bool _isSubmitting = false;
  ApiFailure? _error;
  List<UserAccount> _items = const <UserAccount>[];
  int _page = 1;
  int _lastPage = 1;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _debounce?.cancel();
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
        title: const Text('Ubah Nama Gudang'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nama'),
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
    if (!nextActive) {
      final confirmed = await _confirm(
        title: 'Nonaktifkan akun gudang?',
        message:
            'Akun ${user.name} (${user.username}) akan keluar dari semua '
            'perangkat dan tidak bisa login sampai diaktifkan lagi.',
        actionLabel: 'Nonaktifkan',
      );
      if (!confirmed) return;
    }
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
      title: 'Hapus akun gudang?',
      message:
          'Akun ${user.name} (${user.username}) akan dihapus permanen bila '
          'belum punya riwayat checklist/penyesuaian stok. Bila sudah '
          'berriwayat, akun hanya dinonaktifkan agar riwayat tetap utuh.',
      actionLabel: 'Hapus',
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
            child: Text(actionLabel),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ResponsiveCenterContainer(
      maxWidth: 1440,
      onRefresh: () => _load(page: _page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pengguna Gudang',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Akun gudang hanya bisa edit qty barang dan checklist '
                      'pengambilan, terikat toko ini, dan terkunci satu '
                      'perangkat seperti sales.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: AppTheme.mutedText,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: _isSubmitting ? null : _create,
                icon: const Icon(Icons.person_add_outlined),
                label: const Text('Tambah Gudang'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AppFilterBar(
            search: AppSearchField(
              controller: _searchController,
              hintText: 'Cari nama atau username gudang...',
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(
                  const Duration(milliseconds: 400),
                  () => _load(),
                );
              },
            ),
            filters: [
              AppFilterDropdown<bool?>(
                label: 'Status',
                value: _statusFilter,
                options: const [
                  AppFilterOption<bool?>(value: null, label: 'Semua'),
                  AppFilterOption<bool?>(value: true, label: 'Aktif'),
                  AppFilterOption<bool?>(value: false, label: 'Nonaktif'),
                ],
                onChanged: (value) {
                  setState(() => _statusFilter = value);
                  _load();
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(child: Text(_error!.message)),
                    TextButton(
                      onPressed: _load,
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            )
          else if (_items.isEmpty)
            const AppEmptyState(
              icon: Icons.warehouse_outlined,
              title: 'Belum ada akun gudang',
              message:
                  'Tambahkan akun gudang agar petugas bisa mencentang '
                  'checklist dan menyesuaikan qty barang.',
            )
          else ...[
            for (final user in _items) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: AppTheme.orangeSoftTint,
                        child: const Icon(
                          Icons.warehouse_outlined,
                          color: AppTheme.deepOrange,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.name,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '@${user.username}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppTheme.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (user.isActive)
                        StatusBadge.active(theme.colorScheme)
                      else
                        StatusBadge.inactive(theme.colorScheme),
                      PopupMenuButton<String>(
                        enabled: !_isSubmitting,
                        onSelected: (action) {
                          switch (action) {
                            case 'edit':
                              _editName(user);
                            case 'status':
                              _toggleStatus(user);
                            case 'reset':
                              _resetPassword(user);
                            case 'delete':
                              _delete(user);
                          }
                        },
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                            value: 'edit',
                            child: Text('Ubah nama'),
                          ),
                          PopupMenuItem(
                            value: 'status',
                            child: Text(
                              user.isActive ? 'Nonaktifkan' : 'Aktifkan',
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'reset',
                            child: Text('Reset password'),
                          ),
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text('Hapus'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_lastPage > 1)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  OutlinedButton.icon(
                    onPressed: _page > 1 ? () => _load(page: _page - 1) : null,
                    icon: const Icon(Icons.chevron_left),
                    label: const Text('Sebelumnya'),
                  ),
                  Text('Halaman $_page dari $_lastPage • $_total akun'),
                  OutlinedButton.icon(
                    onPressed: _page < _lastPage
                        ? () => _load(page: _page + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('Berikutnya'),
                  ),
                ],
              ),
          ],
        ],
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
                  decoration: const InputDecoration(labelText: 'Nama'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Nama wajib diisi.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _usernameController,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    hintText: 'huruf, angka, strip, underscore',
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
                    labelText: 'Password awal',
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
                  title: const Text('Aktif'),
                  subtitle: const Text('Bisa langsung login setelah dibuat.'),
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
          child: const Text('Buat Akun'),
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
      title: const Text('Reset Password Gudang'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Password baru untuk ${widget.user.name} '
                '(@${widget.user.username}). Semua sesi aktifnya akan '
                'dicabut, jadi ia bisa login lagi di perangkat mana pun.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _passwordController,
                autofocus: true,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: 'Password baru',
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
