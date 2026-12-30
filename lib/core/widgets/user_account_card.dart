import 'package:flutter/material.dart';

import '../../features/auth/domain/user_account.dart';
import 'status_badge.dart';

/// Card akun pengguna bersama untuk daftar akun karyawan, supaya list
/// selaras persis: avatar, nama, username, badge status, label akses,
/// dan tombol aksi yang sama.
class UserAccountCard extends StatelessWidget {
  const UserAccountCard({
    required this.account,
    required this.isBusy,
    required this.onEditName,
    required this.onToggleStatus,
    required this.onResetPassword,
    required this.onDelete,
    this.onResetLogin,
    this.editLabel = 'Ubah Nama',
    this.showAccesses = false,
    super.key,
  });

  final UserAccount account;
  final bool isBusy;
  final VoidCallback onEditName;
  final VoidCallback onToggleStatus;
  final VoidCallback onResetPassword;
  final VoidCallback onDelete;

  /// Aksi Reset Login (reset session login karyawan). Opsional:
  /// hanya halaman Akun Karyawan yang menampilkannya, dan tidak
  /// untuk akun admin utama sendiri.
  final VoidCallback? onResetLogin;

  /// Label tombol ubah; halaman Akun Karyawan memakai `Ubah Akun`
  /// karena formnya juga mengubah gabungan akses.
  final String editLabel;

  /// Tampilkan chip label akses (Sales/Admin Gudang) dan nama
  /// gudang luar yang terikat, untuk akun multi-akses.
  final bool showAccesses;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: account.isActive
                      ? colorScheme.surfaceContainerLow
                      : colorScheme.surfaceContainerHighest,
                  child: Icon(
                    Icons.person_outline,
                    color: account.isActive
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Username: ${account.username}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                account.isActive
                    ? StatusBadge.active(colorScheme)
                    : StatusBadge.inactive(colorScheme),
              ],
            ),
            if (showAccesses) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final access in UserAccess.values)
                    if (account.accesses.contains(access))
                      StatusBadge(
                        label: access.displayLabel,
                        icon: switch (access) {
                          UserAccess.sales => Icons.badge_outlined,
                          UserAccess.warehouseAdmin => Icons.warehouse_outlined,
                        },
                        backgroundColor: colorScheme.surfaceContainerLow,
                        foregroundColor: colorScheme.onSurface,
                        borderColor: colorScheme.outlineVariant,
                      ),
                  if (account.isUnboundWarehouseAdmin)
                    StatusBadge(
                      label: 'Belum terikat gudang luar',
                      icon: Icons.link_off_outlined,
                      backgroundColor: colorScheme.errorContainer,
                      foregroundColor: colorScheme.onErrorContainer,
                      borderColor: colorScheme.error.withValues(alpha: 0.35),
                    ),
                  if (account.hasWarehouseAdminAccess &&
                      account.stockLocationName != null)
                    StatusBadge(
                      label: 'Gudang Luar ${account.stockLocationName}',
                      icon: Icons.location_on_outlined,
                      backgroundColor: colorScheme.primaryContainer.withValues(
                        alpha: 0.55,
                      ),
                      foregroundColor: colorScheme.onPrimaryContainer,
                      borderColor: colorScheme.primary.withValues(alpha: 0.35),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 12),
            _UserAccountActions(
              account: account,
              isBusy: isBusy,
              editLabel: editLabel,
              onEditName: onEditName,
              onToggleStatus: onToggleStatus,
              onResetPassword: onResetPassword,
              onResetLogin: onResetLogin,
              onDelete: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

/// Area aksi card akun: grid tombol sama lebar dan sama tinggi yang
/// tepinya sejajar penuh dengan isi card. Card sempit (mobile) memakai
/// grid 2 kolom (4 aksi menjadi 2x2; 5 aksi dengan Reset Login
/// menjadi 2+2 lalu Hapus selebar penuh di baris terakhir), card
/// lebar (web) satu baris semua tombol. Jumlah kolom ditentukan dari
/// lebar card aktual, bukan lebar layar.
class _UserAccountActions extends StatelessWidget {
  const _UserAccountActions({
    required this.account,
    required this.isBusy,
    required this.editLabel,
    required this.onEditName,
    required this.onToggleStatus,
    required this.onResetPassword,
    required this.onResetLogin,
    required this.onDelete,
  });

  final UserAccount account;
  final bool isBusy;
  final String editLabel;
  final VoidCallback onEditName;
  final VoidCallback onToggleStatus;
  final VoidCallback onResetPassword;
  final VoidCallback? onResetLogin;
  final VoidCallback onDelete;

  static const double _gap = 10;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final actions = <_UserAccountAction>[
      _UserAccountAction(
        key: const ValueKey('user-account-action-edit'),
        icon: Icons.edit_outlined,
        label: editLabel,
        onPressed: isBusy ? null : onEditName,
        backgroundColor: colorScheme.surfaceContainerLow,
        foregroundColor: colorScheme.onSurface,
        borderColor: colorScheme.outlineVariant,
      ),
      _UserAccountAction(
        key: const ValueKey('user-account-action-toggle'),
        icon: account.isActive
            ? Icons.person_off_outlined
            : Icons.person_outline,
        label: account.isActive ? 'Nonaktifkan' : 'Aktifkan',
        onPressed: isBusy ? null : onToggleStatus,
        backgroundColor: account.isActive
            ? colorScheme.primaryContainer.withValues(alpha: 0.55)
            : colorScheme.tertiaryContainer.withValues(alpha: 0.65),
        foregroundColor: account.isActive
            ? colorScheme.onPrimaryContainer
            : colorScheme.onTertiaryContainer,
        borderColor: account.isActive
            ? colorScheme.primary.withValues(alpha: 0.35)
            : colorScheme.tertiary.withValues(alpha: 0.35),
      ),
      _UserAccountAction(
        key: const ValueKey('user-account-action-reset'),
        icon: Icons.lock_reset,
        label: 'Reset Password',
        onPressed: isBusy ? null : onResetPassword,
        backgroundColor: colorScheme.surfaceContainerLow,
        foregroundColor: colorScheme.onSurface,
        borderColor: colorScheme.outlineVariant,
      ),
      if (onResetLogin != null)
        _UserAccountAction(
          key: const ValueKey('user-account-action-reset-login'),
          icon: Icons.logout_outlined,
          label: 'Reset Login',
          onPressed: isBusy ? null : onResetLogin,
          backgroundColor: colorScheme.surfaceContainerLow,
          foregroundColor: colorScheme.onSurface,
          borderColor: colorScheme.outlineVariant,
        ),
      _UserAccountAction(
        key: const ValueKey('user-account-action-delete'),
        icon: Icons.delete_outline,
        label: 'Hapus',
        onPressed: isBusy ? null : onDelete,
        backgroundColor: colorScheme.errorContainer.withValues(alpha: 0.55),
        foregroundColor: colorScheme.error,
        borderColor: colorScheme.error.withValues(alpha: 0.35),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        // Satu baris semua tombol hanya bila tiap tombol masih cukup
        // lebar untuk label terpanjang ("Reset Password") tanpa
        // terjepit: 4 tombol mulai 640px, 5 tombol (dengan Reset
        // Login) mulai 800px. Di bawah itu grid 2 kolom; sisa satu
        // tombol di baris terakhir (Hapus) selebar penuh sejajar tepi.
        final oneRowMinWidth = actions.length > 4 ? 800.0 : 640.0;
        final columns = constraints.maxWidth >= oneRowMinWidth
            ? actions.length
            : 2;
        final rows = <Widget>[];
        for (var start = 0; start < actions.length; start += columns) {
          final rowActions = actions.skip(start).take(columns).toList();
          if (rows.isNotEmpty) rows.add(const SizedBox(height: _gap));
          rows.add(
            Row(
              children: [
                for (var i = 0; i < rowActions.length; i++) ...[
                  if (i > 0) const SizedBox(width: _gap),
                  Expanded(child: _UserAccountActionButton(rowActions[i])),
                ],
              ],
            ),
          );
        }
        return Column(children: rows);
      },
    );
  }
}

