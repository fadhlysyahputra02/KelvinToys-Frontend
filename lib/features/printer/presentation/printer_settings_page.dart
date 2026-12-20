import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/status_badge.dart';
import '../domain/printer_connection_state.dart';
import '../domain/printer_device.dart';
import 'printer_controller.dart';

/// Administrator page to connect to the Bluetooth thermal printer
/// (PUTIAN POS POS80-01) and print a test receipt: natively on Android,
/// through Chrome's Web Serial chooser on Chrome desktop.
class PrinterSettingsPage extends ConsumerStatefulWidget {
  const PrinterSettingsPage({super.key});

  @override
  ConsumerState<PrinterSettingsPage> createState() =>
      _PrinterSettingsPageState();
}

class _PrinterSettingsPageState extends ConsumerState<PrinterSettingsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(printerControllerProvider.notifier).load();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(printerControllerProvider);
    final controller = ref.read(printerControllerProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 760,
          onRefresh: state.status == PrinterConnectionStatus.unsupported
              ? null
              : controller.refreshDevices,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: AppTheme.brandGradient,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.print_outlined,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pengaturan Printer',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Hubungkan printer thermal Bluetooth 80 mm '
                          '(POS80-01) untuk mencetak struk kasir.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (state.status == PrinterConnectionStatus.unsupported)
                const _UnsupportedCard()
              else ...[
                _StatusCard(state: state),
                if (state.message != null) ...[
                  const SizedBox(height: 12),
                  _MessageBanner(state: state),
                ],
                const SizedBox(height: 16),
                if (state.status == PrinterConnectionStatus.permissionDenied)
                  _PermissionCard(state: state, controller: controller)
                else if (state.status == PrinterConnectionStatus.bluetoothOff)
                  _BluetoothOffCard(controller: controller)
                else if (state.status ==
                    PrinterConnectionStatus.bluetoothUnavailable)
                  _BluetoothUnavailableCard(controller: controller)
                else ...[
                  _SelectedPrinterCard(state: state, controller: controller),
                  const SizedBox(height: 16),
                  if (controller.usesDeviceChooser)
                    _WebSerialCard(state: state, controller: controller)
                  else
                    _PairedDevicesCard(state: state, controller: controller),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      padding: const EdgeInsets.all(18),
      child: child,
    );
  }
}

class _UnsupportedCard extends StatelessWidget {
  const _UnsupportedCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.desktop_windows_outlined,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Cetak Bluetooth Langsung Butuh Chrome atau Android',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Browser ini tidak mendukung koneksi langsung ke printer '
            'thermal Bluetooth. Di komputer, buka Kelvin Toys memakai '
            'Google Chrome, pairing printer POS80-01 di Pengaturan '
            'Bluetooth komputer, lalu hubungkan dari halaman ini. '
            'Di perangkat kasir, aplikasi Android juga bisa '
            'menghubungkan printer yang sama.\n\n'
            'Selama memakai browser ini, cetak invoice dan bukti retur '
            'tetap bisa memakai PDF seperti sekarang.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Chrome desktop: the printer is granted through Chrome's chooser
/// after pairing in the OS Bluetooth settings. There is no paired
/// list to show; Chrome remembers the grant across reloads.
class _WebSerialCard extends StatelessWidget {
  const _WebSerialCard({required this.state, required this.controller});

