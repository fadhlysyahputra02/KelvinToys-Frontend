import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Asset GIF splash pilihan Syahputra: anak menangkap koin logo
/// Kelvin Toys, latar transparan, diputar sekali di splash screen.
const String splashAnimationAssetPath =
    'assets/images/kelvin_toys_splash_anak_koin.gif';

/// Lebar maksimum animasi splash di web dan mobile. Sengaja tidak
/// terlalu besar supaya anak + koin tidak mendominasi halaman.
const double splashAnimationMaxSize = 240;

/// Rasio tampil splash: area anak + koin dari frame GIF 768x432
/// (margin transparan kiri/kanan dipangkas tampilan BoxFit.cover,
/// file GIF asli tidak diubah supaya animasi tetap utuh).
const double splashAnimationAspectRatio = 332 / 426;

/// Latar putih splash. GIF berlatar transparan, jadi anak + koin
/// tampil langsung di atas putih tanpa kotak/tepi kontras.
const Color splashBackgroundColor = Color(0xFFFFFFFF);

/// Durasi penuh animasi splash anak menangkap koin logo
/// (71 frame, total 2360 ms; gerbang 2400 ms).
///
/// Router menahan pengguna di halaman startup selama durasi ini,
/// walaupun pemeriksaan sesi selesai lebih dulu, supaya animasi
/// logo selalu terlihat utuh sekali jalan dan tidak berulang.
const Duration splashAnimationDuration = Duration(milliseconds: 2400);

/// Durasi splash yang berlaku; bisa di-override di tes (misalnya
/// [Duration.zero] pada tes lama yang tidak menguji splash).
final splashDurationProvider = Provider<Duration>(
  (ref) => splashAnimationDuration,
);

/// Gerbang splash: `false` selama animasi berjalan, `true` setelah
/// animasi selesai sekali. Sekali `true`, tidak pernah kembali ke
/// `false` dalam satu sesi aplikasi, jadi logout atau pemeriksaan
/// sesi ulang tidak memutar animasi lagi.
class SplashGateNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void markFinished() {
    if (!state) {
      state = true;
    }
  }
}

final splashFinishedProvider = NotifierProvider<SplashGateNotifier, bool>(
  SplashGateNotifier.new,
);
