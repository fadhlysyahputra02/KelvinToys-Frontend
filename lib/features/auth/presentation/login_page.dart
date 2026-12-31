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
import '../data/last_username_store.dart';
import 'auth_controller.dart';

/// Asset ilustrasi mainan anak untuk panel login (web & mobile).
const String _loginToysAsset = 'assets/images/kelvin_toys_login_toys.webp';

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
        backgroundColor: Colors.white,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 920;
            if (isWide) {
              return _buildWideLayout(context, noticeMessage: noticeMessage);
            }
            return _buildMobileLayout(context, noticeMessage: noticeMessage);
          },
        ),
      ),
    );
  }

  /// Web / layar lebar: panel oren besar di kiri berisi judul dan ilustrasi
  /// mainan, form login bersih di kanan.
  Widget _buildWideLayout(
    BuildContext context, {
    required String? noticeMessage,
  }) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Expanded(flex: 11, child: _BrandPanel()),
          Expanded(
            flex: 10,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 32),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: MediaQuery.sizeOf(context).height - 112,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: _buildFormColumn(
                      context,
                      noticeMessage: noticeMessage,
                      showBrandHeader: true,
                      pillFields: false,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Mobile: kepala gradasi oren dengan gelombang putih di bawahnya,
  /// ilustrasi mainan menyatu di kaki kepala, form di area putih.
  Widget _buildMobileLayout(
    BuildContext context, {
    required String? noticeMessage,
  }) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _MobileBrandHeader(),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: _buildFormColumn(
                  context,
                  noticeMessage: noticeMessage,
                  showBrandHeader: false,
                  pillFields: true,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _fieldDecoration({
    required String label,
    required String hint,
    required IconData icon,
    required bool focused,
    required bool pill,
    String? errorText,
    Widget? suffixIcon,
  }) {
    final radius = pill ? 999.0 : 18.0;
    OutlineInputBorder border(Color color, [double width = 1]) {
      return OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: BorderSide(color: color, width: width),
      );
    }

    return InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: errorText,
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: focused ? const Color(0xFFFFF7ED) : const Color(0xFFF6F7F9),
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
      prefixIcon: Icon(
        icon,
        size: 21,
        color: focused ? AppTheme.deepOrange : AppTheme.mutedText,
      ),
      contentPadding: EdgeInsets.fromLTRB(pill ? 8 : 4, 19, 16, 17),
      border: border(Colors.transparent),
      enabledBorder: border(Colors.transparent),
      disabledBorder: border(Colors.transparent),
      focusedBorder: border(AppTheme.primaryOrange, 1.7),
      errorBorder: border(const Color(0xFFB3261E), 1.25),
      focusedErrorBorder: border(const Color(0xFFB3261E), 1.7),
    );
  }

  Widget _buildFormColumn(
    BuildContext context, {
    required String? noticeMessage,
    required bool showBrandHeader,
    required bool pillFields,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final buttonRadius = pillFields ? 999.0 : 18.0;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showBrandHeader) ...[
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              BrandLogo(size: 52, borderRadius: 16, padding: 5),
              SizedBox(width: 12),
              Text(
                'Kelvin Toys',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: AppTheme.inkText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 34),
        ],
        Text(
          'Selamat datang kembali',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            color: AppTheme.inkText,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Masuk ke akun toko Anda',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: AppTheme.mutedText,
          ),
        ),
        const SizedBox(height: 30),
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
                  color: AppTheme.inkText,
                ),
                decoration: _fieldDecoration(
                  label: 'Username',
                  hint: 'Masukkan username',
                  icon: Icons.person_outline_rounded,
                  focused: _usernameFocusNode.hasFocus,
                  pill: pillFields,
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
                  color: AppTheme.inkText,
                  letterSpacing: 0.4,
                ),
                decoration: _fieldDecoration(
                  label: 'Password',
                  hint: 'Masukkan password',
                  icon: Icons.lock_outline_rounded,
                  focused: _passwordFocusNode.hasFocus,
                  pill: pillFields,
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
              const SizedBox(height: 26),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [AppTheme.accentOrange, AppTheme.primaryOrange],
                  ),
                  borderRadius: BorderRadius.circular(buttonRadius),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x40EA580C),
                      blurRadius: 24,
                      offset: Offset(0, 12),
                    ),
                  ],
                ),
                child: FilledButton(
                  onPressed: _isSubmitting ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    disabledBackgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    minimumSize: const Size.fromHeight(58),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(buttonRadius),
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
                            Icon(Icons.arrow_forward_rounded, size: 19),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 18),
              const AppVersionLabel(),
            ],
          ),
        ),
        const SizedBox(height: 14),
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

