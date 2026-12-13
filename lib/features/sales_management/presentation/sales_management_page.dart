import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/domain/user_account.dart';
import 'sales_management_controller.dart';

class SalesManagementPage extends ConsumerStatefulWidget {
  const SalesManagementPage({super.key});

  @override
  ConsumerState<SalesManagementPage> createState() =>
      _SalesManagementPageState();
}

class _SalesManagementPageState extends ConsumerState<SalesManagementPage> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref.read(salesManagementControllerProvider.notifier).loadSales(page: 1);
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openCreateDialog() async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _CreateSalesDialog(ref: ref),
    );
    if (created == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Akun sales berhasil ditambahkan.')),
      );
    }
  }

  Future<void> _openEditNameDialog(UserAccount account) async {
    final updated = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _EditSalesNameDialog(ref: ref, account: account),
    );
    if (updated == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama akun sales berhasil diperbarui.')),
      );
    }
  }

  Future<void> _confirmToggleStatus(UserAccount account) async {
    final nextActive = !account.isActive;
    final actionLabel = nextActive ? 'Aktifkan' : 'Nonaktifkan';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$actionLabel Akun Sales?'),
        content: Text(
          nextActive
              ? 'Akun "${account.name}" (${account.username}) akan diaktifkan '
                    'kembali agar dapat login.'
              : 'Akun "${account.name}" (${account.username}) akan dinonaktifkan '
                    'dan seluruh sesi aktifnya akan dicabut.',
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
          .read(salesManagementControllerProvider.notifier)
          .updateSalesStatus(id: account.id, isActive: nextActive);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextActive
                ? 'Akun sales berhasil diaktifkan.'
                : 'Akun sales berhasil dinonaktifkan.',
          ),
        ),
      );
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      _showErrorSnackBar(failure.message);
    }
  }

  Future<void> _openResetPasswordDialog(UserAccount account) async {
    final message = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _ResetPasswordDialog(ref: ref, account: account),
    );
    if (message != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(salesManagementControllerProvider);
    final controller = ref.read(salesManagementControllerProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Kembali ke Beranda Admin',
          onPressed: () => context.go('/admin'),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('Pengguna Sales'),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            onPressed: state.isLoading ? null : () => controller.loadSales(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: state.isSubmitting ? null : _openCreateDialog,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Tambah Sales'),
      ),
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 880,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 300,
                        child: TextField(
                          controller: _searchController,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (value) =>
                              controller.loadSales(page: 1, searchQuery: value),
                          decoration: InputDecoration(
                            hintText: 'Cari nama atau username...',
                            prefixIcon: const Icon(Icons.search),
                            border: const OutlineInputBorder(),
                            isDense: true,
                            suffixIcon: IconButton(
                              tooltip: 'Cari',
                              onPressed: () => controller.loadSales(
                                page: 1,
                                searchQuery: _searchController.text,
                              ),
                              icon: const Icon(Icons.arrow_forward),
                            ),
                          ),
                        ),
                      ),
                      SegmentedButton<bool?>(
                        segments: const [
                          ButtonSegment<bool?>(
                            value: null,
                            label: Text('Semua'),
                          ),
                          ButtonSegment<bool?>(
                            value: true,
                            label: Text('Aktif'),
                          ),
                          ButtonSegment<bool?>(
                            value: false,
                            label: Text('Nonaktif'),
                          ),
                        ],
                        selected: <bool?>{state.statusFilter},
                        onSelectionChanged: (selection) {
                          controller.loadSales(
                            page: 1,
                            statusFilter: selection.first,
                            updateStatusFilter: true,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (state.isLoading)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Memuat daftar akun sales...'),
                        ],
                      ),
                    ),
                  ),
                )
              else if (state.error != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 40,
                          color: colorScheme.error,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          state.error!.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.error,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(state.error!.message, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => controller.loadSales(),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (state.items.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Text('Belum ada akun sales yang sesuai filter.'),
                    ),
                  ),
                )
              else ...[
                ...state.items.map(
                  (account) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _SalesAccountCard(
                      account: account,
                      isBusy: state.isSubmitting,
                      onEditName: () => _openEditNameDialog(account),
                      onToggleStatus: () => _confirmToggleStatus(account),
                      onResetPassword: () => _openResetPasswordDialog(account),
                    ),
                  ),
                ),
                if (state.pagination != null)
                  _PaginationBar(
                    pagination: state.pagination!,
                    isLoading: state.isLoading,
                    onPrevious: () => controller.loadSales(
                      page: state.pagination!.currentPage - 1,
                    ),
                    onNext: () => controller.loadSales(
                      page: state.pagination!.currentPage + 1,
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

class _SalesAccountCard extends StatelessWidget {
  const _SalesAccountCard({
    required this.account,
    required this.isBusy,
    required this.onEditName,
    required this.onToggleStatus,
    required this.onResetPassword,
  });

  final UserAccount account;
  final bool isBusy;
  final VoidCallback onEditName;
  final VoidCallback onToggleStatus;
  final VoidCallback onResetPassword;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: account.isActive
                      ? colorScheme.primaryContainer
                      : colorScheme.surfaceContainerHighest,
                  child: Icon(
                    Icons.person_outline,
                    color: account.isActive
                        ? colorScheme.onPrimaryContainer
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Username: ${account.username}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Chip(
                  label: Text(account.isActive ? 'Aktif' : 'Nonaktif'),
                  backgroundColor: account.isActive
                      ? colorScheme.primaryContainer
                      : colorScheme.errorContainer,
                  labelStyle: TextStyle(
                    color: account.isActive
                        ? colorScheme.onPrimaryContainer
                        : colorScheme.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: isBusy ? null : onEditName,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Ubah Nama'),
                ),
                OutlinedButton.icon(
                  onPressed: isBusy ? null : onToggleStatus,
                  icon: Icon(
                    account.isActive
                        ? Icons.person_off_outlined
                        : Icons.person_outline,
                    size: 18,
                  ),
                  label: Text(account.isActive ? 'Nonaktifkan' : 'Aktifkan'),
                ),
                OutlinedButton.icon(
                  onPressed: isBusy ? null : onResetPassword,
                  icon: const Icon(Icons.lock_reset, size: 18),
                  label: const Text('Reset Password'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PaginationBar extends StatelessWidget {
  const _PaginationBar({
    required this.pagination,
    required this.isLoading,
    required this.onPrevious,
    required this.onNext,
  });

  final dynamic pagination;
  final bool isLoading;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Halaman ${pagination.currentPage} dari ${pagination.lastPage} '
              '(${pagination.total} akun)',
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  onPressed: !isLoading && pagination.hasPreviousPage
                      ? onPrevious
                      : null,
                  child: const Text('Sebelumnya'),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: !isLoading && pagination.hasNextPage
                      ? onNext
                      : null,
                  child: const Text('Berikutnya'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateSalesDialog extends StatefulWidget {
  const _CreateSalesDialog({required this.ref});

  final WidgetRef ref;

  @override
  State<_CreateSalesDialog> createState() => _CreateSalesDialogState();
}

class _CreateSalesDialogState extends State<_CreateSalesDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isActive = true;
  bool _obscurePassword = true;
  bool _isSubmitting = false;
  String? _errorMessage;
  Map<String, List<String>> _fieldErrors = const <String, List<String>>{};

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _fieldErrors = const <String, List<String>>{};
    });

    try {
      await widget.ref
          .read(salesManagementControllerProvider.notifier)
          .createSales(
            name: _nameController.text,
            username: _usernameController.text,
            password: _passwordController.text,
            isActive: _isActive,
          );
      if (mounted) Navigator.of(context).pop(true);
    } on ValidationFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _errorMessage = failure.message;
        _fieldErrors = failure.fieldErrors;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() => _errorMessage = failure.message);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tambah Akun Sales'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_errorMessage != null) ...[
                  Text(
                    _errorMessage!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: _nameController,
                  enabled: !_isSubmitting,
                  decoration: InputDecoration(
                    labelText: 'Nama Lengkap',
                    border: const OutlineInputBorder(),
                    errorText: _fieldErrors['name']?.firstOrNull,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Nama wajib diisi.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _usernameController,
                  enabled: !_isSubmitting,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'Username',
                    border: const OutlineInputBorder(),
                    errorText: _fieldErrors['username']?.firstOrNull,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Username wajib diisi.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _passwordController,
                  enabled: !_isSubmitting,
                  obscureText: _obscurePassword,
                  decoration: InputDecoration(
                    labelText: 'Password Awal',
                    border: const OutlineInputBorder(),
                    errorText: _fieldErrors['password']?.firstOrNull,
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
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Password wajib diisi.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Akun Aktif'),
                  value: _isActive,
                  onChanged: _isSubmitting
                      ? null
                      : (value) => setState(() => _isActive = value),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _isSubmitting ? null : _submit,
          child: _isSubmitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Simpan'),
        ),
      ],
    );
  }
}

class _EditSalesNameDialog extends StatefulWidget {
  const _EditSalesNameDialog({required this.ref, required this.account});

  final WidgetRef ref;
  final UserAccount account;

  @override
  State<_EditSalesNameDialog> createState() => _EditSalesNameDialogState();
}

class _EditSalesNameDialogState extends State<_EditSalesNameDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;

  bool _isSubmitting = false;
  String? _errorMessage;
  Map<String, List<String>> _fieldErrors = const <String, List<String>>{};

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.account.name);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _fieldErrors = const <String, List<String>>{};
    });

    try {
      await widget.ref
          .read(salesManagementControllerProvider.notifier)
          .updateSalesName(id: widget.account.id, name: _nameController.text);
      if (mounted) Navigator.of(context).pop(true);
    } on ValidationFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _errorMessage = failure.message;
        _fieldErrors = failure.fieldErrors;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() => _errorMessage = failure.message);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ubah Nama Akun Sales'),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_errorMessage != null) ...[
                Text(
                  _errorMessage!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _nameController,
                enabled: !_isSubmitting,
                decoration: InputDecoration(
                  labelText: 'Nama Lengkap',
                  border: const OutlineInputBorder(),
                  errorText: _fieldErrors['name']?.firstOrNull,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Nama wajib diisi.';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _isSubmitting ? null : _submit,
          child: _isSubmitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Simpan'),
        ),
      ],
    );
  }
}

