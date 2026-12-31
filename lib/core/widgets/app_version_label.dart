import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Mengambil nomor versi (tanpa nomor build) dari isi version.json
/// hasil `flutter build web`, misalnya
/// `{"version":"1.0.1","build_number":"2"}` menjadi `1.0.1`.
///
/// Menerima Map hasil decode JSON maupun String JSON mentah.
/// Mengembalikan null bila isinya tidak bisa dipahami.
String? parseVersionJson(Object? data) {
  try {
    final decoded = data is String ? jsonDecode(data) : data;
    if (decoded is! Map) return null;
    final raw = decoded['version'];
    if (raw is! String) return null;
    final version = raw.split('+').first.trim();
    return version.isEmpty ? null : version;
  } catch (_) {
    return null;
  }
}

/// URL version.json web dengan query cache-buster berbasis waktu.
///
/// Tanpa ini browser bisa menyajikan version.json lama dari cache
/// (Firebase Hosting memberi Cache-Control max-age=3600 secara
/// bawaan), sehingga label versi tetap nomor lama sampai sejam
/// setelah deploy. Query yang selalu berubah memaksa browser
/// mengambil file terbaru; firebase.json juga kini mengirim
/// Cache-Control no-cache untuk /version.json sebagai lapis kedua.
Uri versionJsonUri({Uri? base, DateTime? now}) {
  final resolved = (base ?? Uri.base).resolve('version.json');
  final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  return resolved.replace(queryParameters: {'v': '$stamp'});
}

/// Nomor versi aplikasi yang terpasang/ter-build, tanpa nomor build.
///
/// Di Android ini versionName dari PackageInfo. Di web, version.json
/// diambil langsung dari origin yang sama memakai Dio: jalur plugin web
/// package_info_plus terbukti tidak ikut ter-bundle pada build web
/// Kelvin Toys (bundle live tidak memuat "version.json"), sehingga
/// label versi tidak pernah tampil. Mengembalikan null bila versi
/// tidak bisa dibaca, supaya labelnya cukup disembunyikan tanpa
/// mengganggu halaman. Provider ini bisa di-override di tes.
final appVersionProvider = FutureProvider<String?>((ref) async {
  try {
    if (kIsWeb) {
      try {
        final response = await Dio().getUri<Object?>(
          versionJsonUri(),
          options: Options(responseType: ResponseType.json),
        );
        final version = parseVersionJson(response.data);
        if (version != null) return version;
      } catch (_) {
        // Lanjut ke PackageInfo sebagai cadangan di bawah.
      }
    }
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
  const AppVersionLabel({
    super.key,
    this.textAlign = TextAlign.center,
    this.prominent = false,
    this.color,
  });

  final TextAlign textAlign;

  /// Tampilan lebih tegas untuk splash, tempat nomor versi wajib
  /// terlihat jelas di bawah animasi.
  final bool prominent;

  /// Warna teks khusus, mis. putih di atas latar oren splash.
  final Color? color;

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
              style: prominent
                  ? theme.textTheme.bodyMedium?.copyWith(
                      color: color ?? theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    )
                  : theme.textTheme.bodySmall?.copyWith(
                      color: color ?? theme.colorScheme.onSurfaceVariant,
                    ),
            );
          },
          // Di splash, ruang label versi dipertahankan sejak frame
          // pertama supaya nomor versi tidak muncul terlambat atau
          // menggeser animasi setelah selesai dibaca.
          loading: () => prominent
              ? Text(
                  'Versi …',
                  textAlign: textAlign,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: color ?? theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                )
              : const SizedBox.shrink(),
          error: (_, _) => const SizedBox.shrink(),
        );
  }
}
