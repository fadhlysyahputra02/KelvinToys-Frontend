import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/domain/user_account.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../printer/data/pdf_raster_escpos.dart';
import '../../printer/presentation/printer_controller.dart';
import '../../printer/presentation/printer_status_card.dart';
import '../../printer/presentation/pdf_format_preview.dart';
import '../../warehouse/data/warehouse_repository.dart';
import '../data/sales_repository.dart';
import '../domain/invoice.dart';
import '../domain/warehouse_checklist.dart';
import 'invoice_pdf_renderer.dart';
import 'sales_print_bundle_renderer.dart';
import 'warehouse_checklist_pdf_renderer.dart';

enum SalesPrintDocumentMode {
  combined,
  invoiceOnly,
  checklistOnly;

  String get shortLabel => switch (this) {
    SalesPrintDocumentMode.combined => 'Gabungan',
    SalesPrintDocumentMode.invoiceOnly => 'Struk Pelanggan',
    SalesPrintDocumentMode.checklistOnly => 'Checklist Gudang',
  };
}

abstract interface class InvoicePrintDelegate {
  Future<bool> layoutPdf({required Uint8List bytes, required String filename});

  Future<bool> sharePdf({required Uint8List bytes, required String filename});
}

class PrintingInvoiceDelegate implements InvoicePrintDelegate {
  const PrintingInvoiceDelegate();

  @override
  Future<bool> layoutPdf({required Uint8List bytes, required String filename}) {
    return Printing.layoutPdf(onLayout: (_) async => bytes, name: filename);
  }

  @override
  Future<bool> sharePdf({required Uint8List bytes, required String filename}) {
    return Printing.sharePdf(bytes: bytes, filename: filename);
  }
}

final invoicePrintDelegateProvider = Provider<InvoicePrintDelegate>(
  (ref) => const PrintingInvoiceDelegate(),
);

class InvoicePreviewPage extends ConsumerStatefulWidget {
  const InvoicePreviewPage({
    required this.saleId,
    this.useNativePdfPreview = true,
    this.initialMaxTechnicalPageHeightPt,
    super.key,
  });

  final int saleId;

  /// Can be disabled in headless widget tests where platform PDF rasterizer
  /// is not available.
  final bool useNativePdfPreview;

  /// Optional override for testing technical page height limits in UI.
  final double? initialMaxTechnicalPageHeightPt;

  @override
  ConsumerState<InvoicePreviewPage> createState() => _InvoicePreviewPageState();
}

class _InvoicePreviewPageState extends ConsumerState<InvoicePreviewPage> {
  late InvoiceLayoutConfig _layoutConfig;
  final TextEditingController _customWidthController = TextEditingController(
    text: '100',
  );

  SalesPrintDocumentMode _previewMode = SalesPrintDocumentMode.combined;
  bool _allowChecklistSplit = false;
  bool _isLoading = true;
  bool _isActing = false;
  ApiFailure? _loadError;
  String? _permissionError;
  String? _renderError;
  ChecklistPageLimitException? _checklistLimitError;
  InvoiceData? _invoice;
  List<WarehouseChecklistData> _checklists = const <WarehouseChecklistData>[];
  PdfRenderOutput? _invoiceOutput;
  PdfRenderOutput? _checklistOutput;
  PdfRenderOutput? _combinedOutput;
  List<InvoicePageSlice> _slices = const <InvoicePageSlice>[];
  int _epoch = 0;
  int? _activeUserId;

  @override
  void initState() {
    super.initState();
    _layoutConfig = InvoiceLayoutConfig(
      maxTechnicalPageHeightPt:
          widget.initialMaxTechnicalPageHeightPt ?? 4000.0,
    );
    final auth = ref.read(authControllerProvider);
    _activeUserId = auth is AuthAuthenticated ? auth.user.id : null;
    Future.microtask(_loadInvoice);
    // Android native socket and Chrome Web Serial grant alike: sync
    // printer status on entry so the status card is truthful. On
    // unsupported browsers this resolves to the unsupported state.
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
    _invoice = null;
    _checklists = const <WarehouseChecklistData>[];
    _invoiceOutput = null;
    _checklistOutput = null;
    _combinedOutput = null;
    _slices = const <InvoicePageSlice>[];
    _checklistLimitError = null;
    _renderError = null;
  }

