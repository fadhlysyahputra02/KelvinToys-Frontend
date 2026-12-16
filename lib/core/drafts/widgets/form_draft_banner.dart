import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../features/auth/presentation/auth_controller.dart';
import '../../network/connection_status.dart';
import '../../recovery/recovery_repository.dart';
import '../../widgets/status_badge.dart';
import '../form_draft_coordinator.dart';
import '../local_draft_manager.dart';
import '../local_draft_record.dart';

String formatShortTime(DateTime dt) {
  final h = dt.hour.toString().padLeft(2, '0');
  final m = dt.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

/// Reusable banner displaying local autosave status, offline draft safety,
/// storage quota/availability warnings, restore prompt ("Lanjutkan isian" /
/// "Buang isian"), server snapshot changes, and ambiguous outcome recovery.
class FormDraftBanner extends ConsumerWidget {
  const FormDraftBanner({
    required this.coordinator,
    required this.onRestoreDraft,
    this.onDiscardDraft,
    this.onReloadOtherTabDraft,
    this.onOpenVerifiedResult,
    this.onRetryWithSameKey,
    this.onCheckManualResult,
    this.serverSavedLabel,
    super.key,
  });

  final FormDraftCoordinator coordinator;
  final void Function(LocalDraftRecord record) onRestoreDraft;
  final VoidCallback? onDiscardDraft;
  final void Function(LocalDraftRecord record)? onReloadOtherTabDraft;
  final void Function(RecoveryLookupResult result)? onOpenVerifiedResult;
  final VoidCallback? onRetryWithSameKey;
  final VoidCallback? onCheckManualResult;
  final String? serverSavedLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connection = ref.watch(connectionStatusProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListenableBuilder(
      listenable: coordinator,
      builder: (context, _) {
        final awaitingRestore =
            coordinator.awaitingUserRestoreChoice &&
            coordinator.recoverablePromptRecord != null;
        final pendingOp = coordinator.pendingOperation;
        final showSaveFailed =
            coordinator.saveIndicator == LocalSaveIndicator.failed ||
            coordinator.isRevisionConflict;
        final showDrift = coordinator.serverDriftWarnings.isNotEmpty;
        final showPending =
            pendingOp != null &&
            (pendingOp.status == PendingOperationStatus.ambiguous ||
                pendingOp.status == PendingOperationStatus.unknown ||
                pendingOp.status == PendingOperationStatus.resourceDeleted ||
                pendingOp.status == PendingOperationStatus.expired ||
                pendingOp.status == PendingOperationStatus.succeededVerified);

        final hasContent =
            showSaveFailed || awaitingRestore || showDrift || showPending;

        if (!hasContent) {
          return const SizedBox.shrink();
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showSaveFailed) ...[
              _AlertPanel(
                icon: Icons.warning_amber_rounded,
                backgroundColor: colorScheme.errorContainer,
                foregroundColor: colorScheme.onErrorContainer,
                message: coordinator.isRevisionConflict
                    ? 'Isian ini diubah pada tab lain dengan versi lebih baru. Pilih Muat Draft Tab Lain atau Timpa dari Tab Ini.'
                    : 'Isian belum tersimpan di perangkat. Jangan tutup halaman.',
                details: coordinator.saveErrorMessage,
                actions: coordinator.isRevisionConflict
                    ? [
                        OutlinedButton(
                          onPressed: () async {
                            final latest = await coordinator
                                .reloadNewestFromOtherTab();
                            if (latest != null) {
                              onReloadOtherTabDraft?.call(latest);
                            }
                          },
                          child: const Text('Muat Draft Tab Lain'),
                        ),
                        FilledButton(
                          onPressed: () => coordinator.flushSaveNow(
                            allowOverwriteConflict: true,
                          ),
                          child: const Text('Timpa dari Tab Ini'),
                        ),
                      ]
                    : [
                        FilledButton.icon(
                          onPressed: () => coordinator.flushSaveNow(),
                          icon: const Icon(Icons.save_alt, size: 18),
                          label: const Text('Coba simpan kembali'),
                        ),
                      ],
              ),
            ],

            if (awaitingRestore) ...[
              if (showSaveFailed) const SizedBox(height: 8),
              _RestoreDraftCard(
                record: coordinator.recoverablePromptRecord!,
                onRestore: () {
                  final rec = coordinator.acceptRecoverableDraft();
                  if (rec != null) onRestoreDraft(rec);
                },
                onDiscard: () async {
                  await coordinator.discardDraft();
                  onDiscardDraft?.call();
                },
              ),
            ],

            if (coordinator.serverDriftWarnings.isNotEmpty) ...[
              if (showSaveFailed || awaitingRestore) const SizedBox(height: 8),
              _AlertPanel(
                icon: Icons.sync_problem_outlined,
                backgroundColor: colorScheme.errorContainer,
                foregroundColor: colorScheme.onErrorContainer,
                message:
                    'Data server berubah sejak isian lokal dibuat. Tinjau ulang sebelum menyimpan:',
                bulletPoints: coordinator.serverDriftWarnings,
                actions: coordinator.hasUnreviewedServerDrift
                    ? [
                        OutlinedButton(
                          onPressed: coordinator.markServerDriftReviewed,
                          child: const Text('Saya Sudah Meninjau Perubahan'),
                        ),
                      ]
                    : const <Widget>[],
              ),
            ],

            if (pendingOp != null &&
                (pendingOp.status == PendingOperationStatus.ambiguous ||
                    pendingOp.status == PendingOperationStatus.unknown ||
                    pendingOp.status ==
                        PendingOperationStatus.resourceDeleted ||
                    pendingOp.status == PendingOperationStatus.expired ||
                    pendingOp.status ==
                        PendingOperationStatus.succeededVerified)) ...[
              if (showSaveFailed || awaitingRestore || showDrift)
                const SizedBox(height: 8),
              _PendingOperationCard(
                coordinator: coordinator,
                pendingOp: pendingOp,
                isApiOffline: connection.isApiOffline,
                onOpenVerifiedResult: onOpenVerifiedResult,
                onRetryWithSameKey: onRetryWithSameKey,
                onCheckManualResult: onCheckManualResult,
              ),
            ],
            const SizedBox(height: 12),
          ],
        );
      },
    );
  }
}

