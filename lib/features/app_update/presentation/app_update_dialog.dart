import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

import '../data/app_update_service.dart';
import '../domain/app_update_manifest.dart';

enum _UpdatePhase { idle, downloading, downloaded, permissionNeeded, error }

/// Update card shown once per session when a newer Android build exists.
///
/// This is a plain widget, NOT a Navigator route: [AppUpdateOverlayHost]
/// renders it as a permanent app-level overlay above `GoRouter`'s
/// `Navigator` inside `MaterialApp.router(builder: ...)`. Navigation
/// redirects cannot discard it, and authenticated (`AppShell`) and
/// unauthenticated (`LoginPage`) flows share the exact same host.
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

class _AppUpdateDialogState extends State<AppUpdateDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final Animation<double> _entrance;
  _UpdatePhase _phase = _UpdatePhase.idle;
  double? _progress;
  String? _downloadedPath;
  String? _errorMessage;

  AppUpdateManifest get _manifest => widget.result.manifest;
  bool get _isMandatory => widget.result.isMandatory;
  bool get _isDownloading => _phase == _UpdatePhase.downloading;

  // Bare version numbers only ("1.0.15" → "1.0.16"): the pill captions
  // already say Terpasang/Terbaru, and a "versi " prefix made the number
  // ellipsize ("versi 1.0…") on narrow phones.
  String get _latestLabel {
    final name = _manifest.latestVersionName;
    return name.isEmpty ? '${_manifest.latestVersionCode}' : name;
  }

  String get _installedLabel {
    final name = widget.result.installed.versionName;
    return name.isEmpty ? '${widget.result.installed.versionCode}' : name;
  }

  String? get _sizeLabel {
    final size = widget.result.download.sizeBytes;
    if (size == null || size <= 0) return null;
    final mb = size / (1024 * 1024);
    return 'Ukuran unduhan ±${mb.toStringAsFixed(1).replaceAll('.', ',')} MB';
  }

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    _entrance = CurvedAnimation(
      parent: _entranceController,
      curve: Curves.easeOutCubic,
    );
    _entranceController.forward();
  }

  @override
  void dispose() {
    _entranceController.dispose();
    super.dispose();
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
      // The overlay host renders this card above the Navigator without a
      // Material ancestor, so there is no ambient DefaultTextStyle: any
      // Text whose style omits fontSize would inherit Flutter's giant
      // fallback size. Pin a sane base style for the whole card.
      child: DefaultTextStyle(
        style:
            theme.textTheme.bodyMedium ??
            const TextStyle(fontSize: 14, color: AppTheme.inkText),
        child: FadeTransition(
          opacity: _entrance,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1).animate(_entrance),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white,
                      Color(0xFFFFFBF7),
                      Color(0xFFFFF4EC),
                    ],
                    stops: [0.0, 0.58, 1.0],
                  ),
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: const Color(0xFFF1E0D2)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x33172554),
                      blurRadius: 48,
                      offset: Offset(0, 24),
                    ),
                    BoxShadow(
                      color: Color(0x1F7C2D12),
                      blurRadius: 22,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(32),
                  child: Stack(
                    children: [
                      const Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: SizedBox(
                          height: 5,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Color(0xFFE52C2C),
                                  AppTheme.accentOrange,
                                  Color(0xFF6A95DA),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: -70,
                        right: -54,
                        child: _SoftCircle(
                          size: 170,
                          color: const Color(
                            0xFF6A95DA,
                          ).withValues(alpha: 0.10),
                        ),
                      ),
                      Positioned(
                        bottom: -84,
                        left: -60,
                        child: _SoftCircle(
                          size: 180,
                          color: const Color(
                            0xFFE52C2C,
                          ).withValues(alpha: 0.06),
                        ),
                      ),
                      SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Center(child: _UpdateIconBadge()),
                            const SizedBox(height: 14),
                            Text(
                              _isMandatory
                                  ? 'Pembaruan Wajib Tersedia'
                                  : 'Pembaruan Tersedia',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                                color: AppTheme.inkText,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Versi terbaru Kelvin Toys siap dipasang '
                              'tanpa keluar dari aplikasi.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: AppTheme.mutedText,
                                height: 1.45,
                              ),
                            ),
                            const SizedBox(height: 16),
                            _VersionJourney(
                              installedLabel: _installedLabel,
                              latestLabel: _latestLabel,
                            ),
                            if (_isMandatory) ...[
                              const SizedBox(height: 16),
                              const _StatusBox(
                                icon: Icons.priority_high_rounded,
                                message:
                                    'Pembaruan ini wajib dipasang sebelum '
                                    'aplikasi dilanjutkan dipakai.',
                                foreground: Color(0xFF9A3412),
                                background: Color(0xFFFFEDD5),
                              ),
                            ],
                            if (notes.isNotEmpty) ...[
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: const Color(0xFFF0E2D5),
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x0D7C2D12),
                                      blurRadius: 16,
                                      offset: Offset(0, 7),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 30,
                                          height: 30,
                                          decoration: BoxDecoration(
                                            color: AppTheme.orangeSoftTint,
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            border: Border.all(
                                              color: AppTheme.orangeBorderTint,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.auto_awesome_rounded,
                                            size: 17,
                                            color: AppTheme.deepOrange,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          'Catatan rilis',
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                                fontWeight: FontWeight.w800,
                                                color: AppTheme.inkText,
                                              ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      notes,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: AppTheme.mutedText,
                                            height: 1.5,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (_sizeLabel != null &&
                                _phase == _UpdatePhase.idle) ...[
                              const SizedBox(height: 14),
                              Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEFF4FF),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: const Color(0xFFD7E4FA),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.download_rounded,
                                        size: 15,
                                        color: Color(0xFF1E3A8A),
                                      ),
                                      const SizedBox(width: 7),
                                      Flexible(
                                        child: Text(
                                          _sizeLabel!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: const Color(0xFF1E3A8A),
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                            if (_isDownloading) ...[
                              const SizedBox(height: 20),
                              _DownloadProgress(progress: _progress),
                            ],
                            if (_phase == _UpdatePhase.downloaded) ...[
                              const SizedBox(height: 16),
                              const _StatusBox(
                                icon: Icons.verified_rounded,
                                message:
                                    'Unduhan selesai dan terverifikasi. Ketuk '
                                    'Install, lalu konfirmasi pemasangan di '
                                    'layar Android.',
                                foreground: Color(0xFF0F766E),
                                background: Color(0xFFCCFBF1),
                              ),
                            ],
                            if (_phase == _UpdatePhase.permissionNeeded) ...[
                              const SizedBox(height: 16),
                              const _StatusBox(
                                icon: Icons.admin_panel_settings_rounded,
                                message:
                                    'Android belum mengizinkan Kelvin Toys '
                                    'memasang pembaruan. Ketuk Buka Pengaturan, '
                                    'aktifkan izin "Install aplikasi tidak '
                                    'dikenal" untuk Kelvin Toys, lalu kembali '
                                    'dan ketuk Lanjutkan.',
                                foreground: Color(0xFF1E3A8A),
                                background: Color(0xFFDBEAFE),
                              ),
                            ],
                            if (_phase == _UpdatePhase.error &&
                                _errorMessage != null) ...[
                              const SizedBox(height: 16),
                              _StatusBox(
                                icon: Icons.error_outline_rounded,
                                message: _errorMessage!,
                                foreground: theme.colorScheme.error,
                                background: theme.colorScheme.errorContainer,
                              ),
                            ],
                            const SizedBox(height: 22),
                            _buildActions(context),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _primaryButton({
    required VoidCallback? onPressed,
    required IconData icon,
    required String label,
  }) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFE52C2C), AppTheme.primaryOrange],
        ),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
        boxShadow: onPressed == null
            ? null
            : const [
                BoxShadow(
                  color: Color(0x3DE52C2C),
                  blurRadius: 22,
                  offset: Offset(0, 11),
                ),
                BoxShadow(
                  color: Color(0x1FEA580C),
                  blurRadius: 9,
                  offset: Offset(0, 4),
                ),
              ],
      ),
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 19),
        label: Text(label),
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          disabledForegroundColor: Colors.white70,
          shadowColor: Colors.transparent,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(17),
          ),
          textStyle: const TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.15,
          ),
        ),
      ),
    );
  }

  Widget _secondaryButton({
    required VoidCallback onPressed,
    required String label,
    IconData? icon,
  }) {
    final style = OutlinedButton.styleFrom(
      backgroundColor: Colors.white.withValues(alpha: 0.82),
      foregroundColor: AppTheme.mutedText,
      minimumSize: const Size.fromHeight(52),
      side: const BorderSide(color: Color(0xFFE7D8CB)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    );
    return icon == null
        ? OutlinedButton(onPressed: onPressed, style: style, child: Text(label))
        : OutlinedButton.icon(
            onPressed: onPressed,
            style: style,
            icon: Icon(icon, size: 18),
            label: Text(label),
          );
  }

  Widget _buildActions(BuildContext context) {
    if (_isDownloading) {
      return _primaryButton(
        onPressed: null,
        icon: Icons.downloading_rounded,
        label: 'Mengunduh…',
      );
    }
    if (_phase == _UpdatePhase.permissionNeeded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _secondaryButton(
                  onPressed: _openSettings,
                  icon: Icons.settings_rounded,
                  label: 'Buka Pengaturan',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _primaryButton(
                  onPressed: _startDownloadAndInstall,
                  icon: Icons.arrow_forward_rounded,
                  label: 'Lanjutkan',
                ),
              ),
            ],
          ),
          if (!_isMandatory) ...[
            const SizedBox(height: 10),
            TextButton(
              onPressed: widget.onPostpone,
              child: const Text('Nanti'),
            ),
          ],
        ],
      );
    }
    final primary = _primaryButton(
      onPressed: _startDownloadAndInstall,
      icon: _phase == _UpdatePhase.downloaded
          ? Icons.install_mobile_rounded
          : Icons.download_rounded,
      label: switch (_phase) {
        _UpdatePhase.downloaded => 'Install',
        _UpdatePhase.error => 'Coba Lagi',
        _ => 'Unduh & Install',
      },
    );
    if (_isMandatory) return primary;
    return Row(
      children: [
        Expanded(
          child: _secondaryButton(onPressed: widget.onPostpone, label: 'Nanti'),
        ),
        const SizedBox(width: 12),
        Expanded(flex: 2, child: primary),
      ],
    );
  }
}

