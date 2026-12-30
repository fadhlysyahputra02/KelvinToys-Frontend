import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/app_version_label.dart';
import '../../../core/widgets/responsive_center_container.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/admin_settings_repository.dart';

/// Administrator account settings.
///
/// Currently hosts the change-password form. Changing the password revokes
/// sessions on other devices; this device stays signed in.
class AdminSettingsPage extends ConsumerStatefulWidget {
  const AdminSettingsPage({super.key});

  @override
  ConsumerState<AdminSettingsPage> createState() => _AdminSettingsPageState();
}

class _AdminSettingsPageState extends ConsumerState<AdminSettingsPage> {
  final _formKey = GlobalKey<FormState>();
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmationController = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirmation = true;
  bool _isSubmitting = false;
  String? _errorMessage;
  String? _successMessage;
  Map<String, List<String>> _fieldErrors = const <String, List<String>>{};

  @override
  void dispose() {
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _successMessage = null;
      _fieldErrors = const <String, List<String>>{};
    });

    try {
      final message = await ref
          .read(adminSettingsRepositoryProvider)
          .changePassword(
            currentPassword: _currentPasswordController.text,
            newPassword: _newPasswordController.text,
            newPasswordConfirmation: _confirmationController.text,
          );
      if (!mounted) return;
      _currentPasswordController.clear();
      _newPasswordController.clear();
      _confirmationController.clear();
      setState(() {
        _successMessage = message;
        _obscureCurrent = true;
        _obscureNew = true;
        _obscureConfirmation = true;
      });
      AppSnackBar.showSuccess(message, context: context);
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
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Terjadi kesalahan saat menghubungi server. Silakan coba lagi.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  /// Pull-to-refresh / ikon refresh app bar: periksa sesi dan data
  /// akun terbaru tanpa menyentuh isian kata sandi.
  Future<void> _refreshPage() async {
    if (_isSubmitting) return;
    await ref.read(authControllerProvider.notifier).checkActiveSession();
  }

  Widget _passwordField({
    required Key fieldKey,
    required TextEditingController controller,
    required String label,
    required bool obscure,
    required VoidCallback onToggleObscure,
    required String? serverError,
    required String? Function(String?) validator,
    required TextInputAction textInputAction,
    List<String>? autofillHints,
    VoidCallback? onSubmitted,
  }) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      enabled: !_isSubmitting,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: false,
      autofillHints: autofillHints,
      textInputAction: textInputAction,
      onFieldSubmitted: onSubmitted == null ? null : (_) => onSubmitted(),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.lock_outline),
        border: const OutlineInputBorder(),
        errorText: serverError,
        suffixIcon: IconButton(
          tooltip: obscure ? 'Tampilkan kata sandi' : 'Sembunyikan kata sandi',
          onPressed: _isSubmitting ? null : onToggleObscure,
          icon: Icon(
            obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          ),
        ),
      ),
      validator: validator,
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final user = authState is AuthAuthenticated ? authState.user : null;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveCenterContainer(
          maxWidth: 720,
          onRefresh: _refreshPage,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Pengaturan',
                onBack: () => context.go(AppRoutes.adminHome),
                backTooltip: 'Kembali ke Beranda Admin',
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppTheme.orangeSoftPill,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.lock_reset_outlined,
                                color: AppTheme.deepOrange,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Ganti Kata Sandi',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    user == null
                                        ? 'Untuk akun administrator yang sedang masuk.'
                                        : 'Untuk akun ${user.name} (@${user.username}). '
                                              'Sesi di perangkat lain akan dicabut, '
                                              'perangkat ini tetap masuk.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),
                        if (_successMessage != null) ...[
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: colorScheme.tertiaryContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.check_circle_outline,
                                  size: 20,
                                  color: colorScheme.onTertiaryContainer,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _successMessage!,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colorScheme.onTertiaryContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (_errorMessage != null) ...[
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: colorScheme.errorContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.error_outline,
                                  size: 20,
                                  color: colorScheme.onErrorContainer,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _errorMessage!,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colorScheme.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        _passwordField(
                          fieldKey: const Key('current_password_field'),
                          controller: _currentPasswordController,
                          label: 'Kata Sandi Saat Ini',
                          obscure: _obscureCurrent,
                          onToggleObscure: () => setState(
                            () => _obscureCurrent = !_obscureCurrent,
                          ),
                          serverError:
                              _fieldErrors['current_password']?.firstOrNull,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.password],
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'Kata sandi saat ini wajib diisi.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        _passwordField(
                          fieldKey: const Key('new_password_field'),
                          controller: _newPasswordController,
                          label: 'Kata Sandi Baru',
                          obscure: _obscureNew,
                          onToggleObscure: () =>
                              setState(() => _obscureNew = !_obscureNew),
                          serverError: _fieldErrors['password']?.firstOrNull,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.newPassword],
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'Kata sandi baru wajib diisi.';
                            }
                            if (value.length < 8) {
                              return 'Kata sandi baru minimal 8 karakter.';
                            }
                            if (value.length > 128) {
                              return 'Kata sandi baru maksimal 128 karakter.';
                            }
                            if (value == _currentPasswordController.text) {
                              return 'Kata sandi baru harus berbeda dari '
                                  'kata sandi saat ini.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        _passwordField(
                          fieldKey: const Key('confirmation_password_field'),
                          controller: _confirmationController,
                          label: 'Konfirmasi Kata Sandi Baru',
                          obscure: _obscureConfirmation,
                          onToggleObscure: () => setState(
                            () => _obscureConfirmation = !_obscureConfirmation,
                          ),
                          serverError: _fieldErrors['password_confirmation']
                              ?.firstOrNull,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.newPassword],
                          onSubmitted: _submit,
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'Konfirmasi kata sandi baru wajib diisi.';
                            }
                            if (value != _newPasswordController.text) {
                              return 'Konfirmasi kata sandi baru tidak cocok.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 22),
                        FilledButton.icon(
                          key: const Key('change_password_submit'),
                          onPressed: _isSubmitting ? null : _submit,
                          icon: _isSubmitting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.lock_reset_outlined, size: 18),
                          label: Text(
                            _isSubmitting ? 'Menyimpan...' : 'Ganti Kata Sandi',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Gunakan kata sandi yang berbeda dari akun sales dan '
                          'jangan membagikannya ke siapa pun.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 18,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppTheme.orangeSoftPill,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.info_outline_rounded,
                          color: AppTheme.deepOrange,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'Versi Aplikasi',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const AppVersionLabel(textAlign: TextAlign.end),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
