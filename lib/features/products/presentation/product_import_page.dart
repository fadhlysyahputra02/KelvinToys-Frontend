import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/decimal_price.dart';
import '../../../core/utils/idempotency_key.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../data/product_import_repository.dart';
import '../domain/product_import.dart';

/// File yang dipilih admin untuk diimport.
class PickedImportFile {
  const PickedImportFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;

  int get sizeBytes => bytes.length;
}

/// Abstraksi pemilih/penyimpan file agar alur halaman dapat dites tanpa
/// plugin platform.
abstract interface class ProductImportFileDelegate {
  Future<PickedImportFile?> pickSpreadsheet();

  /// Simpan template; mengembalikan true bila tersimpan/terunduh.
  Future<bool> saveTemplate(Uint8List bytes);
}

class FilePickerImportDelegate implements ProductImportFileDelegate {
  const FilePickerImportDelegate();

  @override
  Future<PickedImportFile?> pickSpreadsheet() async {
    final result = await FilePicker.pickFiles(
      dialogTitle: 'Pilih file Excel/CSV barang',
      type: FileType.custom,
      allowedExtensions: const <String>['xlsx', 'csv'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) return null;
    return PickedImportFile(name: file.name, bytes: bytes);
  }

  @override
  Future<bool> saveTemplate(Uint8List bytes) async {
    final path = await FilePicker.saveFile(
      dialogTitle: 'Simpan template import barang',
      fileName: ApiProductImportRepository.templateFileName,
      bytes: bytes,
    );
    // Di web, saveFile memicu unduhan browser tetapi mengembalikan null;
    // itu tetap berhasil, bukan kegagalan.
    return kIsWeb || path != null;
  }
}

final productImportFileDelegateProvider = Provider<ProductImportFileDelegate>(
  (ref) => const FilePickerImportDelegate(),
);

enum _ImportPhase { idle, previewing, importing, done }

class ProductImportPage extends ConsumerStatefulWidget {
  const ProductImportPage({super.key});

  @override
  ConsumerState<ProductImportPage> createState() => _ProductImportPageState();
}

class _ProductImportPageState extends ConsumerState<ProductImportPage> {
  PickedImportFile? _file;
  ProductImportMode _mode = ProductImportMode.skipDuplicates;
  ProductImportReport? _preview;
  ProductImportReport? _result;
  _ImportPhase _phase = _ImportPhase.idle;
  bool _downloadingTemplate = false;
  String? _errorMessage;

  /// Kunci idempotensi satu sesi import; dibuat ulang saat file/mode
  /// berubah, dipertahankan saat retry setelah kegagalan jaringan.
  String _idempotencyKey = IdempotencyKey.generateUuidV4();

  bool get _busy =>
      _phase == _ImportPhase.previewing || _phase == _ImportPhase.importing;

  void _resetSession() {
    _preview = null;
    _result = null;
    _errorMessage = null;
    _phase = _ImportPhase.idle;
    _idempotencyKey = IdempotencyKey.generateUuidV4();
  }

  Future<void> _downloadTemplate() async {
    if (_downloadingTemplate) return;
    setState(() => _downloadingTemplate = true);
    try {
      final bytes = await ref
          .read(productImportRepositoryProvider)
          .downloadTemplate();
      final saved = await ref
          .read(productImportFileDelegateProvider)
          .saveTemplate(bytes);
      if (!mounted) return;
      if (saved) {
        AppSnackBar.showSuccess(
          'Template import barang berhasil diunduh.',
          context: context,
        );
      }
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() => _errorMessage = failure.message);
    } catch (error, stackTrace) {
      // Error non-API (mis. penyimpanan file browser) tetap dicatat
      // agar penyebabnya bisa ditelusuri dari console, bukan hilang
      // di balik pesan generik.
      developer.log(
        'Unduh template import gagal: $error',
        name: 'ProductImportPage',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(
        () => _errorMessage =
            'Template gagal diunduh. Periksa koneksi lalu coba lagi.',
      );
    } finally {
      if (mounted) setState(() => _downloadingTemplate = false);
    }
  }

