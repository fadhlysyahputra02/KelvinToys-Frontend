import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/back_navigation.dart';
import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_version_label.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../app_update/presentation/app_update_gate.dart';
import 'auth_controller.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _usernameFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();
  final _doubleBackTracker = DoubleBackExitTracker();

  bool _obscurePassword = true;
  bool _isSubmitting = false;
  String? _errorMessage;
  Map<String, List<String>> _fieldErrors = const <String, List<String>>{};

  @override
  void initState() {
    super.initState();
    _usernameFocusNode.addListener(_onFocusChanged);
    _passwordFocusNode.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _usernameFocusNode.removeListener(_onFocusChanged);
    _passwordFocusNode.removeListener(_onFocusChanged);
    _usernameFocusNode.dispose();
    _passwordFocusNode.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _fieldErrors = const <String, List<String>>{};
    });

    ref.read(authControllerProvider.notifier).clearNotice();

    try {
      await ref
          .read(authControllerProvider.notifier)
          .login(
            username: _usernameController.text,
            password: _passwordController.text,
          );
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
        _errorMessage = 'Terjadi kesalahan saat menghubungi server.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final noticeMessage = authState is AuthUnauthenticated
        ? authState.noticeMessage
        : null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (ref.read(appUpdatePromptProvider).isVisibleForAuth(authState)) {
          return;
        }
        await _doubleBackTracker.handleRootBack(
          now: ref.read(backExitClockProvider),
          onExit: ref.read(appExitActionProvider),
        );
      },
      child: Scaffold(
        body: Stack(
          children: [
            const Positioned.fill(child: _LoginBackdrop()),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 920;
                  final form = _buildFormColumn(
                    context,
                    noticeMessage: noticeMessage,
                    showBrandHeader: !isWide,
                  );
                  return SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: isWide ? 40 : 20,
                      vertical: isWide ? 36 : 24,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight - (isWide ? 72 : 48),
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: isWide ? 1060 : 460,
                          ),
                          child: isWide
                              ? IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      const Expanded(
                                        flex: 11,
                                        child: _BrandPanel(),
                                      ),
                                      const SizedBox(width: 28),
                                      Expanded(flex: 10, child: form),
                                    ],
                                  ),
                                )
                              : form,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _fieldDecoration({
    required String label,
    required String hint,
    required IconData icon,
    required bool focused,
    String? errorText,
    Widget? suffixIcon,
  }) {
    OutlineInputBorder border(Color color, [double width = 1]) {
      return OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: color, width: width),
      );
    }

    return InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: errorText,
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: focused ? Colors.white : const Color(0xFFFFFBF7),
      labelStyle: TextStyle(
        color: focused ? AppTheme.deepOrange : AppTheme.mutedText,
        fontWeight: FontWeight.w600,
      ),
      floatingLabelStyle: const TextStyle(
        color: AppTheme.deepOrange,
        fontWeight: FontWeight.w700,
      ),
      hintStyle: TextStyle(
        color: AppTheme.mutedText.withValues(alpha: 0.62),
        fontWeight: FontWeight.w400,
      ),
      prefixIcon: Padding(
        padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          width: 38,
          decoration: BoxDecoration(
            gradient: focused
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFE52C2C), AppTheme.primaryOrange],
                  )
                : null,
            color: focused ? null : AppTheme.orangeSoftTint,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: focused
                  ? Colors.white.withValues(alpha: 0.35)
                  : AppTheme.orangeBorderTint,
            ),
            boxShadow: focused
                ? const [
                    BoxShadow(
                      color: Color(0x33E52C2C),
                      blurRadius: 12,
                      offset: Offset(0, 5),
                    ),
                  ]
                : null,
          ),
          child: Icon(
            icon,
            size: 20,
            color: focused ? Colors.white : AppTheme.deepOrange,
          ),
        ),
      ),
      prefixIconConstraints: const BoxConstraints(minWidth: 56, minHeight: 56),
      contentPadding: const EdgeInsets.fromLTRB(4, 19, 16, 17),
      border: border(const Color(0xFFE9DCD0)),
      enabledBorder: border(const Color(0xFFE9DCD0)),
      disabledBorder: border(const Color(0xFFF0E6DC)),
      focusedBorder: border(AppTheme.primaryOrange, 1.7),
      errorBorder: border(const Color(0xFFB3261E), 1.25),
      focusedErrorBorder: border(const Color(0xFFB3261E), 1.7),
    );
  }

  Widget _buildFormColumn(
    BuildContext context, {
    required String? noticeMessage,
    required bool showBrandHeader,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showBrandHeader) ...[
          const _MobileBrandHeader(),
          const SizedBox(height: 22),
        ],
        if (noticeMessage != null) ...[
          _BannerBox(
            icon: Icons.info_outline_rounded,
            message: noticeMessage,
            backgroundColor: colorScheme.secondaryContainer,
            foregroundColor: colorScheme.onSecondaryContainer,
          ),
          const SizedBox(height: 14),
        ],
        if (_errorMessage != null) ...[
          _BannerBox(
            icon: Icons.error_outline_rounded,
            message: _errorMessage!,
            backgroundColor: colorScheme.errorContainer,
            foregroundColor: colorScheme.onErrorContainer,
          ),
          const SizedBox(height: 14),
        ],
        Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Colors.white, Color(0xFFFFFBF7), Color(0xFFFFF6EE)],
              stops: [0.0, 0.62, 1.0],
            ),
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: const Color(0xFFF1E4D8)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1A7C2D12),
                blurRadius: 44,
                offset: Offset(0, 22),
              ),
              BoxShadow(
                color: Color(0x121C1917),
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
              BoxShadow(
                color: Color(0x0D1E3A8A),
                blurRadius: 64,
                offset: Offset(0, 30),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: Stack(
              children: [
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SizedBox(
                    height: 5,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Color(0xFFE52C2C),
                            AppTheme.accentOrange,
                            Color(0xFF6A95DA),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: -64,
                  right: -48,
                  child: _SoftCircle(
                    size: 150,
                    color: const Color(0xFF6A95DA).withValues(alpha: 0.08),
                  ),
                ),
                Positioned(
                  bottom: -72,
                  left: -52,
                  child: _SoftCircle(
                    size: 160,
                    color: const Color(0xFFE52C2C).withValues(alpha: 0.055),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 34, 28, 26),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: _LoginBadge(),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Selamat datang kembali',
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: AppTheme.inkText,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Masuk untuk melanjutkan pengelolaan toko Anda.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: AppTheme.mutedText,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 26),
                        _PremiumField(
                          focused: _usernameFocusNode.hasFocus,
                          child: TextFormField(
                            controller: _usernameController,
                            focusNode: _usernameFocusNode,
                            enabled: !_isSubmitting,
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            autofillHints: const [AutofillHints.username],
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.inkText,
                            ),
                            decoration: _fieldDecoration(
                              label: 'Username',
                              hint: 'Masukkan username',
                              icon: Icons.person_outline_rounded,
                              focused: _usernameFocusNode.hasFocus,
                              errorText: _fieldErrors['username']?.firstOrNull,
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Username wajib diisi.';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(height: 16),
                        _PremiumField(
                          focused: _passwordFocusNode.hasFocus,
                          child: TextFormField(
                            controller: _passwordController,
                            focusNode: _passwordFocusNode,
                            enabled: !_isSubmitting,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.done,
                            autofillHints: const [AutofillHints.password],
                            onFieldSubmitted: (_) => _submit(),
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.inkText,
                              letterSpacing: 0.4,
                            ),
                            decoration: _fieldDecoration(
                              label: 'Password',
                              hint: 'Masukkan password',
                              icon: Icons.lock_outline_rounded,
                              focused: _passwordFocusNode.hasFocus,
                              errorText: _fieldErrors['password']?.firstOrNull,
                              suffixIcon: IconButton(
                                tooltip: _obscurePassword
                                    ? 'Tampilkan password'
                                    : 'Sembunyikan password',
                                onPressed: _isSubmitting
                                    ? null
                                    : () => setState(() {
                                        _obscurePassword = !_obscurePassword;
                                      }),
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  color: _passwordFocusNode.hasFocus
                                      ? AppTheme.deepOrange
                                      : AppTheme.mutedText,
                                ),
                              ),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Password wajib diisi.';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(height: 24),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFFE52C2C),
                                AppTheme.primaryOrange,
                              ],
                            ),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.35),
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x40E52C2C),
                                blurRadius: 24,
                                offset: Offset(0, 12),
                              ),
                              BoxShadow(
                                color: Color(0x1FEA580C),
                                blurRadius: 10,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: FilledButton(
                            onPressed: _isSubmitting ? null : _submit,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              disabledBackgroundColor: Colors.transparent,
                              shadowColor: Colors.transparent,
                              minimumSize: const Size.fromHeight(56),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                              textStyle: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.2,
                              ),
                            ),
                            child: _isSubmitting
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text('Masuk'),
                                      SizedBox(width: 8),
                                      Icon(
                                        Icons.arrow_forward_rounded,
                                        size: 19,
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        const AppVersionLabel(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextButton.icon(
          onPressed: _isSubmitting
              ? null
              : () => context.push(AppRoutes.connection),
          icon: const Icon(Icons.settings_ethernet_rounded, size: 18),
          label: const Text('Periksa Koneksi Backend'),
          style: TextButton.styleFrom(
            foregroundColor: AppTheme.mutedText,
            textStyle: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Password tidak pernah disimpan sebagai draft lokal. '
          'Isian form belum selesai dipulihkan hanya untuk akun & '
          'lingkungan server yang sama, serta dapat dihapus saat logout '
          'atau pergantian akun.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppTheme.mutedText.withValues(alpha: 0.85),
            height: 1.5,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// Pembungkus field dengan bayangan halus yang menguat saat fokus, supaya
/// input terasa terangkat dari card, bukan flat menempel.
class _PremiumField extends StatelessWidget {
  const _PremiumField({required this.focused, required this.child});

  final bool focused;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: focused
            ? const [
                BoxShadow(
                  color: Color(0x24EA580C),
                  blurRadius: 22,
                  offset: Offset(0, 10),
                ),
                BoxShadow(
                  color: Color(0x121C1917),
                  blurRadius: 8,
                  offset: Offset(0, 3),
                ),
              ]
            : const [
                BoxShadow(
                  color: Color(0x0D7C2D12),
                  blurRadius: 14,
                  offset: Offset(0, 6),
                ),
              ],
      ),
      child: child,
    );
  }
}

class _LoginBadge extends StatelessWidget {
  const _LoginBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFF1E6), Color(0xFFFFE7D6)],
        ),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.orangeBorderTint),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14EA580C),
            blurRadius: 12,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.storefront_rounded, size: 15, color: AppTheme.deepOrange),
          SizedBox(width: 7),
          Text(
            'Akses toko',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppTheme.deepOrange,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

/// Latar lembut krem dengan aksen lingkaran merah/biru logo yang sangat
/// halus, tanpa mengganggu keterbacaan form.
class _LoginBackdrop extends StatelessWidget {
  const _LoginBackdrop();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFFF6EE),
            AppTheme.canvasBackground,
            Color(0xFFEFF4FF),
          ],
          stops: [0.0, 0.55, 1.0],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -120,
            right: -80,
            child: _SoftCircle(
              size: 300,
              color: const Color(0xFFE52C2C).withValues(alpha: 0.07),
            ),
          ),
          Positioned(
            bottom: -140,
            left: -90,
            child: _SoftCircle(
              size: 340,
              color: const Color(0xFF6A95DA).withValues(alpha: 0.10),
            ),
          ),
        ],
      ),
    );
  }
}