class _SoftCircle extends StatelessWidget {
  const _SoftCircle({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _UpdateIconBadge extends StatelessWidget {
  const _UpdateIconBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE52C2C), AppTheme.primaryOrange],
        ),
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: Colors.white.withValues(alpha: 0.45)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x40E52C2C),
            blurRadius: 26,
            offset: Offset(0, 13),
          ),
          BoxShadow(
            color: Color(0x1F1E3A8A),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: -18,
            right: -14,
            child: _SoftCircle(
              size: 52,
              color: Colors.white.withValues(alpha: 0.16),
            ),
          ),
          const Center(
            child: Icon(
              Icons.system_update_alt_rounded,
              size: 32,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _VersionJourney extends StatelessWidget {
  const _VersionJourney({
    required this.installedLabel,
    required this.latestLabel,
  });

  final String installedLabel;
  final String latestLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.76),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFF0E2D5)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D7C2D12),
            blurRadius: 16,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: _VersionPill(
              caption: 'Terpasang',
              label: installedLabel,
              highlighted: false,
            ),
          ),
          Container(
            width: 34,
            height: 34,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFE52C2C), AppTheme.primaryOrange],
              ),
              shape: BoxShape.circle,
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33E52C2C),
                  blurRadius: 13,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: const Icon(
              Icons.arrow_forward_rounded,
              size: 18,
              color: Colors.white,
            ),
          ),
          Expanded(
            child: _VersionPill(
              caption: 'Terbaru',
              label: latestLabel,
              highlighted: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _VersionPill extends StatelessWidget {
  const _VersionPill({
    required this.caption,
    required this.label,
    required this.highlighted,
  });

  final String caption;
  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        gradient: highlighted
            ? const LinearGradient(
                colors: [Color(0xFFFFF1E6), Color(0xFFFFE4D1)],
              )
            : null,
        color: highlighted ? null : const Color(0xFFFAF8F6),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: highlighted
              ? AppTheme.orangeBorderTint
              : const Color(0xFFECE5DE),
        ),
      ),
      child: Column(
        children: [
          Text(
            caption,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
              color: highlighted
                  ? AppTheme.deepOrange
                  : AppTheme.mutedText.withValues(alpha: 0.8),
            ),
          ),
          const SizedBox(height: 3),
          // Full version number, never ellipsized: shrink to fit instead.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: highlighted ? AppTheme.deepOrange : AppTheme.inkText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBox extends StatelessWidget {
  const _StatusBox({
    required this.icon,
    required this.message,
    required this.foreground,
    required this.background,
  });

  final IconData icon;
  final String message;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: background.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: foreground.withValues(alpha: 0.20)),
        boxShadow: [
          BoxShadow(
            color: foreground.withValues(alpha: 0.10),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: foreground.withValues(alpha: 0.16)),
            ),
            child: Icon(icon, size: 19, color: foreground),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: foreground,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DownloadProgress extends StatelessWidget {
  const _DownloadProgress({required this.progress});

  final double? progress;

  @override
  Widget build(BuildContext context) {
    final percent = progress == null ? null : (progress! * 100).round();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.76),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFF0E2D5)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D7C2D12),
            blurRadius: 16,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.downloading_rounded,
                size: 19,
                color: AppTheme.deepOrange,
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Text(
                  'Mengunduh pembaruan…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.inkText,
                  ),
                ),
              ),
              if (percent != null) ...[
                const SizedBox(width: 10),
                Text(
                  '$percent%',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.deepOrange,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 13),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 10,
              backgroundColor: const Color(0xFFF3E7DB),
              valueColor: const AlwaysStoppedAnimation<Color>(
                AppTheme.primaryOrange,
              ),
            ),
          ),
          const SizedBox(height: 9),
          Text(
            'File akan diverifikasi sebelum installer Android dibuka.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppTheme.mutedText,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
