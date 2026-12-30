import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/indonesian_date.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../products/data/products_repository.dart';
import '../../products/domain/product.dart';
import '../data/stock_locations_repository.dart';
import '../data/stock_transfer_orders_repository.dart';
import '../domain/stock_location.dart';
import '../domain/stock_transfer_order.dart';

/// Halaman khusus Riwayat Transfer antar gudang + aksi tahapnya.
/// Admin utama: buat kiriman supplier / mutasi, terima mutasi di Store.
/// Admin gudang: terima supplier, checklist penyerahan mutasi.
class StockTransferOrdersPage extends ConsumerStatefulWidget {
  const StockTransferOrdersPage({super.key});
  @override
  ConsumerState<StockTransferOrdersPage> createState() => _State();
}

class _State extends ConsumerState<StockTransferOrdersPage> {
  bool _loading = true;
  ApiFailure? _error;
  List<StockTransferOrder> _orders = const [];
  String? _type;
  String? _status;
  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final orders = await ref
          .read(stockTransferOrdersRepositoryProvider)
          .fetchOrders(type: _type, status: _status);
      if (!mounted) return;
      setState(() {
        _orders = orders;
        _loading = false;
      });
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is AuthAuthenticated ? auth.user : null;
    final isAdmin = user?.isAdministrator ?? false;
    return ResponsiveCenterContainer(
      maxWidth: 1200,
      onRefresh: _load,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Riwayat Transfer Antar Gudang',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Penerimaan supplier dan mutasi gudang luar ke Store, terpisah dari riwayat pergerakan umum.',
                      style: TextStyle(color: AppTheme.mutedText),
                    ),
                  ],
                ),
              ),
              IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 240,
                child: DropdownButtonFormField<String?>(
                  initialValue: _type,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Jenis',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Semua jenis')),
                    DropdownMenuItem(
                      value: 'supplier_inbound',
                      child: Text('Penerimaan Supplier'),
                    ),
                    DropdownMenuItem(
                      value: 'warehouse_to_store',
                      child: Text('Mutasi ke Store'),
                    ),
                  ],
                  onChanged: (v) {
                    setState(() => _type = v);
                    _load();
                  },
                ),
              ),
              SizedBox(
                width: 280,
                child: DropdownButtonFormField<String?>(
                  initialValue: _status,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Status',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Semua status')),
                    DropdownMenuItem(
                      value: 'awaiting_handover',
                      child: Text('Menunggu penyerahan'),
                    ),
                    DropdownMenuItem(
                      value: 'awaiting_receipt',
                      child: Text('Menunggu penerimaan'),
                    ),
                    DropdownMenuItem(
                      value: 'completed',
                      child: Text('Selesai'),
                    ),
                    DropdownMenuItem(
                      value: 'cancelled',
                      child: Text('Dibatalkan'),
                    ),
                  ],
                  onChanged: (v) {
                    setState(() => _status = v);
                    _load();
                  },
                ),
              ),
              if (isAdmin)
                FilledButton.icon(
                  onPressed: () => _createDialog(supplier: true),
                  icon: const Icon(Icons.local_shipping_outlined),
                  label: const Text('Kiriman Supplier'),
                ),
              if (isAdmin)
                FilledButton.icon(
                  onPressed: () => _createDialog(supplier: false),
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Mutasi ke Store'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text(_error!.message),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _load,
                      child: const Text('Coba Lagi'),
                    ),
                  ],
                ),
              ),
            )
          else if (_orders.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Belum ada transfer antar gudang.'),
              ),
            )
          else
            for (final order in _orders)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _orderCard(order, isAdmin),
              ),
        ],
      ),
    );
  }

  Widget _orderCard(StockTransferOrder o, bool isAdmin) {
    final canHandover = !isAdmin && o.status == 'awaiting_handover';
    final canReceive =
        o.status == 'awaiting_receipt' &&
        (o.isSupplierInbound ? !isAdmin : isAdmin);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${o.typeLabel} #${o.id}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                Chip(label: Text(o.statusLabel)),
                if (o.createdAt != null)
                  Text(
                    formatIndonesianDateTimeWib(o.createdAt!),
                    style: const TextStyle(color: AppTheme.mutedText),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${o.fromLocationName ?? 'Supplier'} → ${o.toLocationName ?? '-'}',
            ),
            if (o.narrative != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(o.narrative!),
              ),
            const SizedBox(height: 10),
            for (final item in o.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${item.productCode} — ${item.productName}: direncanakan ${item.plannedPieces} pcs'
                  '${item.handedOverPieces != null ? ', diserahkan ${item.handedOverPieces} pcs' : ''}'
                  '${item.receivedPieces != null ? ', diterima ${item.receivedPieces} pcs' : ''}'
                  '${item.discrepancyNote != null ? ' (${item.discrepancyNote})' : ''}',
                ),
              ),
            Wrap(
              spacing: 16,
              children: [
                if (o.createdByName != null) Text('Dibuat: ${o.createdByName}'),
                if (o.handedOverByName != null)
                  Text(
                    'Diserahkan: ${o.handedOverByName}${o.handedOverAt != null ? ' • ${formatIndonesianDateTimeWib(o.handedOverAt!)}' : ''}',
                  ),
                if (o.receivedByName != null)
                  Text(
                    'Diterima: ${o.receivedByName}${o.receivedAt != null ? ' • ${formatIndonesianDateTimeWib(o.receivedAt!)}' : ''}',
                  ),
              ],
            ),
            if (canHandover ||
                canReceive ||
                (isAdmin && o.status != 'completed' && o.status != 'cancelled'))
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(
                  spacing: 12,
                  children: [
                    if (canHandover)
                      FilledButton.icon(
                        onPressed: () => _checklistDialog(o, handover: true),
                        icon: const Icon(Icons.checklist),
                        label: const Text('Checklist Penyerahan'),
                      ),
                    if (canReceive)
                      FilledButton.icon(
                        onPressed: () => _checklistDialog(o, handover: false),
                        icon: const Icon(Icons.fact_check_outlined),
                        label: Text(
                          o.isSupplierInbound
                              ? 'Checklist Penerimaan'
                              : 'Submit Penerimaan di Store',
                        ),
                      ),
                    if (isAdmin &&
                        o.status != 'completed' &&
                        o.status != 'cancelled')
                      OutlinedButton(
                        onPressed: () => _cancel(o),
                        child: const Text('Batalkan'),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _cancel(StockTransferOrder o) async {
    try {
      await ref.read(stockTransferOrdersRepositoryProvider).cancel(id: o.id);
      if (mounted) AppSnackBar.showSuccess('Transfer dibatalkan.');
      _load();
    } on ApiFailure catch (e) {
      if (mounted) AppSnackBar.showError(e.message);
    }
  }

  Future<void> _checklistDialog(
    StockTransferOrder o, {
    required bool handover,
  }) async {
    final controllers = {
      for (final i in o.items)
        i.id: TextEditingController(
          text:
              '${handover ? i.plannedPieces : (i.handedOverPieces ?? i.plannedPieces)}',
        ),
    };
    final noteControllers = {
      for (final i in o.items) i.id: TextEditingController(),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(handover ? 'Checklist Penyerahan' : 'Checklist Penerimaan'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  handover
                      ? 'Stok gudang belum berkurang setelah checklist ini; baru berkurang saat Admin Utama menerima di Store.'
                      : (o.isSupplierInbound
                            ? 'Stok gudang bertambah qty diterima; Store tidak berkurang. Koreksi qty bila yang sampai berbeda.'
                            : 'Stok gudang berkurang dan Store bertambah qty diterima.'),
                ),
                const SizedBox(height: 16),
                for (final item in o.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${item.productCode} — ${item.productName} (direncanakan ${item.plannedPieces} pcs${item.handedOverPieces != null ? ', diserahkan ${item.handedOverPieces} pcs' : ''})',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: controllers[item.id],
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                decoration: const InputDecoration(
                                  labelText: 'Qty pcs',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: noteControllers[item.id],
                                decoration: const InputDecoration(
                                  labelText: 'Catatan selisih (opsional)',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit Checklist'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final items = o.items
        .map(
          (i) => (
            itemId: i.id,
            quantityPieces: int.tryParse(controllers[i.id]!.text) ?? -1,
            discrepancyNote: noteControllers[i.id]!.text,
          ),
        )
        .toList();
    if (items.any((e) => e.quantityPieces < 0)) {
      if (mounted) AppSnackBar.showError('Qty harus angka 0 atau lebih.');
      return;
    }
    try {
      final repo = ref.read(stockTransferOrdersRepositoryProvider);
      if (handover) {
        await repo.handover(id: o.id, items: items);
      } else {
        await repo.receive(id: o.id, items: items);
      }
      if (mounted) AppSnackBar.showSuccess('Checklist tersimpan.');
      _load();
    } on ApiFailure catch (e) {
      if (mounted) AppSnackBar.showError(e.message);
    }
  }

  Future<void> _createDialog({required bool supplier}) async {
    List<StockLocation> warehouses = const [];
    List<Product> products = const [];
    try {
      final locations = await ref
          .read(stockLocationsRepositoryProvider)
          .fetchStockLocations();
      warehouses = locations.where((e) => e.isExternal && e.isActive).toList();
      products =
          (await ref
                  .read(productsRepositoryProvider)
                  .fetchProducts(page: 1, perPage: 100, isActive: true))
              .items;
    } on ApiFailure catch (e) {
      if (mounted) AppSnackBar.showError(e.message);
      return;
    }
    if (!mounted) return;
    if (warehouses.isEmpty || products.isEmpty) {
      AppSnackBar.showError('Gudang luar/barang aktif belum ada.');
      return;
    }
    int warehouseId = warehouses.first.id;
    final rows = <({int? productId, TextEditingController qty})>[
      (productId: products.first.id, qty: TextEditingController()),
    ];
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(
            supplier
                ? 'Kiriman Supplier ke Gudang Luar'
                : 'Mutasi Gudang Luar ke Store',
          ),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    supplier
                        ? 'Stok belum tercatat sampai Admin Gudang menerima dan menchecklist qty yang sampai.'
                        : 'Admin Gudang checklist penyerahan dulu; stok baru bergerak saat Anda submit penerimaan di Store.',
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<int>(
                    initialValue: warehouseId,
                    decoration: InputDecoration(
                      labelText: supplier ? 'Gudang tujuan' : 'Gudang asal',
                      border: const OutlineInputBorder(),
                    ),
                    items: warehouses
                        .map(
                          (w) => DropdownMenuItem(
                            value: w.id,
                            child: Text(w.transferLabel),
                          ),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setLocal(() => warehouseId = v ?? warehouseId),
                  ),
                  const SizedBox(height: 14),
                  for (var i = 0; i < rows.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: DropdownButtonFormField<int>(
                              initialValue: rows[i].productId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Barang',
                                border: OutlineInputBorder(),
                              ),
                              items: products
                                  .map(
                                    (p) => DropdownMenuItem(
                                      value: p.id,
                                      child: Text(
                                        '${p.itemCode} — ${p.name}',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) => setLocal(
                                () =>
                                    rows[i] = (productId: v, qty: rows[i].qty),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: rows[i].qty,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Qty pcs',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: rows.length == 1
                                ? null
                                : () => setLocal(() => rows.removeAt(i)),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setLocal(
                        () => rows.add((
                          productId: products.first.id,
                          qty: TextEditingController(),
                        )),
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('Tambah Item'),
                    ),
                  ),
                  TextField(
                    controller: note,
                    decoration: const InputDecoration(
                      labelText: 'Catatan (opsional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Buat Transfer'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final items = rows
        .map(
          (r) => (
            productId: r.productId ?? 0,
            quantityPieces: int.tryParse(r.qty.text) ?? 0,
          ),
        )
        .toList();
    if (items.any((e) => e.productId == 0 || e.quantityPieces <= 0) ||
        items.map((e) => e.productId).toSet().length != items.length) {
      if (mounted) {
        AppSnackBar.showError(
          'Setiap item wajib barang berbeda dan qty lebih dari 0.',
        );
      }
      return;
    }
    try {
      final repo = ref.read(stockTransferOrdersRepositoryProvider);
      if (supplier) {
        await repo.createSupplierInbound(
          warehouseId: warehouseId,
          items: items,
          note: note.text,
        );
      } else {
        await repo.createMutation(
          warehouseId: warehouseId,
          items: items,
          note: note.text,
        );
      }
      if (mounted) {
        AppSnackBar.showSuccess(
          'Transfer dibuat dan Admin Gudang ternotifikasi.',
        );
      }
      _load();
    } on ApiFailure catch (e) {
      if (mounted) AppSnackBar.showError(e.message);
    }
  }
}