class _SoftCircle extends StatelessWidget {
  const _SoftCircle({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// Panel merek untuk layar lebar (web): biru tua logo dengan aksen merah,
/// logo besar, dan ringkasan manfaat aplikasi.
class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E3A8A), Color(0xFF172554)],
        ),
        borderRadius: BorderRadius.circular(32),
        boxShadow: const [
          BoxShadow(
            color: Color(0x26172554),
            blurRadius: 36,
            offset: Offset(0, 18),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: Stack(
          children: [
            Positioned(
              top: -90,
              right: -70,
              child: _SoftCircle(
                size: 260,
                color: const Color(0xFFE52C2C).withValues(alpha: 0.22),
              ),
            ),
            Positioned(
              bottom: -110,
              left: -60,
              child: _SoftCircle(
                size: 280,
                color: const Color(0xFF6A95DA).withValues(alpha: 0.20),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const BrandLogo(size: 96, borderRadius: 24, padding: 8),
                  const SizedBox(height: 28),
                  Text(
                    'Kelvin Toys',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Kasir, stok, dan pesanan toko mainan '
                    'dalam satu aplikasi yang rapi.',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: Colors.white.withValues(alpha: 0.82),
                      height: 1.5,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 30),
                  const Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _BrandChip(
                        icon: Icons.point_of_sale_rounded,
                        label: 'Kasir',
                      ),
                      _BrandChip(
                        icon: Icons.inventory_2_rounded,
                        label: 'Stok Barang',
                      ),
                      _BrandChip(
                        icon: Icons.receipt_long_rounded,
                        label: 'Pesanan',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BrandChip extends StatelessWidget {
  const _BrandChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: Colors.white),
          const SizedBox(width: 7),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

/// Kepala merek ringkas untuk mobile: logo, nama, dan tagline di tengah.
class _MobileBrandHeader extends StatelessWidget {
  const _MobileBrandHeader();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        const BrandLogo(size: 88, borderRadius: 24, padding: 7),
        const SizedBox(height: 18),
        Text(
          'Kelvin Toys',
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            color: AppTheme.inkText,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          'Masuk ke aplikasi kasir & stok',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: AppTheme.mutedText,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _BannerBox extends StatelessWidget {
  const _BannerBox({
    required this.icon,
    required this.message,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final IconData icon;
  final String message;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: foregroundColor.withValues(alpha: 0.18)),
        boxShadow: [
          BoxShadow(
            color: foregroundColor.withValues(alpha: 0.10),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(icon, color: foregroundColor),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: foregroundColor),
            ),
          ),
        ],
      ),
    );
  }
}
