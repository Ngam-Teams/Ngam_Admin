import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/admin_env_service.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/utils/pwa_theme_bridge.dart';
import '../../../widgets/ngam_aurora_auth_shell.dart';
import '../../admin/data/role_verification_service.dart';

/// ============================================================================
/// Ngam Admin — Unified Aurora Super Admin Auth Portal
/// 2-Column Desktop + Centered Mobile, real assets/app.png logo, Light & Dark
/// ============================================================================
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _roleService = RoleVerificationService();
  StreamSubscription<AuthState>? _authSub;
  bool _obscurePassword = true;
  bool _loading = false;
  bool _isDark = true;
  bool _isMs = true;
  String? _error;

  late AnimationController _fadeCtrl;
  late Animation<double> _fadeAnim;

  SupabaseClient get _client => AdminEnvService.instance.client;

  @override
  void initState() {
    super.initState();
    applyAppThemeOverlay(_isDark);
    AppUpdateService.getAppVersion();
    AppUpdateService.checkForUpdate();
    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    )..forward();
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOutCubic);

    _bindAuthListener();
  }

  void _bindAuthListener() {
    _authSub?.cancel();
    // Handle Google OAuth redirect return cleanly with strict super_admin check
    _authSub = _client.auth.onAuthStateChange.listen((data) {
      if (data.event == AuthChangeEvent.signedIn && !_loading) {
        _verifySuperAdminAndNavigate();
      }
    });
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _fadeCtrl.dispose();
    super.dispose();
  }

  String _t(String ms, String en) => _isMs ? ms : en;

  Future<bool> _verifySuperAdminAndNavigate() async {
    bool ok = false;
    try {
      ok = await _roleService.isSuperAdmin();
    } catch (_) {
      ok = false;
    }

    if (!ok) {
      try {
        await _client.auth.signOut();
      } catch (_) {}
      resetSuperAdminGuardCache();
      if (mounted) {
        final envLabel = AdminEnvService.instance.currentEnv.label;
        setState(() {
          _loading = false;
          _error = _t(
            'Akses ditolak: Akaun ini bukan Super Admin di $envLabel.',
            'Access denied: This account does not have Super Admin privileges on $envLabel.',
          );
        });
        context.go('/unauthorized');
      }
      return false;
    }

    if (mounted) {
      context.go('/admin');
    }
    return true;
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: kIsWeb ? Uri.base.origin : null,
      );
      if (mounted && _client.auth.currentUser != null) {
        await _verifySuperAdminAndNavigate();
      }
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = _t(
            'Log masuk Google gagal. Sila cuba lagi.',
            'Google sign in failed. Please try again.',
          );
          _loading = false;
        });
      }
    }
  }

  Future<void> _signIn() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final email = _emailCtrl.text.trim();
      final password = _passwordCtrl.text;
      await _client.auth.signInWithPassword(
        email: email,
        password: password,
      );
      final verified = await _verifySuperAdminAndNavigate();
      // Silently pre-authenticate the other DB (Staging <-> Production) ONLY
      // after super_admin access is confirmed on the active DB.
      if (verified) {
        unawaited(
          AdminEnvService.instance.preAuthenticateOtherEnvWithPassword(
            email: email,
            password: password,
          ),
        );
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = _t(
              'Log masuk gagal. Sila cuba lagi.',
              'Sign in failed. Please try again.',
            ));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = NgamAuthPalette(_isDark);

    return Scaffold(
      backgroundColor: palette.scaffoldBg,
      body: FadeTransition(
        opacity: _fadeAnim,
        child: NgamAuroraAuthShell(
          isDark: _isDark,
          productPill: 'Admin',
          pillAccent: const Color(0xFF8B5CF6),
          heroTitle: _t(
            'Kawalan penuh,\noperasi terjamin.',
            'Total control,\nsecure operations.',
          ),
          heroSubtitle: _t(
            'Pusat kawalan Super Admin untuk premis,\npengesahan KYC & operasi platform Ngam.',
            'Super Admin command center for merchants,\nKYC verification & platform operations.',
          ),
          features: [
            NgamAuthFeatureItem(
              icon: HugeIcons.strokeRoundedShield01,
              text: _t(
                'Pengesahan eKYC premis & pemantauan keselamatan masa nyata',
                'Merchant eKYC verification & real-time security monitoring',
              ),
            ),
            NgamAuthFeatureItem(
              icon: HugeIcons.strokeRoundedAnalyticsUp,
              text: _t(
                'Analitik hasil platform, pembayaran & kawalan komisen',
                'Platform revenue analytics, payouts & commission controls',
              ),
            ),
            NgamAuthFeatureItem(
              icon: HugeIcons.strokeRoundedAudit01,
              text: _t(
                'Jejak audit penuh & akses terhad untuk Super Admin sahaja',
                'Full audit trails & restricted access for Super Admins only',
              ),
            ),
          ],
          copyrightText: _t(
            '© 2026 Ngam Admin\nPusat Kawalan Platform',
            '© 2026 Ngam Admin\nPlatform Control Center',
          ),
          onToggleLanguage: () => setState(() => _isMs = !_isMs),
          languageTooltip: _t('Tukar Bahasa', 'Change Language'),
          onToggleTheme: () {
            setState(() => _isDark = !_isDark);
            applyAppThemeOverlay(_isDark);
          },
          themeTooltip: _t('Tukar Tema', 'Toggle Theme'),
          card: _buildAuthForm(palette),
        ),
      ),
    );
  }

  Widget _buildAuthForm(NgamAuthPalette palette) {
    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _t('Log Masuk Admin', 'Admin Sign In'),
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              color: palette.textPrimary,
              fontSize: 21,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _t(
              'Masuk untuk menguruskan platform Ngam',
              'Sign in to manage the Ngam platform',
            ),
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              color: palette.textSecondary,
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
          if (AdminEnvService.instance.isStaging) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  const HugeIcon(
                    icon: HugeIcons.strokeRoundedDatabase01,
                    color: Color(0xFFF59E0B),
                    size: 15,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _t(
                        'Log masuk ke DB Staging',
                        'Signing in to Staging DB',
                      ),
                      style: GoogleFonts.inter(
                        color: const Color(0xFFF59E0B),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await AdminEnvService.instance.switchEnvironment(
                        AdminEnv.production,
                      );
                      resetSuperAdminGuardCache();
                      if (!mounted) return;
                      _bindAuthListener();
                      setState(() => _error = null);
                      if (_client.auth.currentUser != null) {
                        _verifySuperAdminAndNavigate();
                      }
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      _t('Production', 'Production'),
                      style: GoogleFonts.inter(
                        color: const Color(0xFF10B981),
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),

          if (_error != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: NgamAuthPalette.errorRed.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: NgamAuthPalette.errorRed.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  const HugeIcon(
                    icon: HugeIcons.strokeRoundedAlertCircle,
                    color: NgamAuthPalette.errorRed,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _error!,
                      style: GoogleFonts.inter(
                        color: NgamAuthPalette.errorRed,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          Text(
            _t('ALAMAT E-MEL ADMIN', 'ADMIN EMAIL ADDRESS'),
            style: GoogleFonts.inter(
              color: palette.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 5),
          TextFormField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            style: GoogleFonts.inter(color: palette.textPrimary, fontSize: 14),
            decoration: palette.inputDecoration(
              hintText: 'admin@ngam.my',
              prefixIcon: HugeIcons.strokeRoundedMail01,
            ),
            validator: (v) => (v == null || !v.contains('@'))
                ? _t('Masukkan e-mel yang sah', 'Enter a valid email')
                : null,
          ),
          const SizedBox(height: 12),

          Text(
            _t('KATA LALUAN', 'PASSWORD'),
            style: GoogleFonts.inter(
              color: palette.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 5),
          TextFormField(
            controller: _passwordCtrl,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.done,
            style: GoogleFonts.inter(color: palette.textPrimary, fontSize: 14),
            onFieldSubmitted: (_) => _signIn(),
            decoration: palette.inputDecoration(
              hintText: '••••••••',
              prefixIcon: HugeIcons.strokeRoundedLockPassword,
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: HugeIcon(
                  icon: _obscurePassword
                      ? HugeIcons.strokeRoundedViewOff
                      : HugeIcons.strokeRoundedView,
                  color: palette.textSecondary,
                  size: 18,
                ),
              ),
            ),
            validator: (v) => (v == null || v.length < 6)
                ? _t('Kata laluan terlalu pendek', 'Password is too short')
                : null,
          ),
          const SizedBox(height: 18),

          SizedBox(
            height: 46,
            child: ElevatedButton(
              onPressed: _loading ? null : _signIn,
              style: ElevatedButton.styleFrom(
                backgroundColor: NgamAuthPalette.accentBlue,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: _loading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      _t('Log Masuk ke Portal', 'Sign In to Portal'),
                      style: GoogleFonts.outfit(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 12),

          // Divider
          Row(
            children: [
              Expanded(child: Container(height: 1, color: palette.dividerColor)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  _t('atau', 'or'),
                  style: GoogleFonts.inter(
                    color: palette.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Expanded(child: Container(height: 1, color: palette.dividerColor)),
            ],
          ),
          const SizedBox(height: 11),

          // Continue with Google Button
          SizedBox(
            height: 44,
            child: OutlinedButton(
              onPressed: _loading ? null : _handleGoogleSignIn,
              style: OutlinedButton.styleFrom(
                foregroundColor: palette.textPrimary,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: palette.secondaryBtnBg,
                side: BorderSide(color: palette.secondaryBtnBorder, width: 1),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Image.asset('assets/google_logo.png', width: 18, height: 18),
                  const SizedBox(width: 10),
                  Text(
                    _t('Teruskan dengan Google', 'Continue with Google'),
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: palette.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