  Future<void> _pickFile() async {
    if (_busy) return;
    try {
      final picked = await ref
          .read(productImportFileDelegateProvider)
          .pickSpreadsheet();
      if (picked == null || !mounted) return;

      final extension = picked.name.split('.').last.toLowerCase();
      if (extension != 'xlsx' && extension != 'csv') {
        setState(() {
          _resetSession();
          _file = null;
          _errorMessage =
              'Format file tidak didukung. Gunakan file .xlsx atau .csv dari template import.';
        });
        return;
      }
      if (picked.sizeBytes > ApiProductImportRepository.maxFileBytes) {
        setState(() {
          _resetSession();
          _file = null;
          _errorMessage =
              'Ukuran file maksimal 5 MB. Bagi file menjadi beberapa bagian bila lebih besar.';
        });
        return;
      }

      setState(() {
        _resetSession();
        _file = picked;
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _errorMessage = 'File gagal dipilih. Coba pilih file lagi.',
      );
    }
  }

  Future<void> _runPreview() async {
    final file = _file;
    if (file == null || _busy) return;
    setState(() {
      _phase = _ImportPhase.previewing;
      _errorMessage = null;
      _result = null;
    });
    try {
      final report = await ref
          .read(productImportRepositoryProvider)
          .preview(fileName: file.name, fileBytes: file.bytes, mode: _mode);
      if (!mounted) return;
      setState(() {
        _preview = report;
        _phase = _ImportPhase.idle;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _phase = _ImportPhase.idle;
        _errorMessage = failure.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _ImportPhase.idle;
        _errorMessage =
            'Pratinjau gagal dimuat. Periksa koneksi lalu coba lagi.';
      });
    }
  }

  Future<void> _confirmAndImport() async {
    final file = _file;
    final preview = _preview;
    if (file == null || preview == null || _busy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Import barang sekarang?'),
        content: Text(
          '${preview.summary.create} barang akan dibuat dan '
          '${preview.summary.update} barang akan diperbarui dari file '
          '"${file.name}". '
          '${preview.summary.skipped} baris dilewati dan '
          '${preview.summary.failed} baris gagal tidak akan diproses.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Import Sekarang'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _phase = _ImportPhase.importing;
      _errorMessage = null;
    });
    try {
      final report = await ref
          .read(productImportRepositoryProvider)
          .importProducts(
            fileName: file.name,
            fileBytes: file.bytes,
            mode: _mode,
            idempotencyKey: _idempotencyKey,
          );
      if (!mounted) return;
      setState(() {
        _result = report;
        _phase = _ImportPhase.done;
      });
      AppSnackBar.showSuccess(
        'Import selesai: ${report.summary.create} dibuat, '
        '${report.summary.update} diperbarui, '
        '${report.summary.skipped} dilewati, '
        '${report.summary.failed} gagal.',
        context: context,
      );
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _phase = _ImportPhase.idle;
        _errorMessage =
            '${failure.message} Anda dapat menekan Import Sekarang lagi; '
            'sesi yang sama tidak akan menggandakan data.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _ImportPhase.idle;
        _errorMessage =
            'Import gagal terkirim. Periksa koneksi lalu tekan Import '
            'Sekarang lagi; sesi yang sama tidak akan menggandakan data.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final report = _result ?? _preview;
    final isResult = _result != null;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 1160,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Import Barang dari Excel',
                subtitle:
                    'Tambah atau perbarui banyak barang sekaligus dari file '
                    '.xlsx/.csv, lengkap dengan stok awal dan modal.',
                onBack: () => context.go(AppRoutes.adminProducts),
                backTooltip: 'Kembali ke Barang & Stok',
              ),
              if (_errorMessage != null) ...[
                Card(
                  color: theme.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: theme.colorScheme.onErrorContainer,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: TextStyle(
                              color: theme.colorScheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              _StepCard(
                step: '1',
                title: 'Unduh template',
                description:
                    'Template berisi kolom yang benar. Tanda * berarti wajib '
                    'diisi, tanpa * berarti opsional. Maksimal 5.000 baris '
                    'dan 5 MB per import.',
                action: OutlinedButton.icon(
                  onPressed: _downloadingTemplate ? null : _downloadTemplate,
                  icon: _downloadingTemplate
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_outlined, size: 18),
                  label: const Text('Unduh Template Excel'),
                ),
              ),
              const SizedBox(height: 12),
              _StepCard(
                step: '2',
                title: 'Pilih file dan mode duplikat',
                description: _file == null
                    ? 'Pilih file .xlsx atau .csv yang sudah diisi.'
                    : '${_file!.name} (${_formatBytes(_file!.sizeBytes)})',
                action: OutlinedButton.icon(
                  onPressed: _busy ? null : _pickFile,
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: Text(_file == null ? 'Pilih File' : 'Ganti File'),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: RadioGroup<ProductImportMode>(
                    groupValue: _mode,
                    onChanged: _busy || _phase == _ImportPhase.done
                        ? (_) {}
                        : (value) {
                            if (value == null) return;
                            setState(() {
                              _mode = value;
                              _resetSession();
                            });
                          },
                    child: Column(
                      children: ProductImportMode.values
                          .map(
                            (mode) => RadioListTile<ProductImportMode>(
                              value: mode,
                              enabled: !_busy && _phase != _ImportPhase.done,
                              title: Text(mode.label),
                              subtitle: Text(
                                mode == ProductImportMode.skipDuplicates
                                    ? 'Paling aman untuk menambah barang baru. '
                                          'Kode yang sudah ada tidak diubah.'
                                    : 'Nama, isi box, harga, modal, dan status '
                                          'barang lama mengikuti isi file. '
                                          'Stok awal hanya untuk barang yang '
                                          'belum punya riwayat stok.',
                              ),
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _StepCard(
                step: '3',
                title: 'Pratinjau lalu import',
                description:
                    'Pratinjau memeriksa setiap baris tanpa menyimpan. '
                    'Baris gagal dilaporkan dengan nomor baris Excel dan '
                    'alasannya, tanpa menggagalkan baris lain.',
                action: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _file == null || _busy || isResult
                          ? null
                          : _runPreview,
                      icon: _phase == _ImportPhase.previewing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.fact_check_outlined, size: 18),
                      label: const Text('Pratinjau & Validasi'),
                    ),
                    FilledButton.icon(
                      onPressed:
                          _preview == null ||
                              _busy ||
                              isResult ||
                              _preview!.summary.readyCount == 0
                          ? null
                          : _confirmAndImport,
                      icon: _phase == _ImportPhase.importing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.cloud_upload_outlined, size: 18),
                      label: Text(
                        _phase == _ImportPhase.importing
                            ? 'Mengimport...'
                            : 'Import Sekarang',
                      ),
                    ),
                    if (isResult)
                      FilledButton.tonalIcon(
                        onPressed: () => context.go(AppRoutes.adminProducts),
                        icon: const Icon(Icons.inventory_2_outlined, size: 18),
                        label: const Text('Lihat Barang & Stok'),
                      ),
                  ],
                ),
              ),
              if (_phase == _ImportPhase.importing) ...[
                const SizedBox(height: 14),
                const LinearProgressIndicator(),
                const SizedBox(height: 8),
                const Text(
                  'Import sedang diproses di server. Jangan tutup halaman '
                  'ini sampai laporan hasil tampil.',
                ),
              ],
              if (report != null) ...[
                const SizedBox(height: 16),
                _ReportSection(report: report, isResult: isResult),
              ],
              const SizedBox(height: 72),
            ],
          ),
        ),
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1).replaceAll('.', ',')} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2).replaceAll('.', ',')} MB';
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.step,
    required this.title,
    required this.description,
    required this.action,
    this.child,
  });

  final String step;
  final String title;
  final String description;
  final Widget action;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: theme.colorScheme.primaryContainer,
                  foregroundColor: theme.colorScheme.onPrimaryContainer,
                  child: Text(
                    step,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(description),
                    ],
                  ),
                ),
              ],
            ),
            if (child != null) child!,
            const SizedBox(height: 14),
            action,
          ],
        ),
      ),
    );
  }
}