/// Panel merek layar lebar: gradasi oren dengan ilustrasi mainan anak di
/// bagian bawah, judul besar, dan chip ringkasan fitur.
class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(36),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFFB923C),
                  AppTheme.accentOrange,
                  AppTheme.primaryOrange,
                ],
              ),
            ),
          ),
          // Strip mainan ditampilkan utuh (fitWidth, tidak di-crop cover)
          // dengan ruang di tepi panel agar boneka, dino, dan mobil tidak
          // terpotong.
          Positioned(
            left: 28,
            right: 28,
            bottom: 24,
            child: Image.asset(
              _loginToysAsset,
              fit: BoxFit.fitWidth,
              filterQuality: FilterQuality.high,
              semanticLabel: 'Ilustrasi mainan anak Kelvin Toys',
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(44, 48, 44, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kelola toko mainan\njadi lebih mudah.',
                  style: theme.textTheme.displaySmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  width: 120,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Kasir, stok, dan pesanan toko mainan '
                  'dalam satu aplikasi yang rapi.',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.92),
                    height: 1.5,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 24),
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
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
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

/// Kepala merek mobile: gradasi oren, logo dan nama di tengah, ilustrasi
/// mainan di kaki kepala, ditutup gelombang putih menuju form.
class _MobileBrandHeader extends StatelessWidget {
  const _MobileBrandHeader();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ClipRect(
      child: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFFFB923C),
                    AppTheme.accentOrange,
                    AppTheme.primaryOrange,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: -70,
            right: -50,
            child: _SoftCircle(
              size: 190,
              color: Colors.white.withValues(alpha: 0.14),
            ),
          ),
          Positioned(
            top: 90,
            left: -80,
            child: _SoftCircle(
              size: 200,
              color: const Color(0xFFE52C2C).withValues(alpha: 0.16),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
              child: Column(
                children: [
                  const BrandLogo(size: 84, borderRadius: 24, padding: 7),
                  const SizedBox(height: 16),
                  Text(
                    'Kelvin Toys',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: Colors.white,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Masuk ke aplikasi kasir & stok',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.white.withValues(alpha: 0.9),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  // Strip mainan utuh selebar kepala (fitWidth, tanpa crop),
                  // lalu ruang kosong untuk gelombang putih di bawahnya agar
                  // gelombang tidak menutupi mainan.
                  Image.asset(
                    _loginToysAsset,
                    width: double.infinity,
                    fit: BoxFit.fitWidth,
                    filterQuality: FilterQuality.high,
                    semanticLabel: 'Ilustrasi mainan anak Kelvin Toys',
                  ),
                  const SizedBox(height: 48),
                ],
              ),
            ),
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: -1,
            child: SizedBox(
              height: 52,
              child: CustomPaint(painter: _WavePainter()),
            ),
          ),
        ],
      ),
    );
  }
}

/// Gelombang putih di kaki kepala mobile, seperti referensi login mobile.
class _WavePainter extends CustomPainter {
  const _WavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white;
    final path = Path()
      ..moveTo(0, size.height * 0.55)
      ..cubicTo(
        size.width * 0.28,
        size.height * 1.15,
        size.width * 0.45,
        size.height * -0.35,
        size.width * 0.72,
        size.height * 0.28,
      )
      ..cubicTo(
        size.width * 0.88,
        size.height * 0.62,
        size.width * 0.96,
        size.height * 0.55,
        size.width,
        size.height * 0.42,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
