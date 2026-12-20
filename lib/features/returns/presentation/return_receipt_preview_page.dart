import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/utils/decimal_price.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../printer/presentation/printer_controller.dart';
import '../../printer/presentation/printer_status_card.dart';
import '../../sales/presentation/invoice_escpos_renderer.dart';
import '../../sales/presentation/invoice_pdf_renderer.dart';
import '../../sales/presentation/invoice_preview_page.dart';
import '../data/returns_repository.dart';
import '../domain/sales_return.dart';
import 'return_receipt_escpos_renderer.dart';
import 'return_receipt_pdf_renderer.dart';

class ReturnReceiptPreviewPage extends ConsumerStatefulWidget {
  const ReturnReceiptPreviewPage({
    required this.returnId,
    this.useNativePdfPreview = true,
    super.key,
  });

  final int returnId;
  final bool useNativePdfPreview;

  @override
  ConsumerState<ReturnReceiptPreviewPage> createState() =>
      _ReturnReceiptPreviewPageState();
}

class _ReturnReceiptPreviewPageState
    extends ConsumerState<ReturnReceiptPreviewPage> {
  InvoiceLayoutConfig _layoutConfig = const InvoiceLayoutConfig();
  final TextEditingController _customWidthController = TextEditingController(
    text: '100',
  );

  bool _isLoading = true;
  bool _isActing = false;
  ApiFailure? _loadError;
  String? _renderError;
  ReturnReceiptData? _receipt;
  Uint8List? _pdfBytes;
  List<ReturnReceiptPageSlice> _slices = const <ReturnReceiptPageSlice>[];
  int _epoch = 0;
  int? _activeUserId;

  ReturnReceiptPdfRenderer get _renderer =>
      ReturnReceiptPdfRenderer(config: _layoutConfig);

  @override
  void initState() {
    super.initState();
    final auth = ref.read(authControllerProvider);
    _activeUserId = auth is AuthAuthenticated ? auth.user.id : null;
    Future.microtask(_loadReceipt);
    Future.microtask(
      () => ref.read(printerControllerProvider.notifier).ensureLoaded(),
    );
  }

  @override
  void dispose() {
    _customWidthController.dispose();
    _clearSensitiveMemory();
    super.dispose();
  }

  void _clearSensitiveMemory() {
    _receipt = null;
    _pdfBytes = null;
    _slices = const <ReturnReceiptPageSlice>[];
  }

  Future<void> _loadReceipt() async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated) {
      _clearSensitiveMemory();
      return;
    }
    final userId = auth.user.id;
    _activeUserId = userId;
    final epoch = ++_epoch;

    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final receipt = await ref
          .read(returnsRepositoryProvider)
          .fetchReturnReceipt(widget.returnId);
      final latestAuth = ref.read(authControllerProvider);
      if (!mounted ||
          epoch != _epoch ||
          latestAuth is! AuthAuthenticated ||
          latestAuth.user.id != userId) {
        return;
      }

      final renderer = _renderer;
      final slices = renderer.paginate(receipt);
      final output = await renderer.renderDetailed(receipt);
      if (!mounted ||
          epoch != _epoch ||
          ref.read(authControllerProvider) is! AuthAuthenticated) {
        return;
      }

      setState(() {
        _receipt = receipt;
        _slices = slices;
        _pdfBytes = output.bytes;
        _renderError = null;
        _isLoading = false;
      });
    } on ReceiptLayoutLimitException catch (e) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _renderError = e.message;
        _isLoading = false;
      });
    } on ApiFailure catch (failure) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _loadError = failure;
        _isLoading = false;
      });
    }
  }

  Future<void> _updatePaperPreset(ReceiptPaperPreset preset) async {
    setState(() {
      _layoutConfig = _layoutConfig.copyWith(preset: preset);
    });
    await _rerenderPdf();
  }

  Future<void> _applyCustomWidth() async {
    final parsed = double.tryParse(_customWidthController.text.trim());
    if (parsed == null || parsed < 48 || parsed > 220) {
      AppSnackBar.showWarning(
        'Masukkan lebar khusus antara 48 mm hingga 220 mm.',
        context: context,
      );
      return;
    }
    setState(() {
      _layoutConfig = _layoutConfig.copyWith(
        preset: ReceiptPaperPreset.custom,
        customWidthMm: parsed,
      );
    });
    await _rerenderPdf();
  }

  Future<void> _rerenderPdf() async {
    final receipt = _receipt;
    if (receipt == null) return;
    final epoch = ++_epoch;
    setState(() {
      _isLoading = true;
      _renderError = null;
    });
    try {
      final renderer = _renderer;
      final slices = renderer.paginate(receipt);
      final output = await renderer.renderDetailed(receipt);
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _slices = slices;
        _pdfBytes = output.bytes;
        _isLoading = false;
      });
    } on ReceiptLayoutLimitException catch (e) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _renderError = e.message;
        _isLoading = false;
      });
    }
  }

  int get _escPosColumns =>
      _layoutConfig.preset == ReceiptPaperPreset.mm58 ||
          (_layoutConfig.preset == ReceiptPaperPreset.custom &&
              _layoutConfig.customWidthMm < 72)
      ? escPos58mmColumns
      : escPos80mmColumnsDirect;

  bool get _usesWebSerial =>
      ref.read(printerControllerProvider.notifier).usesDeviceChooser;

  Future<void> _handlePrint() async {
    if (_receipt == null || _isActing) return;
    if (kIsWeb && !_usesWebSerial) {
      await _handlePdfPrint();
      return;
    }
    // Android and Chrome print directly to the Bluetooth printer.
    // Refresh first: the native socket / Chrome grant can be live
    // even when Dart state has no selected device.
    await ref.read(printerControllerProvider.notifier).ensureLoaded();
    if (!mounted) return;
    if (ref.read(printerControllerProvider).selectedDevice != null) {
      await _handleDirectPrint();
      return;
    }
    final choice = await showNoPrinterDialog(
      context,
      allowChooser: _usesWebSerial,
      allowPdf: kIsWeb || _usesWebSerial,
    );
    if (!mounted) return;
    switch (choice) {
      case NoPrinterChoice.openSettings:
        context.go(AppRoutes.adminPrinter);
      case NoPrinterChoice.printPdf:
        await _handlePdfPrint();
      case NoPrinterChoice.connectChooser:
        await ref.read(printerControllerProvider.notifier).requestAndConnect();
        if (!mounted) return;
        if (ref.read(printerControllerProvider).isConnected) {
          await _handleDirectPrint();
        }
      case null:
        break;
    }
  }

  Future<void> _handleDirectPrint() async {
    final receipt = _receipt;
    if (receipt == null || _isActing) return;
    setState(() => _isActing = true);
    try {
      final bytes = await buildReturnReceiptEscPosBytes(
        receipt: receipt,
        columns: _escPosColumns,
      );
      final sent = await ref
          .read(printerControllerProvider.notifier)
          .printBytes(bytes, label: 'Bukti Retur');
      if (!mounted) return;
      if (sent) {
        final name =
            ref.read(printerControllerProvider).selectedDevice?.displayName ??
            'printer';
        AppSnackBar.showInfo(
          'Bukti Retur terkirim ke $name. Periksa hasil cetak fisiknya.',
          context: context,
        );
      } else {
        await _showDirectPrintFailure();
      }
    } catch (_) {
      if (!mounted) return;
      await _showDirectPrintFailure();
    } finally {
      if (mounted) setState(() => _isActing = false);
    }
  }

  Future<void> _showDirectPrintFailure() async {
    final printer = ref.read(printerControllerProvider);
    final choice = await showDirectPrintFailureDialog(
      context,
      message: printer.message,
      canReconnect: printer.selectedDevice != null,
      allowPdf: kIsWeb || _usesWebSerial,
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case DirectPrintFailureChoice.printPdf:
        await _handlePdfPrint();
      case DirectPrintFailureChoice.openSettings:
        context.go(AppRoutes.adminPrinter);
      case DirectPrintFailureChoice.reconnect:
        // Reconnect only; the user presses Cetak again so a partially
        // printed receipt is never duplicated automatically.
        await ref.read(printerControllerProvider.notifier).connectSelected();
        if (!mounted) return;
        final after = ref.read(printerControllerProvider);
        if (after.isConnected) {
          AppSnackBar.showInfo(
            'Terhubung ke ${after.selectedDevice?.displayName ?? 'printer'}. '
            'Tekan Cetak lagi untuk mencetak.',
            context: context,
          );
        }
    }
  }

  Future<void> _handlePdfPrint() async {
    final receipt = _receipt;
    final bytes = _pdfBytes;
    if (receipt == null || bytes == null || _isActing) return;

    setState(() => _isActing = true);
    try {
      final submitted = await ref
          .read(invoicePrintDelegateProvider)
          .layoutPdf(filename: receipt.safePdfFilename, bytes: bytes);
      if (!mounted) return;
      AppSnackBar.showInfo(
        submitted
            ? 'Permintaan cetak dikirim ke layanan cetak OS.'
            : 'Dialog cetak ditutup atau dibatalkan.',
        context: context,
      );
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(
        'Layanan cetak tidak tersedia. Dokumen retur tetap tersimpan aman.',
        context: context,
      );
    } finally {
      if (mounted) setState(() => _isActing = false);
    }
  }

  Future<void> _handleShareOrDownload() async {
    final receipt = _receipt;
    final bytes = _pdfBytes;
    if (receipt == null || bytes == null || _isActing) return;

    setState(() => _isActing = true);
    try {
      await ref
          .read(invoicePrintDelegateProvider)
          .sharePdf(bytes: bytes, filename: receipt.safePdfFilename);
      if (!mounted) return;
      AppSnackBar.showSuccess(
        kIsWeb
            ? 'Unduhan PDF dimulai (${receipt.safePdfFilename}).'
            : 'PDF siap disimpan atau dibagikan (${receipt.safePdfFilename}).',
        context: context,
      );
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(
        'Gagal mengunduh atau membagikan PDF. Dokumen retur tetap aman.',
        context: context,
      );
    } finally {
      if (mounted) setState(() => _isActing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild when printer connection status changes.
    ref.watch(printerControllerProvider);
    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      if (next is! AuthAuthenticated || next.user.id != _activeUserId) {
        _epoch++;
        _clearSensitiveMemory();
      }
    });

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: PageHeader(
                title: _receipt != null
                    ? 'Bukti Retur ${_receipt!.returnNumber}'
                    : 'Bukti Retur',
                onBack: () => context.canPop()
                    ? context.pop()
                    : context.go(AppRoutes.adminReturnDetail(widget.returnId)),
                actions: [
                  if (_receipt != null && _pdfBytes != null) ...[
                    if (kIsWeb)
                      TextButton.icon(
                        onPressed: _isActing ? null : _handleShareOrDownload,
                        icon: const Icon(Icons.download_outlined),
                        label: const Text('Unduh PDF'),
                      ),
                    FilledButton.icon(
                      onPressed: _isActing ? null : _handlePrint,
                      icon: const Icon(Icons.print_outlined),
                      label: const Text('Cetak'),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _loadError != null
                  ? ResponsiveCenterContainer(
                      maxWidth: 600,
                      onRefresh: _loadReceipt,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            children: [
                              Icon(
                                Icons.error_outline,
                                size: 42,
                                color: colorScheme.error,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _loadError!.message,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              FilledButton(
                                onPressed: _loadReceipt,
                                child: const Text('Coba Lagi'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : _renderError != null
                  ? ResponsiveCenterContainer(
                      maxWidth: 600,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(_renderError!),
                        ),
                      ),
                    )
                  : _buildPreviewBody(theme, colorScheme),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewBody(ThemeData theme, ColorScheme colorScheme) {
    final receipt = _receipt!;
    final bytes = _pdfBytes!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Ukuran cetak: ${_layoutConfig.profileDescription} • '
                    '${receipt.items.length} item (${_slices.length} halaman)',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    'Maksimal 15 item per halaman. Panjang halaman mengikuti isi. '
                    'Penjualan asal tidak diubah • Tidak menampilkan modal/laba.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<ReceiptPaperPreset>(
                    segments: ReceiptPaperPreset.values
                        .map(
                          (p) => ButtonSegment(
                            value: p,
                            label: Text(p.displayLabel),
                          ),
                        )
                        .toList(growable: false),
                    selected: {_layoutConfig.preset},
                    onSelectionChanged: _isActing
                        ? null
                        : (selection) => _updatePaperPreset(selection.first),
                  ),
                  if (_layoutConfig.preset == ReceiptPaperPreset.custom)
                    SizedBox(
                      width: 140,
                      child: TextField(
                        controller: _customWidthController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Lebar (mm)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _applyCustomWidth(),
                      ),
                    ),
                  if (_layoutConfig.preset == ReceiptPaperPreset.custom)
                    OutlinedButton(
                      onPressed: _applyCustomWidth,
                      child: const Text('Terapkan'),
                    ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PrinterStatusCard(columns: _escPosColumns),
              if (kIsWeb || _usesWebSerial) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: _isActing ? null : _handlePdfPrint,
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Cetak via PDF (Cadangan)'),
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: !kIsWeb
              ? _buildAndroidDocumentSummary(theme, receipt)
              : widget.useNativePdfPreview
              ? PdfPreview(
                  build: (format) async => bytes,
                  canChangeOrientation: false,
                  canChangePageFormat: false,
                  canDebug: false,
                  allowPrinting: false,
                  allowSharing: false,
                  pdfFileName: receipt.safePdfFilename,
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _slices.length,
                  itemBuilder: (context, idx) {
                    final slice = _slices[idx];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Halaman ${slice.pageNumber} dari ${slice.totalPages} '
                          '(${slice.items.length} item)',
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Android document preview: a plain summary of what will be printed
  /// directly to the Bluetooth printer. Android has no PDF print flow,
  /// so the preview is deliberately not a PDF page.
  Widget _buildAndroidDocumentSummary(
    ThemeData theme,
    ReturnReceiptData receipt,
  ) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Pratinjau isi cetakan printer ($_escPosColumns kolom)',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${receipt.store.name} • ${receipt.documentTitle}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text('No. Retur: ${receipt.returnNumber}'),
                Text('Ref. Jual: ${receipt.saleNumber}'),
                Text('Pelanggan: ${receipt.customerName}'),
                Text('Alasan: ${receipt.reason}'),
                const SizedBox(height: 8),
                for (final item in receipt.items)
                  Text(
                    '${item.lineNumber}. ${item.productName} — '
                    '${item.returnPieces} pcs • '
                    '${DecimalPrice.formatIdr(item.netRefundAmount)}',
                  ),
                const SizedBox(height: 8),
                Text(
                  'Total Nilai Retur: '
                  '${DecimalPrice.formatIdr(receipt.refundDue)}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  'Status Pemeriksaan: '
                  '${receipt.inspectionStatus.displayLabel}',
                ),
                Text(
                  'Status Pengembalian Uang: '
                  '${receipt.refundStatus.displayLabel}',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
