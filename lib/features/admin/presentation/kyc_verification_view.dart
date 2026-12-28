import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/admin_env_service.dart';
import '../../../widgets/glass_toast.dart';

/// Papan semakan KYC peniaga (IC dan SSM). Data sebenar daripada `business_kyc`.
/// Dokumen berada dalam bucket peribadi `kyc-documents` dan dibuka melalui
/// signed URL yang tamat dalam 120 saat. Hanya super_admin lulus RLS.
class KycVerificationView extends StatefulWidget {
  final VoidCallback? onBack;
  final bool standalone;

  const KycVerificationView({
    super.key,
    this.onBack,
    this.standalone = false,
  });

  @override
  State<KycVerificationView> createState() => _KycVerificationViewState();
}

class _KycVerificationViewState extends State<KycVerificationView> {
  SupabaseClient get _client => AdminEnvService.instance.client;
  final TextEditingController _searchCtrl = TextEditingController();

  String _filter = 'pending';
  String _query = '';
  bool _loading = true;
  bool _updating = false;
  String? _error;
  List<Map<String, dynamic>> _rows = [];
  Map<String, String> _bankHolders = {};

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
      final data = await _client
          .from('business_kyc')
          .select('*, businesses(business_name, business_phone)')
          .order('submitted_at', ascending: false);
      _rows = List<Map<String, dynamic>>.from(data as List);
      _bankHolders = {};
      try {
        final comp = await _client
            .from('business_compliance')
            .select('business_id, account_holder');
        for (final c in (comp as List)) {
          _bankHolders[c['business_id'].toString()] =
              (c['account_holder'] ?? '').toString();
        }
      } catch (_) {
        // Semakan bank dipaparkan sebagai 'tiada data' jika tiada rekod compliance
      }
    } catch (e) {
      final env = AdminEnvService.instance.currentEnv.label;
      _error = 'Gagal memuatkan data KYC ($env): $e';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _openDoc(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final url =
          await _client.storage.from('kyc-documents').createSignedUrl(path, 120);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'Gagal membuka dokumen: $e', isError: true);
      }
    }
  }

  Future<void> _review(
    Map<String, dynamic> row,
    String status, {
    String? reason,
  }) async {
    if (_updating) return;
    setState(() => _updating = true);
    final businessId = row['business_id']?.toString() ?? '';
    final bizName =
        (row['businesses']?['business_name'] ?? 'Premis').toString();
    try {
      await _client.from('business_kyc').update({
        'status': status,
        'reject_reason': status == 'rejected' ? reason : null,
        'reviewed_at': DateTime.now().toUtc().toIso8601String(),
        if (_client.auth.currentUser?.id != null)
          'reviewed_by': _client.auth.currentUser!.id,
      }).eq('business_id', businessId);

      // Sync businesses.kyc_status as well (best-effort in case DB trigger absent)
      try {
        await _client
            .from('businesses')
            .update({'kyc_status': status}).eq('id', businessId);
      } catch (_) {}

      // Record audit trail
      try {
        final user = _client.auth.currentUser;
        await _client.from('audit_logs').insert({
          if (businessId.isNotEmpty) 'business_id': businessId,
          'actor_user_id': user?.id,
          'actor_email': user?.email ?? 'super_admin',
          'actor_role': 'super_admin',
          'action': status == 'verified'
              ? 'admin_kyc_approved'
              : 'admin_kyc_rejected',
          'severity': status == 'verified' ? 'info' : 'warning',
          'target_type': 'business_kyc',
          'target_id': businessId,
          'description': status == 'verified'
              ? 'KYC disahkan untuk $bizName'
              : 'KYC ditolak untuk $bizName${reason != null ? ': $reason' : ''}',
        });
      } catch (_) {}

      if (mounted) {
        showGlassToast(
          context,
          status == 'verified'
              ? 'KYC $bizName berjaya disahkan.'
              : 'Permohonan KYC $bizName telah ditolak.',
          type: status == 'verified'
              ? GlassToastType.success
              : GlassToastType.warning,
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'Gagal mengemas kini status KYC: $e',
            isError: true);
      }
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _confirmApprove(Map<String, dynamic> row) async {
    final bizName =
        (row['businesses']?['business_name'] ?? 'Premis').toString();
    final ownerName = (row['owner_full_name'] ?? '-').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141827),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Sahkan KYC Peniaga?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Anda pasti semua dokumen untuk "$bizName" (Pemilik: $ownerName) telah disemak dan sah?',
          style: const TextStyle(color: Colors.white70, height: 1.45),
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
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sahkan KYC'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _review(row, 'verified');
    }
  }

  Future<void> _askReject(Map<String, dynamic> row) async {
    final ctrl = TextEditingController();
    String? reason;
    try {
      reason = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF141827),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text(
            'Sebab Penolakan KYC',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
          content: TextField(
            controller: ctrl,
            maxLines: 3,
            style: const TextStyle(color: Colors.white, fontSize: 13.5),
            decoration: InputDecoration(
              hintText: 'Contoh: Gambar IC kabur atau nombor SSM tidak jelas',
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 12.5),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.05),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child:
                  const Text('Batal', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Tolak Permohonan'),
            ),
          ],
        ),
      );
    } finally {
      ctrl.dispose();
    }
    if (reason != null && reason.isNotEmpty) {
      await _review(row, 'rejected', reason: reason);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _rows.where((r) {
      if (_filter != 'all' && r['status'] != _filter) return false;
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      final biz =
          (r['businesses']?['business_name'] ?? '').toString().toLowerCase();
      return biz.contains(q) ||
          (r['owner_full_name'] ?? '').toString().toLowerCase().contains(q) ||
          (r['ssm_number'] ?? '').toString().toLowerCase().contains(q) ||
          (r['ic_number'] ?? '').toString().toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        color: const Color(0xFF6C63FF),
        backgroundColor: const Color(0xFF141827),
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 120),
          children: [
            if (widget.standalone) ...[
              Row(
                children: [
                  if (widget.onBack != null || Navigator.canPop(context))
                    IconButton(
                      icon: const HugeIcon(
                        icon: HugeIcons.strokeRoundedArrowLeft01,
                        color: Colors.white,
                        size: 20,
                      ),
                      onPressed:
                          widget.onBack ?? () => Navigator.of(context).pop(),
                    ),
                  const Expanded(
                    child: Text(
                      'Pengesahan KYC Peniaga',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                    decoration: InputDecoration(
                      hintText: 'Cari nama premis, pemilik, IC atau SSM...',
                      hintStyle: const TextStyle(color: Colors.white38),
                      prefixIcon: const Padding(
                        padding: EdgeInsets.all(12),
                        child: HugeIcon(
                          icon: HugeIcons.strokeRoundedSearch01,
                          color: Colors.white38,
                          size: 18,
                        ),
                      ),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.05),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(
                          color: Colors.white.withValues(alpha: 0.1),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(
                          color: Colors.white.withValues(alpha: 0.1),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Tooltip(
                  message: 'Muat semula KYC',
                  child: InkWell(
                    onTap: _loading ? null : _load,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12)),
                      ),
                      child: const Center(
                        child: HugeIcon(
                          icon: HugeIcons.strokeRoundedRefresh,
                          color: Colors.white70,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in const {
                  'pending': 'Menunggu',
                  'verified': 'Disahkan',
                  'rejected': 'Ditolak',
                  'all': 'Semua',
                }.entries)
                  ChoiceChip(
                    label: Text(
                      '${f.value} (${f.key == 'all' ? _rows.length : _rows.where((r) => r['status'] == f.key).length})',
                    ),
                    selected: _filter == f.key,
                    selectedColor: const Color(0xFF6C63FF),
                    backgroundColor: Colors.white.withValues(alpha: 0.06),
                    labelStyle: TextStyle(
                      color: _filter == f.key ? Colors.white : Colors.white70,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                    onSelected: (_) => setState(() => _filter = f.key),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(
                  child: CircularProgressIndicator(color: Color(0xFF6C63FF)),
                ),
              )
            else if (_error != null)
              Container(
                margin: const EdgeInsets.symmetric(vertical: 8),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: Colors.redAccent.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _error!,
                      style: const TextStyle(
                          color: Colors.redAccent, fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: _load,
                      icon: const HugeIcon(
                        icon: HugeIcons.strokeRoundedRefresh,
                        color: Colors.white,
                        size: 16,
                      ),
                      label: const Text('Cuba Semula'),
                    ),
                  ],
                ),
              )
            else if (filtered.isEmpty)
              Container(
                padding: const EdgeInsets.all(40),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(18),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: const Column(
                  children: [
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedLegal01,
                      color: Colors.white24,
                      size: 38,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Tiada permohonan KYC dalam kategori ini.',
                      style: TextStyle(color: Colors.white54, fontSize: 13.5),
                    ),
                  ],
                ),
              )
            else
              ...filtered.map(_card),
          ],
        ),
      ),
    );
  }

  String _normIc(dynamic v) =>
      (v ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');

  /// 6 digit pertama IC = YYMMDD. Tahun 2 digit: >currentYY dianggap 19xx.
  bool _icDobValid(String ic) {
    if (ic.length != 12) return false;
    final yy = int.parse(ic.substring(0, 2));
    final mm = int.parse(ic.substring(2, 4));
    final dd = int.parse(ic.substring(4, 6));
    final nowYY = DateTime.now().year % 100;
    final year = yy > nowYY ? 1900 + yy : 2000 + yy;
    final d = DateTime(year, mm, dd);
    return d.year == year &&
        d.month == mm &&
        d.day == dd &&
        d.isBefore(DateTime.now());
  }

  Set<String> _nameTokens(String n) => n
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((t) =>
          t.length > 1 &&
          !const {'bin', 'binti', 'bt', 'b', 'a/l', 'a/p', 'sdn', 'bhd'}
              .contains(t))
      .toSet();

  /// true = padan, false = tak padan, null = tiada data bank
  bool? _bankMatches(Map<String, dynamic> r) {
    final holder = _bankHolders[r['business_id'].toString()] ?? '';
    if (holder.trim().isEmpty) return null;
    final a = _nameTokens(r['owner_full_name']?.toString() ?? '');
    final b = _nameTokens(holder);
    if (a.isEmpty || b.isEmpty) return null;
    return a.containsAll(b) || b.containsAll(a);
  }

  Widget _flag(bool? ok, String okText, String badText, [String naText = '']) {
    final color = ok == null
        ? Colors.white38
        : (ok ? const Color(0xFF44CF6C) : Colors.redAccent);
    final icon = ok == null
        ? HugeIcons.strokeRoundedHelpCircle
        : (ok
            ? HugeIcons.strokeRoundedCheckmarkCircle02
            : HugeIcons.strokeRoundedAlert02);
    final text = ok == null ? naText : (ok ? okText : badText);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          HugeIcon(icon: icon, size: 15, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: TextStyle(color: color, fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _checks(Map<String, dynamic> r) {
    final ic = _normIc(r['ic_number']);
    final int dupCount = ic.isEmpty
        ? 0
        : _rows
            .where((x) =>
                x['business_id'] != r['business_id'] &&
                _normIc(x['ic_number']) == ic)
            .length;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Semakan Automatik',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          _flag(
            ic.isEmpty ? null : _icDobValid(ic),
            'Format IC dan tarikh lahir sah',
            'Format IC atau tarikh lahir tidak sah',
            'Nombor IC belum diisi',
          ),
          _flag(
            ic.isEmpty ? null : dupCount == 0,
            'IC tidak digunakan akaun lain',
            'IC sama digunakan oleh $dupCount akaun lain!',
            'Tiada nombor IC untuk semakan pendua',
          ),
          _flag(
            _bankMatches(r),
            'Nama akaun bank sepadan dengan nama pemilik',
            'Nama akaun bank tidak sepadan dengan nama pemilik',
            'Akaun bank belum diisi dalam rekod pematuhan',
          ),
        ],
      ),
    );
  }

  String _formatDate(dynamic raw) {
    final dt = DateTime.tryParse((raw ?? '').toString())?.toLocal();
    if (dt == null) return '-';
    return DateFormat('dd MMM yyyy, hh:mm a').format(dt);
  }

  Widget _card(Map<String, dynamic> r) {
    final biz = r['businesses'] as Map?;
    final isSsm = r['entity_type'] == 'ssm';
    final status = (r['status'] ?? 'pending').toString();
    final color = status == 'verified'
        ? const Color(0xFF44CF6C)
        : (status == 'rejected' ? Colors.redAccent : Colors.amber);
    final docs = <MapEntry<String, String?>>[
      if (isSsm) MapEntry('Sijil SSM', r['ssm_cert_path']?.toString()),
      MapEntry('IC Depan', r['ic_front_path']?.toString()),
      if (!isSsm) MapEntry('IC Belakang', r['ic_back_path']?.toString()),
      if (!isSsm) MapEntry('Swafoto IC', r['selfie_path']?.toString()),
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  biz?['business_name']?.toString() ?? 'Premis Tanpa Nama',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status.toUpperCase(),
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isSsm
                ? 'Entiti SSM: ${r['ssm_number'] ?? '-'}'
                : 'Entiti Individu (MyKad)',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          Text(
            'Pemilik: ${r['owner_full_name'] ?? '-'}',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          SelectableText(
            'No. IC: ${r['ic_number'] ?? '-'}',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          if ((r['licence_no'] ?? '').toString().isNotEmpty)
            Text(
              'Lesen atau permit: ${r['licence_no']}',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          Text(
            r['consent_at'] != null
                ? 'Persetujuan PDPA: ${_formatDate(r['consent_at'])}'
                : 'Persetujuan PDPA: Tiada rekod',
            style: TextStyle(
              color:
                  r['consent_at'] != null ? Colors.white54 : Colors.redAccent,
              fontSize: 12,
            ),
          ),
          if (biz?['business_phone'] != null)
            Text(
              'Telefon: ${biz!['business_phone']}',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          if ((r['reject_reason'] ?? '').toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Sebab tolak: ${r['reject_reason']}',
                style: const TextStyle(color: Colors.redAccent, fontSize: 12),
              ),
            ),
          _checks(r),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final d in docs)
                ActionChip(
                  avatar: const HugeIcon(
                    icon: HugeIcons.strokeRoundedFile01,
                    color: Colors.white70,
                    size: 15,
                  ),
                  label: Text(
                    d.key,
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                  ),
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  onPressed:
                      (d.value ?? '').isEmpty ? null : () => _openDoc(d.value),
                ),
            ],
          ),
          if (status != 'verified') ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _updating ? null : () => _askReject(r),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      side: BorderSide(
                          color: Colors.redAccent.withValues(alpha: 0.5)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('Tolak'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _updating ? null : () => _confirmApprove(r),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('Sahkan'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
