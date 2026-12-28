import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';

import '../../../core/services/admin_env_service.dart';
import '../../../widgets/glass_toast.dart';
import '../data/api_service.dart';

class PlatformRevenueView extends StatefulWidget {
  final VoidCallback? onBack;
  final bool standalone;

  const PlatformRevenueView({
    super.key,
    this.onBack,
    this.standalone = false,
  });

  @override
  State<PlatformRevenueView> createState() => _PlatformRevenueViewState();
}

class _PlatformRevenueViewState extends State<PlatformRevenueView> {
  final ApiService _api = ApiService();
  final NumberFormat _currFmt =
      NumberFormat.currency(locale: 'en_MY', symbol: 'RM ');

  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _data;

  static const _sectorPalette = [
    Color(0xFF6C63FF),
    Color(0xFF4ECDC4),
    Color(0xFFF59E0B),
    Color(0xFF10B981),
    Color(0xFFEC4899),
    Color(0xFF38BDF8),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _api.fetchRevenueAnalytics();
      if (!mounted) return;
      setState(() {
        _data = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Gagal memuatkan analitik hasil: $e';
        _loading = false;
      });
    }
  }

  Future<void> _exportCsvToClipboard() async {
    final d = _data;
    if (d == null) return;
    final env = AdminEnvService.instance.currentEnv.label;
    final sectors = (d['sectors'] as List<Map<String, dynamic>>?) ?? const [];
    final buf = StringBuffer()
      ..writeln(
          '# Penyata Hasil Platform Ngam ($env) - Dijana ${DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())}')
      ..writeln('Sektor,Bilangan Premis,GMV (RM),Komisen Platform (RM),Anggaran SaaS MRR (RM),Jumlah Hasil (RM)');
    for (final s in sectors) {
      final secName = (s['sector'] ?? 'Lain-lain').toString().replaceAll(',', ' ');
      buf.writeln(
        '$secName,${s['businessCount']},${(s['gmv'] as double).toStringAsFixed(2)},${(s['commission'] as double).toStringAsFixed(2)},${(s['subsMrr'] as double).toStringAsFixed(2)},${(s['totalEarned'] as double).toStringAsFixed(2)}',
      );
    }
    buf.writeln(
      'JUMLAH,${d['totalBusinesses']},${(d['totalGmv'] as double).toStringAsFixed(2)},${(d['totalCommission'] as double).toStringAsFixed(2)},${(d['totalSaasMrr'] as double).toStringAsFixed(2)},${(d['totalNetRevenue'] as double).toStringAsFixed(2)}',
    );
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    if (!mounted) return;
    showGlassToast(
      context,
      'Penyata CSV hasil sebenar ($env) disalin ke papan keratan!',
    );
  }

  @override
  Widget build(BuildContext context) {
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
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 64),
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFF6C63FF)),
                  ),
                )
              else if (_error != null)
                _buildErrorBanner()
              else ...[
                _buildRevenueHeroCard(_data!),
                const SizedBox(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'Pecahan Mengikut Sektor (Data Langsung)',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _exportCsvToClipboard,
                      icon: const HugeIcon(
                        icon: HugeIcons.strokeRoundedCopy01,
                        color: Colors.white70,
                        size: 15,
                      ),
                      label: const Text(
                        'Salin CSV',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: const BorderSide(color: Colors.white24),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ..._buildSectorCards(),
                const SizedBox(height: 20),
                _buildTakeRateExplainer(_data!),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Row(
      children: [
        if (widget.standalone && (widget.onBack != null || Navigator.canPop(context))) ...[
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
            color: const Color(0xFF6C63FF).withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xFF6C63FF).withValues(alpha: 0.3),
            ),
          ),
          child: const HugeIcon(
            icon: HugeIcons.strokeRoundedChartIncrease,
            color: Color(0xFF6C63FF),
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
                  'Platform Revenue & Take-Rate',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              Text(
                'Analitik langsung GMV, komisen transaksi & anggaran SaaS MRR dari ${AdminEnvService.instance.currentEnv.label}',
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

  Widget _buildErrorBanner() {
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

  Widget _buildRevenueHeroCard(Map<String, dynamic> d) {
    final totalNet = (d['totalNetRevenue'] as double?) ?? 0.0;
    final totalGmv = (d['totalGmv'] as double?) ?? 0.0;
    final totalCommission = (d['totalCommission'] as double?) ?? 0.0;
    final totalSaasMrr = (d['totalSaasMrr'] as double?) ?? 0.0;
    final paidInvoices = (d['totalPaidInvoices'] as double?) ?? 0.0;
    final momPct = d['momGrowthPercent'] as double?;

    String deltaLabel;
    Color deltaColor;
    if (momPct == null) {
      deltaLabel = 'Bulan Semasa: ${_currFmt.format((d['thisMonthGmv'] as double?) ?? 0.0)}';
      deltaColor = const Color(0xFF38BDF8);
    } else if (momPct >= 0) {
      deltaLabel = '↑ +${momPct.toStringAsFixed(1)}% GMV MoM';
      deltaColor = const Color(0xFF10B981);
    } else {
      deltaLabel = '↓ ${momPct.toStringAsFixed(1)}% GMV MoM';
      deltaColor = const Color(0xFFEF4444);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF1E1B4B), Color(0xFF0F172A)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: const Color(0xFF6C63FF).withValues(alpha: 0.35),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Jumlah Hasil Platform (Komisen + SaaS MRR)',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: deltaColor.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      deltaLabel,
                      style: TextStyle(
                        color: deltaColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _currFmt.format(totalNet),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Divider(color: Colors.white12),
              const SizedBox(height: 12),
              Wrap(
                spacing: 24,
                runSpacing: 12,
                children: [
                  _statItem('Gross Volume (GMV)', _currFmt.format(totalGmv), Colors.white),
                  _statItem('Komisen Transaksi', _currFmt.format(totalCommission), const Color(0xFF4ECDC4)),
                  _statItem('Anggaran SaaS MRR', _currFmt.format(totalSaasMrr), const Color(0xFFA5B4FC)),
                  _statItem('Invois Dibayar', _currFmt.format(paidInvoices), const Color(0xFF10B981)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statItem(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
        const SizedBox(height: 4),
        Text(value,
            style: TextStyle(color: color, fontSize: 14.5, fontWeight: FontWeight.w800)),
      ],
    );
  }

  List<Widget> _buildSectorCards() {
    final sectors = (_data?['sectors'] as List<Map<String, dynamic>>?) ?? const [];
    if (sectors.isEmpty) {
      return [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white10),
          ),
          child: const Center(
            child: Text(
              'Belum ada rekod perniagaan atau transaksi untuk diagregatkan mengikut sektor.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 13),
            ),
          ),
        ),
      ];
    }

    return sectors.asMap().entries.map((entry) {
      final idx = entry.key;
      final sec = entry.value;
      final color = _sectorPalette[idx % _sectorPalette.length];
      final count = (sec['businessCount'] as int?) ?? 0;

      return Container(
        margin: const EdgeInsets.only(bottom: 12),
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
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: HugeIcon(
                          icon: HugeIcons.strokeRoundedStore01,
                          color: color,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (sec['sector'] ?? 'Lain-lain').toString(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '$count premis berdaftar',
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        _currFmt.format((sec['totalEarned'] as double?) ?? 0.0),
                        style: TextStyle(
                          color: color,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Text(
                          'GMV: ${_currFmt.format((sec['gmv'] as double?) ?? 0.0)}',
                          style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                        Text(
                          'Komisen: ${_currFmt.format((sec['commission'] as double?) ?? 0.0)}',
                          style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                        Text(
                          'SaaS MRR: ${_currFmt.format((sec['subsMrr'] as double?) ?? 0.0)}',
                          style: const TextStyle(color: Colors.white70, fontSize: 11.5),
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
    }).toList();
  }

  Widget _buildTakeRateExplainer(Map<String, dynamic> d) {
    final avgFee = (d['avgFeePercent'] as double?) ?? 0.0;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const HugeIcon(
            icon: HugeIcons.strokeRoundedInformationCircle,
            color: Color(0xFF6C63FF),
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Struktur Hasil Ngam Sebenar: Purata kadar komisen premis aktif ialah ${avgFee.toStringAsFixed(2)}% per transaksi CHIP Asia, ditambah pelan langganan SaaS Ngam Business (Starter RM 0, Pro RM 49/bln, Enterprise RM 129/bln). Semua angka dijana terus dari pangkalan data tanpa data anggaran palsu.',
              style: const TextStyle(color: Colors.white60, fontSize: 12, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}
