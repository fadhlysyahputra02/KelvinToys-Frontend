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
import '../../printer/domain/printer_connection_state.dart';
import '../../printer/presentation/printer_controller.dart';
import '../data/sales_repository.dart';
import '../domain/invoice.dart';
import '../domain/warehouse_checklist.dart';
import 'invoice_escpos_renderer.dart';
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
  WarehouseChecklistData? _checklist;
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
    if (!kIsWeb) {
      Future.microtask(
        () => ref.read(printerControllerProvider.notifier).ensureLoaded(),
      );
    }
  }

  @override
  void dispose() {
    _customWidthController.dispose();
    _clearSensitiveMemory();
    super.dispose();
  }

  void _clearSensitiveMemory() {
    _invoice = null;
    _checklist = null;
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

      final checklist = WarehouseChecklistData.fromInvoice(invoice);
      PdfRenderOutput? checklistOut;
      PdfRenderOutput? combinedOut;
      ChecklistPageLimitException? limitError;

      try {
        checklistOut = await WarehouseChecklistPdfRenderer(
          config: _layoutConfig,
        ).renderDetailed(checklist, allowSplit: _allowChecklistSplit);
        combinedOut = await SalesPrintBundleRenderer(config: _layoutConfig)
            .renderCombinedDetailed(
              invoice,
              allowChecklistSplit: _allowChecklistSplit,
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
        _checklist = checklist;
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
    final chk = _checklist;
    if (inv == null || chk == null) return null;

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
        return (bytes: out.bytes, filename: chk.safePdfFilename, output: out);
    }
  }

  int get _escPosColumns =>
      _layoutConfig.preset == ReceiptPaperPreset.mm58 ||
          (_layoutConfig.preset == ReceiptPaperPreset.custom &&
              _layoutConfig.customWidthMm < 72)
      ? escPos58mmColumns
      : escPos80mmColumnsDirect;

  bool get _directPrintAvailable =>
      !kIsWeb && ref.read(printerControllerProvider).selectedDevice != null;

  Future<void> _onPrintModePressed(SalesPrintDocumentMode mode) async {
    if (_directPrintAvailable) {
      await _onDirectPrintPressed(mode);
    } else {
      await _onPdfPrintPressed(mode);
    }
  }

  Future<void> _onDirectPrintPressed(SalesPrintDocumentMode mode) async {
    final inv = _invoice;
    final chk = _checklist;
    if (_isActing || inv == null || chk == null || !_isAuthorizedAdmin) {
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
      final bytes = await buildInvoiceEscPosBytes(
        invoice: inv,
        checklist: chk,
        includeInvoice: mode != SalesPrintDocumentMode.checklistOnly,
        includeChecklist: mode != SalesPrintDocumentMode.invoiceOnly,
        columns: _escPosColumns,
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
    } catch (_) {
      if (!mounted) return;
      await _showDirectPrintFailure(mode);
    } finally {
      if (mounted) setState(() => _isActing = false);
    }
  }

  Future<void> _showDirectPrintFailure(SalesPrintDocumentMode mode) async {
    final message = ref.read(printerControllerProvider).message;
    final usePdf = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cetak Langsung Gagal'),
        content: Text(
          message ??
              'Printer tidak dapat dihubungi. Pastikan printer menyala, '
                  'dalam mode struk, dan berada dalam jangkauan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Tutup'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Cetak via PDF'),
          ),
        ],
      ),
    );
    if (usePdf == true && mounted) {
      setState(() => _isActing = false);
      await _onPdfPrintPressed(mode);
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
    final chk = _checklist!;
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
                  'Disarankan 80 mm agar kode, isi dus, dan kotak centang bolpoin lebih lega; tetap mendukung 58 mm dan Ukuran Khusus. '
                  'Struk pelanggan maksimal 15 item per halaman, sedangkan checklist gudang merender seluruh item dalam satu halaman memanjang dengan lebar kertas yang sama.',
                  style: TextStyle(color: colorScheme.onSecondaryContainer),
                ),
                const SizedBox(height: 4),
                Text(
                  'Keterbatasan cetak: Pemisahan halaman PDF tidak menjamin printer memotong kertas otomatis (auto-cutter bergantung driver & printer). '
                  'Jika driver tidak mendukung halaman dengan tinggi berbeda dalam satu job gabungan, cetak terpisah melalui "Cetak Struk Saja" dan "Cetak Checklist Gudang Saja". '
                  'Kemampuan satu checklist sangat panjang harus diuji pada printer fisik.',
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
        if (!kIsWeb) ...[
          _buildPrinterStatusCard(theme, colorScheme),
          const SizedBox(height: 12),
        ],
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
                  (_directPrintAvailable || _combinedOutput != null),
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
                  (_directPrintAvailable || _invoiceOutput != null),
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
                  (_directPrintAvailable || _checklistOutput != null),
              onPressed: () =>
                  _onPrintModePressed(SalesPrintDocumentMode.checklistOnly),
            ),
            if (_directPrintAvailable) ...[
              const SizedBox(height: 10),
              _printButton(
                icon: Icons.picture_as_pdf_outlined,
                label: 'Cetak via PDF (Cadangan)',
                enabled:
                    !_isActing && _isAuthorizedAdmin && activePayload != null,
                onPressed: () => _onPdfPrintPressed(_previewMode),
              ),
            ],
            const SizedBox(height: 10),
            SizedBox(
              height: 52,
              child: FilledButton.tonalIcon(
                onPressed:
                    _isActing || activePayload == null || !_isAuthorizedAdmin
                    ? null
                    : _onDownloadOrSharePressed,
                icon: Icon(kIsWeb ? Icons.download : Icons.share_outlined),
                label: Text(
                  kIsWeb
                      ? 'Unduh PDF (${_previewMode.shortLabel})'
                      : 'Simpan / Bagikan PDF',
                ),
              ),
            ),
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
                                '${chk.itemLineCount} baris (${chk.totalPieces} pcs) • Tanpa nominal uang',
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
                else if (widget.useNativePdfPreview)
                  SizedBox(
                    height: 620,
                    child: PdfPreview(
                      key: ValueKey<String>(
                        '${_previewMode.name}:${_layoutConfig.preset.name}:'
                        '${_layoutConfig.customWidthMm}:$_allowChecklistSplit:'
                        '${activePayload.bytes.length}',
                      ),
                      build: (_) async => activePayload.bytes,
                      useActions: false,
                      canChangePageFormat: false,
                      canChangeOrientation: false,
                      canDebug: false,
                    ),
                  )
                else
                  Text(
                    'PDF ${_previewMode.shortLabel} siap '
                    '(${activePayload.bytes.length} bytes, '
                    '${activePayload.output.pageFormats.length} halaman).',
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

  Widget _buildPrinterStatusCard(ThemeData theme, ColorScheme colorScheme) {
    final printer = ref.watch(printerControllerProvider);
    final device = printer.selectedDevice;
    final connected = printer.isConnected && device != null;
    final (title, subtitle, icon) = switch (printer.status) {
      PrinterConnectionStatus.connected when device != null => (
        'Printer terhubung: ${device.displayName}',
        'Tombol Cetak mencetak langsung ke printer ini '
            '($_escPosColumns kolom).',
        Icons.bluetooth_connected,
      ),
      PrinterConnectionStatus.connecting when device != null => (
        'Menghubungkan ke ${device.displayName}...',
        'Tunggu sampai status terhubung, lalu tekan Cetak.',
        Icons.bluetooth_searching,
      ),
      PrinterConnectionStatus.permissionDenied => (
        'Izin Bluetooth belum diberikan',
        'Berikan izin "Perangkat di sekitar" agar bisa cetak langsung, '
            'atau gunakan Cetak via PDF.',
        Icons.bluetooth_disabled,
      ),
      PrinterConnectionStatus.bluetoothOff => (
        'Bluetooth belum menyala',
        'Nyalakan Bluetooth untuk cetak langsung, atau gunakan '
            'Cetak via PDF.',
        Icons.bluetooth_disabled,
      ),
      _ when device != null => (
        'Printer tersimpan: ${device.displayName}',
        'Belum terhubung. Tekan Hubungkan, atau langsung tekan Cetak '
            'untuk menghubungkan otomatis.',
        Icons.print_outlined,
      ),
      _ => (
        'Belum ada printer dipilih',
        'Pilih printer di Pengaturan Printer untuk cetak langsung. '
            'Sementara ini tombol Cetak membuka PDF.',
        Icons.print_disabled_outlined,
      ),
    };
    return Card(
      color: connected
          ? colorScheme.primaryContainer
          : colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(subtitle, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            if (!connected) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 48,
                child:
                    device != null &&
                        printer.status !=
                            PrinterConnectionStatus.permissionDenied
                    ? FilledButton.icon(
                        onPressed: printer.isBusy
                            ? null
                            : () => ref
                                  .read(printerControllerProvider.notifier)
                                  .connectSelected(),
                        icon: const Icon(Icons.bluetooth_connected),
                        label: Text(
                          printer.isConnecting
                              ? 'Menghubungkan...'
                              : 'Hubungkan Printer',
                        ),
                      )
                    : OutlinedButton.icon(
                        onPressed: () => context.go(AppRoutes.adminPrinter),
                        icon: const Icon(Icons.settings_outlined),
                        label: const Text('Buka Pengaturan Printer'),
                      ),
              ),
            ],
          ],
        ),
      ),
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
