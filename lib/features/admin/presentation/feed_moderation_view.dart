import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/admin_env_service.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/ngam_network_image.dart';

/// Panel Moderasi Kandungan Feed untuk Ngam Admin.
/// Memaparkan semua laporan & dislike daripada `feed_post_reports`,
/// mengambil nama pelapor daripada `users` (`user_name`, `user_email`),
/// dan memadam pos sebenar daripada `feed_posts`.
class FeedModerationView extends StatefulWidget {
  final VoidCallback? onBack;
  final bool standalone;

  const FeedModerationView({
    super.key,
    this.onBack,
    this.standalone = false,
  });

  @override
  State<FeedModerationView> createState() => _FeedModerationViewState();
}

class _FeedModerationViewState extends State<FeedModerationView> {
  SupabaseClient get _client => AdminEnvService.instance.client;
  List<Map<String, dynamic>> _reports = [];
  Map<String, String> _reporterNames = {};
  bool _isLoading = true;
  bool _isUpdating = false;
  String? _error;
  String _filter = 'pending'; // pending | report | dislike | done | all

  @override
  void initState() {
    super.initState();
    _loadReports();
  }

  Future<void> _loadReports() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final raw = await _client
          .from('feed_post_reports')
          .select('*')
          .order('created_at', ascending: false)
          .limit(200);

