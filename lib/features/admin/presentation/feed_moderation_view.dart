import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/admin_env_service.dart';

/// Feed Content Moderation panel for Ngam Admin.
/// Displays all user-submitted feed post reports and dislikes from `feed_post_reports`
/// and allows admins to Dismiss, Resolve with Note, or Remove/Delete the offending post.
class FeedModerationView extends StatefulWidget {
  final VoidCallback? onBack;

  const FeedModerationView({super.key, this.onBack});

  @override
  State<FeedModerationView> createState() => _FeedModerationViewState();
}

class _FeedModerationViewState extends State<FeedModerationView> {
  SupabaseClient get _client => AdminEnvService.instance.client;
  List<Map<String, dynamic>> _reports = [];
  Map<String, String> _reporterNames = {};
  bool _isLoading = true;
  String _filter = 'pending'; // pending | report | dislike | done | all

  @override
  void initState() {
    super.initState();
    _loadReports();
  }

  Future<void> _loadReports() async {
    if (mounted) setState(() => _isLoading = true);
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
              .select('id, full_name, email')
              .inFilter('id', reporterIds);
          for (final p in (pRows as List).whereType<Map>()) {
            final id = (p['id'] ?? '').toString();
            final nm = (p['full_name'] ?? p['email'] ?? 'Pengguna').toString();
            if (id.isNotEmpty) names[id] = nm;
          }
        } catch (_) {}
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
      if (mounted) setState(() => _isLoading = false);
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
    final reportId = (report['id'] ?? '').toString();
    final postId = (report['post_id'] ?? '').toString();
    final adminId = _client.auth.currentUser?.id;

    try {
      if (deletePost && postId.isNotEmpty) {
        try {
          await _client.from('posts').delete().eq('id', postId);
        } catch (e) {
          debugPrint('[FeedModerationView] delete post error: $e');
        }
        // Mark all reports for this post_id as removed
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

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              deletePost
                  ? 'Pos telah dipadam & laporan ditanda selesai.'
                  : 'Status laporan dikemas kini ($newStatus).',
            ),
            backgroundColor: deletePost ? Colors.redAccent : Colors.teal,
          ),
        );
      }
      await _loadReports();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengemas kini laporan: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<void> _promptResolveWithNote(Map<String, dynamic> report) async {
    final ctrl = TextEditingController(text: (report['admin_note'] ?? '').toString());
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151828),
        title: const Text('Selesaikan Laporan', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Catatan tindakan admin / amaran (pilihan)...',
            hintStyle: TextStyle(color: Colors.white38),
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Simpan & Selesai'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _updateStatus(report, 'resolved', adminNote: ctrl.text.trim());
    }
  }

  Future<void> _confirmDeletePost(Map<String, dynamic> report) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151828),
        title: const Text('Padam Pos Feed?', style: TextStyle(color: Colors.white)),
        content: const Text(
          'Tindakan ini akan memadam pos daripada Ngam Feed secara kekal dan menandakan semua laporan berkaitan sebagai dipadam.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Padam Pos', style: TextStyle(color: Colors.white)),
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
    final pendingCount = _reports.where((r) => (r['status'] ?? 'pending') == 'pending').length;
    final reportCount = _reports.where((r) => (r['report_type'] ?? 'report') == 'report').length;
    final dislikeCount = _reports.where((r) => (r['report_type'] ?? '') == 'dislike').length;
    final items = _filteredReports;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top header bar
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              if (widget.onBack != null) ...[
                IconButton(
                  onPressed: widget.onBack,
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                ),
                const SizedBox(width: 4),
              ],
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Moderasi Feed & Laporan Kandungan',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Semak laporan & dislike pengguna, abaikan atau padam pos yang melanggar polisi',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: _loadReports,
                icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
                tooltip: 'Muat semula',
              ),
            ],
          ),
        ),

        // KPI Summary Row
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _kpiPill('Menunggu', pendingCount, Colors.amber),
              _kpiPill('Laporan', reportCount, Colors.redAccent),
              _kpiPill('Dislike', dislikeCount, Colors.orangeAccent),
              _kpiPill('Jumlah', _reports.length, Colors.cyanAccent),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Filter Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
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
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
                  ? const Center(
                      child: Text(
                        'Tiada laporan dalam kategori ini.',
                        style: TextStyle(color: Colors.white54, fontSize: 13.5),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) => _buildReportCard(items[i]),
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
            style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w900),
          ),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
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
        selectedColor: const Color(0xFF4F46E5),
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
    final DateTime? createdAt = DateTime.tryParse((r['created_at'] ?? '').toString());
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
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: typeColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isDislike ? 'DISLIKE' : 'LAPORAN',
                  style: TextStyle(color: typeColor, fontSize: 10.5, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  status.toUpperCase(),
                  style: TextStyle(color: statusColor, fontSize: 10.5, fontWeight: FontWeight.w800),
                ),
              ),
              const Spacer(),
              Text(dateStr, style: const TextStyle(color: Colors.white38, fontSize: 11)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (mediaUrl.isNotEmpty) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    mediaUrl,
                    width: 64,
                    height: 64,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 64,
                      height: 64,
                      color: Colors.white10,
                      child: const Icon(Icons.image_not_supported, color: Colors.white38),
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
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      'Pelapor: $reporterName • Pos: ${postId.length > 8 ? postId.substring(0, 8) : postId}',
                      style: const TextStyle(color: Colors.white38, fontSize: 11),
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
                style: const TextStyle(color: Colors.tealAccent, fontSize: 11.5),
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
                  onPressed: () => _updateStatus(r, 'dismissed', adminNote: 'Diabaikan oleh Admin'),
                  icon: const Icon(Icons.check_circle_outline, size: 15),
                  label: const Text('Abaikan'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _promptResolveWithNote(r),
                  icon: const Icon(Icons.edit_note_rounded, size: 15),
                  label: const Text('Selesai + Nota'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
                  onPressed: () => _confirmDeletePost(r),
                  icon: const Icon(Icons.delete_forever_rounded, size: 15, color: Colors.white),
                  label: const Text('Padam Pos', style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