  final PrinterSettingsState state;
  final PrinterController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Hubungkan dari Chrome',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '1. Nyalakan printer POS80-01 dalam mode struk.\n'
            '2. Putuskan printer dari HP: printer Bluetooth hanya '
            'bisa terhubung ke satu perangkat, jadi matikan '
            'Bluetooth HP sementara agar HP tidak menyambung lagi '
            'sendiri.\n'
            '3. Pairing printer di Pengaturan Bluetooth komputer ini '
            '(di Mac: Pengaturan Sistem > Bluetooth) sampai '
            'selesai, dan tutup tab Kelvin Toys lain atau aplikasi '
            'lain yang mungkin memakai printer.\n'
            '4. Tekan tombol di bawah, lalu pilih printer pada '
            'jendela yang dibuka Chrome.\n\n'
            'Chrome mengingat izin ini, jadi setelah halaman dimuat '
            'ulang printer tidak perlu dipilih lagi. Bila koneksi '
            'gagal dibuka, periksa langkah 2–3 lalu tekan Hubungkan '
            'lagi; bila tetap gagal, tekan Ganti Printer untuk '
            'meminta izin baru dari Chrome. Cetak via PDF tetap '
            'tersedia sebagai cadangan.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: state.isBusy ? null : controller.requestAndConnect,
            icon: state.isConnecting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.bluetooth_connected),
            label: Text(
              state.isConnecting
                  ? 'Menghubungkan...'
                  : 'Hubungkan Printer Bluetooth',
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.state});

  final PrinterSettingsState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final (label, icon, bg, fg) = switch (state.status) {
      PrinterConnectionStatus.connected => (
        'Terhubung',
        Icons.bluetooth_connected,
        const Color(0xFFCCFBF1),
        const Color(0xFF0F3D38),
      ),
      PrinterConnectionStatus.connecting => (
        'Menghubungkan',
        Icons.bluetooth_searching,
        AppTheme.orangeSoftPill,
        AppTheme.deepOrange,
      ),
      PrinterConnectionStatus.failed => (
        'Gagal Terhubung',
        Icons.bluetooth_disabled,
        colorScheme.errorContainer,
        colorScheme.onErrorContainer,
      ),
      PrinterConnectionStatus.permissionDenied => (
        'Izin Belum Diberikan',
        Icons.bluetooth_disabled,
        AppTheme.orangeSoftPill,
        AppTheme.deepOrange,
      ),
      PrinterConnectionStatus.bluetoothOff => (
        'Bluetooth Mati',
        Icons.bluetooth_disabled,
        AppTheme.orangeSoftPill,
        AppTheme.deepOrange,
      ),
      PrinterConnectionStatus.bluetoothUnavailable => (
        'Bluetooth Tidak Tersedia',
        Icons.bluetooth_disabled,
        colorScheme.errorContainer,
        colorScheme.onErrorContainer,
      ),
      PrinterConnectionStatus.disconnected => (
        'Terputus',
        Icons.bluetooth,
        colorScheme.surfaceContainerLow,
        colorScheme.onSurface,
      ),
      PrinterConnectionStatus.unsupported => (
        'Tidak Didukung',
        Icons.bluetooth_disabled,
        colorScheme.surfaceContainerLow,
        colorScheme.onSurface,
      ),
    };

    return _Card(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Status Koneksi',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  state.selectedDevice == null
                      ? 'Belum ada printer dipilih.'
                      : state.selectedDevice!.isWebSerialPort
                      ? state.selectedDevice!.displayName
                      : '${state.selectedDevice!.displayName} • '
                            '${state.selectedDevice!.macAddress}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          StatusBadge(
            label: label,
            icon: icon,
            backgroundColor: bg,
            foregroundColor: fg,
          ),
        ],
      ),
    );
  }
}

class _MessageBanner extends StatelessWidget {
  const _MessageBanner({required this.state});

  final PrinterSettingsState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isError =
        state.status == PrinterConnectionStatus.failed ||
        state.status == PrinterConnectionStatus.permissionDenied ||
        state.status == PrinterConnectionStatus.bluetoothOff ||
        state.status == PrinterConnectionStatus.bluetoothUnavailable;
    return Container(
      decoration: BoxDecoration(
        color: isError
            ? colorScheme.errorContainer
            : colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.info_outline,
            size: 19,
            color: isError
                ? colorScheme.onErrorContainer
                : colorScheme.onSecondaryContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              state.message!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: isError
                    ? colorScheme.onErrorContainer
                    : colorScheme.onSecondaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({required this.state, required this.controller});

  final PrinterSettingsState state;
  final PrinterController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Izin Bluetooth Diperlukan',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Kelvin Toys membutuhkan izin "Perangkat di sekitar" '
            '(Bluetooth) untuk melihat printer yang sudah ter-pairing dan '
            'terhubung ke printer kasir. Izin ini tidak dipakai untuk '
            'melacak lokasi.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: state.isBusy ? null : controller.requestPermission,
            icon: const Icon(Icons.bluetooth),
            label: const Text('Minta Izin Bluetooth'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: controller.openAppSettings,
            icon: const Icon(Icons.settings_outlined),
            label: const Text('Buka Pengaturan Aplikasi'),
          ),
        ],
      ),
    );
  }
}

class _BluetoothOffCard extends StatelessWidget {
  const _BluetoothOffCard({required this.controller});

  final PrinterController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Bluetooth Belum Menyala',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Nyalakan Bluetooth di perangkat ini, pastikan printer '
            'POS80-01 menyala, lalu muat ulang daftar perangkat.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: controller.refreshDevices,
            icon: const Icon(Icons.refresh),
            label: const Text('Muat Ulang'),
          ),
        ],
      ),
    );
  }
}