      final rows = (raw as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final reporterIds = rows
          .map((r) => (r['reporter_id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      final Map<String, String> names = {};
      if (reporterIds.isNotEmpty) {
        try {
          final pRows = await _client
              .from('users')
              .select('id, user_name, user_email')
              .inFilter('id', reporterIds);
          for (final p in (pRows as List).whereType<Map>()) {
            final id = (p['id'] ?? '').toString();
            final rawName = (p['user_name'] ?? '').toString().trim();
            final rawEmail = (p['user_email'] ?? '').toString().trim();
            final nm = rawName.isNotEmpty
                ? rawName
                : (rawEmail.isNotEmpty ? rawEmail : 'Pengguna');
            if (id.isNotEmpty) names[id] = nm;
          }
        } catch (e) {
          debugPrint('[FeedModerationView] reporter lookup skipped: $e');
        }
      }

      if (mounted) {
        setState(() {
          _reports = rows;
          _reporterNames = names;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('[FeedModerationView] load error: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = 'Gagal memuatkan laporan moderasi: $e';
        });
      }
    }
  }

  List<Map<String, dynamic>> get _filteredReports {
    return _reports.where((r) {
      final st = (r['status'] ?? 'pending').toString().toLowerCase();
      final tp = (r['report_type'] ?? 'report').toString().toLowerCase();
      return switch (_filter) {
        'pending' => st == 'pending',
        'report' => tp == 'report',
        'dislike' => tp == 'dislike',
        'done' => st != 'pending',
        _ => true,
      };
    }).toList();
  }

  Future<void> _updateStatus(
    Map<String, dynamic> report,
    String newStatus, {
    String? adminNote,
    bool deletePost = false,
  }) async {
    if (_isUpdating) return;
    setState(() => _isUpdating = true);

    final reportId = (report['id'] ?? '').toString();
    final postId = (report['post_id'] ?? '').toString();
    final user = _client.auth.currentUser;
    final adminId = user?.id;

    try {
      if (deletePost && postId.isNotEmpty) {
        await _client.from('feed_posts').delete().eq('id', postId);

        // Tandakan semua laporan berkaitan pos ini sebagai dipadam
        await _client.from('feed_post_reports').update({
          'status': 'removed',
          'admin_note': adminNote ?? 'Pos dipadam oleh Admin',
          if (adminId != null) 'resolved_by': adminId,
          'resolved_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('post_id', postId);
      } else if (reportId.isNotEmpty) {
        await _client.from('feed_post_reports').update({
          'status': newStatus,
          if (adminNote != null && adminNote.trim().isNotEmpty)
            'admin_note': adminNote.trim(),
          if (adminId != null) 'resolved_by': adminId,
          'resolved_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', reportId);
      }

      // Rekod audit
      try {
        await _client.from('audit_logs').insert({
          'actor_user_id': adminId,
          'actor_email': user?.email ?? 'super_admin',
          'actor_role': 'super_admin',
          'action': deletePost
              ? 'admin_feed_post_removed'
              : 'admin_feed_report_$newStatus',
          'severity': deletePost ? 'warning' : 'info',
          'target_type': 'feed_post',
          'target_id': postId.isNotEmpty ? postId : reportId,
          'description': deletePost
              ? 'Pos feed dipadam dan laporan diselesaikan'
              : 'Status laporan feed dikemas kini ($newStatus)',
        });
      } catch (_) {}

      if (mounted) {
        showGlassToast(
          context,
          deletePost
              ? 'Pos telah dipadam daripada Ngam Feed dan laporan ditanda selesai.'
              : 'Status laporan berjaya dikemas kini ($newStatus).',
          type: deletePost ? GlassToastType.warning : GlassToastType.success,
        );
      }
      await _loadReports();
    } catch (e) {
      if (mounted) {
        showGlassToast(
          context,
          'Gagal mengemas kini laporan: $e',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  Future<void> _promptResolveWithNote(Map<String, dynamic> report) async {
    final ctrl =
        TextEditingController(text: (report['admin_note'] ?? '').toString());
    bool? confirmed;
    String note = '';
    try {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF141827),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text(
            'Selesaikan Laporan',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
          content: TextField(
            controller: ctrl,
            maxLines: 3,
            style: const TextStyle(color: Colors.white, fontSize: 13.5),
            decoration: InputDecoration(
              hintText: 'Catatan tindakan admin atau amaran (pilihan)...',
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 12.5),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.05),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child:
                  const Text('Batal', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Simpan dan Selesai'),
            ),
          ],
        ),
      );
      note = ctrl.text.trim();
    } finally {
      ctrl.dispose();
    }
    if (confirmed == true) {
      await _updateStatus(report, 'resolved', adminNote: note);
    }
  }

  Future<void> _confirmDeletePost(Map<String, dynamic> report) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141827),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Padam Pos Feed?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'Tindakan ini akan memadam pos daripada Ngam Feed secara kekal dan menandakan semua laporan berkaitan sebagai dipadam.',
          style: TextStyle(color: Colors.white70, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Padam Pos'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _updateStatus(report, 'removed', deletePost: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingCount =
        _reports.where((r) => (r['status'] ?? 'pending') == 'pending').length;
    final reportCount =
        _reports.where((r) => (r['report_type'] ?? 'report') == 'report').length;
    final dislikeCount =
        _reports.where((r) => (r['report_type'] ?? '') == 'dislike').length;
    final items = _filteredReports;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header bar (standalone shows back+title; embedded shows compact context+refresh)
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.standalone ? 4 : 0,
            widget.standalone ? 8 : 0,
            0,
            12,
          ),
          child: Row(
            children: [
              if (widget.standalone && widget.onBack != null) ...[
                IconButton(
                  onPressed: widget.onBack,
                  icon: const HugeIcon(
                    icon: HugeIcons.strokeRoundedArrowLeft01,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.standalone)
                      const Text(
                        'Moderasi Feed',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    const Text(
                      'Semak laporan kandungan pengguna, abaikan atau padam pos yang melanggar polisi.',
                      style: TextStyle(color: Colors.white54, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              Tooltip(
                message: 'Muat semula laporan',
                child: InkWell(
                  onTap: _isLoading ? null : _loadReports,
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
        ),

        // KPI Summary Row
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _kpiPill('Menunggu', pendingCount, Colors.amber),
            _kpiPill('Laporan', reportCount, Colors.redAccent),
            _kpiPill('Dislike', dislikeCount, Colors.orangeAccent),
            _kpiPill('Jumlah', _reports.length, Colors.cyanAccent),
          ],
        ),
        const SizedBox(height: 12),

        // Filter Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _filterChip('pending', 'Menunggu ($pendingCount)'),
              _filterChip('report', 'Laporan ($reportCount)'),
              _filterChip('dislike', 'Dislike ($dislikeCount)'),
              _filterChip('done', 'Selesai'),
              _filterChip('all', 'Semua'),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // List
        Expanded(
          child: _isLoading
              ? const Center(
                  child: CircularProgressIndicator(color: Color(0xFF6C63FF)),
                )
              : _error != null
                  ? Center(
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                              color: Colors.redAccent.withValues(alpha: 0.35)),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.redAccent,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              onPressed: _loadReports,
                              icon: const HugeIcon(
                                icon: HugeIcons.strokeRoundedRefresh,
                                color: Colors.white,
                                size: 16,
                              ),
                              label: const Text('Cuba Semula'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : items.isEmpty
                      ? const Center(
                          child: Text(
                            'Tiada laporan dalam kategori ini.',
                            style:
                                TextStyle(color: Colors.white54, fontSize: 13.5),
                          ),
                        )
                      : RefreshIndicator(
                          color: const Color(0xFF6C63FF),
                          backgroundColor: const Color(0xFF141827),
                          onRefresh: _loadReports,
                          child: ListView.separated(
                            padding: const EdgeInsets.only(top: 4, bottom: 120),
                            itemCount: items.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (_, i) => _buildReportCard(items[i]),
                          ),
                        ),
        ),
      ],
    );
  }

  Widget _kpiPill(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$count',
            style: TextStyle(
                color: color, fontSize: 15, fontWeight: FontWeight.w900),
          ),
          const SizedBox(width: 6),
          Text(label,
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _filterChip(String key, String label) {
    final active = _filter == key;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: active,
        onSelected: (_) => setState(() => _filter = key),
        selectedColor: const Color(0xFF6C63FF),
        backgroundColor: const Color(0xFF1A1D2E),
        labelStyle: TextStyle(
          color: active ? Colors.white : Colors.white70,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildReportCard(Map<String, dynamic> r) {
    final String status = (r['status'] ?? 'pending').toString().toLowerCase();
    final String type = (r['report_type'] ?? 'report').toString().toLowerCase();
    final String reason = (r['reason'] ?? '-').toString();
    final String caption = (r['post_caption'] ?? '').toString().trim();
    final String mediaUrl = (r['post_media_url'] ?? '').toString().trim();
    final String postId = (r['post_id'] ?? '').toString();
    final String reporterId = (r['reporter_id'] ?? '').toString();
    final String reporterName = _reporterNames[reporterId] ?? 'Pengguna';
    final String adminNote = (r['admin_note'] ?? '').toString().trim();
    final DateTime? createdAt =
        DateTime.tryParse((r['created_at'] ?? '').toString());
    final String dateStr = createdAt != null
        ? DateFormat('d MMM yyyy, h:mm a').format(createdAt.toLocal())
        : '';

    final bool isDislike = type == 'dislike';
    final Color typeColor = isDislike ? Colors.orangeAccent : Colors.redAccent;
    final Color statusColor = switch (status) {
      'removed' => Colors.redAccent,
      'dismissed' => Colors.grey,
      'resolved' => Colors.tealAccent,
      _ => Colors.amber,
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF151828),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: typeColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isDislike ? 'DISLIKE' : 'LAPORAN',
                  style: TextStyle(
                    color: typeColor,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  status.toUpperCase(),
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                dateStr,
                style: const TextStyle(color: Colors.white38, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (mediaUrl.isNotEmpty) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: NgamNetworkImage(
                    imageUrl: mediaUrl,
                    width: 64,
                    height: 64,
                    cacheWidth: 200,
                    fit: BoxFit.cover,
                    errorBuilder: (_) => Container(
                      width: 64,
                      height: 64,
                      color: Colors.white10,
                      alignment: Alignment.center,
                      child: const HugeIcon(
                        icon: HugeIcons.strokeRoundedImage01,
                        color: Colors.white38,
                        size: 20,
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
                      'Sebab: $reason',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (caption.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        caption,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      'Pelapor: $reporterName · Pos: ${postId.length > 8 ? postId.substring(0, 8) : postId}',
                      style:
                          const TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (adminNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Nota Admin: $adminNote',
                style:
                    const TextStyle(color: Colors.tealAccent, fontSize: 11.5),
              ),
            ),
          ],
          if (status == 'pending') ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _isUpdating
                      ? null
                      : () => _updateStatus(r, 'dismissed',
                          adminNote: 'Diabaikan oleh Admin'),
                  icon: const HugeIcon(
                    icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                    color: Colors.white70,
                    size: 15,
                  ),
                  label: const Text('Abaikan'),
                ),
                OutlinedButton.icon(
                  onPressed:
                      _isUpdating ? null : () => _promptResolveWithNote(r),
                  icon: const HugeIcon(
                    icon: HugeIcons.strokeRoundedPencilEdit02,
                    color: Colors.white70,
                    size: 15,
                  ),
                  label: const Text('Selesai Nota'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _isUpdating ? null : () => _confirmDeletePost(r),
                  icon: const HugeIcon(
                    icon: HugeIcons.strokeRoundedDelete02,
                    color: Colors.white,
                    size: 15,
                  ),
                  label: const Text('Padam Pos'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
