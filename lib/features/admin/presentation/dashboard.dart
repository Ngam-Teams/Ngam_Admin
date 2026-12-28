// =============================================================================
// Dashboard
// Master layout for the Ngam Admin Super Admin portal (Production & Staging).
// 100% live Supabase telemetry — ZERO hardcoded or mock numbers.
// =============================================================================

import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/router/app_router.dart';
import '../../../core/services/admin_env_service.dart';
import '../../../core/services/app_update_service.dart';
import '../../../widgets/env_switcher_widget.dart';
import '../data/api_service.dart';
import 'billing_view.dart';
import 'business_directory_view.dart';
import 'db_health_view.dart';
import 'disputes_view.dart';
import 'feed_moderation_view.dart';
import 'feed_music_library_view.dart';
import 'impersonation_view.dart';
import 'kyc_verification_view.dart';
import 'payout_clearinghouse_view.dart';
import 'platform_revenue_view.dart';
import 'settings_view.dart';
import 'subscription_manager_view.dart';
import 'support_tickets_view.dart';
import 'system_control_view.dart';
import 'widgets/bottom_nav.dart';

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});

  /// Preserves sidebar expanded/collapsed state across tab & route changes.
  static final ValueNotifier<bool> isExpandedNotifier =
      ValueNotifier<bool>(true);

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final ApiService _api = ApiService();
  final NumberFormat _currFmt =
      NumberFormat.currency(locale: 'en_MY', symbol: 'RM ');

  int _selectedIndex = 0;
  String? _activeSubView;
  bool _refreshingOverview = false;

  late Future<Map<String, dynamic>> _overviewFuture;
  Stream<List<Map<String, dynamic>>>? _openTicketsStream;
  Stream<List<Map<String, dynamic>>>? _disputesStream;

  @override
  void initState() {
    super.initState();
    _overviewFuture = _api.fetchDashboardOverview();
    _initRealtimeStreams();
    AppUpdateService.checkOnStartup(context);
  }

  void _initRealtimeStreams() {
    final client = AdminEnvService.instance.client;
    if (client.auth.currentUser != null) {
      _openTicketsStream = client
          .from('support_tickets')
          .stream(primaryKey: ['id'])
          .eq('status', 'open');
      _disputesStream = _api.watchDisputes();
    } else {
      _openTicketsStream = null;
      _disputesStream = null;
    }
  }

  Future<void> _refreshOverview() async {
    if (_refreshingOverview) return;
    setState(() {
      _refreshingOverview = true;
      _overviewFuture = _api.fetchDashboardOverview();
    });
    try {
      await _overviewFuture;
    } catch (_) {
      // Error is handled by FutureBuilder UI state
    } finally {
      if (mounted) {
        setState(() => _refreshingOverview = false);
      }
    }
  }

  void _openSubView(String subView) {
    setState(() => _activeSubView = subView);
  }

  void _closeSubView() {
    setState(() {
      _activeSubView = null;
      _overviewFuture = _api.fetchDashboardOverview();
    });
  }

  static const _navItems = [
    (icon: HugeIcons.strokeRoundedHome11, label: 'Ringkasan'),
    (icon: HugeIcons.strokeRoundedNote01, label: 'Premis'),
    (icon: HugeIcons.strokeRoundedInvoice01, label: 'Bil'),
    (icon: HugeIcons.strokeRoundedRocket, label: 'DevOps'),
    (icon: HugeIcons.strokeRoundedSettings01, label: 'Tetapan'),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        final isCompactHeight = constraints.maxHeight < 520;
        final useSidebar = constraints.maxWidth >= 768 || isLandscape;
        return Scaffold(
          backgroundColor: const Color(0xFF0A0A14),
          extendBody: true,
          bottomNavigationBar: useSidebar ? null : _buildBottomNav(),
          body: SafeArea(
            bottom: false,
            child: useSidebar
                ? Row(
                    children: [
                      _buildNavigationRail(
                        isCompactHeight: isCompactHeight,
                        maxAvailableWidth: constraints.maxWidth,
                      ),
                      Expanded(child: _buildContent(useSidebar)),
                    ],
                  )
                : _buildContent(useSidebar),
          ),
        );
      },
    );
  }

  Widget _buildBottomNav() {
    return BottomNav(
      currentIndex: _selectedIndex,
      onTap: (index) => setState(() {
        final returningToOverview = index == 0 && (_selectedIndex != 0 || _activeSubView != null);
        _selectedIndex = index;
        _activeSubView = null;
        if (returningToOverview) {
          _overviewFuture = _api.fetchDashboardOverview();
        }
      }),
      items: _navItems.map((item) {
        return NavItem(
          icon: item.icon,
          title: item.label,
        );
      }).toList(),
    );
  }

  // ---------------------------------------------------------------------------
  // Navigation Rail (Floating Collapsible Liquid Glass Sidebar)
  // ---------------------------------------------------------------------------

  Widget _buildNavigationRail({
    bool isCompactHeight = false,
    double maxAvailableWidth = 1000,
  }) {
    final user = AdminEnvService.instance.client.auth.currentUser;
    final String adminName = (user?.userMetadata?['full_name'] ??
            user?.email?.split('@').first ??
            'Super Admin')
        .toString()
        .trim();
    final String adminSub = (user?.email ?? 'Portal Super Admin').toString();
    final double expandedWidth =
        (maxAvailableWidth * 0.35).clamp(190.0, 260.0);
    final double collapsedWidth = isCompactHeight ? 64.0 : 72.0;

    return ValueListenableBuilder<bool>(
      valueListenable: Dashboard.isExpandedNotifier,
      builder: (context, isExpanded, _) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            isCompactHeight ? 10 : 16,
            isCompactHeight ? 8 : 16,
            0,
            isCompactHeight ? 8 : 16,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(isCompactHeight ? 22 : 28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeInOutCubic,
                width: isExpanded ? expandedWidth : collapsedWidth,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius:
                      BorderRadius.circular(isCompactHeight ? 22 : 28),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    SizedBox(height: isCompactHeight ? 8 : 16),

                    // Top Bar (Logo & Expand / Shrink)
                    if (isExpanded)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.asset(
                                'assets/app.png',
                                width: 36,
                                height: 36,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Image.asset(
                                  'assets/splash.png',
                                  width: 36,
                                  height: 36,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF2196F3),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    alignment: Alignment.center,
                                    child: const Text(
                                      'N',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 18,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Ngam',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    'ADMIN',
                                    style: TextStyle(
                                      color: Color(0xFF42A5F5),
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.4,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            _CollapseSidebarButton(
                              onTap: () =>
                                  Dashboard.isExpandedNotifier.value = false,
                            ),
                          ],
                        ),
                      )
                    else
                      _LogoExpandButton(
                        brandName: 'Ngam Admin',
                        onTap: () => Dashboard.isExpandedNotifier.value = true,
                      ),

                    SizedBox(height: isCompactHeight ? 8 : 14),

                    // Admin Profile Section
                    if (isExpanded)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            onTap: () => setState(() {
                              _selectedIndex = 4;
                              _activeSubView = null;
                            }),
                            borderRadius: BorderRadius.circular(12),
                            hoverColor: Colors.white.withValues(alpha: 0.08),
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: isCompactHeight ? 5 : 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.08),
                                ),
                              ),
                              child: Row(
                                children: [
                                  _buildAdminSidebarAvatar(
                                    adminName,
                                    isCompactHeight ? 14 : 17,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          adminName,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 1.5),
                                        Text(
                                          adminSub,
                                          style: TextStyle(
                                            color: Colors.white
                                                .withValues(alpha: 0.45),
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w500,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  HugeIcon(
                                    icon: HugeIcons.strokeRoundedArrowRight01,
                                    size: 15,
                                    color: Colors.white.withValues(alpha: 0.35),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      Tooltip(
                        message: adminName,
                        child: InkWell(
                          onTap: () => setState(() {
                            _selectedIndex = 4;
                            _activeSubView = null;
                          }),
                          borderRadius: BorderRadius.circular(14),
                          child: _buildAdminSidebarAvatar(
                            adminName,
                            isCompactHeight ? 16 : 19,
                          ),
                        ),
                      ),

                    SizedBox(height: isCompactHeight ? 6 : 12),

                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Divider(
                        color: Colors.white.withValues(alpha: 0.08),
                        height: 1,
                      ),
                    ),

                    SizedBox(height: isCompactHeight ? 4 : 8),

                    // Nav items
                    Expanded(
                      child: ListView.separated(
                        padding: EdgeInsets.zero,
                        physics: const ClampingScrollPhysics(),
                        itemCount: _navItems.length,
                        separatorBuilder: (_, __) =>
                            SizedBox(height: isCompactHeight ? 2 : 4),
                        itemBuilder: (context, index) {
                          final item = _navItems[index];
                          final selected =
                              index == _selectedIndex && _activeSubView == null;
                          return _SidebarNavItem(
                            icon: item.icon,
                            label: item.label,
                            selected: selected,
                            isExpanded: isExpanded,
                            isCompactHeight: isCompactHeight,
                            onTap: () => setState(() {
                              final returningToOverview = index == 0 &&
                                  (_selectedIndex != 0 ||
                                      _activeSubView != null);
                              _selectedIndex = index;
                              _activeSubView = null;
                              if (returningToOverview) {
                                _overviewFuture = _api.fetchDashboardOverview();
                              }
                            }),
                          );
                        },
                      ),
                    ),

                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Divider(
                        color: Colors.white.withValues(alpha: 0.08),
                        height: 1,
                      ),
                    ),
                    SizedBox(height: isCompactHeight ? 4 : 6),

                    // Sign Out
                    _SidebarNavItem(
                      icon: HugeIcons.strokeRoundedLogout02,
                      label: 'Log Keluar',
                      selected: false,
                      isExpanded: isExpanded,
                      isCompactHeight: isCompactHeight,
                      onTap: () => _confirmAdminSignOut(context),
                    ),

                    SizedBox(height: isCompactHeight ? 8 : 16),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildAdminSidebarAvatar(String name, double radius) {
    final String initial = name.isNotEmpty ? name[0].toUpperCase() : 'A';
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: radius * 2,
          height: radius * 2,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: [Color(0xFF42A5F5), Color(0xFF1976D2)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            initial,
            style: TextStyle(
              color: Colors.white,
              fontSize: radius * 0.88,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Positioned(
          right: -1,
          bottom: -1,
          child: Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: const Color(0xFF10B981),
              shape: BoxShape.circle,
              border: Border.all(
                color: const Color(0xFF141826),
                width: 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _confirmAdminSignOut(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: const Color(0xFF141420),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Log Keluar',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'Adakah anda pasti mahu log keluar daripada konsol Ngam Admin (termasuk sesi Production dan Staging)?',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Batal', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Log Keluar'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      resetSuperAdminGuardCache();
      await AdminEnvService.instance.signOutAll();
      if (context.mounted) {
        context.go('/login');
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Content Area
  // ---------------------------------------------------------------------------

  Widget _buildContent(bool isDesktop) {
    final env = AdminEnvService.instance.currentEnv;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        isDesktop ? 32 : 16,
        isDesktop ? 26 : 14,
        isDesktop ? 32 : 16,
        isDesktop ? 24 : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top bar
          Row(
            children: [
              if (_activeSubView != null) ...[
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: _closeSubView,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.10),
                        ),
                      ),
                      child: const Center(
                        child: HugeIcon(
                          icon: HugeIcons.strokeRoundedArrowLeft01,
                          color: Colors.white,
                          size: 18,
                          strokeWidth: 2.2,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _pageTitle,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: isDesktop ? 25 : 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Portal Super Admin · ${env.label}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.48),
                        fontSize: isDesktop ? 13 : 12,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _buildTopBarActions(),
            ],
          ),

          const SizedBox(height: 14),

          // Staging safety banner (visible only when connected to Staging DB)
          const StagingBannerStrip(),

          // Page body
          Expanded(child: _buildPageBody(isDesktop)),
        ],
      ),
    );
  }

  String get _pageTitle {
    if (_activeSubView != null) {
      return switch (_activeSubView) {
        'kyc' => 'Pengesahan KYC',
        'payouts' => 'Pelepasan DuitNow',
        'impersonation' => 'Diagnostik Peniaga',
        'killswitch' => 'Kawalan Platform',
        'revenue' => 'Hasil Platform',
        'subscriptions' => 'Pelan Langganan',
        'tickets' => 'Tiket Sokongan',
        'disputes' => 'Pusat Pertikaian',
        'feed_moderation' => 'Moderasi Feed',
        'music' => 'Pustaka Muzik Feed',
        _ => 'Super Admin',
      };
    }
    return switch (_selectedIndex) {
      0 => 'Ringkasan',
      1 => 'Direktori Premis',
      2 => 'Bil Bulanan',
      3 => 'DevOps',
      4 => 'Tetapan',
      _ => 'Admin',
    };
  }

  Widget _buildPageBody(bool isDesktop) {
    if (_activeSubView != null) {
      return switch (_activeSubView) {
        'kyc' => KycVerificationView(onBack: _closeSubView),
        'payouts' => PayoutClearinghouseView(onBack: _closeSubView),
        'impersonation' => ImpersonationView(onBack: _closeSubView),
        'killswitch' => SystemControlView(onBack: _closeSubView),
        'revenue' => PlatformRevenueView(onBack: _closeSubView),
        'subscriptions' => SubscriptionManagerView(onBack: _closeSubView),
        'tickets' => SupportTicketsView(onBack: _closeSubView),
        'disputes' => DisputesView(onBack: _closeSubView),
        'feed_moderation' => FeedModerationView(onBack: _closeSubView),
        'music' => FeedMusicLibraryView(onBack: _closeSubView),
        _ => _buildOverviewPage(isDesktop),
      };
    }
    return IndexedStack(
      index: _selectedIndex.clamp(0, 4),
      children: [
        _buildOverviewPage(isDesktop),
        const BusinessDirectoryView(),
        const BillingView(),
        const DbHealthView(),
        const SettingsView(),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Overview Page – 100% Live Telemetry
  // ---------------------------------------------------------------------------

  Widget _buildOverviewPage(bool isDesktop) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _overviewFuture,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final isLoading =
            snapshot.connectionState == ConnectionState.waiting && data == null;
        final rev = (data?['platformRevenue'] as num?)?.toDouble() ?? 0.0;
        final invoiceRev =
            (data?['invoiceRevenue'] as num?)?.toDouble() ?? 0.0;
        final businesses = (data?['totalBusinesses'] as num?)?.toInt() ?? 0;
        final active = (data?['activeCount'] as num?)?.toInt() ?? 0;
        final trial = (data?['trialCount'] as num?)?.toInt() ?? 0;
        final suspended = (data?['suspendedCount'] as num?)?.toInt() ?? 0;

        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;

            return RefreshIndicator(
              color: const Color(0xFF6C63FF),
              backgroundColor: const Color(0xFF141827),
              onRefresh: _refreshOverview,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 160),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (snapshot.hasError)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: Colors.redAccent.withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          children: [
                            const HugeIcon(
                              icon: HugeIcons.strokeRoundedAlert02,
                              color: Colors.redAccent,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Gagal memuatkan data ringkasan: ${snapshot.error}',
                                style: const TextStyle(
                                    color: Colors.redAccent, fontSize: 12.5),
                              ),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: _refreshOverview,
                              child: const Text('Cuba Semula'),
                            ),
                          ],
                        ),
                      ),

                    // 1. 4 KPI Stat Cards (100% Live)
                    _buildAdminOverviewStats(
                      width: width,
                      isLoading: isLoading,
                      rev: rev,
                      revBadge: invoiceRev > 0 ? 'Invois' : 'Komisen & MRR',
                      businesses: businesses,
                      trial: trial,
                      active: active,
                      suspended: suspended,
                    ),
                    const SizedBox(height: 22),

                    // 2. Pusat Kawalan Pantas Super Admin (10 Live Modules)
                    _buildSuperAdminCommandCenter(data, isLoading),
                    const SizedBox(height: 22),

                    // 3. Recent Activity + Live System Snapshot + Quick Actions
                    if (width >= 1000)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 2,
                            child: _buildRecentActivity(data, isLoading),
                          ),
                          const SizedBox(width: 22),
                          Expanded(
                            flex: 1,
                            child: Column(
                              children: [
                                _buildSystemHealth(data, isLoading),
                                const SizedBox(height: 22),
                                _buildQuickActions(),
                              ],
                            ),
                          ),
                        ],
                      )
                    else
                      Column(
                        children: [
                          _buildRecentActivity(data, isLoading),
                          const SizedBox(height: 22),
                          _buildSystemHealth(data, isLoading),
                          const SizedBox(height: 22),
                          _buildQuickActions(),
                        ],
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildAdminOverviewStats({
    required double width,
    required bool isLoading,
    required double rev,
    required String revBadge,
    required int businesses,
    required int trial,
    required int active,
    required int suspended,
  }) {
    final card0 = _buildAdminStatCard(
      label: 'Hasil Platform',
      value: isLoading ? '...' : _currFmt.format(rev),
      badge: revBadge,
      badgeColor: const Color(0xFF6C63FF),
      icon: HugeIcons.strokeRoundedChartIncrease,
      accentColor: const Color(0xFF6C63FF),
      onTap: () => _openSubView('revenue'),
    );
    final card1 = _buildAdminStatCard(
      label: 'Jumlah Premis',
      value: isLoading ? '...' : '$businesses',
      badge: trial > 0 ? '$trial Percubaan' : 'Berdaftar',
      badgeColor: const Color(0xFF4ECDC4),
      icon: HugeIcons.strokeRoundedBuilding03,
      accentColor: const Color(0xFF4ECDC4),
      onTap: () => setState(() {
        _selectedIndex = 1;
        _activeSubView = null;
      }),
    );
    final card2 = _buildAdminStatCard(
      label: 'Langganan Aktif',
      value: isLoading ? '...' : '$active',
      badge: 'Aktif',
      badgeColor: const Color(0xFF44CF6C),
      icon: HugeIcons.strokeRoundedTickDouble01,
      accentColor: const Color(0xFF44CF6C),
      onTap: () => _openSubView('subscriptions'),
    );
    final card3 = _buildAdminStatCard(
      label: 'Akaun Digantung',
      value: isLoading ? '...' : '$suspended',
      badge: suspended > 0 ? 'Perhatian' : 'Bersih',
      badgeColor:
          suspended > 0 ? const Color(0xFFFF6B6B) : const Color(0xFF10B981),
      icon: HugeIcons.strokeRoundedCancel01,
      accentColor:
          suspended > 0 ? const Color(0xFFFF6B6B) : const Color(0xFF10B981),
      onTap: () => setState(() {
        _selectedIndex = 1;
        _activeSubView = null;
      }),
    );

    if (width >= 1000) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: card0),
            const SizedBox(width: 12),
            Expanded(child: card1),
            const SizedBox(width: 12),
            Expanded(child: card2),
            const SizedBox(width: 12),
            Expanded(child: card3),
          ],
        ),
      );
    } else {
      return Column(
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: card0),
                const SizedBox(width: 12),
                Expanded(child: card1),
              ],
            ),
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: card2),
                const SizedBox(width: 12),
                Expanded(child: card3),
              ],
            ),
          ),
        ],
      );
    }
  }

  Widget _buildAdminStatCard({
    required String label,
    required String value,
    required String badge,
    required Color badgeColor,
    required dynamic icon,
    required Color accentColor,
    VoidCallback? onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        splashColor: Colors.transparent,
        highlightColor: Colors.white.withValues(alpha: 0.05),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: accentColor.withValues(alpha: 0.22),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: accentColor.withValues(alpha: 0.08),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: HugeIcon(
                      icon: icon,
                      color: accentColor,
                      size: 20,
                      strokeWidth: 2.1,
                    ),
                  ),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        badge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: badgeColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Live System Health Snapshot (Real PostgreSQL Metrics via RPC)
  // ---------------------------------------------------------------------------

  Widget _buildSystemHealth(Map<String, dynamic>? data, bool isLoading) {
    final dbHealth = data?['dbHealth'] as Map<String, dynamic>?;
    final pingMs = (data?['pingMs'] as num?)?.toInt();

    final activeConns = (dbHealth?['active_connections'] as num?)?.toInt();
    final maxConns = (dbHealth?['max_connections'] as num?)?.toInt();
    final cacheHitRate = (dbHealth?['cache_hit_rate'] as num?)?.toDouble();
    final dbSizeMb = (dbHealth?['db_size_mb'] as num?)?.toDouble();

    final Color pingColor = pingMs == null
        ? Colors.white54
        : (pingMs < 400
            ? const Color(0xFF44CF6C)
            : (pingMs < 1000
                ? const Color(0xFFF59E0B)
                : const Color(0xFFEF4444)));

    return _buildPanel(
      title: 'Status Pangkalan Data',
      icon: HugeIcons.strokeRoundedActivity01,
      trailing: TextButton(
        onPressed: () => setState(() {
          _selectedIndex = 3;
          _activeSubView = null;
        }),
        child: const Text(
          'DevOps',
          style: TextStyle(
            color: Color(0xFF9C96FF),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      child: isLoading
          ? const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFF6C63FF),
                ),
              ),
            )
          : Column(
              children: [
                _buildHealthRow(
                  'Kependaman API',
                  pingMs != null ? '$pingMs ms' : '—',
                  pingColor,
                ),
                const SizedBox(height: 12),
                if (dbHealth != null) ...[
                  _buildHealthRow(
                    'Sambungan Aktif',
                    maxConns != null
                        ? '${activeConns ?? 0} / $maxConns'
                        : '${activeConns ?? 0}',
                    const Color(0xFF6C63FF),
                  ),
                  const SizedBox(height: 12),
                  _buildHealthRow(
                    'Kadar Cache DB',
                    cacheHitRate != null
                        ? '${cacheHitRate.toStringAsFixed(1)}%'
                        : '—',
                    (cacheHitRate ?? 0) >= 90
                        ? const Color(0xFF44CF6C)
                        : const Color(0xFFF59E0B),
                  ),
                  const SizedBox(height: 12),
                  _buildHealthRow(
                    'Saiz Pangkalan Data',
                    dbSizeMb != null
                        ? '${dbSizeMb.toStringAsFixed(1)} MB'
                        : '—',
                    const Color(0xFF4ECDC4),
                  ),
                ] else
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                      ),
                    ),
                    child: const Text(
                      'RPC get_db_health_metrics belum dipasang pada projek Supabase ini. Jalankan migrasi SQL terbaru untuk metrik penuh.',
                      style: TextStyle(
                        color: Color(0xFFFBBF24),
                        fontSize: 11.5,
                        height: 1.4,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildHealthRow(String label, String value, Color color) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.65),
              fontSize: 13.5,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
            const SizedBox(width: 8),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Live Recent Activity (from `audit_logs` / recent `businesses`)
  // ---------------------------------------------------------------------------

  Widget _buildRecentActivity(Map<String, dynamic>? data, bool isLoading) {
    final raw = (data?['recentActivity'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const <Map<String, dynamic>>[];

    return _buildPanel(
      title: 'Aktiviti Terkini',
      icon: HugeIcons.strokeRoundedClock01,
      child: isLoading
          ? const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFF6C63FF),
                ),
              ),
            )
          : raw.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'Belum ada aktiviti sistem direkodkan dalam pangkalan data ini.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.5),
                        fontSize: 13,
                      ),
                    ),
                  ),
                )
              : Column(
                  children: raw.map((a) {
                    final type = (a['type'] ?? '').toString().toLowerCase();
                    final severity =
                        (a['severity'] ?? 'info').toString().toLowerCase();
                    final title = (a['title'] ?? 'Aktiviti Sistem').toString();
                    final subtitle = (a['subtitle'] ?? '').toString();
                    final timeStr =
                        _formatRelativeTime((a['created_at'] ?? '').toString());
                    final Color col = _activityColor(type, severity);
                    final dynamic icon = _activityIcon(type, severity);

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: col.withValues(alpha: 0.15),
                              shape: BoxShape.circle,
                            ),
                            child: HugeIcon(icon: icon, color: col, size: 18),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    height: 1.35,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  subtitle.isNotEmpty
                                      ? '$subtitle · $timeStr'
                                      : timeStr,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.48),
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
    );
  }

  Color _activityColor(String type, String severity) {
    if (severity == 'critical' ||
        type.contains('suspend') ||
        type.contains('reject')) {
      return const Color(0xFFFF6B6B);
    }
    if (severity == 'warning' || type.contains('setting')) {
      return const Color(0xFFF59E0B);
    }
    if (type.contains('payout') ||
        type.contains('invoice') ||
        type.contains('paid')) {
      return const Color(0xFF10B981);
    }
    if (type.contains('business')) {
      return const Color(0xFF4ECDC4);
    }
    return const Color(0xFF6C63FF);
  }

  dynamic _activityIcon(String type, String severity) {
    if (severity == 'critical' || type.contains('suspend')) {
      return HugeIcons.strokeRoundedShield01;
    }
    if (type.contains('payout')) return HugeIcons.strokeRoundedBank;
    if (type.contains('invoice') || type.contains('bill')) {
      return HugeIcons.strokeRoundedInvoice01;
    }
    if (type.contains('business')) return HugeIcons.strokeRoundedBuilding03;
    if (type.contains('setting')) return HugeIcons.strokeRoundedSettings01;
    return HugeIcons.strokeRoundedActivity01;
  }

  String _formatRelativeTime(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return 'Baru direkod';
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'Baru sahaja';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m lalu';
    if (diff.inHours < 24) return '${diff.inHours}j lalu';
    if (diff.inDays < 7) return '${diff.inDays}h lalu';
    return DateFormat('dd MMM yyyy').format(dt);
  }

  String _compactRm(double amount) {
    if (amount >= 1000000) {
      return 'RM ${(amount / 1000000).toStringAsFixed(1)}M';
    }
    if (amount >= 1000) {
      return 'RM ${(amount / 1000).toStringAsFixed(1)}k';
    }
    return 'RM ${amount.toStringAsFixed(0)}';
  }

  // ---------------------------------------------------------------------------
  // Command Center (10 Live Super Admin Modules — Zero Hardcoded Badges)
  // ---------------------------------------------------------------------------

  Widget _buildSuperAdminCommandCenter(
    Map<String, dynamic>? data,
    bool isLoading,
  ) {
    final client = AdminEnvService.instance.client;
    final pendingKyc = (data?['pendingKycCount'] as num?)?.toInt() ?? 0;
    final pendingPayoutCount =
        (data?['pendingPayoutCount'] as num?)?.toInt() ?? 0;
    final pendingPayoutAmt =
        (data?['pendingPayoutAmount'] as num?)?.toDouble() ?? 0.0;
    final activeCount = (data?['activeCount'] as num?)?.toInt() ?? 0;
    final totalBiz = (data?['totalBusinesses'] as num?)?.toInt() ?? 0;
    final anyKillSwitch = data?['anyKillSwitchActive'] == true;
    final platformRev = (data?['platformRevenue'] as num?)?.toDouble() ?? 0.0;
    final pendingReports =
        (data?['pendingReportsCount'] as num?)?.toInt() ?? 0;
    final activeMusic = (data?['activeMusicCount'] as num?)?.toInt() ?? 0;

    return StreamBuilder<AuthState>(
      stream: client.auth.onAuthStateChange,
      builder: (context, _) {
        final isSignedIn = client.auth.currentUser != null;
        return StreamBuilder<List<Map<String, dynamic>>>(
          stream: isSignedIn ? _openTicketsStream : null,
          builder: (context, ticketSnap) {
            final openTickets = ticketSnap.data?.length ?? 0;
            final ticketBadge = !isSignedIn
                ? 'Perlu Log Masuk'
                : (openTickets > 0 ? '$openTickets Baru' : 'Semua Selesai');
            final ticketBadgeColor = !isSignedIn
                ? const Color(0xFFF59E0B)
                : (openTickets > 0
                    ? const Color(0xFFEF4444)
                    : const Color(0xFF10B981));

            return StreamBuilder<List<Map<String, dynamic>>>(
              stream: isSignedIn ? _disputesStream : null,
              builder: (context, dispSnap) {
                final allDisp =
                    dispSnap.data ?? const <Map<String, dynamic>>[];
                final activeDisp = allDisp.where((d) {
                  final st = (d['status'] ?? '').toString();
                  return !st.startsWith('resolved_') && st != 'withdrawn';
                }).length;
                final medDisp = allDisp.where((d) {
                  final st = (d['status'] ?? '').toString();
                  return st == 'escalated' || st == 'under_review';
                }).length;
                final dispBadge = !isSignedIn
                    ? 'Perlu Log Masuk'
                    : (medDisp > 0
                        ? '$medDisp Mediator'
                        : (activeDisp > 0 ? '$activeDisp Aktif' : 'Tiada Kes'));
                final dispBadgeColor = !isSignedIn
                    ? const Color(0xFFF59E0B)
                    : (medDisp > 0
                        ? const Color(0xFFA855F7)
                        : (activeDisp > 0
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF10B981)));

                final cards = <Widget>[
                  _buildCommandCard((
                    title: 'Pengesahan KYC',
                    subtitle: 'Semak dokumen SSM, IC pemilik dan kelulusan',
                    icon: HugeIcons.strokeRoundedLegal01,
                    color: const Color(0xFF6C63FF),
                    badge: isLoading
                        ? '...'
                        : (pendingKyc > 0 ? '$pendingKyc Menunggu' : 'Selesai'),
                    badgeColor: pendingKyc > 0
                        ? const Color(0xFFF59E0B)
                        : const Color(0xFF10B981),
                    subView: 'kyc',
                  )),
                  _buildCommandCard((
                    title: 'Pelepasan DuitNow',
                    subtitle: 'Proses pengeluaran dana escrow ke bank peniaga',
                    icon: HugeIcons.strokeRoundedBank,
                    color: const Color(0xFF10B981),
                    badge: isLoading
                        ? '...'
                        : (pendingPayoutCount > 0
                            ? _compactRm(pendingPayoutAmt)
                            : 'Tiada Tuntutan'),
                    badgeColor: pendingPayoutCount > 0
                        ? const Color(0xFFF59E0B)
                        : const Color(0xFF10B981),
                    subView: 'payouts',
                  )),
                  _buildCommandCard((
                    title: 'Diagnostik Peniaga',
                    subtitle: 'Semak pesanan, tempahan dan baki kedai secara langsung',
                    icon: HugeIcons.strokeRoundedUserAccount,
                    color: const Color(0xFFF59E0B),
                    badge: isLoading ? '...' : '$activeCount Aktif',
                    badgeColor: const Color(0xFF6C63FF),
                    subView: 'impersonation',
                  )),
                  _buildCommandCard((
                    title: 'Kawalan Kecemasan',
                    subtitle: 'Mod penyelenggaraan, sekatan bayaran dan kadar caj',
                    icon: HugeIcons.strokeRoundedShield01,
                    color: const Color(0xFFEF4444),
                    badge: isLoading
                        ? '...'
                        : (anyKillSwitch ? 'Sekatan Aktif' : 'Operasi Normal'),
                    badgeColor: anyKillSwitch
                        ? const Color(0xFFEF4444)
                        : const Color(0xFF10B981),
                    subView: 'killswitch',
                  )),
                  _buildCommandCard((
                    title: 'Hasil Platform',
                    subtitle: 'Analisis GMV, komisen platform dan MRR langganan',
                    icon: HugeIcons.strokeRoundedChartIncrease,
                    color: const Color(0xFF4ECDC4),
                    badge: isLoading ? '...' : _compactRm(platformRev),
                    badgeColor: const Color(0xFF4ECDC4),
                    subView: 'revenue',
                  )),
                  _buildCommandCard((
                    title: 'Pelan Langganan',
                    subtitle: 'Urus tier Starter, Pro, Enterprise dan caj khas',
                    icon: HugeIcons.strokeRoundedCrown02,
                    color: const Color(0xFF8B5CF6),
                    badge: isLoading ? '...' : '$totalBiz Premis',
                    badgeColor: const Color(0xFF8B5CF6),
                    subView: 'subscriptions',
                  )),
                  _buildCommandCard((
                    title: 'Tiket Sokongan',
                    subtitle: 'Triaj laporan pepijat dan aduan pengguna serta peniaga',
                    icon: HugeIcons.strokeRoundedCustomerSupport,
                    color: const Color(0xFF4ECDC4),
                    badge: ticketBadge,
                    badgeColor: ticketBadgeColor,
                    subView: 'tickets',
                  )),
                  _buildCommandCard((
                    title: 'Pusat Pertikaian',
                    subtitle: 'Perhati chat asal, sertai mediasi dan laksana escrow',
                    icon: HugeIcons.strokeRoundedLegal01,
                    color: const Color(0xFFF59E0B),
                    badge: dispBadge,
                    badgeColor: dispBadgeColor,
                    subView: 'disputes',
                  )),
                  _buildCommandCard((
                    title: 'Moderasi Feed',
                    subtitle: 'Semak laporan kandungan pengguna dan padam pos',
                    icon: HugeIcons.strokeRoundedFlag02,
                    color: const Color(0xFFFF6B6B),
                    badge: isLoading
                        ? '...'
                        : (pendingReports > 0
                            ? '$pendingReports Laporan'
                            : 'Bersih'),
                    badgeColor: pendingReports > 0
                        ? const Color(0xFFFF6B6B)
                        : const Color(0xFF10B981),
                    subView: 'feed_moderation',
                  )),
                  _buildCommandCard((
                    title: 'Pustaka Muzik',
                    subtitle: 'Urus trek audio bebas royalti R2 untuk Ngam Feed',
                    icon: HugeIcons.strokeRoundedMusicNote03,
                    color: const Color(0xFFED0058),
                    badge: isLoading ? '...' : '$activeMusic Trek Aktif',
                    badgeColor: const Color(0xFFED0058),
                    subView: 'music',
                  )),
                ];

                return _buildPanel(
                  title: 'Pusat Kawalan Super Admin',
                  icon: HugeIcons.strokeRoundedCommand,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 960
                          ? 4
                          : (constraints.maxWidth >= 660 ? 3 : 2);
                      return _buildResponsiveCardGrid(cards, cols);
                    },
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildResponsiveCardGrid(List<Widget> cards, int columns) {
    final rows = <Widget>[];
    for (int i = 0; i < cards.length; i += columns) {
      final slice = cards.sublist(
        i,
        (i + columns) > cards.length ? cards.length : (i + columns),
      );
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int c = 0; c < columns; c++) ...[
                if (c > 0) const SizedBox(width: 12),
                Expanded(
                  child: c < slice.length ? slice[c] : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      );
      if (i + columns < cards.length) {
        rows.add(const SizedBox(height: 12));
      }
    }
    return Column(children: rows);
  }

  Widget _buildCommandCard(dynamic cmd) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openSubView(cmd.subView as String),
        borderRadius: BorderRadius.circular(18),
        splashColor: Colors.transparent,
        highlightColor: Colors.white.withValues(alpha: 0.05),
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: (cmd.color as Color).withValues(alpha: 0.22),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: (cmd.color as Color).withValues(alpha: 0.07),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8.5),
                    decoration: BoxDecoration(
                      color: (cmd.color as Color).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: HugeIcon(
                      icon: cmd.icon,
                      color: cmd.color as Color,
                      size: 19,
                      strokeWidth: 2.1,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color:
                            (cmd.badgeColor as Color).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        cmd.badge as String,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: cmd.badgeColor as Color,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                cmd.title as String,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                cmd.subtitle as String,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.55),
                  fontSize: 11.5,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActions() {
    return _buildPanel(
      title: 'Tindakan Pantas',
      icon: HugeIcons.strokeRoundedZap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _QuickActionButton(
            label: 'Semakan KYC Peniaga',
            icon: HugeIcons.strokeRoundedLegal01,
            onTap: () => _openSubView('kyc'),
          ),
          const SizedBox(height: 9),
          _QuickActionButton(
            label: 'Pelepasan DuitNow',
            icon: HugeIcons.strokeRoundedBank,
            onTap: () => _openSubView('payouts'),
          ),
          const SizedBox(height: 9),
          _QuickActionButton(
            label: 'Moderasi Feed',
            icon: HugeIcons.strokeRoundedFlag02,
            onTap: () => _openSubView('feed_moderation'),
          ),
          const SizedBox(height: 9),
          _QuickActionButton(
            label: 'Pusat Pertikaian',
            icon: HugeIcons.strokeRoundedShield01,
            onTap: () => _openSubView('disputes'),
          ),
          const SizedBox(height: 9),
          _QuickActionButton(
            label: 'Tiket Sokongan',
            icon: HugeIcons.strokeRoundedCustomerSupport,
            onTap: () => _openSubView('tickets'),
          ),
          const SizedBox(height: 9),
          _QuickActionButton(
            label: 'Direktori Premis',
            icon: HugeIcons.strokeRoundedNote01,
            onTap: () => setState(() {
              _selectedIndex = 1;
              _activeSubView = null;
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildPanel({
    required String title,
    required dynamic icon,
    required Widget child,
    Widget? trailing,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.13),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6C63FF).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: HugeIcon(
                      icon: icon,
                      color: const Color(0xFF6C63FF),
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  if (trailing != null) trailing,
                ],
              ),
              const SizedBox(height: 18),
              child,
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Top bar actions
  // ---------------------------------------------------------------------------

  Widget _buildTopBarActions() {
    final client = AdminEnvService.instance.client;
    return StreamBuilder<AuthState>(
      stream: client.auth.onAuthStateChange,
      builder: (context, _) {
        final isSignedIn = client.auth.currentUser != null;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const EnvSwitcherBadge(),
            if (_selectedIndex == 0 && _activeSubView == null) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: 'Muat semula data ringkasan',
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: _refreshingOverview ? null : _refreshOverview,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.09),
                        ),
                      ),
                      child: Center(
                        child: _refreshingOverview
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF6C63FF),
                                ),
                              )
                            : const HugeIcon(
                                icon: HugeIcons.strokeRoundedRefresh,
                                color: Colors.white70,
                                size: 18,
                                strokeWidth: 2.1,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 8),
            Tooltip(
              message: 'Tiket Sokongan',
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => _openSubView('tickets'),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.09),
                      ),
                    ),
                    child: const Center(
                      child: HugeIcon(
                        icon: HugeIcons.strokeRoundedNotification02,
                        color: Colors.white70,
                        size: 19,
                        strokeWidth: 2.1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'Pustaka Muzik Feed',
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => _openSubView('music'),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFFED0058).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFED0058).withValues(alpha: 0.45),
                      ),
                    ),
                    child: const Center(
                      child: HugeIcon(
                        icon: HugeIcons.strokeRoundedMusicNote03,
                        color: Color(0xFFED0058),
                        size: 19,
                        strokeWidth: 2.1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: isSignedIn ? 'Profil dan Tetapan' : 'Log Masuk',
              child: InkWell(
                onTap: () => setState(() {
                  _selectedIndex = 4;
                  _activeSubView = null;
                }),
                borderRadius: BorderRadius.circular(20),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CircleAvatar(
                      radius: 19,
                      backgroundColor:
                          const Color(0xFF6C63FF).withValues(alpha: 0.25),
                      child: const HugeIcon(
                        icon: HugeIcons.strokeRoundedUser,
                        color: Color(0xFF9C96FF),
                        size: 18,
                        strokeWidth: 2.1,
                      ),
                    ),
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(
                        width: 11,
                        height: 11,
                        decoration: BoxDecoration(
                          color: isSignedIn
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF59E0B),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFF0A0A14),
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Logo Expand Button (Hover logo -> Expand icon)
// ─────────────────────────────────────────────────────────────────────────────
class _LogoExpandButton extends StatefulWidget {
  final String brandName;
  final VoidCallback onTap;

  const _LogoExpandButton({
    required this.brandName,
    required this.onTap,
  });

  @override
  State<_LogoExpandButton> createState() => _LogoExpandButtonState();
}

class _LogoExpandButtonState extends State<_LogoExpandButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: _isHovered ? 'Kembangkan bar sisi' : widget.brandName,
      waitDuration: const Duration(milliseconds: 300),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: _isHovered
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _isHovered
                    ? Colors.white.withValues(alpha: 0.18)
                    : Colors.transparent,
                width: 1,
              ),
            ),
            alignment: Alignment.center,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(scale: animation, child: child),
              ),
              child: _isHovered
                  ? const HugeIcon(
                      key: ValueKey('expand_icon'),
                      icon: HugeIcons.strokeRoundedSidebarLeft01,
                      color: Colors.white,
                      size: 20,
                      strokeWidth: 2.1,
                    )
                  : ClipRRect(
                      key: const ValueKey('logo_img'),
                      borderRadius: BorderRadius.circular(10),
                      child: Image.asset(
                        'assets/app.png',
                        width: 36,
                        height: 36,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Image.asset(
                          'assets/splash.png',
                          width: 36,
                          height: 36,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFF2196F3),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            alignment: Alignment.center,
                            child: const Text(
                              'N',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 18,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Collapse Sidebar Button
// ─────────────────────────────────────────────────────────────────────────────
class _CollapseSidebarButton extends StatefulWidget {
  final VoidCallback onTap;

  const _CollapseSidebarButton({required this.onTap});

  @override
  State<_CollapseSidebarButton> createState() => _CollapseSidebarButtonState();
}

class _CollapseSidebarButtonState extends State<_CollapseSidebarButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Kecilkan bar sisi',
      waitDuration: const Duration(milliseconds: 300),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: _isHovered
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _isHovered
                    ? Colors.white.withValues(alpha: 0.18)
                    : Colors.white.withValues(alpha: 0.08),
                width: 1,
              ),
            ),
            child: const Center(
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedSidebarLeft,
                color: Colors.white70,
                size: 18,
                strokeWidth: 2.0,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Sidebar Nav Item
// ─────────────────────────────────────────────────────────────────────────────
class _SidebarNavItem extends StatelessWidget {
  final dynamic icon;
  final String label;
  final bool selected;
  final bool isExpanded;
  final bool isCompactHeight;
  final VoidCallback onTap;

  const _SidebarNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.isExpanded,
    this.isCompactHeight = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (!isExpanded) {
      return Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 300),
        child: Center(
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(isCompactHeight ? 12 : 16),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: isCompactHeight ? 42 : 48,
              height: isCompactHeight ? 42 : 48,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(isCompactHeight ? 12 : 16),
                color: selected
                    ? const Color(0xFF42A5F5).withValues(alpha: 0.18)
                    : Colors.transparent,
                border: Border.all(
                  color: selected
                      ? const Color(0xFF42A5F5).withValues(alpha: 0.35)
                      : Colors.transparent,
                  width: 1,
                ),
              ),
              child: Center(
                child: HugeIcon(
                  icon: icon,
                  color: selected ? const Color(0xFF42A5F5) : Colors.white38,
                  size: isCompactHeight ? 20 : 22,
                  strokeWidth: selected ? 2.3 : 1.9,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: EdgeInsets.symmetric(
            horizontal: 12, vertical: isCompactHeight ? 1.5 : 3),
        padding: EdgeInsets.symmetric(
            horizontal: 14, vertical: isCompactHeight ? 7 : 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: selected
              ? const Color(0xFF42A5F5).withValues(alpha: 0.18)
              : Colors.transparent,
          border: Border.all(
            color: selected
                ? const Color(0xFF42A5F5).withValues(alpha: 0.35)
                : Colors.transparent,
            width: 1,
          ),
        ),
        child: Row(
          children: [
            HugeIcon(
              icon: icon,
              color: selected ? const Color(0xFF42A5F5) : Colors.white38,
              size: isCompactHeight ? 18 : 20,
              strokeWidth: selected ? 2.3 : 1.9,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.white : Colors.white54,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                  fontSize: isCompactHeight ? 13 : 14,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Quick Action Button
// ---------------------------------------------------------------------------

class _QuickActionButton extends StatelessWidget {
  final String label;
  final dynamic icon;
  final VoidCallback onTap;

  const _QuickActionButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: Colors.white.withValues(alpha: 0.06),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: Row(
            children: [
              HugeIcon(
                icon: icon,
                color: const Color(0xFF6C63FF),
                size: 18,
                strokeWidth: 2.1,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              HugeIcon(
                icon: HugeIcons.strokeRoundedArrowRight01,
                color: Colors.white38,
                size: 15,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
