import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_version_label.dart';
import '../../../core/widgets/responsive_center_container.dart';
import 'auth_controller.dart';
import 'splash_gate.dart';

/// Halaman startup: splash animasi logo sekali jalan, lalu menunggu
/// pemeriksaan sesi atau menampilkan error restore seperti sebelumnya.
///
/// Timer animasi hanya berjalan sekali per sesi aplikasi. Setelah
/// animasi selesai, gerbang splash terbuka dan router melanjutkan ke
/// halaman masuk atau beranda sesuai hasil pemeriksaan sesi; bila sesi
/// belum selesai diperiksa, latar oren splash dan nomor versi
/// ditampilkan tanpa logo lama, spinner, atau mengulang animasi.
class StartupPage extends ConsumerStatefulWidget {
  const StartupPage({super.key});

  @override
  ConsumerState<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends ConsumerState<StartupPage> {
  Timer? _splashTimer;

  @override
  void initState() {
    super.initState();
    if (!ref.read(splashFinishedProvider)) {
      _splashTimer = Timer(ref.read(splashDurationProvider), () {
        if (mounted) {
          ref.read(splashFinishedProvider.notifier).markFinished();
        }
      });
    }
  }

  @override
  void dispose() {
    _splashTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final splashFinished = ref.watch(splashFinishedProvider);

    if (!splashFinished) {
      return const _SplashAnimationView();
    }

    return switch (authState) {
      AuthRestoreFailed(:final failure) => _RestoreFailedView(
        failureTitle: failure.title,
        failureMessage: failure.message,
      ),
      _ => const _SplashWaitingView(),
    };
  }
}

/// Splash animasi: GIF anak menangkap koin di tengah latar oren
/// yang menyatu dengan GIF, nomor versi tepat di bawahnya, tanpa
/// logo lama, kartu, spinner, atau teks merek ganda (teks merek
/// sudah menjadi bagian dari animasi).
class _SplashAnimationView extends StatelessWidget {
  const _SplashAnimationView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: splashBackgroundColor,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: splashAnimationMaxSize,
                  ),
                  child: AspectRatio(
                    aspectRatio: splashAnimationAspectRatio,
                    child: Image.asset(
                      splashAnimationAssetPath,
                      // Cover memangkas margin transparan kiri/kanan
                      // frame landscape; anak + koin tampil utuh.
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.high,
                      semanticLabel: 'Logo Kelvin Toys',
                      // Asset final wajib ada di repo. Bila gagal
                      // dimuat, tetap oren kosong; jangan tampilkan
                      // logo lama sebelum/sesudah animasi.
                      errorBuilder: (context, error, stackTrace) =>
                          const SizedBox.expand(),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                const AppVersionLabel(prominent: true, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Animasi sudah selesai tetapi sesi masih diperiksa: latar oren
/// splash yang sama,
/// keterangan pemeriksaan, dan nomor versi, tanpa logo lama/spinner
/// dan tanpa mengulang animasi.
class _SplashWaitingView extends StatelessWidget {
  const _SplashWaitingView();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: splashBackgroundColor,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Memeriksa sesi pengguna...',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Colors.white,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              const AppVersionLabel(prominent: true, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

/// UI error restore sesi yang lama, ditampilkan setelah animasi
/// splash selesai.
class _RestoreFailedView extends ConsumerWidget {
  const _RestoreFailedView({
    required this.failureTitle,
    required this.failureMessage,
  });

  final String failureTitle;
  final String failureMessage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[AppTheme.orangeSoftTint, AppTheme.canvasBackground],
            stops: <double>[0.0, 0.4],
          ),
        ),
        child: SafeArea(
          child: ResponsiveCenterContainer(
            maxWidth: 480,
            centerVertically: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Card(
                  elevation: 2,
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Icon(
                          Icons.cloud_off_rounded,
                          size: 48,
                          color: colorScheme.error,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          failureTitle,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.error,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          failureMessage,
                          style: theme.textTheme.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: () => ref
                              .read(authControllerProvider.notifier)
                              .restoreSession(),
                          child: const Text('Coba Lagi'),
                        ),
                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: () => context.push(AppRoutes.connection),
                          icon: const Icon(Icons.settings_ethernet),
                          label: const Text('Periksa Koneksi Backend'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const AppVersionLabel(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
