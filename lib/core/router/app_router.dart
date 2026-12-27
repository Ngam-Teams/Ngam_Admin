// =============================================================================
// AppRouter
// GoRouter configuration with super_admin guard (§5.1).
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
import '../../features/admin/data/role_verification_service.dart';
import '../../features/admin/models/business_summary_model.dart';
import '../../features/auth/presentation/login_screen.dart';

// Cached verified super_admin key (`<env>:<uid>`) to avoid redundant DB queries
// on sub-route hops while always re-verifying when switching Production <-> Staging.
String? _verifiedSuperAdminKey;

/// Clears the cached super_admin verification state (call on env switch / sign-out).
void resetSuperAdminGuardCache() {
  _verifiedSuperAdminKey = null;
}

// ---------------------------------------------------------------------------
// ---------------------------------------------------------------------------
class _UnauthorizedScreen extends StatelessWidget {
  const _UnauthorizedScreen();

  @override
  Widget build(BuildContext context) {
    final env = AdminEnvService.instance.currentEnv;
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A14),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const HugeIcon(icon: HugeIcons.strokeRoundedLock, color: Colors.redAccent, size: 56, strokeWidth: 2.1),
            const SizedBox(height: 20),
            const Text(
              'Unauthorized',
              style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'You do not have super_admin access on ${env.label}.',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () => context.go('/login'),
              child: const Text('Back to Login'),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Router
// ---------------------------------------------------------------------------

final appRouter = GoRouter(
  initialLocation: '/login',
  refreshListenable: AdminEnvService.instance.clientVersion,
  redirect: (context, state) async {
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

    final envUidKey = '${AdminEnvService.instance.currentEnv.id}:${user.id}';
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
      builder: (context, state) => Scaffold(
        backgroundColor: const Color(0xFF0A0A14),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: KycVerificationView(onBack: () => context.go('/admin')),
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/admin/payouts',
      builder: (context, state) => Scaffold(
        backgroundColor: const Color(0xFF0A0A14),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: PayoutClearinghouseView(onBack: () => context.go('/admin')),
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/admin/impersonation',
      builder: (context, state) => Scaffold(
        backgroundColor: const Color(0xFF0A0A14),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ImpersonationView(onBack: () => context.go('/admin')),
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/admin/system-controls',
      builder: (context, state) => Scaffold(
        backgroundColor: const Color(0xFF0A0A14),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SystemControlView(onBack: () => context.go('/admin')),
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/admin/revenue',
      builder: (context, state) => Scaffold(
        backgroundColor: const Color(0xFF0A0A14),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: PlatformRevenueView(onBack: () => context.go('/admin')),
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/admin/subscriptions',
      builder: (context, state) => Scaffold(
        backgroundColor: const Color(0xFF0A0A14),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SubscriptionManagerView(onBack: () => context.go('/admin')),
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/admin/business',
      builder: (context, state) {
        final business = state.extra as BusinessSummaryModel;
        return BusinessProfilePage(business: business);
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