  bool get _isAuthorizedAdmin {
    final auth = ref.read(authControllerProvider);
    return auth is AuthAuthenticated &&
        auth.user.role == UserRole.administrator;
  }

  Future<void> _loadInvoice() async {
    final auth = ref.read(authControllerProvider);
    if (auth is! AuthAuthenticated) {
      _clearSensitiveMemory();
      return;
    }
    if (auth.user.role != UserRole.administrator) {
      _clearSensitiveMemory();
      setState(() {
        _isLoading = false;
        _permissionError =
            'Hanya administrator yang dapat mengakses cetak struk dan checklist gudang.';
      });
      return;
    }

    final userId = auth.user.id;
    _activeUserId = userId;
    final epoch = ++_epoch;

    setState(() {
      _isLoading = true;
      _loadError = null;
      _permissionError = null;
      _renderError = null;
      _checklistLimitError = null;
    });

    try {
      final invoice = await ref
          .read(salesRepositoryProvider)
          .fetchSaleInvoice(widget.saleId);
      final latestAuth = ref.read(authControllerProvider);
      if (!mounted ||
          epoch != _epoch ||
          latestAuth is! AuthAuthenticated ||
          latestAuth.user.id != userId ||
          latestAuth.user.role != UserRole.administrator) {
        return;
      }

      await _renderOutputsForInvoice(invoice, epoch: epoch);
    } on ApiFailure catch (failure) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _isLoading = false;
        _loadError = failure;
      });
    }
  }

  Future<void> _renderOutputsForInvoice(
    InvoiceData invoice, {
    required int epoch,
  }) async {
    try {
      final invoiceRenderer = InvoicePdfRenderer(config: _layoutConfig);
      final slices = invoiceRenderer.paginate(invoice);
      final invoiceOut = await invoiceRenderer.renderDetailed(invoice);

      // Sale/invoice agregat tanpa rincian lokasi: checklist per
      // lokasi diambil dari groups backend. Gagal/kosong -> fallback
      // alokasi invoice / satu checklist store (data lama).
      var checklists = WarehouseChecklistData.listFromInvoice(invoice);
      try {
        final detail = await ref
            .read(warehouseRepositoryProvider)
            .fetchChecklistDetail(invoice.orderId);
        final fromGroups = WarehouseChecklistData.listFromGroups(
          invoice,
          detail.displayGroups,
        );
        if (fromGroups.isNotEmpty) checklists = fromGroups;
      } catch (_) {
        // Checklist groups tidak tersedia; struk konsumen tetap jalan.
      }
      PdfRenderOutput? checklistOut;
      PdfRenderOutput? combinedOut;
      ChecklistPageLimitException? limitError;

      try {
        checklistOut = await WarehouseChecklistPdfRenderer(
          config: _layoutConfig,
        ).renderManyDetailed(checklists, allowSplit: _allowChecklistSplit);
        combinedOut = await SalesPrintBundleRenderer(config: _layoutConfig)
            .renderCombinedDetailed(
              invoice,
              allowChecklistSplit: _allowChecklistSplit,
              checklists: checklists,
            );
      } on ChecklistPageLimitException catch (e) {
        limitError = e;
      }

      if (!mounted ||
          epoch != _epoch ||
          ref.read(authControllerProvider) is! AuthAuthenticated) {
        return;
      }

      setState(() {
        _invoice = invoice;
        _checklists = checklists;
        _slices = slices;
        _invoiceOutput = invoiceOut;
        _checklistOutput = checklistOut;
        _combinedOutput = combinedOut;
        _checklistLimitError = limitError;
        _renderError = null;
        _isLoading = false;
      });
    } on ReceiptLayoutLimitException catch (e) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _isLoading = false;
        _renderError = e.message;
      });
    }
  }

  Future<void> _updatePaperPreset(ReceiptPaperPreset preset) async {
    setState(() {
      _layoutConfig = _layoutConfig.copyWith(preset: preset);
      _allowChecklistSplit = false;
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
      _allowChecklistSplit = false;
    });
    await _rerenderPdf();
  }

  Future<void> _approveChecklistSplit() async {
    setState(() {
      _allowChecklistSplit = true;
    });
    await _rerenderPdf();
  }

  Future<void> _rerenderPdf() async {
    final inv = _invoice;
    if (inv == null) return;
    final epoch = ++_epoch;
    setState(() {
      _isLoading = true;
      _renderError = null;
      _checklistLimitError = null;
    });
    await _renderOutputsForInvoice(inv, epoch: epoch);
  }

  Future<void> _recordAuditBestEffort({
    required int saleId,
    required String action,
    required String channel,
  }) async {
    try {
      await ref
          .read(salesRepositoryProvider)
          .recordInvoiceEvent(saleId: saleId, action: action, channel: channel);
    } catch (_) {
      // Audit logging failure never blocks print/download or mutates sale.
    }
  }

  ({Uint8List bytes, String filename, PdfRenderOutput output})? _payloadForMode(
    SalesPrintDocumentMode mode,
  ) {
    final inv = _invoice;
    if (inv == null || _checklists.isEmpty) return null;

    switch (mode) {
      case SalesPrintDocumentMode.combined:
        final out = _combinedOutput;
        if (out == null) return null;
        return (
          bytes: out.bytes,
          filename: inv.safeCombinedPdfFilename,
          output: out,
        );
      case SalesPrintDocumentMode.invoiceOnly:
        final out = _invoiceOutput;
        if (out == null) return null;
        return (bytes: out.bytes, filename: inv.safePdfFilename, output: out);
      case SalesPrintDocumentMode.checklistOnly:
        final out = _checklistOutput;
        if (out == null) return null;
        return (
          bytes: out.bytes,
          filename: _checklists.length == 1
              ? _checklists.first.safePdfFilename
              : 'checklist-per-lokasi-${inv.transactionReference.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '-')}.pdf',
          output: out,
        );
    }
  }

  int get _rasterDots => rasterDotsForPaperWidthMm(_layoutConfig.widthMm);

  /// Chrome desktop with Web Serial: direct Bluetooth printing, PDF
  /// only as an explicit fallback. Other browsers keep PDF printing.
  bool get _usesWebSerial =>
      ref.read(printerControllerProvider.notifier).usesDeviceChooser;

  Future<void> _onPrintModePressed(SalesPrintDocumentMode mode) async {
    if (kIsWeb && !_usesWebSerial) {
      await _onPdfPrintPressed(mode);
      return;
    }
    // Android and Chrome print directly to the Bluetooth printer.
    // Refresh the connection status first: the native socket / Chrome
    // grant can be live even when Dart state has no selected device
    // (hot restart, reload, failed save), and that must not silently
    // fall back to anything else.
    if (_isActing) return;
    await ref.read(printerControllerProvider.notifier).ensureLoaded();
    if (!mounted) return;
    if (ref.read(printerControllerProvider).selectedDevice != null) {
      await _onDirectPrintPressed(mode);
      return;
    }
    final choice = await showNoPrinterDialog(
      context,
      allowChooser: _usesWebSerial,
      allowPdf:
          (kIsWeb || _usesWebSerial) &&
          mode != SalesPrintDocumentMode.checklistOnly,
    );
    if (!mounted) return;
    switch (choice) {
      case NoPrinterChoice.openSettings:
        context.go(AppRoutes.adminPrinter);
      case NoPrinterChoice.printPdf:
        await _onPdfPrintPressed(mode);
      case NoPrinterChoice.connectChooser:
        await ref.read(printerControllerProvider.notifier).requestAndConnect();
        if (!mounted) return;
        if (ref.read(printerControllerProvider).isConnected) {
          await _onDirectPrintPressed(mode);
        }
      case null:
        break;
    }
  }

  Future<void> _onDirectPrintPressed(SalesPrintDocumentMode mode) async {
    final inv = _invoice;
    final payload = _payloadForMode(mode);
    if (_isActing || inv == null || !_isAuthorizedAdmin) {
      return;
    }
    if (payload == null) {
      // The preview document itself is unavailable (checklist over
      // the one-page height limit). Say so instead of printing a
      // different-looking format.
      await _showDirectPrintFailure(
        mode,
        message:
            'Dokumen ${mode.shortLabel} belum dapat dicetak karena '
            'checklist melebihi batas tinggi satu halaman. Setujui '
            'pemisahan halaman checklist di atas, atau cetak Struk '
            'Pelanggan saja.\n'
            'Detail teknis: dokumen pratinjau tidak tersedia '
            '(kode: dokumen_belum_tersedia).',
      );
      return;
    }
    setState(() => _isActing = true);
    try {
      await _recordAuditBestEffort(
        saleId: inv.transactionId,
        action: 'print_requested',
        channel: 'bluetooth',
      );
      if (!mounted || !_isAuthorizedAdmin) return;
      // Print exactly what the preview shows: rasterize the same
      // PDF bytes for the selected mode and paper width.
      final bytes = await buildPdfRasterEscPosBytes(
        pdfBytes: payload.bytes,
        paperWidthMm: _layoutConfig.widthMm,
        rasterizer: ref.read(pdfPageRasterizerProvider),
      );
      final sent = await ref
          .read(printerControllerProvider.notifier)
          .printBytes(bytes, label: mode.shortLabel);
      if (!mounted) return;
      if (sent) {
        final name =
            ref.read(printerControllerProvider).selectedDevice?.displayName ??
            'printer';
        AppSnackBar.showInfo(
          '${mode.shortLabel} terkirim ke $name. Periksa hasil cetak fisiknya.',
          context: context,
        );
      } else {
        await _showDirectPrintFailure(mode);
      }
    } on RasterPrintException catch (e) {
      if (!mounted) return;
      await _showDirectPrintFailure(mode, message: e.message);
    } catch (_) {
      if (!mounted) return;
      await _showDirectPrintFailure(mode);
    } finally {
      if (mounted) setState(() => _isActing = false);
    }
  }

  Future<void> _showDirectPrintFailure(
    SalesPrintDocumentMode mode, {
    String? message,
  }) async {
    final printer = ref.read(printerControllerProvider);
    final choice = await showDirectPrintFailureDialog(
      context,
      message: message ?? printer.message,
      canReconnect: printer.selectedDevice != null,
      allowPdf:
          (kIsWeb || _usesWebSerial) &&
          mode != SalesPrintDocumentMode.checklistOnly,
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case DirectPrintFailureChoice.printPdf:
        await _onPdfPrintPressed(mode);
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

  Future<void> _onPdfPrintPressed(SalesPrintDocumentMode mode) async {
    final inv = _invoice;
    final payload = _payloadForMode(mode);
    if (_isActing || inv == null || payload == null || !_isAuthorizedAdmin) {
      return;
    }

    setState(() => _isActing = true);
    try {
      await _recordAuditBestEffort(
        saleId: inv.transactionId,
        action: 'print_requested',
        channel: kIsWeb ? 'browser' : 'pdf',
      );
      if (!mounted || !_isAuthorizedAdmin) return;
      final completed = await ref
          .read(invoicePrintDelegateProvider)
          .layoutPdf(bytes: payload.bytes, filename: payload.filename);
      if (!mounted) return;
      AppSnackBar.showInfo(
        completed
            ? 'Dialog cetak ${mode.shortLabel} selesai diproses. Pastikan hasil cetak fisik di printer.'
            : 'Dialog cetak ${mode.shortLabel} ditutup atau dibatalkan.',
        context: context,
      );
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(
        'Gagal membuka dialog cetak sistem. Transaksi penjualan tetap aman.',
        context: context,
      );
    } finally {
      if (mounted) {
        setState(() => _isActing = false);
      }
    }
  }

  Future<void> _onDownloadOrSharePressed() async {
    final inv = _invoice;
    final payload = _payloadForMode(_previewMode);
    if (_isActing || inv == null || payload == null || !_isAuthorizedAdmin) {
      return;
    }

    setState(() => _isActing = true);
    try {
      await _recordAuditBestEffort(
        saleId: inv.transactionId,
        action: 'download_requested',
        channel: 'pdf',
      );
      if (!mounted || !_isAuthorizedAdmin) return;
      await ref
          .read(invoicePrintDelegateProvider)
          .sharePdf(bytes: payload.bytes, filename: payload.filename);
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(
        'Gagal mengunduh atau membagikan file PDF.',
        context: context,
      );
    } finally {
      if (mounted) {
        setState(() => _isActing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    // Rebuild when printer connection status changes.
    ref.watch(printerControllerProvider);
    final isAdminSession =
        authState is AuthAuthenticated &&
        authState.user.role == UserRole.administrator;

    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      final nextUser = next is AuthAuthenticated ? next.user : null;
      if (nextUser == null ||
          nextUser.id != _activeUserId ||
          nextUser.role != UserRole.administrator) {
        _epoch++;
        if (mounted) {
          setState(_clearSensitiveMemory);
        } else {
          _clearSensitiveMemory();
        }
      }
    });

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 960,
          onRefresh: () => _isActing ? Future<void>.value() : _loadInvoice(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: isAdminSession
                    ? (_invoice?.transactionReference ?? 'Preview Invoice')
                    : 'Preview Invoice',
                onBack: () => context.canPop()
                    ? context.pop()
                    : context.go(AppRoutes.adminSaleDetail(widget.saleId)),
              ),
              if (!isAdminSession)
                Card(
                  color: colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Hanya administrator yang dapat mengakses cetak struk dan checklist gudang.',
                      style: TextStyle(
                        color: colorScheme.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                )
              else if (_isLoading)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (_permissionError != null)
                Card(
                  color: colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _permissionError!,
                      style: TextStyle(
                        color: colorScheme.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                )
              else if (_loadError != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Text(_loadError!.message),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _loadInvoice,
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (_renderError != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_renderError!),
                  ),
                )
              else
                _buildPreviewContent(theme, colorScheme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPreviewContent(ThemeData theme, ColorScheme colorScheme) {
    final inv = _invoice!;
    final checklistLabels = _checklists
        .map((c) => c.receiptLocationLabel)
        .join(' • ');
    final checklistLineCount = _checklists.fold<int>(
      0,
      (sum, c) => sum + c.itemLineCount,
    );
    final checklistTotalPieces = _checklists.fold<int>(
      0,
      (sum, c) => sum + c.totalPieces,
    );
    final activePayload = _payloadForMode(_previewMode);
    final invoicePageCount = _invoiceOutput?.pageFormats.length ?? 0;
    final checklistPageCount = _checklistOutput?.pageFormats.length ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          color: colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ukuran cetak: ${_layoutConfig.profileDescription}.',
                  style: TextStyle(
                    color: colorScheme.onSecondaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  kIsWeb
                      ? 'Disarankan 80 mm agar kode, isi dus, dan kotak centang bolpoin lebih lega; tetap mendukung 58 mm dan Ukuran Khusus. '
                            'Struk pelanggan maksimal 15 item per halaman, sedangkan checklist gudang merender seluruh item dalam satu halaman memanjang dengan lebar kertas yang sama.'
                      : 'Disarankan 80 mm agar kode, isi dus, dan kotak centang bolpoin lebih lega; tetap mendukung 58 mm dan Ukuran Khusus. '
                            'Struk pelanggan maksimal 15 item per halaman cetak, dan checklist gudang dicetak seluruhnya setelah struk.',
                  style: TextStyle(color: colorScheme.onSecondaryContainer),
                ),
                const SizedBox(height: 4),
                Text(
                  kIsWeb
                      ? 'Di Chrome, tombol Cetak mengirim langsung ke printer Bluetooth yang terhubung; tombol Cetak via PDF adalah cadangan. '
                            'Pemisahan halaman PDF tidak menjamin printer memotong kertas otomatis (auto-cutter bergantung driver & printer).'
                      : 'Tombol Cetak mengirim langsung ke printer Bluetooth yang terhubung. '
                            'Pastikan printer menyala, dalam mode struk, dan kertas terpasang sebelum mencetak.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSecondaryContainer,
                  ),
                ),
                const SizedBox(height: 10),
                _TidySegmented<ReceiptPaperPreset>(
                  values: ReceiptPaperPreset.values,
                  labelOf: (p) => p.displayLabel,
                  selected: _layoutConfig.preset,
                  onChanged: _isActing ? null : _updatePaperPreset,
                ),
                if (_layoutConfig.preset == ReceiptPaperPreset.custom) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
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
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton(
                          onPressed: _applyCustomWidth,
                          child: const Text('Terapkan'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        if (inv.hasReturns) ...[
          const SizedBox(height: 12),
          Card(
            color: colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: colorScheme.onErrorContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Penjualan ini sudah memiliki catatan retur. Checklist gudang tetap mencerminkan snapshot penjualan asli (tidak mengurangi qty atau menghitung sisa barang yang belum diambil).',
                      style: TextStyle(
                        color: colorScheme.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (_checklistLimitError != null) ...[
          const SizedBox(height: 12),
          Card(
            color: colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Checklist Satu Halaman Melebihi Batas Teknis',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colorScheme.onErrorContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_checklistLimitError!.message} Item tidak dipotong ataupun dipecah otomatis. '
                    'Anda dapat menyetujui pemisahan halaman checklist atau memilih lebar kertas lebih besar (80 mm / Ukuran Khusus).',
                    style: TextStyle(color: colorScheme.onErrorContainer),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _isActing ? null : _approveChecklistSplit,
                        icon: const Icon(Icons.view_agenda_outlined),
                        label: const Text(
                          'Pisahkan Halaman Checklist (Setuju)',
                        ),
                      ),
                      if (_layoutConfig.preset == ReceiptPaperPreset.mm58)
                        OutlinedButton(
                          onPressed: _isActing
                              ? null
                              : () =>
                                    _updatePaperPreset(ReceiptPaperPreset.mm80),
                          child: const Text('Gunakan Lebar 80 mm'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        PrinterStatusCard(dots: _rasterDots),
        const SizedBox(height: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _printButton(
              primary: true,
              icon: Icons.print_outlined,
              label: 'Cetak Struk + Checklist Gudang',
              enabled:
                  !_isActing &&
                  _isAuthorizedAdmin &&
                  (!kIsWeb || _usesWebSerial || _combinedOutput != null),
              onPressed: () =>
                  _onPrintModePressed(SalesPrintDocumentMode.combined),
            ),
            const SizedBox(height: 10),
            _printButton(
              icon: Icons.receipt_long_outlined,
              label: 'Cetak Struk Saja',
              enabled:
                  !_isActing &&
                  _isAuthorizedAdmin &&
                  (!kIsWeb || _usesWebSerial || _invoiceOutput != null),
              onPressed: () =>
                  _onPrintModePressed(SalesPrintDocumentMode.invoiceOnly),
            ),
            const SizedBox(height: 10),
            _printButton(
              icon: Icons.checklist_rounded,
              label: 'Cetak Checklist Gudang Saja',
              enabled:
                  !_isActing &&
                  _isAuthorizedAdmin &&
                  (!kIsWeb || _usesWebSerial || _checklistOutput != null),
              onPressed: () =>
                  _onPrintModePressed(SalesPrintDocumentMode.checklistOnly),
            ),
            // Checklist tidak memakai tombol PDF: cetak checklist
            // langsung ke printer Bluetooth saja.
            if ((kIsWeb || _usesWebSerial) &&
                _previewMode != SalesPrintDocumentMode.checklistOnly) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  onPressed:
                      _isActing || activePayload == null || !_isAuthorizedAdmin
                      ? null
                      : () => _onPdfPrintPressed(_previewMode),
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: Text(
                    'Cetak via PDF (${_previewMode.shortLabel}, Cadangan)',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 52,
                child: FilledButton.tonalIcon(
                  onPressed:
                      _isActing || activePayload == null || !_isAuthorizedAdmin
                      ? null
                      : _onDownloadOrSharePressed,
                  icon: const Icon(Icons.download),
                  label: Text('Unduh PDF (${_previewMode.shortLabel})'),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${inv.store.name} • ${inv.customerName} • '
                  '${inv.itemCount} item (${activePayload?.output.pageFormats.length ?? _slices.length} halaman)',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                _TidySegmented<SalesPrintDocumentMode>(
                  values: SalesPrintDocumentMode.values,
                  labelOf: (mode) => mode.shortLabel,
                  selected: _previewMode,
                  onChanged: (mode) => setState(() => _previewMode = mode),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _DocumentDistinctionChip(
                      title: '1. Struk Pelanggan',
                      detail:
                          '$invoicePageCount hal. (maks. 15 item/hal) • Harga & pembayaran • Tanpa nomor SI',
                      active:
                          _previewMode == SalesPrintDocumentMode.combined ||
                          _previewMode == SalesPrintDocumentMode.invoiceOnly,
                      backgroundColor: AppTheme.orangeSoftTint,
                      borderColor: AppTheme.orangeBorderTint,
                      foregroundColor: AppTheme.deepOrange,
                      icon: Icons.receipt_long_outlined,
                    ),
                    _DocumentDistinctionChip(
                      title: '2. Checklist Gudang',
                      detail: _checklistOutput == null
                          ? 'Melebihi batas tinggi satu halaman'
                          : '$checklistPageCount hal.${_allowChecklistSplit ? ' (dipisah sesuai persetujuan)' : ' memanjang'} • '
                                '${_checklists.length} struk lokasi: $checklistLabels • '
                                '$checklistLineCount baris ($checklistTotalPieces pcs) • Tanpa nominal uang',
                      active:
                          _previewMode == SalesPrintDocumentMode.combined ||
                          _previewMode == SalesPrintDocumentMode.checklistOnly,
                      backgroundColor: const Color(0xFFCCFBF1),
                      borderColor: const Color(0xFF99F6E4),
                      foregroundColor: const Color(0xFF0F3D38),
                      icon: Icons.checklist_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Single print preview in the legacy PDF document
                // format on every platform, following the selected
                // document mode and paper size. Actions are disabled:
                // Android prints direct to Bluetooth, web keeps its
                // separate PDF fallback buttons above.
                Text(
                  'Pratinjau Cetak',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                if (activePayload == null)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.subtleSurface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.subtleBorder),
                    ),
                    child: const Text(
                      'Preview dokumen ini belum tersedia karena batas tinggi halaman checklist. '
                      'Anda tetap dapat beralih ke "Struk Pelanggan" atau menyetujui pemisahan halaman checklist di atas.',
                    ),
                  )
                else
                  PdfFormatPreview(
                    key: ValueKey<String>(
                      '${_previewMode.name}:${_layoutConfig.preset.name}:'
                      '${_layoutConfig.customWidthMm}:$_allowChecklistSplit:'
                      '${activePayload.bytes.length}',
                    ),
                    bytes: activePayload.bytes,
                    pageCount: activePayload.output.pageFormats.length,
                    useNativePdfPreview: widget.useNativePdfPreview,
                    showZoomSlider: true,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

extension _InvoicePreviewPrintUi on _InvoicePreviewPageState {
  Widget _printButton({
    required IconData icon,
    required String label,
    required bool enabled,
    required VoidCallback onPressed,
    bool primary = false,
  }) {
    final child = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 10),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, maxLines: 1),
          ),
        ),
      ],
    );
    return SizedBox(
      height: 52,
      child: primary
          ? FilledButton(onPressed: enabled ? onPressed : null, child: child)
          : OutlinedButton(onPressed: enabled ? onPressed : null, child: child),
    );
  }
}

/// Equal-width segmented control: every segment gets the same width and
/// height, labels shrink instead of wrapping unevenly on mobile.
class _TidySegmented<T> extends StatelessWidget {
  const _TidySegmented({
    required this.values,
    required this.labelOf,
    required this.selected,
    required this.onChanged,
  });

  final List<T> values;
  final String Function(T value) labelOf;
  final T selected;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 52,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          for (final value in values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Material(
                  color: value == selected
                      ? colorScheme.primaryContainer
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: onChanged == null ? null : () => onChanged!(value),
                    child: SizedBox.expand(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (value == selected) ...[
                            Icon(
                              Icons.check,
                              size: 16,
                              color: colorScheme.onPrimaryContainer,
                            ),
                            const SizedBox(width: 4),
                          ],
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                labelOf(value),
                                maxLines: 1,
                                style: TextStyle(
                                  fontWeight: value == selected
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: value == selected
                                      ? colorScheme.onPrimaryContainer
                                      : colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DocumentDistinctionChip extends StatelessWidget {
  const _DocumentDistinctionChip({
    required this.title,
    required this.detail,
    required this.active,
    required this.backgroundColor,
    required this.borderColor,
    required this.foregroundColor,
    required this.icon,
  });

  final String title;
  final String detail;
  final bool active;
  final Color backgroundColor;
  final Color borderColor;
  final Color foregroundColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: active ? 1.0 : 0.55,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: active ? 1.4 : 1.0),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 17, color: foregroundColor),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: foregroundColor,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: TextStyle(color: foregroundColor, fontSize: 11.5),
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
