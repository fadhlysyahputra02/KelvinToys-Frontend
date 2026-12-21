import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../domain/printer_connection_state.dart';
import 'printer_controller.dart';

/// Printer status card shown on every print page (invoice and return
/// receipt), Android and web alike, whatever the current status is:
/// connected with the printer name, saved but not connected, not
/// chosen yet, or blocked by permission/Bluetooth/browser. It never
/// depends on a device being selected, so the user can always see why
/// direct printing is or is not ready and reach Hubungkan /
/// Pengaturan Printer from here.
class PrinterStatusCard extends ConsumerWidget {
  const PrinterStatusCard({required this.dots, super.key});

  /// Printable raster dot width for the chosen paper preset
  /// (576 for 80 mm, 384 for 58 mm).
  final int dots;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final printer = ref.watch(printerControllerProvider);
    final controller = ref.read(printerControllerProvider.notifier);
    final usesChooser = controller.usesDeviceChooser;
    final device = printer.selectedDevice;
    final connected = printer.isConnected && device != null;
    final (title, subtitle, icon) = switch (printer.status) {
      PrinterConnectionStatus.connected when device != null => (
        'Printer terhubung: ${device.displayName}',
        'Tombol Cetak mencetak langsung ke printer ini, '
            'sama persis pratinjau di bawah ($dots titik).',
        Icons.bluetooth_connected,
      ),
      PrinterConnectionStatus.connecting when device != null => (
        'Menghubungkan ke ${device.displayName}...',
        'Tunggu sampai status terhubung, lalu tekan Cetak.',
        Icons.bluetooth_searching,
      ),
      PrinterConnectionStatus.permissionDenied => (
        'Izin Bluetooth belum diberikan',
        'Berikan izin "Perangkat di sekitar" di Pengaturan Printer '
            'agar bisa cetak langsung.',
        Icons.bluetooth_disabled,
      ),
      PrinterConnectionStatus.bluetoothOff => (
        'Bluetooth belum menyala',
        'Nyalakan Bluetooth, lalu tekan Hubungkan untuk cetak '
            'langsung.',
        Icons.bluetooth_disabled,
      ),
      PrinterConnectionStatus.bluetoothUnavailable ||
      PrinterConnectionStatus.unsupported => (
        'Bluetooth tidak tersedia',
        kIsWeb
            ? 'Browser ini tidak mendukung cetak Bluetooth langsung. '
                  'Buka Kelvin Toys di Google Chrome untuk mencetak '
                  'langsung, atau pakai tombol Cetak via PDF.'
            : 'Perangkat ini tidak dapat terhubung ke printer Bluetooth.',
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
        usesChooser
            ? 'Tekan Hubungkan Printer Bluetooth, lalu pilih printer '
                  'yang sudah ter-pairing di Bluetooth komputer ini.'
            : 'Pilih printer di Pengaturan Printer untuk cetak langsung.',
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
                    (device != null || usesChooser) &&
                        printer.status !=
                            PrinterConnectionStatus.permissionDenied &&
                        printer.status !=
                            PrinterConnectionStatus.bluetoothUnavailable &&
                        printer.status != PrinterConnectionStatus.unsupported
                    ? FilledButton.icon(
                        onPressed: printer.isBusy
                            ? null
                            : device != null
                            ? controller.connectSelected
                            : controller.requestAndConnect,
                        icon: const Icon(Icons.bluetooth_connected),
                        label: Text(
                          printer.isConnecting
                              ? 'Menghubungkan...'
                              : usesChooser && device == null
                              ? 'Hubungkan Printer Bluetooth'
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

enum NoPrinterChoice { openSettings, connectChooser, printPdf }

/// Dialog when Cetak is pressed but no printer is selected or
/// connected. On Android there is deliberately no other print route:
/// the only way forward is choosing/connecting a printer. On web the
/// caller may also offer Chrome's chooser and/or the PDF fallback.
Future<NoPrinterChoice?> showNoPrinterDialog(
  BuildContext context, {
  bool allowChooser = false,
  bool allowPdf = false,
}) {
  return showDialog<NoPrinterChoice>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Printer Belum Terhubung'),
      content: Text(
        allowChooser
            ? 'Belum ada printer yang terhubung. Hubungkan printer '
                  'Bluetooth lewat Chrome (printer harus sudah '
                  'ter-pairing di Bluetooth komputer ini), atau cetak '
                  'via PDF.'
            : 'Belum ada printer yang dipilih atau terhubung, jadi cetak '
                  'langsung belum bisa dilakukan. Pilih dan hubungkan printer '
                  'di Pengaturan Printer, lalu kembali ke halaman ini.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Tutup'),
        ),
        if (allowPdf)
          OutlinedButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(NoPrinterChoice.printPdf),
            child: const Text('Cetak via PDF'),
          ),
        if (allowChooser)
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(NoPrinterChoice.connectChooser),
            child: const Text('Hubungkan Printer Bluetooth'),
          )
        else
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(NoPrinterChoice.openSettings),
            child: const Text('Buka Pengaturan Printer'),
          ),
      ],
    ),
  );
}

enum DirectPrintFailureChoice { reconnect, openSettings, printPdf }

/// Dialog when direct printing fails. Shows the coded Detail teknis
/// message from the printer controller and offers reconnecting or
/// opening printer settings. On Android never another print route;
/// on web the caller may add the PDF fallback.
Future<DirectPrintFailureChoice?> showDirectPrintFailureDialog(
  BuildContext context, {
  required String? message,
  required bool canReconnect,
  bool allowPdf = false,
}) {
  return showDialog<DirectPrintFailureChoice>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Cetak Langsung Gagal'),
      content: Text(
        message ??
            'Printer tidak dapat dihubungi. Pastikan printer menyala, '
                'dalam mode struk, dan berada dalam jangkauan.\n'
                'Detail teknis: penyebab tidak diketahui '
                '(kode: kesalahan_tidak_dikenal).',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Tutup'),
        ),
        OutlinedButton(
          onPressed: () => Navigator.of(
            dialogContext,
          ).pop(DirectPrintFailureChoice.openSettings),
          child: const Text('Pengaturan Printer'),
        ),
        if (allowPdf)
          OutlinedButton(
            onPressed: () => Navigator.of(
              dialogContext,
            ).pop(DirectPrintFailureChoice.printPdf),
            child: const Text('Cetak via PDF'),
          ),
        if (canReconnect)
          FilledButton(
            onPressed: () => Navigator.of(
              dialogContext,
            ).pop(DirectPrintFailureChoice.reconnect),
            child: const Text('Hubungkan Ulang'),
          ),
      ],
    ),
  );
}
