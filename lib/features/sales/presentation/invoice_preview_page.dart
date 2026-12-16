import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/sales_repository.dart';
import '../domain/invoice.dart';
import 'invoice_pdf_renderer.dart';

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
    super.key,
  });

  final int saleId;

  /// Can be disabled in headless widget tests where platform PDF rasterizer
  /// is not available.
  final bool useNativePdfPreview;

  @override
  ConsumerState<InvoicePreviewPage> createState() => _InvoicePreviewPageState();
}

class _InvoicePreviewPageState extends ConsumerState<InvoicePreviewPage> {
  InvoiceLayoutConfig _layoutConfig = const InvoiceLayoutConfig();
  final TextEditingController _customWidthController = TextEditingController(
    text: '100',
  );

  bool _isLoading = true;
  bool _isActing = false;
  ApiFailure? _loadError;
  String? _renderError;
  InvoiceData? _invoice;
  Uint8List? _pdfBytes;
  List<InvoicePageSlice> _slices = const <InvoicePageSlice>[];
  int _epoch = 0;
  int? _activeUserId;

  InvoicePdfRenderer get _renderer => InvoicePdfRenderer(config: _layoutConfig);

  @override
  void initState() {
    super.initState();
    final auth = ref.read(authControllerProvider);
    _activeUserId = auth is AuthAuthenticated ? auth.user.id : null;
    Future.microtask(_loadInvoice);
  }

  @override
  void dispose() {
    _customWidthController.dispose();
    _clearSensitiveMemory();
    super.dispose();
  }

  void _clearSensitiveMemory() {
    _invoice = null;
    _pdfBytes = null;
    _slices = const <InvoicePageSlice>[];
  }

  Future<void> _loadInvoice() async {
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
      final invoice = await ref
          .read(salesRepositoryProvider)
          .fetchSaleInvoice(widget.saleId);
      final latestAuth = ref.read(authControllerProvider);
      if (!mounted ||
          epoch != _epoch ||
          latestAuth is! AuthAuthenticated ||
          latestAuth.user.id != userId) {
        return;
      }

      final renderer = _renderer;
      final slices = renderer.paginate(invoice);
      final output = await renderer.renderDetailed(invoice);
      if (!mounted ||
          epoch != _epoch ||
          ref.read(authControllerProvider) is! AuthAuthenticated) {
        return;
      }

      setState(() {
        _invoice = invoice;
        _slices = slices;
        _pdfBytes = output.bytes;
        _renderError = null;
        _isLoading = false;
      });
    } on ReceiptLayoutLimitException catch (e) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _isLoading = false;
        _renderError = e.message;
      });
    } on ApiFailure catch (failure) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _isLoading = false;
        _loadError = failure;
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
    final inv = _invoice;
    if (inv == null) return;
    final epoch = ++_epoch;
    setState(() {
      _isLoading = true;
      _renderError = null;
    });
    try {
      final renderer = _renderer;
      final slices = renderer.paginate(inv);
      final output = await renderer.renderDetailed(inv);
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

  Future<void> _onPrintPressed() async {
    final inv = _invoice;
    final bytes = _pdfBytes;
    if (_isActing || inv == null || bytes == null) return;

    setState(() => _isActing = true);
    try {
      await _recordAuditBestEffort(
        saleId: inv.transactionId,
        action: 'print_requested',
        channel: kIsWeb ? 'browser' : 'pdf',
      );
      if (!mounted) return;
      final completed = await ref
          .read(invoicePrintDelegateProvider)
          .layoutPdf(bytes: bytes, filename: inv.safePdfFilename);
      if (!mounted) return;
      AppSnackBar.showInfo(
        completed
            ? 'Dialog cetak selesai diproses. Pastikan hasil cetak fisik di printer.'
            : 'Dialog cetak ditutup atau dibatalkan.',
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
    final bytes = _pdfBytes;
    if (_isActing || inv == null || bytes == null) return;

    setState(() => _isActing = true);
    try {
      await _recordAuditBestEffort(
        saleId: inv.transactionId,
        action: 'download_requested',
        channel: 'pdf',
      );
      if (!mounted) return;
      await ref
          .read(invoicePrintDelegateProvider)
          .sharePdf(bytes: bytes, filename: inv.safePdfFilename);
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(
        'Gagal mengunduh atau membagikan file PDF invoice.',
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
    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      final nextUser = next is AuthAuthenticated ? next.user : null;
      if (nextUser == null || nextUser.id != _activeUserId) {
        _epoch++;
        _clearSensitiveMemory();
      }
    });

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 960,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: _invoice?.transactionReference ?? 'Preview Invoice',
                onBack: () => context.canPop()
                    ? context.pop()
                    : context.go(AppRoutes.adminSaleDetail(widget.saleId)),
                actions: [
                  IconButton(
                    tooltip: 'Muat Ulang',
                    onPressed: (_isLoading || _isActing) ? null : _loadInvoice,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (_isLoading)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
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
    final bytes = _pdfBytes!;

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
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Maksimal 15 item per halaman. Panjang halaman mengikuti isi. '
                  'Perilaku potong kertas otomatis bergantung pada printer dan driver OS.',
                  style: TextStyle(color: colorScheme.onSecondaryContainer),
                ),
                const SizedBox(height: 10),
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
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _isActing ? null : _onPrintPressed,
              icon: const Icon(Icons.print_outlined),
              label: const Text('Cetak'),
            ),
            FilledButton.tonalIcon(
              onPressed: _isActing ? null : _onDownloadOrSharePressed,
              icon: Icon(kIsWeb ? Icons.download : Icons.share_outlined),
              label: Text(kIsWeb ? 'Unduh PDF' : 'Simpan / Bagikan PDF'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${inv.store.name} • ${inv.customerName} • '
                  '${inv.itemCount} item (${_slices.length} halaman)',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                if (widget.useNativePdfPreview)
                  SizedBox(
                    height: 620,
                    child: PdfPreview(
                      build: (_) async => bytes,
                      useActions: false,
                      canChangePageFormat: false,
                      canChangeOrientation: false,
                      canDebug: false,
                    ),
                  )
                else
                  Text(
                    'PDF siap (${bytes.length} bytes, ${_slices.length} halaman).',
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