class _UserAccountAction {
  const _UserAccountAction({
    required this.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.borderColor,
  });

  final ValueKey<String> key;
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color borderColor;
}

class _UserAccountActionButton extends StatelessWidget {
  const _UserAccountActionButton(this.action);

  final _UserAccountAction action;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return OutlinedButton.icon(
      key: action.key,
      onPressed: action.onPressed,
      icon: Icon(action.icon, size: 17),
      // Label selalu satu baris utuh; pada card sangat sempit label
      // mengecil halus alih-alih terpotong.
      label: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(action.label, maxLines: 1, softWrap: false),
      ),
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 10),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.5)
              : action.backgroundColor,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? colorScheme.onSurface.withValues(alpha: 0.38)
              : action.foregroundColor,
        ),
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.disabled)
                ? colorScheme.outlineVariant.withValues(alpha: 0.6)
                : action.borderColor,
          ),
        ),
        overlayColor: WidgetStatePropertyAll(
          action.foregroundColor.withValues(alpha: 0.08),
        ),
      ),
    );
  }
}

/// Bar pagination bersama list akun pengguna (Sales dan Gudang).
class UserAccountPaginationBar extends StatelessWidget {
  const UserAccountPaginationBar({
    required this.currentPage,
    required this.lastPage,
    required this.total,
    required this.hasPreviousPage,
    required this.hasNextPage,
    required this.isLoading,
    required this.onPrevious,
    required this.onNext,
    super.key,
  });

  final int currentPage;
  final int lastPage;
  final int total;
  final bool hasPreviousPage;
  final bool hasNextPage;
  final bool isLoading;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Halaman $currentPage dari $lastPage ($total akun)'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: !isLoading && hasPreviousPage ? onPrevious : null,
                  child: const Text('Sebelumnya'),
                ),
                OutlinedButton(
                  onPressed: !isLoading && hasNextPage ? onNext : null,
                  child: const Text('Berikutnya'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Keadaan memuat bersama list akun pengguna (Sales dan Gudang).
class UserAccountListLoading extends StatelessWidget {
  const UserAccountListLoading({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              Text(message),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keadaan error bersama list akun pengguna (Sales dan Gudang).
class UserAccountListError extends StatelessWidget {
  const UserAccountListError({
    required this.title,
    required this.message,
    required this.onRetry,
    super.key,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 40,
              color: colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: colorScheme.error,
              ),
            ),
            const SizedBox(height: 6),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Coba Lagi')),
          ],
        ),
      ),
    );
  }
}
