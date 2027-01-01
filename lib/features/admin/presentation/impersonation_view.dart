import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';

import '../../../core/services/admin_env_service.dart';
import '../../../widgets/glass_toast.dart';
import '../data/api_service.dart';
import '../models/business_summary_model.dart';

class ImpersonationView extends StatefulWidget {
  final VoidCallback? onBack;
  final bool standalone;

  const ImpersonationView({
    super.key,
    this.onBack,
    this.standalone = false,
  });

  @override
  State<ImpersonationView> createState() => _ImpersonationViewState();
}

class _ImpersonationViewState extends State<ImpersonationView> {
  final ApiService _api = ApiService();
  final NumberFormat _currFmt =
      NumberFormat.currency(locale: 'en_MY', symbol: 'RM ');

  List<BusinessSummaryModel> _tenants = [];
  bool _loadingList = true;
  bool _loadingDiag = false;
  String? _error;
  String _searchQuery = '';
  Map<String, dynamic>? _activeDiag;

  @override
  void initState() {
    super.initState();
    _loadTenants();
  }

  Future<void> _loadTenants() async {
    setState(() {
      _loadingList = true;
      _error = null;
    });
    try {
      final list = await _api.fetchAllBusinesses();
      if (!mounted) return;
      setState(() {
        _tenants = list;
        _loadingList = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Gagal memuatkan senarai premis: $e';
        _loadingList = false;
      });
    }
  }

