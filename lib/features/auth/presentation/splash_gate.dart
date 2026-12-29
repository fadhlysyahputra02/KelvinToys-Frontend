import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Asset GIF animasi logo yang diputar sekali di splash screen.
///
/// File binary-nya diunggah terpisah ke
/// `assets/images/kelvin_toys_splash.gif`; selama file itu belum ada,
/// halaman startup jatuh ke logo statis lewat `errorBuilder`.
const String splashAnimationAssetPath = 'assets/images/kelvin_toys_splash.gif';

/// Durasi penuh animasi splash (91 frame, 3840 ms).
///
/// Router menahan pengguna di halaman startup selama durasi ini,
/// walaupun pemeriksaan sesi selesai lebih dulu, supaya animasi
/// logo selalu terlihat utuh sekali jalan dan tidak berulang.
const Duration splashAnimationDuration = Duration(milliseconds: 3840);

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
