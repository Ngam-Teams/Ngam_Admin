import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:hugeicons/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'widgets/stat_card.dart';
import '../data/api_service.dart';
import '../../../core/services/admin_env_service.dart';
import '../../../core/services/app_update_service.dart';
import '../../../widgets/glass_toast.dart';

class _EcosystemAppStatus {
  final String id;
  final String name;
  final String subtitle;
  final String repo;
  final String prodUrl;
  final String stagingUrl;
  final dynamic icon;
  final Color color;

  String? deployedVersion;
  String? latestRelease;
  String? releaseUrl;
  bool isChecking = false;

  _EcosystemAppStatus({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.repo,
    required this.prodUrl,
    required this.stagingUrl,
    required this.icon,
    required this.color,
  });
}

class DbHealthView extends StatefulWidget {
  const DbHealthView({super.key});

  @override
  State<DbHealthView> createState() => _DbHealthViewState();
}

class _DbHealthViewState extends State<DbHealthView> {
  final ApiService _api = ApiService();
  Timer? _timer;

  bool _loadingDb = true;
  String? _dbError;
  Map<String, dynamic>? _dbMetrics;
  DateTime? _lastCheckedAt;

  late final List<_EcosystemAppStatus> _apps = [
    _EcosystemAppStatus(
      id: 'consumer',
      name: 'Ngam Consumer',
      subtitle: 'Aplikasi pelanggan: carian kedai, tempahan, pesanan & Feed',
      repo: 'Ngam-Teams/Ngam',
      prodUrl: 'https://ngam.dev',
      stagingUrl: 'https://staging.ngam.dev',
      icon: HugeIcons.strokeRoundedSmartPhone01,
      color: const Color(0xFF6C63FF),
    ),
    _EcosystemAppStatus(
      id: 'business',
      name: 'Ngam Business',
      subtitle: 'Portal operasi peniaga: POS, katalog produk, tempahan & analitik',
      repo: 'Ngam-Teams/Ngam_Business',
      prodUrl: 'https://business.ngam.dev',
      stagingUrl: 'https://staging-business.ngam.dev',
      icon: HugeIcons.strokeRoundedStore01,
      color: const Color(0xFF42A5F5),
    ),
    _EcosystemAppStatus(
      id: 'teams',
      name: 'Ngam Teams',
      subtitle: 'Aplikasi staf: kehadiran, komisen, slip gaji & paparan dapur (KDS)',
      repo: 'Ngam-Teams/Ngam_Teams',
      prodUrl: 'https://teams.ngam.dev',
      stagingUrl: 'https://staging-teams.ngam.dev',
      icon: HugeIcons.strokeRoundedUserGroup,
      color: const Color(0xFF10B981),
    ),
    _EcosystemAppStatus(
      id: 'admin',
      name: 'Ngam Admin',
      subtitle: 'Portal Super Admin: KYC, payout, pertikaian, moderasi & DevOps',
      repo: 'Ngam-Teams/Ngam_Admin',
      prodUrl: 'https://admin.ngam.dev',
      stagingUrl: 'https://staging-admin.ngam.dev',
      icon: HugeIcons.strokeRoundedShield01,
      color: const Color(0xFFEF4444),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _fetchDbMetrics();
    _fetchAllAppVersions();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      _fetchDbMetrics(silent: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _fetchAllAppVersions() async {
    if (!mounted) return;
    setState(() {
      for (final a in _apps) {
        a.isChecking = true;
      }
    });
    await Future.wait(_apps.map(_checkAppStatus));
    if (mounted) setState(() {});
  }

  Future<void> _checkAppStatus(_EcosystemAppStatus app) async {
    final isStaging = AdminEnvService.instance.isStaging;
    final targetBase = isStaging ? app.stagingUrl : app.prodUrl;

    try {
      // 1. Live /version.json (fallback to local AppUpdateService version for admin)
      if (app.id == 'admin') {
        app.deployedVersion = 'v${AppUpdateService.currentVersion}';
      } else {
        try {
          final vResp = await http
              .get(Uri.parse(
                  '$targetBase/version.json?t=${DateTime.now().millisecondsSinceEpoch}'))
              .timeout(const Duration(seconds: 6));
          if (vResp.statusCode == 200) {
            final decoded = json.decode(vResp.body);
            if (decoded is Map && decoded['version'] != null) {
              final v = decoded['version'].toString().trim();
              if (v.isNotEmpty) {
                app.deployedVersion = v.startsWith('v') ? v : 'v$v';
              }
            }
          }
        } catch (_) {}
      }

      // 2. Latest GitHub Release
      final ghUri =
          Uri.parse('https://api.github.com/repos/${app.repo}/releases/latest');
      final response = await http
          .get(
            ghUri,
            headers: kIsWeb
                ? const {'Accept': 'application/vnd.github.v3+json'}
                : const {
                    'User-Agent': 'NgamAdminApp',
                    'Accept': 'application/vnd.github.v3+json',
                  },
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final tag = (data['tag_name'] as String? ?? '').trim();
        final htmlUrl = data['html_url'] as String?;
        if (tag.isNotEmpty) {
          app.latestRelease = tag.startsWith('v') ? tag : 'v$tag';
        }
        if (htmlUrl != null && htmlUrl.isNotEmpty) {
          app.releaseUrl = htmlUrl;
        }
      }
    } catch (e) {
      debugPrint('[DbHealthView] Release lookup error (${app.repo}): $e');
    } finally {
      app.isChecking = false;
    }
  }

  Future<void> _fetchDbMetrics({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _loadingDb = true;
        _dbError = null;
      });
    }
    try {
      final metrics = await _api.fetchRealDbHealth();
      if (!mounted) return;
      setState(() {
        _dbMetrics = metrics;
        _dbError = null;
        _loadingDb = false;
        _lastCheckedAt = DateTime.now();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _dbError = e.toString();
        _loadingDb = false;
      });
    }
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      showGlassToast(context, 'Tidak dapat membuka pautan: $url', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final envCfg = AdminEnvService.instance.activeConfig;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth > 800;

        return RefreshIndicator(
          onRefresh: () async {
            await Future.wait([_fetchDbMetrics(), _fetchAllAppVersions()]);
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 160),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Live Ecosystem Versions & CI/CD Links (Zero Fake Deploy Timer)
                _buildEcosystemStatusPanel(isDesktop),
                const SizedBox(height: 30),

                // 2. Database & Server Health Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4ECDC4).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const HugeIcon(
                        icon: HugeIcons.strokeRoundedDatabase01,
                        color: Color(0xFF4ECDC4),
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Kesihatan Pangkalan Data (${envCfg.env.label} • ${envCfg.projectRef})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          if (_lastCheckedAt != null)
                            Text(
                              'Disemak secara langsung pada ${_lastCheckedAt!.hour.toString().padLeft(2, '0')}:${_lastCheckedAt!.minute.toString().padLeft(2, '0')}:${_lastCheckedAt!.second.toString().padLeft(2, '0')}',
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 11.5),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => _fetchDbMetrics(),
                      tooltip: 'Muat semula metrik DB',
                      icon: const HugeIcon(
                        icon: HugeIcons.strokeRoundedRefresh,
                        color: Colors.white70,
                        size: 18,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                if (_loadingDb && _dbMetrics == null)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: CircularProgressIndicator(color: Color(0xFF4ECDC4)),
                    ),
                  )
                else if (_dbError != null && _dbMetrics == null)
                  _buildDbErrorCard()
                else ...[
                  _buildDbStatCards(isDesktop),
                  const SizedBox(height: 24),
                  _buildCapacityAndCountsCard(),
                  const SizedBox(height: 28),
                  const Text(
                    'Aktiviti Query Langsung (pg_stat_activity)',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _buildLiveQueriesCard(),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDbErrorCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.redAccent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Gagal Mendapatkan Metrik Sebenar Pangkalan Data',
            style: TextStyle(
                color: Colors.redAccent,
                fontSize: 14.5,
                fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            _dbError!,
            style: const TextStyle(color: Colors.white70, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: () => _fetchDbMetrics(),
            child: const Text('Cuba Semula'),
          ),
        ],
      ),
    );
  }

  Widget _buildEcosystemStatusPanel(bool isDesktop) {
    final isStaging = AdminEnvService.instance.isStaging;

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          padding: EdgeInsets.all(isDesktop ? 24 : 16),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.12),
              width: 1.2,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF6C63FF), Color(0xFF4ECDC4)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const HugeIcon(
                      icon: HugeIcons.strokeRoundedRocket,
                      color: Colors.white,
                      size: 22,
                      strokeWidth: 2.2,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Status Ekosistem & Pelepasan (${isStaging ? "Staging" : "Production"})',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Versi sebenar diambil terus dari `/version.json` & GitHub Releases. Lancarkan binaan rasmi melalui GitHub Actions.',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.6),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: _fetchAllAppVersions,
                    tooltip: 'Semak versi terkini',
                    icon: const HugeIcon(
                      icon: HugeIcons.strokeRoundedRefresh,
                      color: Color(0xFF4ECDC4),
                      size: 18,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              ..._apps.map((app) => _buildAppRow(app, isStaging)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppRow(_EcosystemAppStatus app, bool isStaging) {
    final liveUrl = isStaging ? app.stagingUrl : app.prodUrl;
    final activeVer = app.deployedVersion ?? app.latestRelease ?? '—';
    final hasNewer = app.deployedVersion != null &&
        app.latestRelease != null &&
        AppUpdateService.isNewerVersion(app.latestRelease!, app.deployedVersion!);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: app.color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: app.color.withValues(alpha: 0.3)),
            ),
            child: HugeIcon(icon: app.icon, color: app.color, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      app.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: app.color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        activeVer,
                        style: TextStyle(
                          color: app.color,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (app.isChecking)
                      const SizedBox(
                        width: 11,
                        height: 11,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          color: Colors.white54,
                        ),
                      )
                    else if (hasNewer)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.amberAccent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Release ${app.latestRelease}',
                          style: const TextStyle(
                            color: Colors.amberAccent,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  app.subtitle,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 11.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  liveUrl,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.4),
                    fontSize: 11,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: 'Buka Laman Langsung',
            child: IconButton(
              onPressed: () => _openUrl(liveUrl),
              icon: const HugeIcon(
                icon: HugeIcons.strokeRoundedGlobe,
                color: Color(0xFF4ECDC4),
                size: 18,
              ),
            ),
          ),
          Tooltip(
            message: 'Buka GitHub Actions CI/CD',
            child: IconButton(
              onPressed: () =>
                  _openUrl('https://github.com/${app.repo}/actions'),
              icon: const HugeIcon(
                icon: HugeIcons.strokeRoundedRocket,
                color: Color(0xFF6C63FF),
                size: 18,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDbStatCards(bool isDesktop) {
    final m = _dbMetrics!;
    final activeConn = (m['active_connections'] as num?)?.toInt() ?? 0;
    final totalConn = (m['total_connections'] as num?)?.toInt() ?? activeConn;
    final maxConn = (m['max_connections'] as num?)?.toInt();
    final cacheHit = (m['cache_hit_rate'] as num?)?.toDouble();
    final latencyMs = (m['latency_ms'] as num?)?.toInt() ?? 0;

    final cards = [
      StatCard(
        label: 'Sambungan Aktif DB',
        value: '$activeConn',
        subtitle: maxConn != null
            ? 'Jumlah: $totalConn / Maks $maxConn'
            : 'Jumlah: $totalConn sambungan',
        icon: HugeIcons.strokeRoundedActivity01,
        accentColor: const Color(0xFF4ECDC4),
      ),
      StatCard(
        label: 'Cache Hit Ratio',
        value: cacheHit != null ? '${cacheHit.toStringAsFixed(2)}%' : '—',
        subtitle: cacheHit != null && cacheHit >= 95
            ? 'Kecekapan Tinggi'
            : 'Metrik pg_stat_database',
        icon: HugeIcons.strokeRoundedAiNetwork,
        accentColor: const Color(0xFF6C63FF),
      ),
      StatCard(
        label: 'Latensi Ping RPC',
        value: '${latencyMs}ms',
        subtitle: latencyMs < 350 ? 'Respons Pantas' : 'Latensi Semasa',
        icon: HugeIcons.strokeRoundedClock01,
        accentColor: latencyMs < 350
            ? const Color(0xFF10B981)
            : const Color(0xFFF59E0B),
      ),
    ];

    if (isDesktop) {
      return Row(
        children: cards
            .asMap()
            .entries
            .map((e) => Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: e.key == 0 ? 0 : 16),
                    child: e.value,
                  ),
                ))
            .toList(),
      );
    }
    return Wrap(
      spacing: 14,
      runSpacing: 14,
      children: cards.map((c) => SizedBox(width: double.infinity, child: c)).toList(),
    );
  }

  Widget _buildCapacityAndCountsCard() {
    final m = _dbMetrics!;
    final dbSizeBytes = (m['db_size_bytes'] as num?)?.toDouble() ?? 0.0;
    final dbSizeMb = (m['db_size_mb'] as num?)?.toDouble() ??
        (dbSizeBytes / (1024 * 1024));
    final activeConn = (m['active_connections'] as num?)?.toDouble() ?? 0.0;
    final totalConn =
        (m['total_connections'] as num?)?.toDouble() ?? activeConn;
    final maxConn = (m['max_connections'] as num?)?.toDouble() ?? 60.0;
    final connPct = maxConn > 0 ? ((totalConn / maxConn) * 100).clamp(0.0, 100.0) : 0.0;
    final storagePct = ((dbSizeMb / 500.0) * 100).clamp(0.0, 100.0);
    final cacheHit = (m['cache_hit_rate'] as num?)?.toDouble();

    final bizCnt = m['total_businesses'];
    final usrCnt = m['total_users'];
    final ordCnt = m['total_orders'];
    final bkCnt = m['total_bookings'];

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Penggunaan Kapasiti & Rekod Langsung',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 18),
              _ResourceBar(
                label: 'Penggunaan Pool Sambungan (${totalConn.toInt()}/${maxConn.toInt()})',
                percentage: connPct,
                valueText: '${connPct.toStringAsFixed(1)}%',
                color: const Color(0xFF6C63FF),
                icon: HugeIcons.strokeRoundedActivity01,
              ),
              const SizedBox(height: 18),
              _ResourceBar(
                label: 'Saiz Pangkalan Data (${dbSizeMb.toStringAsFixed(2)} MB / 500 MB asas)',
                percentage: storagePct,
                valueText: '${dbSizeMb.toStringAsFixed(2)} MB',
                color: const Color(0xFF10B981),
                icon: HugeIcons.strokeRoundedHardDrive,
              ),
              if (cacheHit != null) ...[
                const SizedBox(height: 18),
                _ResourceBar(
                  label: 'Nisbah Hit Cache Buffer PostgreSQL',
                  percentage: cacheHit.clamp(0.0, 100.0),
                  valueText: '${cacheHit.toStringAsFixed(2)}%',
                  color: const Color(0xFF4ECDC4),
                  icon: HugeIcons.strokeRoundedDatabase01,
                ),
              ],
              if (bizCnt != null || usrCnt != null || ordCnt != null || bkCnt != null) ...[
                const SizedBox(height: 20),
                const Divider(color: Colors.white12),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    if (bizCnt != null) _countPill('Premis', '$bizCnt', const Color(0xFF4ECDC4)),
                    if (usrCnt != null) _countPill('Pengguna', '$usrCnt', const Color(0xFF6C63FF)),
                    if (ordCnt != null) _countPill('Pesanan', '$ordCnt', const Color(0xFFF59E0B)),
                    if (bkCnt != null) _countPill('Tempahan', '$bkCnt', const Color(0xFF10B981)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _countPill(String label, String val, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            val,
            style: TextStyle(
              color: color,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 7),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _buildLiveQueriesCard() {
    final raw = _dbMetrics?['active_queries'];
    final List<Map<String, dynamic>> queries = raw is List
        ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : const [];

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: queries.isEmpty
              ? const Row(
                  children: [
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                      color: Color(0xFF10B981),
                      size: 20,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Tiada query aktif atau perlahan dikesan dalam pg_stat_activity pada masa ini.',
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                    ),
                  ],
                )
              : Column(
                  children: queries.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final q = entry.value;
                    final ms = (q['duration_ms'] as num?)?.toInt() ?? 0;
                    final color = ms > 1000
                        ? Colors.redAccent
                        : (ms > 300 ? Colors.amber : const Color(0xFF10B981));
                    return Column(
                      children: [
                        if (idx > 0)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child: Divider(color: Colors.white10, height: 1),
                          ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              margin: const EdgeInsets.only(top: 5),
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                (q['query'] ?? '').toString(),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.78),
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${ms}ms',
                                style: TextStyle(
                                  color: color,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  }).toList(),
                ),
        ),
      ),
    );
  }
}

class _ResourceBar extends StatelessWidget {
  final String label;
  final double percentage;
  final String valueText;
  final Color color;
  final dynamic icon;

  const _ResourceBar({
    required this.label,
    required this.percentage,
    required this.valueText,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final factor = (percentage / 100.0).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            HugeIcon(icon: icon, color: Colors.white54, size: 17, strokeWidth: 2.0),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w500,
                  fontSize: 13.5,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              valueText,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          height: 8,
          width: double.infinity,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(4),
          ),
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: factor,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                gradient: LinearGradient(
                  colors: [color.withValues(alpha: 0.65), color],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
