import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/config/app_config.dart';

/// Menyimpan username terakhir yang berhasil login di perangkat ini,
/// supaya field username halaman login terisi lagi setelah logout
/// maupun saat aplikasi dibuka tanpa sesi.
///
/// Hanya username yang disimpan, tidak pernah password. Kunci dipisah
/// per environment (dev/production) agar keduanya tidak saling menimpa
/// pada perangkat yang sama.
abstract interface class LastUsernameStore {
  Future<String?> readLastUsername();

  Future<void> saveLastUsername(String username);
}

class SecureLastUsernameStore implements LastUsernameStore {
  SecureLastUsernameStore({
    required String envNamespace,
    FlutterSecureStorage? storage,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _key =
           'kelvin_toys_last_username::'
           '${envNamespace.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}';

  final FlutterSecureStorage _storage;
  final String _key;

  @override
  Future<String?> readLastUsername() async {
    final value = await _storage.read(key: _key);
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  @override
  Future<void> saveLastUsername(String username) async {
    final trimmed = username.trim();
    if (trimmed.isEmpty) return;
    await _storage.write(key: _key, value: trimmed);
  }
}

final lastUsernameStoreProvider = Provider<LastUsernameStore>((ref) {
  final config = ref.watch(appConfigProvider);
  return SecureLastUsernameStore(envNamespace: config.envNamespace);
});
