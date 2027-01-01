import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../data/connection_repository.dart';
import 'connection_controller.dart';

/// Halaman Periksa Koneksi versi radar status.
///
/// Layar utama hanya menampilkan kesimpulan yang jujur dari health
/// endpoint (Aplikasi → Server → Layanan API). Alamat API, endpoint,
/// dan rincian kegagalan disembunyikan di "Detail teknis".
class ConnectionPage extends ConsumerStatefulWidget {
  const ConnectionPage({super.key});

  @override
  ConsumerState<ConnectionPage> createState() => _ConnectionPageState();
}

class _ConnectionPageState extends ConsumerState<ConnectionPage> {
  bool _showDetail = false;

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final state = ref.watch(connectionControllerProvider);
    final theme = Theme.of(context);
    final isLoading = state is ConnectionCheckLoading;
    final isSuccess = state is ConnectionCheckSuccess;
    final isFailure = state is ConnectionCheckFailure;
    final canPop = GoRouter.maybeOf(context)?.canPop() ?? false;
    final isDev =
        config.envNamespace == 'development' ||
        (config.baseUri?.host.startsWith('dev-') ?? false);

    final headline = switch (state) {
      ConnectionCheckInitial() => 'Belum Diperiksa',
      ConnectionCheckLoading() => 'Memeriksa Koneksi',
      ConnectionCheckSuccess() => 'Koneksi Sehat',
      ConnectionCheckFailure() => 'Koneksi Bermasalah',
    };
    final subtitle = switch (state) {
      ConnectionCheckInitial() =>
        'Tekan tombol di bawah untuk memeriksa koneksi ke server.',
      ConnectionCheckLoading() => 'Menghubungi server Kelvin Toys...',
      ConnectionCheckSuccess() => 'Semua layanan siap dipakai',
      ConnectionCheckFailure(:final failure) => failure.message,
    };

    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: <Color>[
              Color(0xFFFFE8D6),
              AppTheme.orangeSoftTint,
              AppTheme.canvasBackground,
            ],
            stops: <double>[0.0, 0.45, 1.0],
          ),
        ),
        child: SafeArea(
          child: ResponsiveCenterContainer(
            maxWidth: 560,
            centerVertically: true,
            onRefresh: () => ref
                .read(connectionControllerProvider.notifier)
                .checkConnection(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 48,
                      child: canPop
                          ? IconButton(
                              tooltip: 'Kembali',
                              onPressed: () => context.pop(),
                              icon: const Icon(Icons.arrow_back_ios_new_rounded),
                            )
                          : null,
                    ),
                    Expanded(
                      child: Text(
                        'Periksa Koneksi',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 48,
                      child: isDev
                          ? Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.orangeSoftPill,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'DEV',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: const Color(0xFFC2410C),
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            )
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Center(
                  child: _RadarStatus(
                    isLoading: isLoading,
                    isFailure: isFailure,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  headline,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: isFailure
                        ? theme.colorScheme.error
                        : const Color(0xFF111827),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                _StatusRows(state: state, config: config),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: isLoading
                      ? null
                      : () => ref
                            .read(connectionControllerProvider.notifier)
                            .checkConnection(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(58),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: isLoading
                      ? const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: Colors.white,
                              ),
                            ),
                            SizedBox(width: 12),
                            Text('Memeriksa Koneksi...'),
                          ],
                        )
                      : Text(
                          isSuccess
                              ? 'Periksa Lagi'
                              : isFailure
                              ? 'Coba Lagi'
                              : 'Periksa Koneksi',
                        ),
                ),
                const SizedBox(height: 8),
                Center(
                  child: TextButton(
                    onPressed: () =>
                        setState(() => _showDetail = !_showDetail),
                    child: Text(
                      _showDetail
                          ? 'Sembunyikan detail teknis'
                          : 'Detail teknis',
                    ),
                  ),
                ),
                AnimatedCrossFade(
                  duration: const Duration(milliseconds: 220),
                  crossFadeState: _showDetail
                      ? CrossFadeState.showSecond
                      : CrossFadeState.showFirst,
                  firstChild: const SizedBox(width: double.infinity),
                  secondChild: _TechnicalDetail(config: config, state: state),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Radar oren berdenyut dengan logo asli Kelvin Toys utuh di tengah.
class _RadarStatus extends StatefulWidget {
  const _RadarStatus({required this.isLoading, required this.isFailure});

  final bool isLoading;
  final bool isFailure;

  @override
  State<_RadarStatus> createState() => _RadarStatusState();
}

class _RadarStatusState extends State<_RadarStatus>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant _RadarStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isLoading != widget.isLoading ||
        oldWidget.isFailure != widget.isFailure) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (widget.isLoading) {
      _controller.repeat();
    } else {
      // Denyut beberapa putaran lalu berhenti supaya halaman tenang
      // (dan pumpAndSettle di tes tidak menggantung).
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final size = math.min(262.0, width * 0.72);
    final color = widget.isFailure
        ? Theme.of(context).colorScheme.error
        : AppTheme.primaryOrange;
    return SizedBox(
      width: size,
      height: size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = _controller.value;
          final pulse = 1 + 0.025 * math.sin(t * math.pi * 4);
          return Stack(
            alignment: Alignment.center,
            children: [
              Transform.scale(
                scale: pulse,
                child: CustomPaint(
                  size: Size.square(size),
                  painter: _RadarPainter(progress: t, color: color),
                ),
              ),
              child!,
            ],
          );
        },
        child: Container(
          width: size * 0.52,
          height: size * 0.52,
          padding: EdgeInsets.all(size * 0.045),
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: AppTheme.orangeBorderTint),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.18),
                blurRadius: 28,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Image.asset(
            BrandLogo.assetPath,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            semanticLabel: 'Logo Kelvin Toys',
          ),
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  const _RadarPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.width / 2 - 4;

    // Sapuan radar berputar.
    final sweepPaint = Paint()
      ..shader = SweepGradient(
        colors: [
          color.withValues(alpha: 0.0),
          color.withValues(alpha: 0.20),
          color.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.12, 0.22],
        transform: GradientRotation(progress * math.pi * 2),
      ).createShader(Rect.fromCircle(center: center, radius: maxRadius));
    canvas.drawCircle(center, maxRadius, sweepPaint);

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = color.withValues(alpha: 0.75);
    for (final fraction in const [1.0, 0.8, 0.62]) {
      canvas.drawCircle(center, maxRadius * fraction, ringPaint);
    }

    final dotPaint = Paint()..color = color;
    for (var i = 0; i < 8; i++) {
      final angle = i * math.pi / 4 - math.pi / 2;
      canvas.drawCircle(
        center +
            Offset(math.cos(angle), math.sin(angle)) * maxRadius,
        4,
        dotPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

enum _RowStatus { ok, pending, bad }

class _StatusRows extends StatelessWidget {
  const _StatusRows({required this.state, required this.config});

  final ConnectionCheckState state;
  final AppConfig config;

  @override
  Widget build(BuildContext context) {
    final (appStatus, appLabel) = config.isValid
        ? (_RowStatus.ok, 'Siap')
        : (_RowStatus.bad, 'Belum Valid');

    final (serverStatus, serverLabel) = switch (state) {
      ConnectionCheckInitial() => (_RowStatus.pending, 'Belum Diperiksa'),
      ConnectionCheckLoading() => (_RowStatus.pending, 'Memeriksa...'),
      ConnectionCheckSuccess() => (_RowStatus.ok, 'Terhubung'),
      ConnectionCheckFailure(:final failure) => switch (failure) {
        NetworkConnectionFailure() => (_RowStatus.bad, 'Tidak Terjangkau'),
        ConfigurationFailure() => (_RowStatus.bad, 'Belum Valid'),
        // Server menjawab, jadi server terhubung; layanannya yang bermasalah.
        _ => (_RowStatus.ok, 'Terhubung'),
      },
    };

    final (apiStatus, apiLabel) = switch (state) {
      ConnectionCheckInitial() => (_RowStatus.pending, 'Belum Diperiksa'),
      ConnectionCheckLoading() => (_RowStatus.pending, 'Memeriksa...'),
      ConnectionCheckSuccess() => (_RowStatus.ok, 'Sehat'),
      ConnectionCheckFailure() => (_RowStatus.bad, 'Bermasalah'),
    };

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.orangeBorderTint),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        children: [
          _StatusRow(label: 'Aplikasi', status: appStatus, value: appLabel),
          const Divider(height: 1),
          _StatusRow(label: 'Server', status: serverStatus, value: serverLabel),
          const Divider(height: 1),
          _StatusRow(label: 'Layanan API', status: apiStatus, value: apiLabel),
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.label,
    required this.status,
    required this.value,
  });

  final String label;
  final _RowStatus status;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, iconColor, bgColor, valueColor) = switch (status) {
      _RowStatus.ok => (
        Icons.check_rounded,
        const Color(0xFF16A34A),
        const Color(0xFFDCFCE7),
        const Color(0xFF16A34A),
      ),
      _RowStatus.pending => (
        Icons.schedule_rounded,
        const Color(0xFFB45309),
        const Color(0xFFFEF3C7),
        const Color(0xFFB45309),
      ),
      _RowStatus.bad => (
        Icons.close_rounded,
        theme.colorScheme.error,
        theme.colorScheme.errorContainer,
        theme.colorScheme.error,
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: bgColor, shape: BoxShape.circle),
            child: Icon(icon, size: 20, color: iconColor),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            value,
            style: theme.textTheme.bodyLarge?.copyWith(color: valueColor),
          ),
        ],
      ),
    );
  }
}

