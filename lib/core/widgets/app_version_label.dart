import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Nomor versi aplikasi yang terpasang/ter-build, tanpa nomor build.
///
/// Di Android ini versionName, di web dibaca dari version.json hasil
/// flutter build. Mengembalikan null bila versi tidak bisa dibaca,
/// supaya labelnya cukup disembunyikan tanpa mengganggu halaman.
/// Provider ini bisa di-override di tes.
final appVersionProvider = FutureProvider<String?>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    final version = info.version.split('+').first.trim();
    return version.isEmpty ? null : version;
  } catch (_) {
    return null;
  }
});

/// Label kecil "Versi x.y.z" yang konsisten di halaman login dan
/// Pengaturan. Nomor build tidak pernah ditampilkan.
class AppVersionLabel extends ConsumerWidget {
  const AppVersionLabel({super.key, this.textAlign = TextAlign.center});

  final TextAlign textAlign;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ref
        .watch(appVersionProvider)
        .when(
          data: (version) {
            if (version == null || version.isEmpty) {
              return const SizedBox.shrink();
            }
            return Text(
              'Versi $version',
              textAlign: textAlign,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            );
          },
          loading: () => const SizedBox.shrink(),
          error: (_, _) => const SizedBox.shrink(),
        );
  }
}
