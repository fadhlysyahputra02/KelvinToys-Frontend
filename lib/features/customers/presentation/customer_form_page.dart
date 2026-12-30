import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/drafts/form_draft_coordinator.dart';
import '../../../core/drafts/local_draft_record.dart';
import '../../../core/drafts/widgets/form_draft_banner.dart';
import '../../../core/navigation/navigation_guard.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/customers_repository.dart';
import '../domain/customer.dart';

class CustomerFormPage extends ConsumerStatefulWidget {
  const CustomerFormPage({this.customerId, this.preferredDraftId, super.key});

  final int? customerId;
  final String? preferredDraftId;

  bool get isEditing => customerId != null;

  @override
  ConsumerState<CustomerFormPage> createState() => _CustomerFormPageState();
}

class _CustomerFormPageState extends ConsumerState<CustomerFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();

  bool _isActive = true;
  int? _version;
  bool _isLoadingInitial = false;
  ApiFailure? _loadError;
  bool _isSubmitting = false;
  bool _hasUnsavedChanges = false;
  bool _bypassLeaveGuard = false;
  VoidCallback? _unregisterGuard;
  String? _errorMessage;
  Map<String, List<String>> _fieldErrors = const <String, List<String>>{};
  late final FormDraftCoordinator _draftCoordinator;

  @override
  void initState() {
    super.initState();
    _draftCoordinator = FormDraftCoordinator.of(
      context,
      formType: DraftFormType.customerForm,
      resourceId: widget.customerId,
      preferredDraftId: widget.preferredDraftId,
    )..attachPayloadBuilder(_buildDraftPayload);
    _unregisterGuard = ref
        .read(navigationGuardRegistryProvider)
        .register(_confirmLeave);
    if (widget.isEditing) {
      _loadCustomerForEdit();
    } else {
      Future.microtask(_draftCoordinator.checkForRecoverableDraft);
    }
  }

  ({
    Map<String, dynamic> fields,
    Map<String, dynamic>? versionSnapshot,
    String? summaryTitle,
  })
  _buildDraftPayload() {
    final trimmedName = _nameController.text.trim();
    return (
      fields: <String, dynamic>{
        'name': _nameController.text,
        'is_active': _isActive,
      },
      versionSnapshot: _version != null
          ? <String, dynamic>{'version': _version, 'is_active': _isActive}
          : null,
      summaryTitle: trimmedName.isEmpty
          ? (widget.isEditing ? 'Pelanggan #${widget.customerId}' : null)
          : trimmedName,
    );
  }

  void _applyRecoveredDraft(LocalDraftRecord record) {
    final f = record.fields;
    setState(() {
      _nameController.text = (f['name'] as String?) ?? '';
      if (!widget.isEditing && f['is_active'] is bool) {
        _isActive = f['is_active'] as bool;
      }
      _hasUnsavedChanges = true;
      _errorMessage = null;
    });
    if (widget.isEditing && _version != null) {
      _draftCoordinator.evaluateServerSnapshotDrift(
        savedSnapshot: record.versionSnapshot,
        latestServerSnapshot: <String, dynamic>{
          'version': _version,
          'is_active': _isActive,
        },
      );
    }
  }

  @override
  void dispose() {
    _draftCoordinator.dispose();
    _unregisterGuard?.call();
    _nameController.dispose();
    super.dispose();
  }

  Future<bool> _confirmLeave() async {
    if (_bypassLeaveGuard || !_hasUnsavedChanges) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Keluar dari Form Pelanggan?'),
        content: const Text(
          'Perubahan yang belum disimpan akan hilang jika Anda keluar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Tetap di Halaman'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (leave == true) {
      await _draftCoordinator.flushSaveNow();
      if (mounted) {
        setState(() {
          _hasUnsavedChanges = false;
          _bypassLeaveGuard = true;
        });
      }
      return true;
    }
    return false;
  }

  Future<void> _loadCustomerForEdit() async {
    setState(() {
      _isLoadingInitial = true;
      _loadError = null;
    });

    try {
      final customer = await ref
          .read(customersRepositoryProvider)
          .fetchCustomerDetail(widget.customerId!);
      if (!mounted) return;
      _applyCustomerToForm(customer);
      setState(() => _isLoadingInitial = false);
      await _draftCoordinator.checkForRecoverableDraft();
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isLoadingInitial = false;
        _loadError = failure;
      });
    }
  }

  void _applyCustomerToForm(Customer customer) {
    _nameController.text = customer.name;
    _isActive = customer.isActive;
    _version = customer.version;
    _hasUnsavedChanges = false;
    _errorMessage = null;
    _fieldErrors = const <String, List<String>>{};
  }

  /// Pull-to-refresh / ikon refresh app bar: muat ulang data
  /// pelanggan dari server hanya bila tidak ada isian belum
  /// tersimpan, supaya ketikan tidak tertimpa. Form baru dan form
  /// kotor cukup memeriksa sesi aktif.
  Future<void> _refreshPage() async {
    if (_isSubmitting || _isLoadingInitial) return;
    if (widget.isEditing && !_hasUnsavedChanges) {
      await _loadCustomerForEdit();
    } else {
      await ref.read(authControllerProvider.notifier).checkActiveSession();
    }
  }

  Future<void> _submit({bool acknowledgeSimilarName = false}) async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_draftCoordinator.hasUnreviewedServerDrift) {
      setState(() {
        _errorMessage =
            'Data pelanggan di server berubah sejak draft dibuat. Tandai sudah meninjau perubahan terlebih dahulu.';
      });
      return;
    }

    final prep = await _draftCoordinator.prepareMutation(
      operationName: widget.isEditing ? 'customers.update' : 'customers.create',
      supportsRecoveryLookup: false,
      supportsSafeIdempotentReplay: false,
      canonicalPayload: <String, dynamic>{
        if (widget.isEditing) 'id': widget.customerId,
        'name': _nameController.text.trim(),
        if (!widget.isEditing) 'is_active': _isActive,
        if (_version != null) 'version': _version,
      },
      resourceVersionAtAttempt: _version,
    );
    if (!mounted) return;
    if (!prep.canProceed) {
      setState(() => _errorMessage = prep.blockedMessage);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _fieldErrors = const <String, List<String>>{};
    });

    try {
      final repo = ref.read(customersRepositoryProvider);
      if (widget.isEditing) {
        final currentVersion = _version;
        if (currentVersion == null) {
          setState(() {
            _errorMessage =
                'Versi data pelanggan tidak tersedia. Muat ulang halaman.';
          });
          return;
        }
        await repo.updateCustomerName(
          id: widget.customerId!,
          name: _nameController.text,
          version: currentVersion,
          acknowledgeSimilarName: acknowledgeSimilarName,
        );
      } else {
        await repo.createCustomer(
          name: _nameController.text,
          isActive: _isActive,
          acknowledgeSimilarName: acknowledgeSimilarName,
        );
      }

      if (!mounted) return;
      _hasUnsavedChanges = false;
      _bypassLeaveGuard = true;
      await _draftCoordinator.markSubmitSucceededAndClearDraft();
      if (!mounted) return;
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go(AppRoutes.adminCustomers);
      }
    } on SimilarNameConfirmationFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final proceed = await _showSimilarNameDialog(failure);
      if (proceed == true && mounted) {
        await _submit(acknowledgeSimilarName: true);
      }
      return;
    } on VersionConflictFailure catch (failure) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      await _showVersionConflictDialog(failure);
      return;
    } on ValidationFailure catch (failure) {
      if (!mounted) return;
      await _draftCoordinator.markMutationRejected(failure.message);
      if (!mounted) return;
      setState(() {
        _errorMessage = failure.message;
        _fieldErrors = failure.fieldErrors;
      });
    } on NetworkConnectionFailure catch (failure) {
      if (!mounted) return;
      const msg =
          'Hasil belum dapat dipastikan. Karena operasi pelanggan tidak memakai '
          'idempotency_key, jangan langsung mengirim ulang create/update; '
          'periksa daftar pelanggan terlebih dahulu.';
      await _draftCoordinator.markMutationAmbiguous(errorMessage: msg);
      if (!mounted) return;
      setState(() {
        _errorMessage = '${failure.message} $msg';
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      await _draftCoordinator.markMutationRejected(failure.message);
      if (!mounted) return;
      setState(() {
        _errorMessage = failure.message;
      });
    } finally {
      if (mounted && _isSubmitting) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<bool?> _showSimilarNameDialog(SimilarNameConfirmationFailure failure) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Nama Pelanggan Sama/Mirip Ditemukan'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(failure.message),
                const SizedBox(height: 12),
                ...failure.candidates.map(
                  (candidate) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(candidate.name),
                    subtitle: Text(
                      'ID: #${candidate.id} • '
                      '${candidate.isActive ? 'Aktif' : 'Nonaktif'}',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Kembali Periksa'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Tetap Simpan'),
          ),
        ],
      ),
    );
  }

  Future<void> _showVersionConflictDialog(
    VersionConflictFailure failure,
  ) async {
    final reload = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Data Sudah Diubah Pengguna Lain'),
        content: Text(failure.message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Tutup'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Muat Ulang Data Terbaru'),
          ),
        ],
      ),
    );

    if (reload != true || !mounted) return;

    if (failure.currentProductJson != null) {
      setState(() {
        _applyCustomerToForm(Customer.fromJson(failure.currentProductJson));
      });
    } else {
      await _loadCustomerForEdit();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return PopScope(
      canPop: _bypassLeaveGuard || !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirmLeave();
        if (leave && context.mounted) {
          if (context.canPop()) {
            context.pop(false);
          } else {
            context.go(AppRoutes.adminCustomers);
          }
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: ResponsiveCenterContainer(
            maxWidth: 620,
            onRefresh: _refreshPage,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeader(
                  title: widget.isEditing
                      ? 'Ubah Pelanggan'
                      : 'Tambah Pelanggan Langganan',
                  onBack: () async {
                    if (await _confirmLeave() && context.mounted) {
                      if (context.canPop()) {
                        context.pop(false);
                      } else {
                        context.go(AppRoutes.adminCustomers);
                      }
                    }
                  },
                ),
                if (_isLoadingInitial)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  )
                else if (_loadError != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _loadError!.title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colorScheme.error,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(_loadError!.message),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: _loadCustomerForEdit,
                            child: const Text('Coba Lagi'),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FormDraftBanner(
                              coordinator: _draftCoordinator,
                              onRestoreDraft: _applyRecoveredDraft,
                              onCheckManualResult: () {
                                _bypassLeaveGuard = true;
                                context.go(AppRoutes.adminCustomers);
                              },
                            ),
                            if (_errorMessage != null) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: colorScheme.errorContainer,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  _errorMessage!,
                                  style: TextStyle(
                                    color: colorScheme.onErrorContainer,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            TextFormField(
                              controller: _nameController,
                              enabled: !_isSubmitting,
                              onChanged: (_) {
                                setState(() => _hasUnsavedChanges = true);
                                _draftCoordinator.scheduleAutosave();
                              },
                              decoration: InputDecoration(
                                labelText: 'Nama Pelanggan',
                                hintText: 'Contoh: Toko Bintang Mainan',
                                border: const OutlineInputBorder(),
                                errorText: _fieldErrors['name']?.firstOrNull,
                              ),
                              validator: (value) {
                                final trimmed = value?.trim() ?? '';
                                if (trimmed.isEmpty) {
                                  return 'Nama pelanggan wajib diisi.';
                                }
                                if (trimmed.length > 255) {
                                  return 'Nama pelanggan maksimal 255 karakter.';
                                }
                                return null;
                              },
                            ),
                            if (!widget.isEditing) ...[
                              const SizedBox(height: 12),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Pelanggan Aktif'),
                                value: _isActive,
                                onChanged: _isSubmitting
                                    ? null
                                    : (value) {
                                        setState(() {
                                          _isActive = value;
                                          _hasUnsavedChanges = true;
                                        });
                                        _draftCoordinator.scheduleAutosave();
                                      },
                              ),
                            ],
                            const SizedBox(height: 20),
                            const FormOfflineSubmitHint(),
                            FilledButton(
                              onPressed: _isSubmitting ? null : _submit,
                              child: _isSubmitting
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(
                                      widget.isEditing
                                          ? 'Simpan Perubahan'
                                          : 'Simpan Pelanggan',
                                    ),
                            ),
                          ],
                        ),
                      ),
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