class _ResetPasswordDialog extends StatefulWidget {
  const _ResetPasswordDialog({required this.ref, required this.account});

  final WidgetRef ref;
  final UserAccount account;

  @override
  State<_ResetPasswordDialog> createState() => _ResetPasswordDialogState();
}

class _ResetPasswordDialogState extends State<_ResetPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _isSubmitting = false;
  String? _errorMessage;
  Map<String, List<String>> _fieldErrors = const <String, List<String>>{};

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Konfirmasi Reset Password'),
        content: Text(
          'Password akun "${widget.account.name}" akan direset dan seluruh '
          'sesi aktifnya akan dicabut.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Ya, Reset'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _fieldErrors = const <String, List<String>>{};
    });

    try {
      final message = await widget.ref
          .read(salesManagementControllerProvider.notifier)
          .resetSalesPassword(
            id: widget.account.id,
            password: _passwordController.text,
          );
      if (mounted) Navigator.of(context).pop(message);
    } on ValidationFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _errorMessage = failure.message;
        _fieldErrors = failure.fieldErrors;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() => _errorMessage = failure.message);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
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
              const Text(
                'Masukkan password baru. Seluruh sesi aktif akun sales ini '
                'akan dicabut setelah reset.',
              ),
              const SizedBox(height: 12),
              if (_errorMessage != null) ...[
                Text(
                  _errorMessage!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _passwordController,
                enabled: !_isSubmitting,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: 'Password Baru',
                  border: const OutlineInputBorder(),
                  errorText: _fieldErrors['password']?.firstOrNull,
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
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Password baru wajib diisi.';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _isSubmitting ? null : _submit,
          child: _isSubmitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Reset Password'),
        ),
      ],
    );
  }
}
