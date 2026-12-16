import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../data/connection_repository.dart';
import 'connection_controller.dart';

class ConnectionPage extends ConsumerWidget {
  const ConnectionPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final connectionState = ref.watch(connectionControllerProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isLoading = connectionState is ConnectionCheckLoading;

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
            centerVertically: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (GoRouter.maybeOf(context)?.canPop() ?? false) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => context.pop(),
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: const Text('Kembali'),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                _HeaderSection(theme: theme, colorScheme: colorScheme),
                const SizedBox(height: 24),
                _ConfigurationCard(config: config),
                const SizedBox(height: 16),
                _ConnectionStatusCard(
                  state: connectionState,
                  isConfigValid: config.isValid,
                  onCheckConnection: () => ref
                      .read(connectionControllerProvider.notifier)
                      .checkConnection(),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: isLoading
                      ? null
                      : () => ref
                            .read(connectionControllerProvider.notifier)
                            .checkConnection(),
                  icon: isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          connectionState is ConnectionCheckFailure
                              ? Icons.refresh
                              : Icons.wifi_tethering,
                        ),
                  label: Text(
                    isLoading
                        ? 'Memeriksa Koneksi...'
                        : connectionState is ConnectionCheckFailure
                        ? 'Coba Lagi'
                        : 'Periksa Koneksi',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderSection extends StatelessWidget {
  const _HeaderSection({required this.theme, required this.colorScheme});

  final ThemeData theme;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Center(
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              gradient: AppTheme.brandGradient,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.primaryOrange.withValues(alpha: 0.25),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: const Icon(
              Icons.storefront_rounded,
              size: 34,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Kelvin Toys',
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          'Aplikasi Kasir & Stok — Pemeriksaan Fondasi Koneksi',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _ConfigurationCard extends StatelessWidget {
  const _ConfigurationCard({required this.config});

  final AppConfig config;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isValid = config.isValid;
    final endpointPreview = isValid
        ? config
              .resolveEndpoint(ApiConnectionRepository.healthEndpoint)
              .toString()
        : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isValid
                      ? Icons.settings_ethernet
                      : Icons.warning_amber_rounded,
                  color: isValid ? colorScheme.primary : colorScheme.error,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Status Konfigurasi',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                _StatusBadge(
                  label: isValid ? 'Terkonfigurasi' : 'Belum Valid',
                  backgroundColor: isValid
                      ? colorScheme.primaryContainer
                      : colorScheme.errorContainer,
                  foregroundColor: isValid
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onErrorContainer,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (isValid) ...[
              Text(
                'API Base URL',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              SelectableText(
                config.baseUri.toString(),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Endpoint Health: $endpointPreview',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ] else
              Text(
                config.validationError ??
                    'API_BASE_URL belum dikonfigurasi dengan benar.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.error,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ConnectionStatusCard extends StatelessWidget {
  const _ConnectionStatusCard({
    required this.state,
    required this.isConfigValid,
    required this.onCheckConnection,
  });

  final ConnectionCheckState state;
  final bool isConfigValid;
  final VoidCallback onCheckConnection;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: switch (state) {
          ConnectionCheckInitial() => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Status Koneksi Backend',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Tekan tombol "Periksa Koneksi" untuk memastikan aplikasi '
                'dapat terhubung ke layanan backend Kelvin Toys.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          ConnectionCheckLoading() => Row(
            children: [
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  'Sedang memeriksa koneksi ke backend...',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
          ConnectionCheckSuccess(:final healthStatus) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.check_circle_rounded, color: colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Backend Berhasil Diakses',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colorScheme.primary,
                      ),
                    ),
                  ),
                  _StatusBadge(
                    label: healthStatus.status.toUpperCase(),
                    backgroundColor: colorScheme.primaryContainer,
                    foregroundColor: colorScheme.onPrimaryContainer,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Layanan: ${healthStatus.service}',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Status: ${healthStatus.status}',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
          ConnectionCheckFailure(:final failure) => _FailureContent(
            failure: failure,
            showRetryHint: isConfigValid,
            onRetry: onCheckConnection,
          ),
        },
      ),
    );
  }
}

class _FailureContent extends StatelessWidget {
  const _FailureContent({
    required this.failure,
    required this.showRetryHint,
    required this.onRetry,
  });

  final ApiFailure failure;
  final bool showRetryHint;
  final VoidCallback onRetry;

  IconData _iconForFailure(ApiFailure failure) {
    return switch (failure) {
      ConfigurationFailure() => Icons.settings_suggest_outlined,
      NetworkConnectionFailure() => Icons.cloud_off_rounded,
      InvalidResponseFormatFailure() => Icons.data_object_rounded,
      _ => Icons.error_outline_rounded,
    };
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(_iconForFailure(failure), color: colorScheme.error),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                failure.title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colorScheme.error,
                ),
              ),
            ),
            _StatusBadge(
              label: _categoryLabel(failure),
              backgroundColor: colorScheme.errorContainer,
              foregroundColor: colorScheme.onErrorContainer,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(failure.message, style: theme.textTheme.bodyMedium),
        if (showRetryHint) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Coba Lagi'),
          ),
        ],
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: foregroundColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
