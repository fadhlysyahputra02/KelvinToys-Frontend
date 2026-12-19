import '../../auth/domain/user_account.dart';

/// Hasil penghapusan akun sales dari backend.
///
/// Ada dua jalur: akun tanpa riwayat dihapus permanen ([deleted]),
/// sedangkan akun yang sudah punya riwayat transaksi/pesanan hanya
/// dinonaktifkan ([deactivated]) agar histori tetap utuh.
class SalesDeleteResult {
  const SalesDeleteResult({
    required this.deleted,
    required this.deactivated,
    required this.hasHistory,
    required this.message,
    this.user,
  });

  final bool deleted;
  final bool deactivated;
  final bool hasHistory;

  /// Pesan bahasa Indonesia dari backend, berbeda untuk tiap jalur.
  final String message;

  /// Snapshot akun yang dihapus/dinonaktifkan, bila dikirim backend.
  final UserAccount? user;

  factory SalesDeleteResult.fromData(Map<String, dynamic> data) {
    final result = data['result'];
    final deleted = data['deleted'] == true || result == 'deleted';
    final deactivated = data['deactivated'] == true || result == 'deactivated';
    final rawMessage = data['message'];
    final message = rawMessage is String && rawMessage.trim().isNotEmpty
        ? rawMessage.trim()
        : deleted
        ? 'Akun sales berhasil dihapus permanen.'
        : 'Akun sales tidak dihapus permanen karena sudah memiliki '
              'riwayat transaksi/pesanan. Akun telah dinonaktifkan dan '
              'seluruh sesi aktifnya dicabut agar riwayat tetap utuh.';

    UserAccount? user;
    final rawUser = data['user'];
    if (rawUser is Map<String, dynamic>) {
      try {
        user = UserAccount.fromJson(rawUser);
      } catch (_) {
        user = null;
      }
    }

    return SalesDeleteResult(
      deleted: deleted,
      deactivated: deactivated,
      hasHistory: data['has_history'] == true,
      message: message,
      user: user,
    );
  }
}
