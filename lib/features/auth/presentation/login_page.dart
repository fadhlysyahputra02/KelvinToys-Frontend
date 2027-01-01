import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/back_navigation.dart';
import '../../../app/routes.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_version_label.dart';
import '../../app_update/presentation/app_update_gate.dart';
import '../data/last_username_store.dart';
import 'auth_controller.dart';

/// Background login portrait untuk mobile / layar tegak.
const String _loginBgPortraitAsset =
    'assets/images/kelvin_toys_login_bg_portrait.webp';

/// Background login landscape untuk web / layar lebar.
const String _loginBgLandscapeAsset =
    'assets/images/kelvin_toys_login_bg_landscape.webp';

/// Logo asli Kelvin Toys (transparan, dipangkas dari file logo resmi)
/// yang melayang utuh di atas card kaca.
const String _loginLogoAsset = 'assets/images/kelvin_toys_login_logo.png';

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
    _prefillLastUsername();
  }

  /// Isi field username dengan username terakhir yang berhasil login
  /// (mis. setelah logout). Password selalu kosong.
  Future<void> _prefillLastUsername() async {
    try {
      final lastUsername = await ref
          .read(lastUsernameStoreProvider)
          .readLastUsername();
      if (!mounted || lastUsername == null) return;
      if (_usernameController.text.isNotEmpty) return;
      _usernameController.value = TextEditingValue(
        text: lastUsername,
        selection: TextSelection.collapsed(offset: lastUsername.length),
      );
    } catch (_) {
      // Penyimpanan lokal gagal dibaca: biarkan field kosong.
    }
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
        backgroundColor: const Color(0xFFFF9E47),
        body: LayoutBuilder(
          builder: (context, constraints) {
            // Layar lebar (web) memakai background landscape, layar tegak
            // (mobile) memakai background portrait, supaya mainan di
            // tepi gambar tidak terpotong crop.
            final isLandscape = constraints.maxWidth > constraints.maxHeight;
            final isWide = constraints.maxWidth >= 920;
            return Stack(
              fit: StackFit.expand,
              children: [
                const _LoginBackground(),
                // Isian buram dari gambar yang sama (cover + blur) supaya
                // sisa ruang di tepi menyatu tanpa garis sambungan,
                // sementara gambar utama di atasnya tetap utuh.
                Positioned.fill(
                  child: ExcludeSemantics(
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                      child: Image.asset(
                        isLandscape
                            ? _loginBgLandscapeAsset
                            : _loginBgPortraitAsset,
                        fit: BoxFit.cover,
                        alignment: Alignment.center,
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: ColoredBox(
                    color: const Color(0xFFFF9E48).withValues(alpha: 0.30),
                  ),
                ),
                Positioned.fill(
                  child: ExcludeSemantics(
                    child: Image.asset(
                      isLandscape
                          ? _loginBgLandscapeAsset
                          : _loginBgPortraitAsset,
                      // contain: seluruh gambar (termasuk mainan di tepi)
                      // tampil utuh, tidak terpotong crop.
                      fit: BoxFit.contain,
                      alignment: Alignment.center,
                      filterQuality: FilterQuality.high,
                    ),
                  ),
                ),
                const Positioned.fill(child: _BackgroundSeamBlend()),
                SafeArea(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      isWide ? 40 : 20,
                      20,
                      isWide ? 40 : 20,
                      24 + MediaQuery.viewInsetsOf(context).bottom,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight > 160
                            ? constraints.maxHeight - 120
                            : 0,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: isWide ? 480 : 440,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _LoginLogo(height: isWide ? 138 : 122),
                              const SizedBox(height: 18),
                              _GlassCard(
                                child: _buildFormColumn(
                                  context,
                                  noticeMessage: noticeMessage,
                                  isWide: isWide,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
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
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide(color: color, width: width),
      );
    }

    return InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: errorText,
      errorStyle: const TextStyle(
        color: Color(0xFFB3261E),
        fontWeight: FontWeight.w600,
      ),
      suffixIcon: suffixIcon,
      filled: true,
      // Field kaca: putih transparan di atas card buram.
      fillColor: Colors.white.withValues(alpha: focused ? 0.66 : 0.46),
      labelStyle: TextStyle(
        color: focused
            ? AppTheme.deepOrange
            : const Color(0xFF7A4A21).withValues(alpha: 0.9),
        fontWeight: FontWeight.w600,
      ),
      floatingLabelStyle: const TextStyle(
        color: AppTheme.deepOrange,
        fontWeight: FontWeight.w700,
      ),
      hintStyle: TextStyle(
        color: const Color(0xFF7A4A21).withValues(alpha: 0.55),
        fontWeight: FontWeight.w400,
      ),
      prefixIcon: _OrangeIconBadge(icon: icon),
      prefixIconConstraints: const BoxConstraints(minWidth: 60, minHeight: 52),
      contentPadding: const EdgeInsets.fromLTRB(4, 20, 14, 18),
      border: border(Colors.white.withValues(alpha: 0.7)),
      enabledBorder: border(Colors.white.withValues(alpha: 0.7)),
      disabledBorder: border(Colors.white.withValues(alpha: 0.45)),
      focusedBorder: border(AppTheme.primaryOrange, 1.8),
      errorBorder: border(const Color(0xFFB3261E), 1.25),
      focusedErrorBorder: border(const Color(0xFFB3261E), 1.8),
    );
  }

  Widget _buildFormColumn(
    BuildContext context, {
    required String? noticeMessage,
    required bool isWide,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Selamat datang kembali',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontSize: isWide ? 28 : 25,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            color: const Color(0xFF40260F),
          ),
        ),
        const SizedBox(height: 7),
        Text(
          'Masuk ke akun toko Anda',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: const Color(0xFF7A4A21).withValues(alpha: 0.92),
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 26),
        if (noticeMessage != null) ...[
          _BannerBox(
            icon: Icons.info_outline_rounded,
            message: noticeMessage,
            backgroundColor: colorScheme.secondaryContainer.withValues(
              alpha: 0.82,
            ),
            foregroundColor: colorScheme.onSecondaryContainer,
          ),
          const SizedBox(height: 14),
        ],
        if (_errorMessage != null) ...[
          _BannerBox(
            icon: Icons.error_outline_rounded,
            message: _errorMessage!,
            backgroundColor: colorScheme.errorContainer.withValues(alpha: 0.88),
            foregroundColor: colorScheme.onErrorContainer,
          ),
          const SizedBox(height: 14),
        ],
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _usernameController,
                focusNode: _usernameFocusNode,
                enabled: !_isSubmitting,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                autofillHints: const [AutofillHints.username],
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF40260F),
                ),
                decoration: _fieldDecoration(
                  label: 'Username',
                  hint: 'Masukkan username',
                  icon: Icons.person_rounded,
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
              const SizedBox(height: 16),
              TextFormField(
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
                  color: Color(0xFF40260F),
                  letterSpacing: 0.4,
                ),
                decoration: _fieldDecoration(
                  label: 'Password',
                  hint: 'Masukkan password',
                  icon: Icons.lock_rounded,
                  focused: _passwordFocusNode.hasFocus,
                  errorText: _fieldErrors['password']?.firstOrNull,
                  suffixIcon: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: IconButton(
                      tooltip: _obscurePassword
                          ? 'Tampilkan password'
                          : 'Sembunyikan password',
                      onPressed: _isSubmitting
                          ? null
                          : () => setState(() {
                              _obscurePassword = !_obscurePassword;
                            }),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.4),
                        shape: const CircleBorder(),
                        fixedSize: const Size(40, 40),
                      ),
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 20,
                        color: _passwordFocusNode.hasFocus
                            ? AppTheme.deepOrange
                            : const Color(0xFF7A4A21),
                      ),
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
              const SizedBox(height: 24),
              _GlossyLoginButton(
                isSubmitting: _isSubmitting,
                onPressed: _isSubmitting ? null : _submit,
              ),
              const SizedBox(height: 16),
              const AppVersionLabel(color: Color(0xFF8A5A33)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: TextButton.icon(
            onPressed: _isSubmitting
                ? null
                : () => context.push(AppRoutes.connection),
            icon: const Icon(Icons.settings_ethernet_rounded, size: 18),
            label: const Text('Periksa Koneksi Backend'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF7A3E12),
              backgroundColor: Colors.white.withValues(alpha: 0.38),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.65)),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
              textStyle: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Password tidak pernah disimpan sebagai draft lokal. '
          'Isian form belum selesai dipulihkan hanya untuk akun & '
          'lingkungan server yang sama, serta dapat dihapus saat logout '
          'atau pergantian akun.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: const Color(0xFF7A4A21).withValues(alpha: 0.82),
            height: 1.5,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// Gradasi oren dasar di belakang gambar background, mengisi sisa ruang
/// saat gambar ditampilkan utuh (contain) agar tidak ada bar kosong.
class _LoginBackground extends StatelessWidget {
  const _LoginBackground();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFF9E48), Color(0xFFFFA257), Color(0xFFFF9A4D)],
        ),
      ),
    );
  }
}

