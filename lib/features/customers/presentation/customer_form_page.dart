import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../data/customers_repository.dart';
import '../domain/customer.dart';

class CustomerFormPage extends ConsumerStatefulWidget {
  const CustomerFormPage({this.customerId, super.key});

  final int? customerId;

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
  String? _errorMessage;
  Map<String, List<String>> _fieldErrors = const <String, List<String>>{};

  @override
  void initState() {
    super.initState();
    if (widget.isEditing) {
      _loadCustomerForEdit();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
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
    _errorMessage = null;
    _fieldErrors = const <String, List<String>>{};
  }

  Future<void> _submit({bool acknowledgeSimilarName = false}) async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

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
                'Versi data customer tidak tersedia. Muat ulang halaman.';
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
      context.pop(true);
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
      setState(() {
        _errorMessage = failure.message;
        _fieldErrors = failure.fieldErrors;
      });
    } on ApiFailure catch (failure) {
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
        title: const Text('Nama Customer Sama/Mirip Ditemukan'),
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

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isEditing ? 'Ubah Customer' : 'Tambah Customer Langganan',
        ),
      ),
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 580,
          child: _isLoadingInitial
              ? const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              : _loadError != null
              ? Card(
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
              : Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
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
                            decoration: InputDecoration(
                              labelText: 'Nama Customer',
                              hintText: 'Contoh: Toko Bintang Mainan',
                              border: const OutlineInputBorder(),
                              errorText: _fieldErrors['name']?.firstOrNull,
                            ),
                            validator: (value) {
                              final trimmed = value?.trim() ?? '';
                              if (trimmed.isEmpty) {
                                return 'Nama customer wajib diisi.';
                              }
                              if (trimmed.length > 255) {
                                return 'Nama customer maksimal 255 karakter.';
                              }
                              return null;
                            },
                          ),
                          if (!widget.isEditing) ...[
                            const SizedBox(height: 12),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Customer Aktif'),
                              value: _isActive,
                              onChanged: _isSubmitting
                                  ? null
                                  : (value) =>
                                        setState(() => _isActive = value),
                            ),
                          ],
                          const SizedBox(height: 20),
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
                                        : 'Simpan Customer',
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
