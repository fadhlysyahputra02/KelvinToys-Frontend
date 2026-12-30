import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/widgets/app_filter_widgets.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../data/stock_locations_repository.dart';
import '../domain/stock_location.dart';

/// Admin utama: kelola gudang luar (>1 per store).
///
/// Akun Admin Gudang (termasuk multi-akses) dikelola di satu halaman
/// Akun Karyawan, bukan lagi di halaman ini.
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
      if (!mounted) return;
      setState(() {
        _locations = locations;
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
                    'Kelola gudang luar toko ini. Akun Admin Gudang '
                    'dikelola di menu Akun Karyawan.',
                onBack: () => context.go(AppRoutes.adminHome),
                backTooltip: 'Kembali ke Beranda Admin',
                actions: [
                  OutlinedButton.icon(
                    onPressed: () => context.push(AppRoutes.adminMovements),
                    icon: const Icon(Icons.history_outlined, size: 18),
                    label: const Text('Riwayat Pergerakan'),
                  ),
                  FilledButton.icon(
                    onPressed: () => context.push(AppRoutes.adminStockTransfer),
                    icon: const Icon(Icons.swap_horiz_outlined, size: 18),
                    label: const Text('Riwayat Transfer'),
                  ),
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
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.group_outlined),
                    title: const Text('Akun Admin Gudang'),
                    subtitle: const Text(
                      'Buat dan ubah akun Admin Gudang (bisa digabung '
                      'akses Sales) di halaman Akun Karyawan.',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.go(AppRoutes.adminEmployees),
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