class _ReportSection extends StatefulWidget {
  const _ReportSection({required this.report, required this.isResult});

  final ProductImportReport report;
  final bool isResult;

  @override
  State<_ReportSection> createState() => _ReportSectionState();
}

class _ReportSectionState extends State<_ReportSection> {
  bool _onlyProblems = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summary = widget.report.summary;
    final rows = _onlyProblems
        ? widget.report.rows
              .where(
                (row) =>
                    row.status == ProductImportRowStatus.failed ||
                    row.status == ProductImportRowStatus.skipped ||
                    row.warnings.isNotEmpty,
              )
              .toList()
        : widget.report.rows;
    // Batasi render awal agar file ribuan baris tetap ringan; laporan
    // lengkap tetap tersedia lewat filter masalah.
    const maxRendered = 300;
    final rendered = rows.take(maxRendered).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.isResult ? 'Laporan hasil import' : 'Hasil pratinjau',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _SummaryChip(
                  label: widget.isResult
                      ? '${summary.create} dibuat'
                      : '${summary.create} siap dibuat',
                  icon: Icons.add_circle_outline,
                ),
                _SummaryChip(
                  label: widget.isResult
                      ? '${summary.update} diperbarui'
                      : '${summary.update} siap diperbarui',
                  icon: Icons.edit_outlined,
                ),
                _SummaryChip(
                  label: '${summary.skipped} dilewati',
                  icon: Icons.skip_next_outlined,
                ),
                _SummaryChip(
                  label: '${summary.failed} gagal',
                  icon: Icons.error_outline,
                ),
                if (summary.initialStockPieces > 0)
                  _SummaryChip(
                    label:
                        'Stok awal ${summary.initialStockPieces} pcs '
                        '(${summary.initialStockRows} barang)',
                    icon: Icons.inventory_outlined,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              value: _onlyProblems,
              onChanged: (value) => setState(() => _onlyProblems = value),
              title: const Text('Tampilkan hanya baris bermasalah'),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
            const Divider(),
            if (rendered.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('Tidak ada baris pada filter ini.'),
              )
            else
              ...rendered.map((row) => _ImportRowTile(row: row)),
            if (rows.length > maxRendered) ...[
              const SizedBox(height: 10),
              Text(
                'Menampilkan $maxRendered dari ${rows.length} baris. '
                'Aktifkan filter baris bermasalah untuk memeriksa baris '
                'yang dilewati/gagal.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  const _SummaryChip({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Chip(
      avatar: Icon(icon, size: 16),
      label: Text(label),
      visualDensity: VisualDensity.compact,
    );
  }
}

class _ImportRowTile extends StatelessWidget {
  const _ImportRowTile({required this.row});

