import 'package:flutter/material.dart';

import '../data/app_update_service.dart';
import '../domain/app_update_manifest.dart';

enum _UpdatePhase { idle, downloading, downloaded, permissionNeeded, error }

/// Update card shown once per session when a newer Android build exists.
///
/// This is a plain widget, NOT a Navigator route: [AppUpdateGate]
/// renders it as an overlay inside the destination page's own widget
/// tree. Every `showDialog` strategy failed on a real device
/// (2026-12-25): the dialog route flashed over the splash and was
/// discarded by the startup navigation chain before the dashboard
/// landed, no matter when it was shown. An overlay in the page tree
/// cannot be discarded that way; it exists exactly while the shell
/// or login page exists.
///
/// Optional updates can be postponed with "Nanti". Mandatory updates
/// (backend flag, or installed version below the minimum supported)
/// have no "Nanti" and cannot be dismissed. Downloading shows a
/// progress bar; the APK is verified (SHA-256) before the Android
/// installer opens, and the user confirms with one tap on Install.
class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({
    super.key,
    required this.result,
    required this.actions,
    required this.onPostpone,
  });

  final AppUpdateCheckResult result;
  final AppUpdateActions actions;

  /// Called when the user taps "Nanti". The gate hides the overlay
  /// and remembers the postponement for the rest of the session.
  final VoidCallback onPostpone;

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  _UpdatePhase _phase = _UpdatePhase.idle;
  double? _progress;
  String? _downloadedPath;
  String? _errorMessage;

  AppUpdateManifest get _manifest => widget.result.manifest;
  bool get _isMandatory => widget.result.isMandatory;
  bool get _isDownloading => _phase == _UpdatePhase.downloading;

  String get _latestLabel {
    final name = _manifest.latestVersionName;
    return name.isEmpty
        ? 'versi ${_manifest.latestVersionCode}'
        : 'versi $name';
  }

  String get _installedLabel {
    final name = widget.result.installed.versionName;
    return name.isEmpty
        ? 'versi ${widget.result.installed.versionCode}'
        : 'versi $name';
  }

  String? get _sizeLabel {
    final size = widget.result.download.sizeBytes;
    if (size == null || size <= 0) return null;
    final mb = size / (1024 * 1024);
    return 'Ukuran unduhan ±${mb.toStringAsFixed(1).replaceAll('.', ',')} MB';
  }

  Future<void> _startDownloadAndInstall() async {
    // Already downloaded and verified: go straight to the installer
    // (e.g. the user cancelled the installer and taps again).
    final existingPath = _downloadedPath;
    if (existingPath != null) {
      await _install(existingPath);
      return;
    }

    if (!await widget.actions.canInstallPackages()) {
      if (!mounted) return;
      setState(() => _phase = _UpdatePhase.permissionNeeded);
      return;
    }

    setState(() {
      _phase = _UpdatePhase.downloading;
      _progress = null;
      _errorMessage = null;
    });
    try {
      final path = await widget.actions.download(
        widget.result,
        onProgress: (progress) {
          if (mounted) setState(() => _progress = progress);
        },
      );
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.downloaded;
        _downloadedPath = path;
        _progress = 1.0;
      });
      await _install(path);
    } on AppUpdateException catch (error) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _errorMessage = error.message;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _errorMessage =
            'Pembaruan gagal diunduh. Periksa koneksi internet lalu '
            'coba lagi.';
      });
    }
  }

  Future<void> _install(String path) async {
    try {
      await widget.actions.install(path);
      // The Android installer is now on top. Keep the dialog (with an
      // "Install" button) underneath in case the user cancels there;
      // a successful install restarts the app on the new version.
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.downloaded;
        _errorMessage = null;
      });
    } on AppUpdateException catch (error) {
      if (!mounted) return;
      setState(() {
        _phase = error.code == 'izin_install_belum_diberikan'
            ? _UpdatePhase.permissionNeeded
            : _UpdatePhase.error;
        _errorMessage = error.message;
      });
    }
  }

  Future<void> _openSettings() async {
    try {
      await widget.actions.openInstallPermissionSettings();
    } on AppUpdateException catch (error) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _errorMessage = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final notes = _manifest.releaseNotes;
    return PopScope(
      // The overlay is not a route; the back button must not pop
      // the page underneath it. "Nanti" is the explicit way out
      // (absent for mandatory updates).
      canPop: false,
      child: AlertDialog(
        icon: const Icon(Icons.system_update_alt_rounded, size: 36),
        title: Text(
          _isMandatory ? 'Pembaruan Wajib Tersedia' : 'Pembaruan Tersedia',
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kelvin Toys $_latestLabel sudah tersedia. '
                  'Versi terpasang saat ini $_installedLabel.',
                ),
                if (_isMandatory) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Pembaruan ini wajib dipasang sebelum aplikasi '
                    'dilanjutkan dipakai.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Catatan rilis',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(notes),
                ],
                if (_sizeLabel != null && _phase == _UpdatePhase.idle) ...[
                  const SizedBox(height: 12),
                  Text(
                    _sizeLabel!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (_isDownloading) ...[
                  const SizedBox(height: 20),
                  LinearProgressIndicator(value: _progress),
                  const SizedBox(height: 8),
                  Text(
                    _progress == null
                        ? 'Mengunduh pembaruan…'
                        : 'Mengunduh pembaruan… '
                              '${(_progress! * 100).round()}%',
                  ),
                ],
                if (_phase == _UpdatePhase.downloaded) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Unduhan selesai dan terverifikasi. Ketuk Install, '
                    'lalu konfirmasi pemasangan di layar Android.',
                  ),
                ],
                if (_phase == _UpdatePhase.permissionNeeded) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Android belum mengizinkan Kelvin Toys memasang '
                    'pembaruan. Ketuk Buka Pengaturan, aktifkan izin '
                    '"Install aplikasi tidak dikenal" untuk Kelvin Toys, '
                    'lalu kembali dan ketuk Lanjutkan.',
                  ),
                ],
                if (_phase == _UpdatePhase.error && _errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _errorMessage!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: _buildActions(context),
      ),
    );
  }

  List<Widget> _buildActions(BuildContext context) {
    if (_isDownloading) {
      return const <Widget>[
        FilledButton(onPressed: null, child: Text('Mengunduh…')),
      ];
    }
    if (_phase == _UpdatePhase.permissionNeeded) {
      return <Widget>[
        if (!_isMandatory)
          TextButton(
            onPressed: widget.onPostpone,
            child: const Text('Nanti'),
          ),
        OutlinedButton(
          onPressed: _openSettings,
          child: const Text('Buka Pengaturan'),
        ),
        FilledButton(
          onPressed: _startDownloadAndInstall,
          child: const Text('Lanjutkan'),
        ),
      ];
    }
    return <Widget>[
      if (!_isMandatory)
        TextButton(
          onPressed: widget.onPostpone,
          child: const Text('Nanti'),
        ),
      FilledButton.icon(
        onPressed: _startDownloadAndInstall,
        icon: Icon(
          _phase == _UpdatePhase.downloaded
              ? Icons.install_mobile_rounded
              : Icons.download_rounded,
        ),
        label: Text(switch (_phase) {
          _UpdatePhase.downloaded => 'Install',
          _UpdatePhase.error => 'Coba Lagi',
          _ => 'Unduh & Install',
        }),
      ),
    ];
  }
}
