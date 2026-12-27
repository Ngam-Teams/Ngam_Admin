import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/services/admin_env_service.dart';
import '../../../widgets/glass_toast.dart';

/// Papan semakan KYC peniaga (IC / SSM). Data sebenar daripada `business_kyc`.
/// Dokumen berada dalam bucket peribadi `kyc-documents` dan dibuka melalui
/// signed URL yang tamat dalam 120 saat. Hanya super_admin lulus RLS.
class KycVerificationView extends StatefulWidget {
  final VoidCallback? onBack;
  const KycVerificationView({super.key, this.onBack});

  @override
  State<KycVerificationView> createState() => _KycVerificationViewState();
}

class _KycVerificationViewState extends State<KycVerificationView> {
  SupabaseClient get _client => AdminEnvService.instance.client;
  String _filter = 'pending';
  String _query = '';
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _rows = [];
  Map<String, String> _bankHolders = {};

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
        // Admin mungkin tiada akses jadual ini; semakan bank dipaparkan sebagai 'tiada data'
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
      final url = await _client.storage.from('kyc-documents').createSignedUrl(path, 120);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) showGlassToast(context, 'Gagal membuka dokumen: $e', isError: true);
    }
  }

  Future<void> _review(Map<String, dynamic> row, String status, {String? reason}) async {
    try {
      await _client.from('business_kyc').update({
        'status': status,
        'reject_reason': status == 'rejected' ? reason : null,
      }).eq('business_id', row['business_id']);
      if (mounted) {
        showGlassToast(context, status == 'verified' ? 'Peniaga disahkan' : 'Permohonan ditolak');
      }
      await _load();
    } catch (e) {
      if (mounted) showGlassToast(context, 'Gagal mengemas kini status', isError: true);
    }
  }

  Future<void> _askReject(Map<String, dynamic> row) async {
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A24),
        title: const Text('Sebab penolakan', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(hintText: 'cth: Gambar IC kabur'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Tolak'),
          ),
        ],
      ),
    );
    if (reason != null && reason.isNotEmpty) await _review(row, 'rejected', reason: reason);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _rows.where((r) {
      if (_filter != 'all' && r['status'] != _filter) return false;
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      final biz = (r['businesses']?['business_name'] ?? '').toString().toLowerCase();
      return biz.contains(q) ||
          (r['owner_full_name'] ?? '').toString().toLowerCase().contains(q) ||
          (r['ssm_number'] ?? '').toString().toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 120),
          children: [
            Row(children: [
              if (widget.onBack != null || Navigator.canPop(context))
                IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
                  onPressed: widget.onBack ?? () => Navigator.of(context).pop(),
                ),
              const Expanded(
                child: Text('Pengesahan KYC Peniaga',
                    style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
              ),
            ]),
            const SizedBox(height: 12),
            TextField(
              onChanged: (v) => setState(() => _query = v),
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Cari kedai / nama / SSM',
                hintStyle: const TextStyle(color: Colors.white38),
                prefixIcon: const Icon(Icons.search, color: Colors.white38),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.05),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              for (final f in const {'pending': 'Menunggu', 'verified': 'Disahkan', 'rejected': 'Ditolak', 'all': 'Semua'}.entries)
                ChoiceChip(
                  label: Text('${f.value} (${f.key == 'all' ? _rows.length : _rows.where((r) => r['status'] == f.key).length})'),
                  selected: _filter == f.key,
                  onSelected: (_) => setState(() => _filter = f.key),
                ),
            ]),
            const SizedBox(height: 14),
            if (_loading)
              const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Container(
                margin: const EdgeInsets.all(12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.redAccent.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
                    const SizedBox(height: 10),
                    ElevatedButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Cuba Semula'),
                    ),
                  ],
                ),
              )
            else if (filtered.isEmpty)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: Text('Tiada permohonan', style: TextStyle(color: Colors.white54))),
              )
            else
              ...filtered.map(_card),
          ],
        ),
      ),
    );
  }

  String _normIc(dynamic v) => (v ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');

  /// 6 digit pertama IC = YYMMDD. Tahun 2 digit: >currentYY dianggap 19xx.
  bool _icDobValid(String ic) {
    if (ic.length != 12) return false;
    final yy = int.parse(ic.substring(0, 2));
    final mm = int.parse(ic.substring(2, 4));
    final dd = int.parse(ic.substring(4, 6));
    final nowYY = DateTime.now().year % 100;
    final year = yy > nowYY ? 1900 + yy : 2000 + yy;
    final d = DateTime(year, mm, dd);
    return d.year == year && d.month == mm && d.day == dd && d.isBefore(DateTime.now());
  }

  Set<String> _nameTokens(String n) => n
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((t) => t.length > 1 && !const {'bin', 'binti', 'bt', 'b', 'a/l', 'a/p', 'sdn', 'bhd'}.contains(t))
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
    final color = ok == null ? Colors.white38 : (ok ? Colors.greenAccent : Colors.redAccent);
    final icon = ok == null ? Icons.help_outline : (ok ? Icons.check_circle : Icons.warning_amber_rounded);
    final text = ok == null ? naText : (ok ? okText : badText);
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: TextStyle(color: color, fontSize: 12))),
      ]),
    );
  }

  Widget _checks(Map<String, dynamic> r) {
    final ic = _normIc(r['ic_number']);
    final dupCount = _rows.where((x) => x['business_id'] != r['business_id'] && _normIc(x['ic_number']) == ic).length;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Semakan automatik', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700)),
        _flag(_icDobValid(ic), 'Format IC & tarikh lahir sah', 'IC tidak sah / tarikh lahir mustahil'),
        _flag(dupCount == 0, 'IC tidak digunakan akaun lain', 'IC sama digunakan $dupCount akaun lain!'),
        _flag(_bankMatches(r), 'Nama akaun bank sepadan dengan nama pemilik', 'Nama akaun bank TIDAK sepadan dengan nama pemilik',
            'Akaun bank belum diisi / tiada data'),
      ]),
    );
  }

  Widget _card(Map<String, dynamic> r) {
    final biz = r['businesses'] as Map?;
    final isSsm = r['entity_type'] == 'ssm';
    final status = r['status'] as String;
    final color = status == 'verified'
        ? Colors.greenAccent
        : (status == 'rejected' ? Colors.redAccent : Colors.amber);
    final docs = <MapEntry<String, String?>>[
      if (isSsm) MapEntry('Sijil SSM', r['ssm_cert_path']),
      MapEntry('IC depan', r['ic_front_path']),
      if (!isSsm) MapEntry('IC belakang', r['ic_back_path']),
      if (!isSsm) MapEntry('Swafoto + IC', r['selfie_path']),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(biz?['business_name']?.toString() ?? '-',
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            Text(status.toUpperCase(), style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12)),
          ]),
          const SizedBox(height: 6),
          Text(isSsm ? 'Berdaftar SSM: ${r['ssm_number']}' : 'Individu (IC)',
              style: const TextStyle(color: Colors.white70, fontSize: 13)),
          Text('Nama: ${r['owner_full_name']}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
          SelectableText('No. IC: ${r['ic_number']}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
          if ((r['licence_no'] ?? '').toString().isNotEmpty)
            Text('Lesen/permit: ${r['licence_no']}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
          Text(r['consent_at'] != null ? 'Persetujuan PDPA: ${r['consent_at']}' : 'Persetujuan PDPA: tiada',
              style: TextStyle(color: r['consent_at'] != null ? Colors.white54 : Colors.redAccent, fontSize: 12)),
          if (biz?['business_phone'] != null)
            Text('Tel: ${biz!['business_phone']}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
          if ((r['reject_reason'] ?? '').toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Sebab tolak: ${r['reject_reason']}',
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
            ),
          _checks(r),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final d in docs)
              ActionChip(
                avatar: const Icon(Icons.description_outlined, size: 16),
                label: Text(d.key),
                onPressed: (d.value ?? '').isEmpty ? null : () => _openDoc(d.value),
              ),
          ]),
          if (status != 'verified') ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _askReject(r),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent),
                  child: const Text('Tolak'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => _review(r, 'verified'),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: Colors.white),
                  child: const Text('Sahkan'),
                ),
              ),
            ]),
          ],
        ],
      ),
    );
  }
}