  final ProductImportRow row;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final (icon, color) = switch (row.status) {
      ProductImportRowStatus.readyCreate || ProductImportRowStatus.created => (
        Icons.check_circle_outline,
        Colors.green.shade700,
      ),
      ProductImportRowStatus.readyUpdate || ProductImportRowStatus.updated => (
        Icons.edit_outlined,
        colorScheme.primary,
      ),
      ProductImportRowStatus.skipped => (
        Icons.skip_next_outlined,
        colorScheme.outline,
      ),
      ProductImportRowStatus.failed => (Icons.error_outline, colorScheme.error),
      ProductImportRowStatus.unknown => (
        Icons.help_outline,
        colorScheme.outline,
      ),
    };

    final titleParts = <String>[
      'Baris ${row.rowNumber}',
      if (row.itemCode != null && row.itemCode!.isNotEmpty) row.itemCode!,
      if (row.name != null && row.name!.isNotEmpty) row.name!,
    ];

    final data = row.data;
    final detailParts = <String>[
      if (data != null) 'Isi ${data.piecesPerBox}/box',
      if (data != null)
        'Harga pcs ${DecimalPrice.formatIdr(data.sellingPricePiece)}',
      if (data?.initialStockPieces != null && data!.initialStockPieces > 0)
        'Stok awal ${data.initialStockPieces} pcs',
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${titleParts.join(' • ')} — ${row.status.label}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (detailParts.isNotEmpty)
                  Text(
                    detailParts.join(' • '),
                    style: theme.textTheme.bodySmall,
                  ),
                for (final message in row.messages)
                  Text(message, style: theme.textTheme.bodySmall),
                for (final warning in row.warnings)
                  Text(
                    'Peringatan: $warning',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.orange.shade800,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