class _TechnicalDetail extends StatelessWidget {
  const _TechnicalDetail({required this.config, required this.state});

  final AppConfig config;
  final ConnectionCheckState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final endpoint = config.isValid
        ? config
              .resolveEndpoint(ApiConnectionRepository.healthEndpoint)
              .toString()
        : null;

    final lines = <(String, String)>[
      (
        'Status Konfigurasi',
        config.isValid ? 'Terkonfigurasi' : 'Belum Valid',
      ),
      if (config.isValid) ...[
        ('API Base URL', config.baseUri.toString()),
        ('Endpoint Health', endpoint ?? '-'),
      ] else
        (
          'Kesalahan Konfigurasi',
          config.validationError ??
              'API_BASE_URL belum dikonfigurasi dengan benar.',
        ),
      if (state case ConnectionCheckSuccess(:final healthStatus)) ...[
        ('Layanan', healthStatus.service),
        ('Status', healthStatus.status),
      ],
      if (state case ConnectionCheckFailure(:final failure)) ...[
        ('Kategori', _categoryLabel(failure)),
        ('Pesan', failure.message),
      ],
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.subtleBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (label, value) in lines) ...[
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
            SelectableText(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  String _categoryLabel(ApiFailure failure) {
    return switch (failure) {
      ConfigurationFailure() => 'Konfigurasi',
      NetworkConnectionFailure(:final isTimeout) =>
        isTimeout ? 'Timeout' : 'Jaringan',
      ServerErrorFailure(:final statusCode) => 'HTTP $statusCode',
      HttpResponseFailure(:final statusCode) =>
        statusCode != null ? 'HTTP $statusCode' : 'HTTP Error',
      InvalidResponseFormatFailure() => 'Format Data',
      _ => 'Respons Server',
    };
  }
}
