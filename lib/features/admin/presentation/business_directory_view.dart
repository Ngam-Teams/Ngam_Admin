// =============================================================================
// BusinessDirectoryView
// Live directory of all businesses from `public.businesses` with search,
// status filters (All / Active / Trial / Suspended), and real-data quick sheet.
// =============================================================================

import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../widgets/glass_toast.dart';
import '../../../widgets/liquid_glass_compat.dart';
import '../data/api_service.dart';
import '../models/business_summary_model.dart';
import 'widgets/business_action_menu.dart';
import 'widgets/modal_sheet.dart';

class BusinessDirectoryView extends StatefulWidget {
  const BusinessDirectoryView({super.key});

  @override
  State<BusinessDirectoryView> createState() => _BusinessDirectoryViewState();
}

class _BusinessDirectoryViewState extends State<BusinessDirectoryView> {
  final ApiService _api = ApiService();
  final TextEditingController _searchController = TextEditingController();

  List<BusinessSummaryModel> _allBusinesses = [];
  List<BusinessSummaryModel> _filteredBusinesses = [];
  String _statusFilter = 'all';
  bool _loading = true;
  String? _error;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _loadBusinesses();
    _searchController.addListener(_applyFilters);
    _pollTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      _loadBusinesses(silent: true);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadBusinesses({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final businesses = await _api.fetchAllBusinesses();
      if (!mounted) return;
      setState(() {
        _allBusinesses = businesses;
        _error = null;
        _applyFilters();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (!silent) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  void _applyFilters() {
    final query = _searchController.text.trim().toLowerCase();
    setState(() {
      _filteredBusinesses = _allBusinesses.where((t) {
        final matchesQuery = query.isEmpty ||
            t.businessName.toLowerCase().contains(query) ||
            t.id.toLowerCase().contains(query) ||
            (t.ownerEmail ?? '').toLowerCase().contains(query) ||
            (t.email ?? '').toLowerCase().contains(query) ||
            (t.city ?? '').toLowerCase().contains(query);

        final matchesStatus =
            _statusFilter == 'all' || t.status == _statusFilter;

        return matchesQuery && matchesStatus;
      }).toList();
    });
  }

  void _setStatusFilter(String status) {
    setState(() => _statusFilter = status);
    _applyFilters();
  }

  Future<void> _callBusiness(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone.trim());
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else if (mounted) {
      await Clipboard.setData(ClipboardData(text: phone.trim()));
      if (mounted) {
        showGlassToast(context, 'Nombor telefon disalin: ${phone.trim()}');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = _allBusinesses.where((b) => b.isActive).length;
    final trialCount = _allBusinesses.where((b) => b.isTrial).length;
    final suspendedCount = _allBusinesses.where((b) => b.isSuspended).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        HugeIcon(
                          icon: HugeIcons.strokeRoundedSearch01,
                          color: Colors.white.withValues(alpha: 0.54),
                          size: 19,
                          strokeWidth: 2.0,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 13.5),
                            decoration: InputDecoration(
                              hintText: 'Cari nama premis, e-mel, bandar atau ID…',
                              hintStyle: TextStyle(
                                color: Colors.white.withValues(alpha: 0.35),
                                fontSize: 13.5,
                              ),
                              filled: false,
                              fillColor: Colors.transparent,
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _StatusChip(
                          label: 'Semua (${_allBusinesses.length})',
                          selected: _statusFilter == 'all',
                          onTap: () => _setStatusFilter('all'),
                        ),
                        const SizedBox(width: 8),
                        _StatusChip(
                          label: 'Aktif ($activeCount)',
                          selected: _statusFilter == 'active',
                          color: const Color(0xFF10B981),
                          onTap: () => _setStatusFilter('active'),
                        ),
                        const SizedBox(width: 8),
                        _StatusChip(
                          label: 'Trial ($trialCount)',
                          selected: _statusFilter == 'trial',
                          color: const Color(0xFFF59E0B),
                          onTap: () => _setStatusFilter('trial'),
                        ),
                        const SizedBox(width: 8),
                        _StatusChip(
                          label: 'Digantung ($suspendedCount)',
                          selected: _statusFilter == 'suspended',
                          color: Colors.redAccent,
                          onTap: () => _setStatusFilter('suspended'),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const HugeIcon(
                            icon: HugeIcons.strokeRoundedRefresh,
                            color: Colors.white54,
                            size: 18,
                            strokeWidth: 2.1,
                          ),
                          tooltip: 'Segar semula',
                          onPressed: _loadBusinesses,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Expanded(child: _buildBody()),
      ],
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF42A5F5)),
      );
    }

    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const HugeIcon(
              icon: HugeIcons.strokeRoundedAlert01,
              color: Colors.redAccent,
              size: 32,
              strokeWidth: 2.1,
            ),
            const SizedBox(height: 12),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.redAccent),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _loadBusinesses,
              child: const Text('Cuba Semula'),
            ),
          ],
        ),
      );
    }

    if (_filteredBusinesses.isEmpty) {
      return Center(
        child: Text(
          'Tiada premis ditemui.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.45)),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 768;
        return isDesktop ? _buildDesktopTable() : _buildMobileCards();
      },
    );
  }

  Widget _buildMobileCards() {
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 160),
      itemCount: _filteredBusinesses.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final business = _filteredBusinesses[index];
        return ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _showBusinessDetails(business),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                business.businessName,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            BusinessActionMenu(
                              business: business,
                              apiService: _api,
                              onActionComplete: _loadBusinesses,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _StatusBadge(status: business.status),
                            _TierBadge(tier: business.normalizedTier),
                            Text(
                              'Fee ${business.platformFeePercent.toStringAsFixed(1)}%',
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Daftar: ${_formatDate(business.createdAt)}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.4),
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDesktopTable() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 160),
            scrollDirection: Axis.vertical,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.white.withValues(alpha: 0.05)),
                child: DataTable(
                  showCheckboxColumn: false,
                  columnSpacing: 28,
                  horizontalMargin: 24,
                  headingRowHeight: 54,
                  dataRowMinHeight: 62,
                  dataRowMaxHeight: 62,
                  headingRowColor: WidgetStateProperty.all(
                    Colors.black.withValues(alpha: 0.2),
                  ),
                  dataRowColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.hovered)) {
                      return Colors.white.withValues(alpha: 0.04);
                    }
                    return Colors.transparent;
                  }),
                  columns: const [
                    DataColumn(
                      label: Text('Premis',
                          style: TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600)),
                    ),
                    DataColumn(
                      label: Text('Pelan',
                          style: TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600)),
                    ),
                    DataColumn(
                      label: Text('Komisen',
                          style: TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600)),
                    ),
                    DataColumn(
                      label: Text('KYC',
                          style: TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600)),
                    ),
                    DataColumn(
                      label: Text('Status',
                          style: TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600)),
                    ),
                    DataColumn(
                      label: Text('Tarikh Daftar',
                          style: TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600)),
                    ),
                    DataColumn(
                      label: Text('Tindakan',
                          style: TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600)),
                    ),
                  ],
                  rows: _filteredBusinesses.map(_buildRow).toList(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  DataRow _buildRow(BusinessSummaryModel business) {
    return DataRow(
      onSelectChanged: (_) => _showBusinessDetails(business),
      cells: [
        DataCell(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                business.businessName,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (business.city != null && business.city!.isNotEmpty)
                Text(
                  business.city!,
                  style: const TextStyle(color: Colors.white38, fontSize: 11),
                ),
            ],
          ),
        ),
        DataCell(_TierBadge(tier: business.normalizedTier)),
        DataCell(
          Text(
            '${business.platformFeePercent.toStringAsFixed(1)}%',
            style: const TextStyle(
                color: Colors.white70, fontWeight: FontWeight.w600),
          ),
        ),
        DataCell(
          Text(
            business.kycStatus.toUpperCase(),
            style: TextStyle(
              color: business.isKycVerified
                  ? const Color(0xFF10B981)
                  : Colors.white54,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        DataCell(_StatusBadge(status: business.status)),
        DataCell(
          Text(
            _formatDate(business.createdAt),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.5),
              fontSize: 12.5,
            ),
          ),
        ),
        DataCell(
          BusinessActionMenu(
            business: business,
            apiService: _api,
            onActionComplete: _loadBusinesses,
          ),
        ),
      ],
    );
  }

  LiquidGlassSettings _glassSettings(bool isDark, {double blur = 2.0}) =>
      LiquidGlassSettings(
        thickness: 0.1,
        blur: blur,
        refractiveIndex: 1.0,
        glassColor: Colors.transparent,
        lightAngle: 45.0,
        lightIntensity: isDark ? 0.1 : 0.2,
        ambientStrength: 1.0,
        saturation: 1.0,
        chromaticAberration: 0.0,
      );

  Widget _innerGlassCard({
    required Widget child,
    required bool isDark,
    double radius = 16.0,
    EdgeInsetsGeometry? padding,
    Color? overrideColor,
    Color? overrideBorder,
  }) {
    return GlassContainer(
      useOwnLayer: true,
      quality: GlassQuality.standard,
      shape: LiquidRoundedSuperellipse(borderRadius: radius),
      settings: _glassSettings(isDark),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          color: overrideColor ??
              (isDark
                  ? Colors.white.withValues(alpha: 0.05)
                  : Colors.white.withValues(alpha: 0.4)),
          border: Border.all(
            color: overrideBorder ??
                Colors.white.withValues(alpha: isDark ? 0.15 : 0.4),
            width: 1.0,
          ),
        ),
        child: child,
      ),
    );
  }

  Widget _statItem(dynamic icon, String value, String label, bool isDark) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          HugeIcon(icon: icon, color: const Color(0xFF42A5F5), size: 20, strokeWidth: 2.0),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isDark ? Colors.white : Colors.black87,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.45),
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      );

  Widget _verticalDivider() => Container(
        height: 30,
        width: 1,
        color: Colors.white.withValues(alpha: 0.1),
      );

  Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      );

  void _showBusinessDetails(BusinessSummaryModel business) {
    const bool isDark = true;
    final profileFuture = _api.fetchBusinessFullProfile(business.id);

    ModalSheet.show(
      context: context,
      initialChildSize: 0.68,
      builder: (ctx, scrollController) => FutureBuilder<Map<String, dynamic>>(
        future: profileFuture,
        builder: (context, snap) {
          final data = snap.data;
          final avgRating = (data?['avgRating'] as double?) ?? 0.0;
          final reviewCount = (data?['reviewCount'] as int?) ?? 0;
          final starCounts = (data?['starCounts'] as Map<int, int>?) ??
              const {5: 0, 4: 0, 3: 0, 2: 0, 1: 0};
          final catalogItems =
              (data?['catalogItems'] as List<Map<String, dynamic>>?) ??
                  const [];

          return ListView(
            controller: scrollController,
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          business.businessName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              business.displaySector.toUpperCase(),
                              style: const TextStyle(
                                color: Color(0xFF42A5F5),
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.0,
                              ),
                            ),
                            _StatusBadge(status: business.status),
                          ],
                        ),
                      ],
                    ),
                  ),
                  BusinessActionMenu(
                    business: business,
                    apiService: _api,
                    onActionComplete: () {
                      Navigator.pop(ctx);
                      _loadBusinesses();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 18),

              _innerGlassCard(
                isDark: isDark,
                radius: 20.0,
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Expanded(
                      child: _statItem(
                        _TierBadge.getIcon(business.normalizedTier),
                        business.tierDisplayName,
                        'Pelan',
                        isDark,
                      ),
                    ),
                    _verticalDivider(),
                    Expanded(
                      child: _statItem(
                        HugeIcons.strokeRoundedStar,
                        snap.connectionState == ConnectionState.waiting
                            ? '...'
                            : (reviewCount > 0
                                ? '${avgRating.toStringAsFixed(1)} ($reviewCount)'
                                : 'Tiada'),
                        'Penilaian',
                        isDark,
                      ),
                    ),
                    _verticalDivider(),
                    Expanded(
                      child: _statItem(
                        HugeIcons.strokeRoundedCalendar01,
                        _formatDate(business.createdAt),
                        'Daftar',
                        isDark,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              Row(
                children: [
                  if (business.phone != null) ...[
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _callBusiness(business.phone!),
                        child: _innerGlassCard(
                          isDark: isDark,
                          radius: 14.0,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          overrideColor:
                              const Color(0xFF10B981).withValues(alpha: 0.18),
                          overrideBorder:
                              const Color(0xFF10B981).withValues(alpha: 0.45),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              HugeIcon(
                                icon: HugeIcons.strokeRoundedCall,
                                color: Color(0xFF10B981),
                                size: 16,
                              ),
                              SizedBox(width: 6),
                              Text(
                                'Hubungi',
                                style: TextStyle(
                                  color: Color(0xFF10B981),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    flex: 2,
                    child: GestureDetector(
                      onTap: () {
                        Navigator.pop(ctx);
                        context.push('/admin/business', extra: business);
                      },
                      child: _innerGlassCard(
                        isDark: isDark,
                        radius: 14.0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        overrideColor:
                            const Color(0xFF42A5F5).withValues(alpha: 0.2),
                        overrideBorder:
                            const Color(0xFF42A5F5).withValues(alpha: 0.45),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            HugeIcon(
                              icon: HugeIcons.strokeRoundedBuilding01,
                              color: Color(0xFF42A5F5),
                              size: 16,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Profil Penuh',
                              style: TextStyle(
                                color: Color(0xFF42A5F5),
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: business.id));
                        showGlassToast(context, 'Business ID disalin!');
                      },
                      child: _innerGlassCard(
                        isDark: isDark,
                        radius: 14.0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        overrideColor:
                            const Color(0xFF6C63FF).withValues(alpha: 0.18),
                        overrideBorder:
                            const Color(0xFF6C63FF).withValues(alpha: 0.45),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            HugeIcon(
                              icon: HugeIcons.strokeRoundedCopy01,
                              color: Color(0xFFA5B4FC),
                              size: 16,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Salin ID',
                              style: TextStyle(
                                color: Color(0xFFA5B4FC),
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              if (business.description != null) ...[
                _sectionTitle('Tentang Premis'),
                _innerGlassCard(
                  isDark: isDark,
                  radius: 16.0,
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    business.description!,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.75),
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
              ],

              _sectionTitle('Ulasan & Penilaian Sebenar'),
              _innerGlassCard(
                isDark: isDark,
                radius: 16.0,
                padding: const EdgeInsets.all(16),
                child: snap.connectionState == ConnectionState.waiting
                    ? const Center(child: CircularProgressIndicator())
                    : reviewCount == 0
                        ? const Text(
                            'Belum ada ulasan pelanggan direkodkan bagi premis ini.',
                            style: TextStyle(color: Colors.white54, fontSize: 13),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const HugeIcon(
                                    icon: HugeIcons.strokeRoundedStar,
                                    color: Colors.amber,
                                    size: 24,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    avgRating.toStringAsFixed(1),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 26,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '/ 5.0  ($reviewCount ulasan)',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.5),
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              for (int s = 5; s >= 1; s--) ...[
                                _StarBar(
                                  stars: s,
                                  percent: reviewCount > 0
                                      ? (starCounts[s] ?? 0) / reviewCount
                                      : 0.0,
                                ),
                                if (s > 1) const SizedBox(height: 4),
                              ],
                            ],
                          ),
              ),
              const SizedBox(height: 18),

              _sectionTitle('Katalog Produk & Servis Aktif (${catalogItems.length})'),
              if (catalogItems.isEmpty)
                _innerGlassCard(
                  isDark: isDark,
                  radius: 14,
                  padding: const EdgeInsets.all(14),
                  child: const Text(
                    'Tiada item katalog aktif buat masa ini.',
                    style: TextStyle(color: Colors.white54, fontSize: 12.5),
                  ),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: catalogItems
                      .take(12)
                      .map(
                        (item) => _innerGlassCard(
                          isDark: isDark,
                          radius: 10,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 7),
                          child: Text(
                            (item['name'] ?? '').toString(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              const SizedBox(height: 18),

              _sectionTitle('Lokasi & Hubungi'),
              _innerGlassCard(
                isDark: isDark,
                radius: 16.0,
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    _contactRow(
                      HugeIcons.strokeRoundedLocation01,
                      'Alamat',
                      business.fullAddress.isNotEmpty
                          ? business.fullAddress
                          : 'Belum diisi',
                      const Color(0xFF42A5F5),
                    ),
                    if (business.phone != null) ...[
                      Divider(
                          color: Colors.white.withValues(alpha: 0.07),
                          height: 18),
                      _contactRow(
                        HugeIcons.strokeRoundedCall,
                        'Telefon',
                        business.phone!,
                        const Color(0xFF42A5F5),
                      ),
                    ],
                    if (business.ownerEmail != null) ...[
                      Divider(
                          color: Colors.white.withValues(alpha: 0.07),
                          height: 18),
                      _contactRow(
                        HugeIcons.strokeRoundedUserAccount,
                        'E-mel Log Masuk (Pemilik)',
                        business.ownerEmail!,
                        const Color(0xFF10B981),
                      ),
                    ],
                    if (business.email != null &&
                        (business.ownerEmail == null ||
                            business.hasDistinctBusinessEmail)) ...[
                      Divider(
                          color: Colors.white.withValues(alpha: 0.07),
                          height: 18),
                      _contactRow(
                        HugeIcons.strokeRoundedMail01,
                        'E-mel Kedai',
                        business.email!,
                        const Color(0xFF42A5F5),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 22),

              GestureDetector(
                onTap: () => Navigator.pop(ctx),
                child: _innerGlassCard(
                  isDark: isDark,
                  radius: 18.0,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  child: const Center(
                    child: Text(
                      'Tutup',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _contactRow(
    dynamic icon,
    String label,
    String value,
    Color iconColor,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HugeIcon(icon: icon, color: iconColor, size: 17, strokeWidth: 2.0),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.45),
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _formatDate(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
}

class _StatusChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  const _StatusChip({
    required this.label,
    required this.selected,
    this.color = Colors.white,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: selected
              ? color.withValues(alpha: 0.2)
              : Colors.white.withValues(alpha: 0.05),
          border: Border.all(
            color: selected ? color : Colors.white.withValues(alpha: 0.1),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? color : Colors.white60,
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;
  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'active' => const Color(0xFF10B981),
      'suspended' => Colors.redAccent,
      'trial' => Colors.amber,
      _ => Colors.white38,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        status.toUpperCase(),
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _TierBadge extends StatelessWidget {
  final String tier;
  const _TierBadge({required this.tier});

  static dynamic getIcon(String tier) {
    switch (tier.toLowerCase()) {
      case 'enterprise':
        return HugeIcons.strokeRoundedDiamond;
      case 'pro':
        return HugeIcons.strokeRoundedCrown;
      default:
        return HugeIcons.strokeRoundedGift;
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color color = switch (tier.toLowerCase()) {
      'enterprise' => const Color(0xFFA855F7),
      'pro' => const Color(0xFF42A5F5),
      _ => const Color(0xFF4ECDC4),
    };
    final iconData = getIcon(tier);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          HugeIcon(icon: iconData, color: color, size: 13, strokeWidth: 2.0),
          const SizedBox(width: 4),
          Text(
            tier.toUpperCase(),
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 10.5,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _StarBar extends StatelessWidget {
  final int stars;
  final double percent;

  const _StarBar({required this.stars, required this.percent});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          '$stars',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.5),
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 4),
        const HugeIcon(
          icon: HugeIcons.strokeRoundedStar,
          color: Colors.amber,
          size: 11,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: percent.clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: Colors.white.withValues(alpha: 0.08),
              valueColor: const AlwaysStoppedAnimation<Color>(Colors.amber),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 34,
          child: Text(
            '${(percent * 100).round()}%',
            textAlign: TextAlign.end,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.45),
              fontSize: 11,
            ),
          ),
        ),
      ],
    );
  }
}