/// Pelembut sambungan tepi gambar background dengan gradasi dasar.
class _BackgroundSeamBlend extends StatelessWidget {
  const _BackgroundSeamBlend();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFFFF9E48).withValues(alpha: 0.18),
              Colors.transparent,
              Colors.transparent,
              const Color(0xFFFF9A4D).withValues(alpha: 0.18),
            ],
            stops: const [0, 0.10, 0.90, 1],
          ),
        ),
      ),
    );
  }
}

/// Logo asli Kelvin Toys melayang di atas card dengan bayangan lembut
/// mengikuti bentuk logo, utuh dan tidak terpotong.
class _LoginLogo extends StatelessWidget {
  const _LoginLogo({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.translate(
            offset: const Offset(0, 7),
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
              child: Image.asset(
                _loginLogoAsset,
                height: height,
                fit: BoxFit.contain,
                color: Colors.black.withValues(alpha: 0.22),
                excludeFromSemantics: true,
              ),
            ),
          ),
          Image.asset(
            _loginLogoAsset,
            height: height,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            semanticLabel: 'Logo Kelvin Toys',
          ),
        ],
      ),
    );
  }
}

/// Card kaca glassmorphism asli: BackdropFilter blur di belakang card
/// transparan berborder terang halus dan highlight di tepi atas.
class _GlassCard extends StatelessWidget {
  const _GlassCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(34);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF9A3412).withValues(alpha: 0.28),
            blurRadius: 42,
            offset: const Offset(0, 20),
          ),
          BoxShadow(
            color: Colors.white.withValues(alpha: 0.25),
            blurRadius: 18,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: 0.44),
                  Colors.white.withValues(alpha: 0.24),
                  Colors.white.withValues(alpha: 0.34),
                ],
                stops: const [0, 0.55, 1],
              ),
              borderRadius: radius,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.68),
                width: 1.2,
              ),
            ),
            child: Stack(
              children: [
                // Highlight kaca di tepi atas card.
                Positioned(
                  top: 0,
                  left: 24,
                  right: 24,
                  height: 1.6,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          Colors.white.withValues(alpha: 0.9),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(26, 30, 26, 26),
                  child: child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ikon field dalam lingkaran oren timbul efek 3D: gradasi, highlight
/// putih di atas, dan bayangan di bawah.
class _OrangeIconBadge extends StatelessWidget {
  const _OrangeIconBadge({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 9, right: 3),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFFC46B), Color(0xFFF97316), Color(0xFFEA580C)],
            stops: [0, 0.55, 1],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.55),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: AppTheme.primaryOrange.withValues(alpha: 0.45),
              blurRadius: 10,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              top: 4,
              left: 8,
              right: 8,
              height: 13,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white.withValues(alpha: 0.65),
                      Colors.white.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            Icon(
              icon,
              size: 20,
              color: Colors.white,
              shadows: [
                Shadow(
                  color: const Color(0xFF9A3412).withValues(alpha: 0.55),
                  offset: const Offset(0, 1.5),
                  blurRadius: 2,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Tombol Masuk gradasi oren glossy: highlight di separuh atas,
/// bayangan di bawah, dan animasi sedikit turun saat ditekan.
class _GlossyLoginButton extends StatefulWidget {
  const _GlossyLoginButton({
    required this.isSubmitting,
    required this.onPressed,
  });

  final bool isSubmitting;
  final VoidCallback? onPressed;

  @override
  State<_GlossyLoginButton> createState() => _GlossyLoginButtonState();
}

class _GlossyLoginButtonState extends State<_GlossyLoginButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value && mounted) {
      setState(() => _pressed = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(22);
    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(0, _pressed ? 2.5 : 0, 0),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFFFFB25E),
              AppTheme.accentOrange,
              AppTheme.primaryOrange,
            ],
            stops: [0, 0.5, 1],
          ),
          borderRadius: radius,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.5),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: AppTheme.primaryOrange.withValues(
                alpha: _pressed ? 0.32 : 0.48,
              ),
              blurRadius: _pressed ? 14 : 26,
              offset: Offset(0, _pressed ? 5 : 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            children: [
              // Kilau glossy di separuh atas tombol.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 28,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withValues(alpha: 0.42),
                          Colors.white.withValues(alpha: 0.04),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              FilledButton(
                onPressed: widget.onPressed,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  disabledBackgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(58),
                  shape: RoundedRectangleBorder(borderRadius: radius),
                  textStyle: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                    shadows: [
                      Shadow(
                        color: Color(0x669A3412),
                        offset: Offset(0, 1.5),
                        blurRadius: 3,
                      ),
                    ],
                  ),
                ),
                child: widget.isSubmitting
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
                          Icon(Icons.arrow_forward_rounded, size: 19),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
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
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.6)),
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