class _RestoreDraftCard extends StatelessWidget {
  const _RestoreDraftCard({
    required this.record,
    required this.onRestore,
    required this.onDiscard,
  });

  final LocalDraftRecord record;
  final VoidCallback onRestore;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasAmbiguousOp = record.hasAmbiguousOrPendingOperation;

    return Card(
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colorScheme.primary.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.restore_page_outlined, color: colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    hasAmbiguousOp
                        ? 'Ditemukan operasi pending ("Hasil penyimpanan belum dapat dipastikan.")'
                        : 'Ditemukan isian lokal belum selesai',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Terakhir diubah pukul ${formatShortTime(record.updatedAt)} '
              '${record.summaryTitle != null ? '• ${record.summaryTitle}' : ''}. '
              'Pilih Lanjutkan isian untuk memulihkan dan memvalidasi ulang dengan data server.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: onRestore,
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: const Text('Lanjutkan isian'),
                ),
                OutlinedButton.icon(
                  onPressed: onDiscard,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Buang isian'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingOperationCard extends StatelessWidget {
  const _PendingOperationCard({
    required this.coordinator,
    required this.pendingOp,
    required this.isApiOffline,
    this.onOpenVerifiedResult,
    this.onRetryWithSameKey,
    this.onCheckManualResult,
  });

  final FormDraftCoordinator coordinator;
  final PendingOperationRecord pendingOp;
  final bool isApiOffline;
  final void Function(RecoveryLookupResult result)? onOpenVerifiedResult;
  final VoidCallback? onRetryWithSameKey;
  final VoidCallback? onCheckManualResult;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final lookup = coordinator.lastRecoveryResult;
    final canRetrySameKey =
        pendingOp.supportsSafeIdempotentReplay &&
        pendingOp.status != PendingOperationStatus.resourceDeleted &&
        pendingOp.status != PendingOperationStatus.expired &&
        pendingOp.status != PendingOperationStatus.succeededVerified &&
        !isApiOffline &&
        onRetryWithSameKey != null;

    return Card(
      color: pendingOp.status == PendingOperationStatus.succeededVerified
          ? colorScheme.secondaryContainer
          : colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  pendingOp.status == PendingOperationStatus.succeededVerified
                      ? Icons.check_circle_outline
                      : Icons.help_outline_rounded,
                  color:
                      pendingOp.status ==
                          PendingOperationStatus.succeededVerified
                      ? colorScheme.onSecondaryContainer
                      : colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    pendingOp.status.displayLabel,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color:
                          pendingOp.status ==
                              PendingOperationStatus.succeededVerified
                          ? colorScheme.onSecondaryContainer
                          : colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
            if (pendingOp.cashOrRefundHandedOverFlag) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.surface.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Anda sudah mengonfirmasi penerimaan/pengembalian uang. Periksa hasil transaksi di server terlebih dahulu — JANGAN menyerahkan atau mengembalikan uang sekali lagi. Aplikasi tidak dapat memverifikasi serah-terima uang fisik.',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
            if (coordinator.recoveryFeedbackMessage != null) ...[
              const SizedBox(height: 8),
              Text(coordinator.recoveryFeedbackMessage!),
            ] else if (pendingOp.lastErrorMessage != null) ...[
              const SizedBox(height: 8),
              Text(pendingOp.lastErrorMessage!),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (pendingOp.supportsRecoveryLookup &&
                    pendingOp.idempotencyKey != null &&
                    pendingOp.status !=
                        PendingOperationStatus.succeededVerified)
                  FilledButton.tonalIcon(
                    onPressed: (coordinator.isLookingUpRecovery || isApiOffline)
                        ? null
                        : () async {
                            final res = await coordinator.runRecoveryLookup();
                            if (res != null &&
                                res.recoveryStatus ==
                                    RecoveryLookupStatus.succeeded &&
                                onOpenVerifiedResult != null) {
                              onOpenVerifiedResult!(res);
                            }
                          },
                    icon: const Icon(Icons.manage_search, size: 18),
                    label: Text(
                      coordinator.isLookingUpRecovery
                          ? 'Memeriksa...'
                          : 'Periksa hasil',
                    ),
                  ),
                if (!pendingOp.supportsRecoveryLookup &&
                    onCheckManualResult != null)
                  FilledButton.tonalIcon(
                    onPressed: isApiOffline ? null : onCheckManualResult,
                    icon: const Icon(Icons.fact_check_outlined, size: 18),
                    label: const Text('Periksa hasil'),
                  ),
                if (lookup != null &&
                    lookup.recoveryStatus == RecoveryLookupStatus.succeeded &&
                    onOpenVerifiedResult != null)
                  FilledButton.icon(
                    onPressed: () => onOpenVerifiedResult!(lookup),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Buka hasil'),
                  ),
                if (canRetrySameKey)
                  OutlinedButton.icon(
                    onPressed: onRetryWithSameKey,
                    icon: const Icon(Icons.replay, size: 18),
                    label: const Text('Kirim ulang dengan key sama'),
                  ),
                TextButton(
                  onPressed: () => coordinator.discardDraft(),
                  child: const Text('Buang isian'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AlertPanel extends StatelessWidget {
  const _AlertPanel({
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.message,
    this.details,
    this.bulletPoints = const <String>[],
    this.actions = const <Widget>[],
  });

  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final String message;
  final String? details;
  final List<String> bulletPoints;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: foregroundColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: foregroundColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (details != null && details!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(details!, style: TextStyle(color: foregroundColor)),
          ],
          if (bulletPoints.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final bullet in bulletPoints)
              Text('• $bullet', style: TextStyle(color: foregroundColor)),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
        ],
      ),
    );
  }
}

/// Compact home card showing unfinished local drafts ("Isian belum selesai")
/// for the active authenticated user only. Renders nothing when empty unless a
/// storage warning exists.
class UnfinishedDraftsHomeSection extends ConsumerWidget {
  const UnfinishedDraftsHomeSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final draftsIndex = ref.watch(localDraftManagerProvider);
    if (auth is! AuthAuthenticated) return const SizedBox.shrink();
    if (draftsIndex.drafts.isEmpty && draftsIndex.storageWarning == null) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final drafts = draftsIndex.drafts;

    return Card(
      color: colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.edit_note_outlined, color: colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Isian Belum Selesai (${drafts.length})',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (drafts.isNotEmpty)
                  TextButton(
                    onPressed: () => showUnfinishedDraftsSheet(context),
                    child: const Text('Lihat Semua'),
                  ),
              ],
            ),
            if (draftsIndex.storageWarning != null) ...[
              const SizedBox(height: 6),
              Text(
                draftsIndex.storageWarning!,
                style: TextStyle(color: colorScheme.error),
              ),
            ],
            if (drafts.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Tersimpan di perangkat (bukan di server). Logout atau pergantian akun dapat menghapus draft lokal sensitif.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              ...drafts.take(3).map((draft) {
                final hasPending = draft.hasAmbiguousOrPendingOperation;
                final route = draft.formType.resolveRoute(
                  role: auth.user.role,
                  resourceId: draft.resourceId,
                  fields: draft.fields,
                );
                final targetUri = Uri.parse(route)
                    .replace(
                      queryParameters: <String, String>{
                        ...Uri.parse(route).queryParameters,
                        'draft': draft.localDraftId,
                      },
                    )
                    .toString();

                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      border: Border.all(color: colorScheme.outlineVariant),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                draft.summaryTitle?.isNotEmpty == true
                                    ? '${draft.formType.displayLabel} — ${draft.summaryTitle}'
                                    : draft.formType.displayLabel,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                hasPending
                                    ? '${draft.pendingOperation!.status.displayLabel} • ${formatShortTime(draft.updatedAt)}'
                                    : 'Tersimpan di perangkat • ${formatShortTime(draft.updatedAt)}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: hasPending
                                      ? colorScheme.error
                                      : colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: () => GoRouter.of(context).go(targetUri),
                          child: Text(
                            hasPending ? 'Periksa hasil' : 'Lanjutkan',
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}

/// Modal / sheet listing all unfinished local drafts ("Isian belum selesai")
/// for the currently authenticated account only.
Future<void> showUnfinishedDraftsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetCtx) => const _UnfinishedDraftsSheetContent(),
  );
}

class _UnfinishedDraftsSheetContent extends ConsumerWidget {
  const _UnfinishedDraftsSheetContent();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final index = ref.watch(localDraftManagerProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (auth is! AuthAuthenticated) {
      return const SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Masuk ke akun terlebih dahulu untuk melihat isian lokal.',
          ),
        ),
      );
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Isian Belum Selesai (${index.drafts.length})',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Tersimpan sementara di perangkat untuk ${auth.user.name} (maks. 24 jam).',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (index.storageWarning != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    index.storageWarning!,
                    style: TextStyle(color: colorScheme.onErrorContainer),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (index.drafts.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'Tidak ada isian form belum selesai untuk akun ini.',
                    textAlign: TextAlign.center,
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: index.drafts.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final draft = index.drafts[i];
                      final hasPending = draft.hasAmbiguousOrPendingOperation;
                      final targetRoute = draft.formType.resolveRoute(
                        role: auth.user.role,
                        resourceId: draft.resourceId,
                        fields: draft.fields,
                      );
                      final routeWithDraft = Uri.parse(targetRoute)
                          .replace(
                            queryParameters: <String, String>{
                              ...Uri.parse(targetRoute).queryParameters,
                              'draft': draft.localDraftId,
                            },
                          )
                          .toString();

                      return Card.outlined(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      draft.summaryTitle?.isNotEmpty == true
                                          ? '${draft.formType.displayLabel} — ${draft.summaryTitle}'
                                          : draft.formType.displayLabel,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  StatusBadge(
                                    label: hasPending
                                        ? 'Perlu Periksa Hasil'
                                        : 'Tersimpan di perangkat',
                                    icon: hasPending
                                        ? Icons.help_outline
                                        : Icons.devices_outlined,
                                    backgroundColor: hasPending
                                        ? colorScheme.errorContainer
                                        : colorScheme.tertiaryContainer,
                                    foregroundColor: hasPending
                                        ? colorScheme.onErrorContainer
                                        : colorScheme.onTertiaryContainer,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Diperbarui ${formatShortTime(draft.updatedAt)}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton.tonal(
                                    onPressed: () {
                                      Navigator.of(context).pop();
                                      GoRouter.of(context).go(routeWithDraft);
                                    },
                                    child: Text(
                                      hasPending
                                          ? 'Periksa hasil'
                                          : 'Lanjutkan isian',
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => ref
                                        .read(
                                          localDraftManagerProvider.notifier,
                                        )
                                        .deleteDraftByKey(draft.recordKey),
                                    child: const Text('Buang isian'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small inline status label rendered near a form's primary submit button
/// when the API connection is known to be unreachable.
class FormOfflineSubmitHint extends ConsumerWidget {
  const FormOfflineSubmitHint({
    this.label = 'Menunggu koneksi untuk menyimpan',
    super.key,
  });

  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connection = ref.watch(connectionStatusProvider);
    if (!connection.isApiOffline) {
      return const SizedBox.shrink();
    }
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off_outlined,
            size: 16,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact info icon button / tooltip for secondary field examples so form
/// layouts stay calm while guidance remains one tap/hover away.
class FieldHelpIcon extends StatelessWidget {
  const FieldHelpIcon({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: message,
      triggerMode: TooltipTriggerMode.tap,
      child: IconButton(
        onPressed: () {
          showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Informasi Pengisian'),
              content: Text(message),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Tutup'),
                ),
              ],
            ),
          );
        },
        icon: Icon(
          Icons.info_outline,
          size: 18,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        tooltip: message,
      ),
    );
  }
}
