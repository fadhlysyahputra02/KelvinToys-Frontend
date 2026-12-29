import 'package:flutter/material.dart';

import '../../../auth/domain/user_account.dart';
import '../../domain/order.dart';

/// Tombol hapus hanya untuk draft, dan hanya untuk sales pemilik draft
/// atau admin utama. Pesanan terkonfirmasi/final/dibatalkan tidak pernah
/// menampilkan tombol hapus; backend tetap menegakkan aturan yang sama.
///
/// Owner boleh kosong pada respons daftar lama: daftar/detail sales
/// sudah dibatasi backend ke pesanan miliknya, jadi tombol tetap tampil
/// untuk akun berakses sales. Bila owner terisi dan bukan akun ini,
/// tombol disembunyikan.
bool canDeleteDraftOrder({required Order order, required UserAccount? user}) {
  if (order.status != OrderStatus.draft || user == null) return false;
  if (user.isAdministrator) return true;
  if (!user.hasSalesAccess) return false;
  final owner = order.owner;
  return owner == null || owner.id == user.id;
}

/// Konfirmasi hapus draft. Mengembalikan true hanya bila pengguna
/// menekan "Hapus Draft"; Batal/tutup dialog tidak menghapus apa pun.
Future<bool> showDeleteDraftOrderDialog(
  BuildContext context, {
  required Order order,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      final colorScheme = Theme.of(context).colorScheme;
      return AlertDialog(
        title: const Text('Hapus Draft Pesanan?'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Nomor draft: ${order.orderNumber}'),
              const SizedBox(height: 4),
              Text('Pelanggan: ${order.displayCustomerName}'),
              const SizedBox(height: 4),
              Text(
                'Total: ${order.formattedTotalAmount}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              const Text(
                'Draft ini akan dihapus permanen dan hold stoknya '
                'dilepas. Tindakan ini tidak bisa dibatalkan.',
              ),
            ],
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Batal'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.error,
                    foregroundColor: colorScheme.onError,
                  ),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Hapus Draft'),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
  return result == true;
}

/// Tombol hapus draft yang sama di daftar dan detail pesanan.
class DeleteDraftOrderButton extends StatelessWidget {
  const DeleteDraftOrderButton({
    required this.onPressed,
    this.isDeleting = false,
    super.key,
  });

  final VoidCallback? onPressed;
  final bool isDeleting;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: colorScheme.error,
        side: BorderSide(color: colorScheme.error),
      ),
      onPressed: isDeleting ? null : onPressed,
      icon: isDeleting
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.delete_outline),
      label: Text(isDeleting ? 'Menghapus...' : 'Hapus Draft'),
    );
  }
}