  Future<void> _inspectTenant(BusinessSummaryModel biz) async {
    setState(() => _loadingDiag = true);
    try {
      final diag = await _api.fetchBusinessLiveDiagnostics(biz.id);
      if (!mounted) return;
      setState(() {
        _activeDiag = diag;
        _loadingDiag = false;
      });
      showGlassToast(
        context,
        'Diagnostik langsung (Read-Only) dimuatkan untuk ${biz.businessName}.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingDiag = false);
      showGlassToast(context, 'Gagal memuatkan diagnostik: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _tenants.where((t) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      return t.businessName.toLowerCase().contains(q) ||
          t.id.toLowerCase().contains(q) ||
          (t.ownerEmail ?? '').toLowerCase().contains(q) ||
          (t.email ?? '').toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _loadTenants,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(context),
              const SizedBox(height: 16),
              if (_loadingDiag)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFFF59E0B)),
                  ),
                ),
              if (_activeDiag != null) ...[
                _buildActiveGhostBanner(),
                const SizedBox(height: 16),
                _buildLiveMerchantDiagnostics(),
                const SizedBox(height: 24),
              ],
              _buildSearchBox(),
              const SizedBox(height: 18),
              Text(
                'Pilih Premis Untuk Diagnostik Langsung (${filtered.length})',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              if (_loadingList)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFF6C63FF)),
                  ),
                )
              else if (_error != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                    border:
                        Border.all(color: Colors.redAccent.withValues(alpha: 0.35)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_error!,
                          style: const TextStyle(color: Colors.redAccent)),
                      const SizedBox(height: 10),
                      ElevatedButton(
                        onPressed: _loadTenants,
                        child: const Text('Cuba Semula'),
                      ),
                    ],
                  ),
                )
              else if (filtered.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Center(
                    child: Text(
                      'Tiada premis ditemui.',
                      style: TextStyle(color: Colors.white54),
                    ),
                  ),
                )
              else
                ...filtered.map(_buildTenantCard),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Row(
      children: [
        if (widget.standalone &&
            (widget.onBack != null || Navigator.canPop(context))) ...[
          IconButton(
            icon: const HugeIcon(
              icon: HugeIcons.strokeRoundedArrowLeft01,
              color: Colors.white,
              size: 20,
            ),
            onPressed: widget.onBack ?? () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: 4),
        ],
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xFFF59E0B).withValues(alpha: 0.3),
            ),
          ),
          child: const HugeIcon(
            icon: HugeIcons.strokeRoundedUserAccount,
            color: Color(0xFFF59E0B),
            size: 20,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.standalone)
                const Text(
                  'Merchant Ghost Inspector',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              Text(
                'Pemeriksaan bacaan langsung (Read-Only) pesanan, tempahan & baki premis di ${AdminEnvService.instance.currentEnv.label} — setiap sesi direkod dalam audit_logs',
                style: const TextStyle(color: Colors.white60, fontSize: 12.5),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: _loadTenants,
          tooltip: 'Muat semula',
          icon: const HugeIcon(
            icon: HugeIcons.strokeRoundedRefresh,
            color: Colors.white70,
            size: 18,
          ),
        ),
      ],
    );
  }

  Widget _buildActiveGhostBanner() {
    final biz = _activeDiag!['business'] as BusinessSummaryModel;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFFF59E0B).withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFF59E0B), width: 1.4),
        ),
        child: Row(
          children: [
            const HugeIcon(
              icon: HugeIcons.strokeRoundedShield01,
              color: Color(0xFFF59E0B),
              size: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'SESI DIAGNOSTIK GHOST AKTIF (READ-ONLY)',
                    style: TextStyle(
                      color: Color(0xFFF59E0B),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${biz.businessName} (${biz.id.substring(0, 8)}…)',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            ElevatedButton(
              onPressed: () {
                setState(() => _activeDiag = null);
                showGlassToast(
                  context,
                  'Sesi diagnostik ditamatkan.',
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              ),
              child: const Text(
                'Tamat Sesi',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveMerchantDiagnostics() {
    final d = _activeDiag!;
    final biz = d['business'] as BusinessSummaryModel;
    final todaySales = (d['todaySales'] as double?) ?? 0.0;
    final openOrders = (d['openOrders'] as int?) ?? 0;
    final activeBookings = (d['activeBookings'] as int?) ?? 0;
    final staffCount = (d['staffCount'] as int?) ?? 0;
    final catalogCount = (d['catalogCount'] as int?) ?? 0;
    final availBal = (d['availableBalance'] as double?) ?? 0.0;
    final recentOrders =
        (d['recentOrders'] as List<Map<String, dynamic>>?) ?? const [];
    final recentBookings =
        (d['recentBookings'] as List<Map<String, dynamic>>?) ?? const [];

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFFF59E0B).withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Ringkasan Operasi Langsung Premis',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _inspectTenant(biz),
                        icon: const HugeIcon(
                          icon: HugeIcons.strokeRoundedRefresh,
                          color: Colors.white70,
                          size: 14,
                        ),
                        label: const Text('Segar Semula',
                            style: TextStyle(fontSize: 11.5)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white70,
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: () =>
                            context.push('/admin/business', extra: biz),
                        icon: const HugeIcon(
                          icon: HugeIcons.strokeRoundedBuilding01,
                          color: Colors.white,
                          size: 14,
                        ),
                        label: const Text('Profil Penuh',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _simCard('Jualan Hari Ini', _currFmt.format(todaySales), Colors.white),
                  _simCard('Baki Tersedia', _currFmt.format(availBal), const Color(0xFF10B981)),
                  _simCard('Pesanan Menunggu', '$openOrders', const Color(0xFFF59E0B)),
                  _simCard('Tempahan Aktif', '$activeBookings', const Color(0xFF38BDF8)),
                  _simCard('Staf Aktif', '$staffCount Orang', const Color(0xFFA855F7)),
                  _simCard('Item Katalog', '$catalogCount Item', const Color(0xFF4ECDC4)),
                ],
              ),
              if (recentOrders.isNotEmpty) ...[
                const SizedBox(height: 18),
                const Text(
                  'PESANAN TERKINI',
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 8),
                ...recentOrders.take(5).map((o) {
                  final amt = (o['total'] as num?)?.toDouble() ?? 0.0;
                  final dt = DateTime.tryParse((o['created_at'] ?? '').toString())
                      ?.toLocal();
                  final tStr =
                      dt != null ? DateFormat('dd MMM, HH:mm').format(dt) : '';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${o['customer_name'] ?? 'Pelanggan POS'} • ${(o['source'] ?? 'pos').toString().toUpperCase()} • $tStr',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _currFmt.format(amt),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
              if (recentBookings.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text(
                  'TEMPAHAN TERKINI',
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 8),
                ...recentBookings.take(5).map((b) {
                  final amt = (b['total_price'] as num?)?.toDouble() ?? 0.0;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${b['customer_name'] ?? '-'} • ${b['service_name'] ?? '-'} (${b['booking_date'] ?? ''} ${b['booking_time'] ?? ''})',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${_currFmt.format(amt)} · ${(b['status'] ?? '').toString().toUpperCase()}',
                          style: const TextStyle(
                            color: Color(0xFF38BDF8),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _simCard(String label, String value, Color color) {
    return Container(
      constraints: const BoxConstraints(minWidth: 145),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(color: Colors.white54, fontSize: 11)),
          const SizedBox(height: 4),
          Text(value,
              style: TextStyle(
                  color: color, fontSize: 14.5, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  Widget _buildSearchBox() {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        children: [
          const HugeIcon(
            icon: HugeIcons.strokeRoundedSearch01,
            color: Colors.white54,
            size: 18,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              style: const TextStyle(color: Colors.white, fontSize: 13.5),
              onChanged: (val) => setState(() => _searchQuery = val.trim()),
              decoration: InputDecoration(
                hintText: 'Cari nama kedai, e-mel atau ID Premis...',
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
    );
  }

  Widget _buildTenantCard(BusinessSummaryModel t) {
    final activeBiz = _activeDiag?['business'] as BusinessSummaryModel?;
    final isCurrent = activeBiz?.id == t.id;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isCurrent
                  ? const Color(0xFFF59E0B).withValues(alpha: 0.10)
                  : Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isCurrent
                    ? const Color(0xFFF59E0B)
                    : Colors.white.withValues(alpha: 0.1),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: const Color(0xFF6C63FF).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const HugeIcon(
                    icon: HugeIcons.strokeRoundedStore01,
                    color: Color(0xFF6C63FF),
                    size: 21,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.businessName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        t.hasDistinctBusinessEmail
                            ? '${t.id.length > 8 ? t.id.substring(0, 8) : t.id}… • Log Masuk: ${t.ownerEmail!} • Kedai: ${t.email!}'
                            : '${t.id.length > 8 ? t.id.substring(0, 8) : t.id}… • ${t.primaryAdminEmail ?? t.phone ?? 'Tiada emel'}',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.55),
                          fontSize: 12,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${t.tierDisplayName} • ${t.status.toUpperCase()}',
                        style: const TextStyle(
                          color: Color(0xFF4ECDC4),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: _loadingDiag ? null : () => _inspectTenant(t),
                  icon: const HugeIcon(
                    icon: HugeIcons.strokeRoundedView,
                    color: Colors.white,
                    size: 15,
                  ),
                  label: const Text('Periksa', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isCurrent
                        ? const Color(0xFFF59E0B)
                        : const Color(0xFF6C63FF),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
