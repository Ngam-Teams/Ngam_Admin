import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';

import '../../../core/services/admin_env_service.dart';
import '../../../widgets/glass_toast.dart';
import '../data/api_service.dart';
import '../models/business_summary_model.dart';

class SubscriptionManagerView extends StatefulWidget {
  final VoidCallback? onBack;
  final bool standalone;

  const SubscriptionManagerView({
    super.key,
    this.onBack,
    this.standalone = false,
  });

  @override
  State<SubscriptionManagerView> createState() =>
      _SubscriptionManagerViewState();
}

class _SubscriptionManagerViewState extends State<SubscriptionManagerView> {
  final ApiService _api = ApiService();
  final TextEditingController _searchCtrl = TextEditingController();

  List<BusinessSummaryModel> _merchants = [];
  bool _loading = true;
  bool _mutating = false;
  String? _error;
  String _selectedFilter = 'all';
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _api.fetchAllBusinesses();
      if (!mounted) return;
      setState(() {
        _merchants = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Gagal memuatkan senarai langganan: $e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _merchants.where((m) {
      if (_selectedFilter == 'starter' && m.normalizedTier != 'starter') {
        return false;
      }
      if (_selectedFilter == 'pro' && m.normalizedTier != 'pro') {
        return false;
      }
      if (_selectedFilter == 'enterprise' && m.normalizedTier != 'enterprise') {
        return false;
      }
      if (_selectedFilter == 'trial' && !m.isTrial) return false;
      if (_selectedFilter == 'suspended' && !m.isSuspended) return false;

      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        return m.businessName.toLowerCase().contains(q) ||
            m.id.toLowerCase().contains(q) ||
            (m.ownerEmail ?? '').toLowerCase().contains(q) ||
            (m.email ?? '').toLowerCase().contains(q);
      }
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _load,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(context),
              const SizedBox(height: 18),
              _buildSearchAndFilters(),
              const SizedBox(height: 18),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 64),
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFF4ECDC4)),
                  ),
                )
              else if (_error != null)
                _buildErrorState()
              else if (filtered.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(32),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: const Center(
                    child: Text(
                      'Tiada premis sepadan dengan penapis langganan ini.',
                      style: TextStyle(color: Colors.white54, fontSize: 13.5),
                    ),
                  ),
                )
              else
                ...filtered.map(_buildMerchantCard),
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
            color: const Color(0xFF4ECDC4).withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xFF4ECDC4).withValues(alpha: 0.3),
            ),
          ),
          child: const HugeIcon(
            icon: HugeIcons.strokeRoundedCrown02,
            color: Color(0xFF4ECDC4),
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
                  'Pengurusan Pelan & Override',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              Text(
                'Urus pelan SaaS (Starter RM 0 • Pro RM 49 • Enterprise RM 129), kadar komisen & status pada ${AdminEnvService.instance.currentEnv.label}',
                style: const TextStyle(color: Colors.white60, fontSize: 12.5),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: _load,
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

  Widget _buildErrorState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.redAccent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: _load, child: const Text('Cuba Semula')),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilters() {
    final starterCount =
        _merchants.where((m) => m.normalizedTier == 'starter').length;
    final proCount = _merchants.where((m) => m.normalizedTier == 'pro').length;
    final entCount =
        _merchants.where((m) => m.normalizedTier == 'enterprise').length;
    final trialCount = _merchants.where((m) => m.isTrial).length;
    final suspCount = _merchants.where((m) => m.isSuspended).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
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
                  controller: _searchCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  onChanged: (val) => setState(() => _searchQuery = val.trim()),
                  decoration: InputDecoration(
                    hintText: 'Cari nama premis, e-mel atau ID...',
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
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _filterChip('all', 'Semua (${_merchants.length})'),
              _filterChip('starter', 'Starter RM 0 ($starterCount)'),
              _filterChip('pro', 'Pro RM 49 ($proCount)'),
              _filterChip('enterprise', 'Enterprise RM 129 ($entCount)'),
              _filterChip('trial', 'Trial ($trialCount)'),
              _filterChip('suspended', 'Digantung ($suspCount)'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _filterChip(String filterId, String label) {
    final isSelected = _selectedFilter == filterId;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: () => setState(() => _selectedFilter = filterId),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF4ECDC4)
                : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF4ECDC4)
                  : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? Colors.black : Colors.white70,
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMerchantCard(BusinessSummaryModel m) {
    final Color statusColor = switch (m.status) {
      'active' => const Color(0xFF10B981),
      'trial' => const Color(0xFFF59E0B),
      _ => const Color(0xFFEF4444),
    };
    final String statusLabel = switch (m.status) {
      'active' => 'AKTIF',
      'trial' => 'TRIAL',
      _ => 'DIGANTUNG',
    };
    final joinedStr = DateFormat('dd MMM yyyy').format(m.createdAt.toLocal());

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m.businessName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${m.id.length > 8 ? m.id.substring(0, 8) : m.id}… • Daftar: $joinedStr • Komisen: ${m.platformFeePercent.toStringAsFixed(2)}%',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.55),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: statusColor.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Pelan & Kadar Komisen',
                            style: TextStyle(color: Colors.white54, fontSize: 11),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${m.tierDisplayName} (${m.monthlyPriceLabel}) • Fee ${m.platformFeePercent.toStringAsFixed(2)}%',
                            style: const TextStyle(
                              color: Color(0xFF4ECDC4),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: _mutating ? null : () => _showFeeOverrideModal(m),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFF59E0B),
                              side: const BorderSide(color: Color(0xFFF59E0B)),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                            ),
                            child: const Text('Ubah Komisen', style: TextStyle(fontSize: 11.5)),
                          ),
                          OutlinedButton(
                            onPressed: _mutating ? null : () => _showStatusModal(m),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white70,
                              side: const BorderSide(color: Colors.white24),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                            ),
                            child: const Text('Status', style: TextStyle(fontSize: 11.5)),
                          ),
                          ElevatedButton(
                            onPressed: _mutating ? null : () => _showChangeTierModal(m),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF6C63FF),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                            ),
                            child: const Text('Tukar Pelan', style: TextStyle(fontSize: 11.5)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showChangeTierModal(BusinessSummaryModel m) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141428),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tukar Pelan untuk ${m.businessName}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 16),
              _tierOption(
                m,
                tierKey: 'starter',
                title: 'Ngam Starter — RM 0/bln',
                desc: 'Percuma selamanya + komisen payout online',
                ctx: ctx,
              ),
              _tierOption(
                m,
                tierKey: 'pro',
                title: 'Ngam Pro — RM 49/bln',
                desc: '0% komisen payout, pengurusan staf, analitik & integrasi',
                ctx: ctx,
              ),
              _tierOption(
                m,
                tierKey: 'enterprise',
                title: 'Ngam Enterprise — RM 129/bln',
                desc: 'Pelbagai cawangan, KDS, akses API & sokongan keutamaan',
                ctx: ctx,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tierOption(
    BusinessSummaryModel m, {
    required String tierKey,
    required String title,
    required String desc,
    required BuildContext ctx,
  }) {
    final isCurrent = m.normalizedTier == tierKey;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        tileColor: isCurrent
            ? const Color(0xFF6C63FF).withValues(alpha: 0.16)
            : Colors.white.withValues(alpha: 0.05),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: isCurrent
                ? const Color(0xFF6C63FF)
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
        title: Text(
          title,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          desc,
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
        trailing: isCurrent
            ? const HugeIcon(
                icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                color: Color(0xFF10B981),
                size: 20,
              )
            : const HugeIcon(
                icon: HugeIcons.strokeRoundedArrowRight01,
                color: Colors.white38,
                size: 16,
              ),
        onTap: () async {
          Navigator.pop(ctx);
          setState(() => _mutating = true);
          try {
            await _api.upgradeBusiness(m.id, tierKey);
            if (!mounted) return;
            showGlassToast(
              context,
              'Pelan ${m.businessName} disimpan sebagai ${tierKey.toUpperCase()} di pangkalan data.',
            );
            await _load();
          } catch (e) {
            if (mounted) {
              showGlassToast(context, 'Gagal menukar pelan: $e', isError: true);
            }
          } finally {
            if (mounted) setState(() => _mutating = false);
          }
        },
      ),
    );
  }

  Future<void> _showFeeOverrideModal(BusinessSummaryModel m) async {
    final ctrl = TextEditingController(
      text: m.platformFeePercent.toStringAsFixed(2),
    );
    try {
      final result = await showDialog<double>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF161826),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            'Override Komisen Platform',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tetapkan peratus komisen khusus untuk ${m.businessName} (0% – 30%).',
                style: const TextStyle(color: Colors.white70, fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                decoration: InputDecoration(
                  suffixText: '%',
                  suffixStyle: const TextStyle(color: Color(0xFFF59E0B)),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.06),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              onPressed: () {
                final v = double.tryParse(ctrl.text.trim());
                if (v == null || v < 0 || v > 30) {
                  showGlassToast(
                    context,
                    'Masukkan nilai antara 0 hingga 30%.',
                    type: GlassToastType.warning,
                  );
                  return;
                }
                Navigator.pop(ctx, v);
              },
              child: const Text('Simpan Komisen'),
            ),
          ],
        ),
      );

      if (result == null || !mounted) return;
      setState(() => _mutating = true);
      try {
        await _api.updateBusinessPlatformFee(m.id, result);
        if (!mounted) return;
        showGlassToast(
          context,
          'Komisen ${m.businessName} dikemas kini ke ${result.toStringAsFixed(2)}%.',
        );
        await _load();
      } catch (e) {
        if (mounted) {
          showGlassToast(context, 'Gagal mengemas kini komisen: $e', isError: true);
        }
      } finally {
        if (mounted) setState(() => _mutating = false);
      }
    } finally {
      ctrl.dispose();
    }
  }

  void _showStatusModal(BusinessSummaryModel m) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141428),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Ubah Status Akaun: ${m.businessName}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 16),
              for (final opt in const [
                ('active', 'Aktif (Beroperasi Penuh)', Color(0xFF10B981)),
                ('trial', 'Dalam Percubaan (Trial)', Color(0xFFF59E0B)),
                ('suspended', 'Gantung Akaun (Suspended)', Color(0xFFEF4444)),
              ])
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    tileColor: Colors.white.withValues(alpha: 0.05),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: m.status == opt.$1
                            ? opt.$3
                            : Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                    title: Text(
                      opt.$2,
                      style: TextStyle(color: opt.$3, fontWeight: FontWeight.w700),
                    ),
                    trailing: m.status == opt.$1
                        ? HugeIcon(
                            icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                            color: opt.$3,
                            size: 20,
                          )
                        : null,
                    onTap: () async {
                      Navigator.pop(ctx);
                      setState(() => _mutating = true);
                      try {
                        await _api.updateBusinessStatus(m.id, opt.$1);
                        if (!mounted) return;
                        showGlassToast(
                          context,
                          'Status ${m.businessName} ditukar kepada ${opt.$1.toUpperCase()}.',
                        );
                        await _load();
                      } catch (e) {
                        if (mounted) {
                          showGlassToast(context, 'Ralat: $e', isError: true);
                        }
                      } finally {
                        if (mounted) setState(() => _mutating = false);
                      }
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