class _BluetoothUnavailableCard extends StatelessWidget {
  const _BluetoothUnavailableCard({required this.controller});

  final PrinterController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Bluetooth Tidak Tersedia',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Android tidak menyediakan adapter Bluetooth untuk aplikasi '
            'ini. Periksa apakah perangkat kasir memiliki Bluetooth, '
            'lalu muat ulang.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: controller.refreshDevices,
            icon: const Icon(Icons.refresh),
            label: const Text('Muat Ulang'),
          ),
        ],
      ),
    );
  }
}

class _SelectedPrinterCard extends StatelessWidget {
  const _SelectedPrinterCard({required this.state, required this.controller});

  final PrinterSettingsState state;
  final PrinterController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final device = state.selectedDevice;

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Printer Pilihan',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (device == null)
            Text(
              controller.usesDeviceChooser
                  ? 'Hubungkan printer lewat tombol Hubungkan Printer '
                        'Bluetooth di bawah. Chrome mengingat izinnya, '
                        'jadi tidak perlu memilih ulang setiap membuka '
                        'halaman ini.'
                  : 'Pilih printer dari daftar perangkat ter-pairing di bawah. '
                        'Pilihan disimpan di perangkat ini, jadi tidak perlu '
                        'memilih ulang setiap membuka aplikasi.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            )
          else ...[
            Row(
              children: [
                const Icon(Icons.print_outlined),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        device.displayName,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (!device.isWebSerialPort)
                        Text(
                          device.macAddress,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (!state.isConnected)
                  FilledButton.icon(
                    onPressed: state.isBusy ? null : controller.connectSelected,
                    icon: state.isConnecting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.bluetooth_connected),
                    label: Text(
                      state.isConnecting ? 'Menghubungkan...' : 'Hubungkan',
                    ),
                  ),
                FilledButton.icon(
                  // Enabled while merely selected: testPrint reopens
                  // the printer first, so it doubles as the
                  // reconnect-and-verify step.
                  onPressed: !state.isBusy ? controller.testPrint : null,
                  icon: state.isPrinting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.receipt_long_outlined),
                  label: Text(state.isPrinting ? 'Mencetak...' : 'Test Print'),
                ),
                if (state.isConnected)
                  OutlinedButton.icon(
                    onPressed: state.isBusy ? null : controller.disconnect,
                    icon: const Icon(Icons.bluetooth_disabled),
                    label: const Text('Putuskan'),
                  ),
                OutlinedButton.icon(
                  onPressed: state.isBusy ? null : controller.changePrinter,
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Ganti Printer'),
                ),
              ],
            ),
            if (!state.isConnected) ...[
              const SizedBox(height: 10),
              Text(
                'Tekan Hubungkan, atau langsung Test Print untuk '
                'menghubungkan ulang lalu mencetak struk uji.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _PairedDevicesCard extends StatelessWidget {
  const _PairedDevicesCard({required this.state, required this.controller});

  final PrinterSettingsState state;
  final PrinterController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Perangkat Ter-pairing',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: state.isBusy ? null : controller.refreshDevices,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Muat Ulang'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (state.isLoadingDevices)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (state.pairedDevices.isEmpty)
            Text(
              'Belum ada perangkat Bluetooth yang ter-pairing.\n\n'
              'Pairing printer terlebih dahulu dari Pengaturan Bluetooth '
              'Android: nyalakan POS80-01, buka Pengaturan > Perangkat '
              'terhubung > Pasangkan perangkat baru, lalu pilih printer '
              'tersebut. Setelah ter-pairing, kembali ke halaman ini dan '
              'tekan Muat Ulang.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            )
          else
            ...state.pairedDevices.map(
              (device) => _DeviceTile(
                device: device,
                state: state,
                onTap: state.isBusy
                    ? null
                    : () => controller.selectAndConnect(device),
              ),
            ),
        ],
      ),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.device,
    required this.state,
    required this.onTap,
  });

  final PrinterDevice device;
  final PrinterSettingsState state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isSelected = state.selectedDevice?.macAddress == device.macAddress;

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        Icons.print_outlined,
        color: isSelected ? colorScheme.primary : colorScheme.onSurfaceVariant,
      ),
      title: Text(
        device.displayName,
        style: TextStyle(
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      subtitle: Text(device.macAddress),
      trailing: isSelected && state.isConnected
          ? const Icon(Icons.check_circle, color: Color(0xFF0F766E))
          : const Icon(Icons.chevron_right),
      selected: isSelected,
      onTap: onTap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      tileColor: isSelected ? AppTheme.orangeSoftTint : null,
    );
  }
}
