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
import '../data/stock_locations_repository.dart';
import '../domain/stock_location.dart';

/// Admin utama: kelola gudang luar (>1 per store) dan akun
/// `admin_gudang` yang terikat ke satu gudang luar.
class AdminStockLocationsPage extends ConsumerStatefulWidget {
  const AdminStockLocationsPage({super.key});

  @override
  ConsumerState<AdminStockLocationsPage> createState() =>
      _AdminStockLocationsPageState();
}

class _AdminStockLocationsPageState
    extends ConsumerState<AdminStockLocationsPage> {
  bool _isLoading = true;
  bool _isSubmitting = false;
  ApiFailure? _error;
  List<StockLocation> _locations = const <StockLocation>[];
  List<UserAccount> _users = const <UserAccount>[];

  List<StockLocation> get _externalLocations =>
      _locations.where((l) => l.isExternal).toList();

  /// Hanya gudang luar aktif yang boleh diikat ke admin_gudang.
  List<StockLocation> get _activeExternalLocations =>
      _externalLocations.where((l) => l.isActive).toList();

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final repo = ref.read(stockLocationsRepositoryProvider);
      final locations = await repo.fetchStockLocations();
      final users = await repo.fetchWarehouseAdminUsers();
      if (!mounted) return;
      setState(() {
        _locations = locations;
        _users = users.items;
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

  Future<String?> _nameDialog({
    required String title,
    String initial = '',
    String label = 'Nama Gudang Luar',
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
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
    return result;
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
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _createLocation() async {
    final name = await _nameDialog(title: 'Tambah Gudang Luar');
    if (name == null || name.isEmpty) return;
    await _run(() async {
      final created = await ref
          .read(stockLocationsRepositoryProvider)
          .createStockLocation(name: name);
      AppSnackBar.showSuccess('Gudang Luar ${created.name} ditambahkan.');
      await _load();
    });
  }

  Future<void> _editLocation(StockLocation location) async {
    final name = await _nameDialog(
      title: 'Ubah Nama Gudang Luar',
      initial: location.name,
    );
    if (name == null || name.isEmpty || name == location.name) return;
    await _run(() async {
      await ref
          .read(stockLocationsRepositoryProvider)
          .updateStockLocation(id: location.id, name: name);
      AppSnackBar.showSuccess('Nama gudang luar diperbarui.');
      await _load();
    });
  }

  Future<void> _toggleLocationActive(StockLocation location) async {
    final nextActive = !location.isActive;
    await _run(() async {
      await ref
          .read(stockLocationsRepositoryProvider)
          .updateStockLocationActive(id: location.id, isActive: nextActive);
      AppSnackBar.showSuccess(
        nextActive
            ? 'Gudang Luar ${location.name} diaktifkan.'
            : 'Gudang Luar ${location.name} dinonaktifkan; tidak ikut '
                  'alokasi order baru.',
      );
      await _load();
    });
  }

  Future<void> _deleteLocation(StockLocation location) async {
    final confirmed = await _confirm(
      title: 'Hapus Gudang Luar?',
      message:
          'Gudang Luar "${location.name}" akan dihapus. Penghapusan '
          'hanya bisa bila stoknya kosong, tidak ada akun admin '
          'gudang aktif, dan belum ada riwayat alokasi/checklist; '
          'selain itu server menolak dan gudang cukup dinonaktifkan.',
      actionLabel: 'Hapus',
    );
    if (!confirmed) return;
    await _run(() async {
      final message = await ref
          .read(stockLocationsRepositoryProvider)
          .deleteStockLocation(id: location.id);
      AppSnackBar.showSuccess(message);
      await _load();
    });
  }

  Future<void> _createUser() async {
    if (_activeExternalLocations.isEmpty) {
      AppSnackBar.showWarning(
        'Tambah/aktifkan gudang luar dulu sebelum membuat akun admin gudang.',
      );
      return;
    }
    final result = await showDialog<_WarehouseAdminFormResult>(
      context: context,
      builder: (context) =>
          _WarehouseAdminFormDialog(locations: _activeExternalLocations),
    );
    if (result == null) return;
    await _run(() async {
      await ref
          .read(stockLocationsRepositoryProvider)
          .createWarehouseAdminUser(
            name: result.name,
            username: result.username,
            password: result.password,
            isActive: result.isActive,
            stockLocationId: result.stockLocationId,
          );
      AppSnackBar.showSuccess('Akun admin gudang ${result.name} dibuat.');
      await _load();
    });
  }

  Future<void> _editUser(UserAccount user) async {
    final result = await showDialog<_WarehouseAdminEditResult>(
      context: context,
      builder: (context) =>
          _WarehouseAdminEditDialog(user: user, locations: _externalLocations),
    );
    if (result == null) return;
    await _run(() async {
      await ref
          .read(stockLocationsRepositoryProvider)
          .updateWarehouseAdminUser(
            id: user.id,
            name: result.name,
            stockLocationId: result.stockLocationId,
          );
      AppSnackBar.showSuccess('Akun admin gudang diperbarui.');
      await _load();
    });
  }

  Future<void> _toggleUserStatus(UserAccount user) async {
    final nextActive = !user.isActive;
    final confirmed = await _confirm(
      title: nextActive
          ? 'Aktifkan Akun Admin Gudang?'
          : 'Nonaktifkan Akun Admin Gudang?',
      message: nextActive
          ? 'Akun "${user.name}" (${user.username}) akan diaktifkan kembali.'
          : 'Akun "${user.name}" (${user.username}) akan dinonaktifkan '
                'dan seluruh sesi aktifnya akan dicabut.',
      actionLabel: nextActive ? 'Aktifkan' : 'Nonaktifkan',
    );
    if (!confirmed) return;
    await _run(() async {
      await ref
          .read(stockLocationsRepositoryProvider)
          .updateWarehouseAdminUserStatus(id: user.id, isActive: nextActive);
      AppSnackBar.showSuccess(
        nextActive
            ? 'Akun admin gudang ${user.name} diaktifkan.'
            : 'Akun admin gudang ${user.name} dinonaktifkan.',
      );
      await _load();
    });
  }

  Future<void> _resetUserPassword(UserAccount user) async {
    final controller = TextEditingController();
    var obscure = true;
    final password = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Reset Password — ${user.name}'),
          content: TextField(
            controller: controller,
            autofocus: true,
            obscureText: obscure,
            decoration: InputDecoration(
              labelText: 'Password Baru',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                onPressed: () => setDialogState(() => obscure = !obscure),
                icon: Icon(
                  obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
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
                if (controller.text.length < 8) return;
                Navigator.of(context).pop(controller.text);
              },
              child: const Text('Reset Password'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (password == null) return;
    await _run(() async {
      final message = await ref
          .read(stockLocationsRepositoryProvider)
          .resetWarehouseAdminUserPassword(id: user.id, password: password);
      AppSnackBar.showSuccess(message);
    });
  }

  Future<void> _deleteUser(UserAccount user) async {
    final confirmed = await _confirm(
      title: 'Hapus Akun Admin Gudang?',
      message:
          'Akun "${user.name}" (${user.username}) akan dihapus. Bila '
          'sudah memiliki riwayat, akun dinonaktifkan agar riwayat '
          'tetap utuh.',
      actionLabel: 'Hapus',
    );
    if (!confirmed) return;
    await _run(() async {
      final message = await ref
          .read(stockLocationsRepositoryProvider)
          .deleteWarehouseAdminUser(id: user.id);
      AppSnackBar.showSuccess(message);
      await _load();
    });
  }

  String _locationNameFor(UserAccount user) {
    if (user.stockLocationName != null) {
      return 'Gudang Luar ${user.stockLocationName}';
    }
    for (final location in _locations) {
      if (location.id == user.stockLocationId) return location.displayLabel;
    }
    return 'Gudang luar belum terikat';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1440,
          onRefresh: _load,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Gudang Luar',
                subtitle:
                    'Kelola gudang luar toko ini dan akun admin gudang '
                    'yang terikat ke tiap gudang luar.',
                onBack: () => context.go(AppRoutes.adminHome),
                backTooltip: 'Kembali ke Beranda Admin',
                actions: [
                  FilledButton.icon(
                    onPressed: _isSubmitting ? null : _createLocation,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Tambah Gudang Luar'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_isLoading)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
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
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                Text(
                  'Lokasi Stok',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                if (_locations.isEmpty)
                  const AppEmptyState(
                    icon: Icons.warehouse_outlined,
                    title: 'Belum ada lokasi stok.',
                    message: 'Tambah gudang luar untuk mulai memisahkan stok.',
                  )
                else
                  ..._locations.map(
                    (location) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Card(
                        child: ListTile(
                          leading: Icon(
                            location.isExternal
                                ? Icons.warehouse_outlined
                                : Icons.storefront_outlined,
                          ),
                          title: Text(
                            location.displayLabel,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            [
                              location.isExternal
                                  ? location.receiptLabel
                                  : 'Gudang utama di store • '
                                        '${location.receiptLabel}',
                              if (!location.isActive) 'Nonaktif',
                              if (location.totalQuantityPieces != null)
                                'Stok ${location.totalQuantityPieces} pcs',
                              if (location.productCount != null)
                                '${location.productCount} barang',
                              if (location.activeUserCount != null)
                                '${location.activeUserCount} admin gudang aktif',
                            ].join(' • '),
                          ),
                          trailing: location.isExternal
                              ? Wrap(
                                  spacing: 4,
                                  children: [
                                    IconButton(
                                      tooltip: 'Ubah nama',
                                      onPressed: _isSubmitting
                                          ? null
                                          : () => _editLocation(location),
                                      icon: const Icon(Icons.edit_outlined),
                                    ),
                                    IconButton(
                                      tooltip: location.isActive
                                          ? 'Nonaktifkan gudang luar'
                                          : 'Aktifkan gudang luar',
                                      onPressed: _isSubmitting
                                          ? null
                                          : () =>
                                                _toggleLocationActive(location),
                                      icon: Icon(
                                        location.isActive
                                            ? Icons.pause_circle_outline
                                            : Icons.play_circle_outline,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Hapus gudang luar',
                                      onPressed: _isSubmitting
                                          ? null
                                          : () => _deleteLocation(location),
                                      icon: const Icon(Icons.delete_outline),
                                    ),
                                  ],
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Akun Admin Gudang Luar',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _isSubmitting ? null : _createUser,
                      icon: const Icon(Icons.person_add_alt_1, size: 18),
                      label: const Text('Tambah Admin Gudang'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Admin gudang hanya mengelola qty stok dan checklist '
                  'gudang luarnya, tanpa harga/modal.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                if (_users.isEmpty)
                  const AppEmptyState(
                    icon: Icons.badge_outlined,
                    title: 'Belum ada akun admin gudang luar.',
                    message: 'Buat akun lalu ikat ke satu gudang luar.',
                  )
                else
                  ..._users.map(
                    (user) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          UserAccountCard(
                            account: user,
                            isBusy: _isSubmitting,
                            onEditName: () => _editUser(user),
                            onToggleStatus: () => _toggleUserStatus(user),
                            onResetPassword: () => _resetUserPassword(user),
                            onDelete: () => _deleteUser(user),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 4, left: 4),
                            child: Text(
                              _locationNameFor(user),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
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

class _WarehouseAdminFormResult {
  const _WarehouseAdminFormResult({
    required this.name,
    required this.username,
    required this.password,
    required this.isActive,
    required this.stockLocationId,
  });

  final String name;
  final String username;
  final String password;
  final bool isActive;
  final int stockLocationId;
}

class _WarehouseAdminFormDialog extends StatefulWidget {
  const _WarehouseAdminFormDialog({required this.locations});

  final List<StockLocation> locations;

  @override
  State<_WarehouseAdminFormDialog> createState() =>
      _WarehouseAdminFormDialogState();
}

class _WarehouseAdminFormDialogState extends State<_WarehouseAdminFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isActive = true;
  bool _obscurePassword = true;
  late int _stockLocationId = widget.locations.first.id;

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
      title: const Text('Tambah Admin Gudang Luar'),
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
                const SizedBox(height: 12),
                AppFilterDropdown<int>(
                  label: 'Gudang Luar',
                  value: _stockLocationId,
                  options: [
                    for (final location in widget.locations)
                      AppFilterOption<int>(
                        value: location.id,
                        label: location.displayLabel,
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _stockLocationId = value),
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
              _WarehouseAdminFormResult(
                name: _nameController.text.trim(),
                username: _usernameController.text.trim(),
                password: _passwordController.text,
                isActive: _isActive,
                stockLocationId: _stockLocationId,
              ),
            );
          },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}

class _WarehouseAdminEditResult {
  const _WarehouseAdminEditResult({
    required this.name,
    required this.stockLocationId,
  });

  final String name;
  final int stockLocationId;
}

class _WarehouseAdminEditDialog extends StatefulWidget {
  const _WarehouseAdminEditDialog({
    required this.user,
    required this.locations,
  });

  final UserAccount user;
  final List<StockLocation> locations;

  @override
  State<_WarehouseAdminEditDialog> createState() =>
      _WarehouseAdminEditDialogState();
}

class _WarehouseAdminEditDialogState extends State<_WarehouseAdminEditDialog> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.user.name,
  );
  late int? _stockLocationId =
      widget.locations.any((l) => l.id == widget.user.stockLocationId)
      ? widget.user.stockLocationId
      : (widget.locations.isEmpty ? null : widget.locations.first.id);

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ubah Admin Gudang Luar'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameController,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Nama Lengkap',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            if (widget.locations.isNotEmpty)
              AppFilterDropdown<int>(
                label: 'Gudang Luar',
                value: _stockLocationId!,
                options: [
                  for (final location in widget.locations)
                    AppFilterOption<int>(
                      value: location.id,
                      label: location.displayLabel,
                    ),
                ],
                onChanged: (value) => setState(() => _stockLocationId = value),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameController.text.trim();
            if (name.isEmpty || _stockLocationId == null) return;
            Navigator.of(context).pop(
              _WarehouseAdminEditResult(
                name: name,
                stockLocationId: _stockLocationId!,
              ),
            );
          },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
