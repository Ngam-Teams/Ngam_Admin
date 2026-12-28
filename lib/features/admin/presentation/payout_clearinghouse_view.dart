import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';

import '../../../core/services/admin_env_service.dart';
import '../../../widgets/glass_toast.dart';
import '../data/api_service.dart';

class PayoutClearinghouseView extends StatefulWidget {
  final VoidCallback? onBack;
  final bool standalone;

  const PayoutClearinghouseView({
    super.key,
    this.onBack,
    this.standalone = false,
  });

  @override
  State<PayoutClearinghouseView> createState() =>
      _PayoutClearinghouseViewState();
}

class _PayoutClearinghouseViewState extends State<PayoutClearinghouseView> {
  final ApiService _api = ApiService();
  final NumberFormat _currFmt =
      NumberFormat.currency(locale: 'en_MY', symbol: 'RM ');

  bool _loading = true;
  bool _processing = false;
  String? _error;
  String _statusFilter = 'pending'; // pending | completed | rejected | all
  Map<String, dynamic>? _data;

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
      final res = await _api.fetchPayoutClearingData();
      if (!mounted) return;
      setState(() {
        _data = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Gagal memuatkan data payout: $e';
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> get _allRequests =>
      (_data?['requests'] as List<Map<String, dynamic>>?) ?? const [];

  List<Map<String, dynamic>> get _filteredRequests {
    return _allRequests.where((r) {
      final st = (r['status'] ?? '').toString().toLowerCase();
      return switch (_statusFilter) {
        'pending' => st == 'pending_approval' || st == 'approved_processing',
        'completed' => st == 'completed',
        'rejected' => st == 'rejected',
        _ => true,
      };
    }).toList();
  }

  Future<void> _completePayout(Map<String, dynamic> req) async {
    final refCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF161826),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text(
            'Sahkan Pelepasan DuitNow',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Masukkan nombor rujukan pindahan bank / DuitNow bagi ${_currFmt.format(_extractAmount(req))} ke ${req['bank_name']} (${req['bank_account_number']}).',
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.4),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: refCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  decoration: InputDecoration(
                    labelText: 'No. Rujukan Bank / DuitNow (Wajib)',
                    labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                    hintText: 'cth: DN202612280001234',
                    hintStyle: const TextStyle(color: Colors.white30),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Catatan Admin (Pilihan)',
                    labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                if (refCtrl.text.trim().isEmpty) {
                  showGlassToast(
                    context,
                    'Sila masukkan No. Rujukan pindahan bank.',
                    type: GlassToastType.warning,
                  );
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Tandakan Selesai', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await _runRpc(
        payoutId: req['id'].toString(),
        action: 'complete',
        referenceNo: refCtrl.text.trim(),
        notes: noteCtrl.text.trim(),
        successMsg: 'Payout ditandakan SELESAI & lejar peniaga dikemas kini.',
      );
    } finally {
      refCtrl.dispose();
      noteCtrl.dispose();
    }
  }

  Future<void> _rejectPayout(Map<String, dynamic> req) async {
    final reasonCtrl = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF161826),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text(
            'Tolak & Kembalikan Dana?',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Dana ${_currFmt.format(_extractAmount(req))} akan dikembalikan secara atomik ke baki tersedia peniaga.',
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.4),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonCtrl,
                  maxLines: 3,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Sebab Penolakan (Wajib)',
                    labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                    hintText: 'cth: Nombor akaun bank tidak sah / KYC belum disahkan',
                    hintStyle: const TextStyle(color: Colors.white30),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                if (reasonCtrl.text.trim().isEmpty) {
                  showGlassToast(
                    context,
                    'Sila nyatakan sebab penolakan.',
                    type: GlassToastType.warning,
                  );
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Tolak Payout', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await _runRpc(
        payoutId: req['id'].toString(),
        action: 'reject',
        notes: reasonCtrl.text.trim(),
        successMsg: 'Permohonan payout ditolak & dana dikembalikan ke baki tersedia peniaga.',
      );
    } finally {
      reasonCtrl.dispose();
    }
  }

  Future<void> _runRpc({
    required String payoutId,
    required String action,
    String? referenceNo,
    String? notes,
    required String successMsg,
  }) async {
    setState(() => _processing = true);
    try {
      await _api.processPayoutRequest(
        payoutId: payoutId,
        action: action,
        referenceNo: referenceNo,
        notes: notes,
      );
      if (!mounted) return;
      showGlassToast(context, successMsg);
      await _load();
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'Ralat payout: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  double _extractAmount(Map<String, dynamic> r) {
    final amt = (r['amount'] as num?)?.toDouble();
    if (amt != null) return amt;
    return ((r['amount_cents'] as num?)?.toDouble() ?? 0.0) / 100.0;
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
                    child: CircularProgressIndicator(color: Color(0xFF10B981)),
                  ),
                )
              else if (_error != null)
                _buildErrorBanner()
              else ...[
                _buildTreasuryCard(_data!),
                const SizedBox(height: 20),
                _buildFilterTabs(),
                const SizedBox(height: 16),
                if (_filteredRequests.isEmpty)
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
                        'Tiada permohonan pengeluaran (payout_requests) dalam kategori ini.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54, fontSize: 13.5),
                      ),
                    ),
                  )
                else
                  ..._filteredRequests.map(_buildSettlementCard),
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
            color: const Color(0xFF10B981).withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xFF10B981).withValues(alpha: 0.3),
            ),
          ),
          child: const HugeIcon(
            icon: HugeIcons.strokeRoundedBank,
            color: Color(0xFF10B981),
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
                  'DuitNow Payout Clearinghouse',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              Text(
                'Semakan & pelepasan manual `payout_requests` + baki lejar `merchant_balances` (${AdminEnvService.instance.currentEnv.label})',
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

  Widget _buildTreasuryCard(Map<String, dynamic> d) {
    final totalEscrow = (d['totalEscrowBalance'] as double?) ?? 0.0;
    final availEscrow = (d['totalAvailableEscrow'] as double?) ?? 0.0;
    final pendingReq = (d['pendingRequestsSum'] as double?) ?? 0.0;
    final completedReq = (d['completedRequestsSum'] as double?) ?? 0.0;

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                const Color(0xFF10B981).withValues(alpha: 0.15),
                const Color(0xFF6C63FF).withValues(alpha: 0.08),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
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
                    'Jumlah Liabiliti Baki Peniaga (Lejar Sebenar)',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'Manual Approval Gate',
                      style: TextStyle(
                        color: Color(0xFF10B981),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _currFmt.format(totalEscrow),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Divider(color: Colors.white12),
              const SizedBox(height: 10),
              Wrap(
                spacing: 24,
                runSpacing: 10,
                children: [
                  _statColumn('Baki Tersedia Peniaga', _currFmt.format(availEscrow), Colors.white),
                  _statColumn('Menunggu Pelepasan', _currFmt.format(pendingReq), const Color(0xFFF59E0B)),
                  _statColumn('Selesai Dilepaskan', _currFmt.format(completedReq), const Color(0xFF10B981)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statColumn(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
        const SizedBox(height: 4),
        Text(value,
            style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w800)),
      ],
    );
  }

  Widget _buildFilterTabs() {
    final pendingCnt = _allRequests.where((r) {
      final st = (r['status'] ?? '').toString().toLowerCase();
      return st == 'pending_approval' || st == 'approved_processing';
    }).length;
    final compCnt = _allRequests
        .where((r) => (r['status'] ?? '').toString().toLowerCase() == 'completed')
        .length;
    final rejCnt = _allRequests
        .where((r) => (r['status'] ?? '').toString().toLowerCase() == 'rejected')
        .length;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _tabChip('pending', 'Menunggu ($pendingCnt)', const Color(0xFFF59E0B)),
          _tabChip('completed', 'Selesai ($compCnt)', const Color(0xFF10B981)),
          _tabChip('rejected', 'Ditolak ($rejCnt)', const Color(0xFFEF4444)),
          _tabChip('all', 'Semua (${_allRequests.length})', const Color(0xFF6C63FF)),
        ],
      ),
    );
  }

  Widget _tabChip(String key, String label, Color accent) {
    final active = _statusFilter == key;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: () => setState(() => _statusFilter = key),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: active
                ? accent.withValues(alpha: 0.22)
                : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: active ? accent : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : Colors.white70,
              fontSize: 12,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSettlementCard(Map<String, dynamic> r) {
    final status = (r['status'] ?? 'pending_approval').toString().toLowerCase();
    final biz = r['businesses'] as Map?;
    final bizName = (biz?['business_name'] ?? r['business_id'] ?? 'Premis').toString();
    final kycSt = (biz?['kyc_status'] ?? 'unverified').toString().toLowerCase();
    final amount = _extractAmount(r);
    final bankName = (r['bank_name'] ?? '-').toString();
    final accNo = (r['bank_account_number'] ?? '-').toString();
    final holder = (r['bank_account_holder'] ?? '-').toString();
    final refNo = (r['admin_reference_no'] ?? '').toString().trim();
    final notes = (r['admin_notes'] ?? '').toString().trim();
    final created = DateTime.tryParse((r['created_at'] ?? '').toString())?.toLocal();
    final dateStr =
        created != null ? DateFormat('dd MMM yyyy, hh:mm a').format(created) : '';

    final (Color statusColor, String statusLabel) = switch (status) {
      'completed' => (const Color(0xFF10B981), 'SELESAI DILEPASKAN'),
      'approved_processing' => (const Color(0xFF38BDF8), 'SEDANG DIPROSES'),
      'rejected' => (const Color(0xFFEF4444), 'DITOLAK (DIKEMBALIKAN)'),
      _ => (const Color(0xFFF59E0B), 'MENUNGGU KELULUSAN'),
    };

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
              border: Border.all(
                color: statusColor.withValues(alpha: 0.35),
              ),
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
                            bizName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '$dateStr • KYC: ${kycSt.toUpperCase()}',
                            style: TextStyle(
                              color: kycSt == 'verified'
                                  ? Colors.white54
                                  : const Color(0xFFF59E0B),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$bankName • $accNo',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Pemegang: $holder',
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Salin No. Akaun',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: accNo));
                          showGlassToast(context, 'No. akaun bank disalin.');
                        },
                        icon: const HugeIcon(
                          icon: HugeIcons.strokeRoundedCopy01,
                          color: Color(0xFF4ECDC4),
                          size: 16,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Jumlah Pengeluaran',
                          style: TextStyle(color: Colors.white54, fontSize: 11),
                        ),
                        Text(
                          _currFmt.format(amount),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    if (refNo.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Ruj: $refNo',
                          style: const TextStyle(
                            color: Color(0xFF10B981),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                  ],
                ),
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Nota Admin: $notes',
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ],
                if (status == 'pending_approval' ||
                    status == 'approved_processing') ...[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _processing ? null : () => _rejectPayout(r),
                        icon: const HugeIcon(
                          icon: HugeIcons.strokeRoundedCancel01,
                          color: Color(0xFFEF4444),
                          size: 15,
                        ),
                        label: const Text('Tolak & Pulangkan'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFEF4444),
                          side: const BorderSide(color: Color(0xFFEF4444)),
                        ),
                      ),
                      if (status == 'pending_approval')
                        OutlinedButton.icon(
                          onPressed: _processing
                              ? null
                              : () => _runRpc(
                                    payoutId: r['id'].toString(),
                                    action: 'approve_processing',
                                    successMsg:
                                        'Payout ditandakan SEDANG DIPROSES.',
                                  ),
                          icon: const HugeIcon(
                            icon: HugeIcons.strokeRoundedClock01,
                            color: Color(0xFF38BDF8),
                            size: 15,
                          ),
                          label: const Text('Tanda Diproses'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF38BDF8),
                            side: const BorderSide(color: Color(0xFF38BDF8)),
                          ),
                        ),
                      ElevatedButton.icon(
                        onPressed: _processing ? null : () => _completePayout(r),
                        icon: const HugeIcon(
                          icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                          color: Colors.white,
                          size: 15,
                        ),
                        label: const Text('Lepaskan & Selesai'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
