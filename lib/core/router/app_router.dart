// =============================================================================
// AppRouter
// GoRouter configuration with strict super_admin guard & env-switch safety.
// Protects all /admin routes – redirects to /login or /unauthorized.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';

import '../services/admin_env_service.dart';
import '../../features/admin/presentation/dashboard.dart';
import '../../features/admin/presentation/business_profile_page.dart';
import '../../features/admin/presentation/kyc_verification_view.dart';
import '../../features/admin/presentation/payout_clearinghouse_view.dart';
import '../../features/admin/presentation/impersonation_view.dart';
import '../../features/admin/presentation/system_control_view.dart';
import '../../features/admin/presentation/platform_revenue_view.dart';
import '../../features/admin/presentation/subscription_manager_view.dart';
import '../../features/admin/presentation/support_tickets_view.dart';
import '../../features/admin/presentation/disputes_view.dart';
import '../../features/admin/presentation/feed_moderation_view.dart';
import '../../features/admin/presentation/feed_music_library_view.dart';
import '../../features/admin/data/role_verification_service.dart';
import '../../features/admin/models/business_summary_model.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../widgets/env_switcher_widget.dart';

// Cached verified super_admin key (`<env>:<uid>`) to avoid redundant DB queries
// on sub-route hops while always re-verifying when switching Production <-> Staging.
String? _verifiedSuperAdminKey;
AdminEnv? _lastRoutedEnv;

/// Clears the cached super_admin verification state (call on env switch / sign-out).
void resetSuperAdminGuardCache() {
  _verifiedSuperAdminKey = null;
}

class _UnauthorizedScreen extends StatelessWidget {
  const _UnauthorizedScreen();

  @override
  Widget build(BuildContext context) {
    final env = AdminEnvService.instance.currentEnv;
    final otherEnv =
        env == AdminEnv.staging ? AdminEnv.production : AdminEnv.staging;
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A14),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.redAccent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: const HugeIcon(
                    icon: HugeIcons.strokeRoundedLock,
                    color: Colors.redAccent,
                    size: 40,
                    strokeWidth: 2.1,
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Akses Ditolak',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Akaun ini tidak mempunyai peranan super_admin pada pangkalan data ${env.label}.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 13.5,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    ElevatedButton(
                      onPressed: () => context.go('/login'),
                      child: const Text('Kembali ke Log Masuk'),
                    ),
                    OutlinedButton(
                      onPressed: () async {
                        resetSuperAdminGuardCache();
                        await AdminEnvService.instance
                            .switchEnvironment(otherEnv);
                        if (context.mounted) {
                          context.go('/login');
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AdminEnvColors.accentFor(otherEnv),
                        side: BorderSide(
                          color: AdminEnvColors.accentFor(otherEnv)
                              .withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text('Tukar ke ${otherEnv.label}'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _standaloneAdminPage(Widget child) {
  return Scaffold(
    backgroundColor: const Color(0xFF0A0A14),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const StagingBannerStrip(),
            Expanded(child: child),
          ],
        ),
      ),
    ),
  );
}

final appRouter = GoRouter(
  initialLocation: '/login',
  refreshListenable: AdminEnvService.instance.clientVersion,
  redirect: (context, state) async {
    final currentEnv = AdminEnvService.instance.currentEnv;
    final envChanged = _lastRoutedEnv != null && _lastRoutedEnv != currentEnv;
    _lastRoutedEnv = currentEnv;

    final client = AdminEnvService.instance.client;
    final user = client.auth.currentUser;
    final loc = state.matchedLocation;
    final isLogin = loc == '/login';
    final isUnauthorized = loc == '/unauthorized';

    if (user == null) {
      _verifiedSuperAdminKey = null;
      if (!isLogin && !isUnauthorized) return '/login';
      return null;
    }

    if (isUnauthorized) return null;

    final envUidKey = '${currentEnv.id}:${user.id}';
    if (_verifiedSuperAdminKey != envUidKey) {
      bool isAdmin = false;
      try {
        isAdmin = await RoleVerificationService(client: client).isSuperAdmin();
      } catch (_) {
        isAdmin = false;
      }

      if (!isAdmin) {
        _verifiedSuperAdminKey = null;
        try {
          await client.auth.signOut();
        } catch (_) {}
        return '/unauthorized';
      }
      _verifiedSuperAdminKey = envUidKey;
    }

    // Never keep stale entity details across a Prod <-> Staging DB switch
    // or when browser refreshed without GoRouter `extra`.
    if (loc == '/admin/business' &&
        (envChanged || state.extra is! BusinessSummaryModel)) {
      return '/admin';
    }

    if (isLogin) return '/admin';
    return null;
  },
  routes: [
    GoRoute(
      path: '/admin',
      builder: (context, state) => const Dashboard(),
    ),
    GoRoute(
      path: '/admin/kyc',
      builder: (context, state) => _standaloneAdminPage(
        KycVerificationView(
          onBack: () => context.go('/admin'),
          standalone: true,
        ),
      ),
    ),
    GoRoute(
      path: '/admin/payouts',
      builder: (context, state) => _standaloneAdminPage(
        PayoutClearinghouseView(
          onBack: () => context.go('/admin'),
          standalone: true,
        ),
      ),
    ),
    GoRoute(
      path: '/admin/impersonation',
      builder: (context, state) => _standaloneAdminPage(
        ImpersonationView(
          onBack: () => context.go('/admin'),
          standalone: true,
        ),
      ),
    ),
    GoRoute(
      path: '/admin/system-controls',
      builder: (context, state) => _standaloneAdminPage(
        SystemControlView(
          onBack: () => context.go('/admin'),
          standalone: true,
        ),
      ),
    ),
    GoRoute(
      path: '/admin/revenue',
      builder: (context, state) => _standaloneAdminPage(
        PlatformRevenueView(
          onBack: () => context.go('/admin'),
          standalone: true,
        ),
      ),
    ),
    GoRoute(
      path: '/admin/subscriptions',
      builder: (context, state) => _standaloneAdminPage(
        SubscriptionManagerView(
          onBack: () => context.go('/admin'),
          standalone: true,
        ),
      ),
    ),
    GoRoute(
      path: '/admin/tickets',
      builder: (context, state) => _standaloneAdminPage(
        SupportTicketsView(
          onBack: () => context.go('/admin'),
          standalone: true,
        ),
      ),
    ),
    GoRoute(
      path: '/admin/disputes',
      builder: (context, state) => _standaloneAdminPage(
        DisputesView(
          onBack: () => context.go('/admin'),
          standalone: true,
        ),
      ),
    ),
    GoRoute(
      path: '/admin/feed-moderation',
      builder: (context, state) => _standaloneAdminPage(
        FeedModerationView(
          onBack: () => context.go('/admin'),
          standalone: true,
        ),
      ),
    ),
    GoRoute(
      path: '/admin/music',
      builder: (context, state) => _standaloneAdminPage(
        FeedMusicLibraryView(
          onBack: () => context.go('/admin'),
          standalone: true,
        ),
      ),
    ),
    GoRoute(
      path: '/admin/business',
      builder: (context, state) {
        final extra = state.extra;
        if (extra is BusinessSummaryModel) {
          return BusinessProfilePage(business: extra);
        }
        return const Dashboard();
      },
    ),
    GoRoute(
      path: '/login',
      builder: (context, state) => const LoginScreen(),
    ),
    GoRoute(
      path: '/unauthorized',
      builder: (context, state) => const _UnauthorizedScreen(),
    ),
  ],
);
