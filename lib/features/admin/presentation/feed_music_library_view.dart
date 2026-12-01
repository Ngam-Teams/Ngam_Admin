import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/r2_storage_service.dart';

/// Admin view to manage royalty-free Feed Music Library (`public.feed_music_tracks`).
/// Allows adding Cloudflare R2 MP3/M4A URLs, toggling active status, and deleting tracks.
class FeedMusicLibraryView extends StatefulWidget {
  final VoidCallback onBack;

  const FeedMusicLibraryView({super.key, required this.onBack});

  @override
  State<FeedMusicLibraryView> createState() => _FeedMusicLibraryViewState();
}

class _FeedMusicLibraryViewState extends State<FeedMusicLibraryView> {
  final _db = Supabase.instance.client;
  bool _loading = true;
  bool _saving = false;
  List<Map<String, dynamic>> _tracks = [];

  @override
  void initState() {
    super.initState();
    _loadTracks();
  }

  Future<void> _loadTracks() async {
    setState(() => _loading = true);
    try {
      final rows = await _db
          .from('feed_music_tracks')
          .select()
          .order('created_at', ascending: false)
          .limit(100);
      if (mounted) {
        setState(() {
          _tracks = (rows as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load tracks: $e')),
        );
      }
    }
  }

  Future<void> _showAddTrackDialog() async {
    final titleCtrl = TextEditingController();
    final artistCtrl = TextEditingController(text: 'Ngam Audio');
    final audioCtrl = TextEditingController();
    final coverCtrl = TextEditingController();
    final durCtrl = TextEditingController(text: '30');
    String mood = 'trending';
    bool uploadingAudio = false;
    String? uploadError;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: const Color(0xFF141824),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text(
            'Add Royalty-Free Track',
            style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _field(titleCtrl, 'Track Title (e.g. Lofi Plant Vibes)'),
                const SizedBox(height: 10),
                _field(artistCtrl, 'Artist / Label'),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: uploadingAudio
                        ? null
                        : () async {
                            try {
                              final res = await FilePicker.pickFiles(
                                type: FileType.custom,
                                allowedExtensions: ['mp3', 'm4a', 'wav', 'aac', 'ogg'],
                                withData: true,
                              );
                              if (res == null || res.files.isEmpty) return;
                              final f = res.files.first;
                              final bytes = f.bytes;
                              if (bytes == null) {
                                setDlg(() => uploadError = 'Gagal membaca fail audio.');
                                return;
                              }
                              setDlg(() {
                                uploadingAudio = true;
                                uploadError = null;
                              });
                              final ext = (f.extension ?? 'mp3').toLowerCase();
                              final mime = ext == 'm4a'
                                  ? 'audio/mp4'
                                  : (ext == 'wav' ? 'audio/wav' : 'audio/mpeg');
                              final url = await R2StorageService().uploadMedia(
                                bytes: bytes,
                                fileName: f.name,
                                folder: 'feed_music',
                                mimeType: mime,
                              );
                              setDlg(() {
                                audioCtrl.text = url;
                                if (titleCtrl.text.trim().isEmpty) {
                                  titleCtrl.text = f.name.replaceAll(RegExp(r'\.[^.]+$'), '');
                                }
                                uploadingAudio = false;
                              });
                            } catch (e) {
                              setDlg(() {
                                uploadingAudio = false;
                                uploadError = 'Ralat muat naik: $e';
                              });
                            }
                          },
                    icon: uploadingAudio
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFED0058)),
                          )
                        : const HugeIcon(icon: HugeIcons.strokeRoundedUpload01, color: Color(0xFFED0058), size: 16),
                    label: Text(
                      uploadingAudio ? 'Memuat naik ke Cloudflare R2...' : 'Pilih & Upload Fail MP3 (R2)',
                      style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                      side: const BorderSide(color: Color(0xFFED0058)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                if (uploadError != null) ...[
                  const SizedBox(height: 6),
                  Text(uploadError!, style: const TextStyle(color: Color(0xFFEF4444), fontSize: 11.5)),
                ],
                const SizedBox(height: 10),
                _field(audioCtrl, 'Cloudflare R2 MP3/M4A URL *'),
                const SizedBox(height: 10),
                _field(coverCtrl, 'Cover Image URL (optional)'),
                const SizedBox(height: 10),
                _field(durCtrl, 'Duration in seconds (e.g. 30)', isNumber: true),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: mood,
                  dropdownColor: const Color(0xFF1C2233),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Category / Mood',
                    labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'trending', child: Text('Trending')),
                    DropdownMenuItem(value: 'chill', child: Text('Chill / Lo-fi')),
                    DropdownMenuItem(value: 'upbeat', child: Text('Upbeat / Promo')),
                    DropdownMenuItem(value: 'cafe', child: Text('Cafe / Acoustic')),
                  ],
                  onChanged: (v) => setDlg(() => mood = v ?? 'trending'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel', style: TextStyle(color: Colors.white60)),
            ),
            ElevatedButton(
              onPressed: () {
                if (titleCtrl.text.trim().isEmpty || audioCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFED0058),
                foregroundColor: Colors.white,
              ),
              child: const Text('Save Track'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      setState(() => _saving = true);
      try {
        await _db.from('feed_music_tracks').insert({
          'title': titleCtrl.text.trim(),
          'artist': artistCtrl.text.trim().isEmpty ? 'Ngam Audio' : artistCtrl.text.trim(),
          'audio_url': audioCtrl.text.trim(),
          'cover_url': coverCtrl.text.trim().isEmpty ? null : coverCtrl.text.trim(),
          'duration_seconds': int.tryParse(durCtrl.text.trim()) ?? 30,
          'mood': mood,
          'is_active': true,
          'created_by': _db.auth.currentUser?.id,
        });
        await _loadTracks();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
        }
      } finally {
        if (mounted) setState(() => _saving = false);
      }
    }

    titleCtrl.dispose();
    artistCtrl.dispose();
    audioCtrl.dispose();
    coverCtrl.dispose();
    durCtrl.dispose();
  }

  Widget _field(TextEditingController ctrl, String label, {bool isNumber = false}) {
    return TextField(
      controller: ctrl,
      keyboardType: isNumber ? TextInputType.number : TextInputType.text,
      style: const TextStyle(color: Colors.white, fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.05),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Future<void> _toggleActive(Map<String, dynamic> row) async {
    final id = row['id'].toString();
    final next = !(row['is_active'] == true);
    await _db.from('feed_music_tracks').update({'is_active': next}).eq('id', id);
    await _loadTracks();
  }

  Future<void> _deleteTrack(Map<String, dynamic> row) async {
    final id = row['id'].toString();
    await _db.from('feed_music_tracks').delete().eq('id', id);
    await _loadTracks();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
          child: Row(
            children: [
              IconButton(
                onPressed: widget.onBack,
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedArrowLeft01, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Feed Music Library',
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      'Manage royalty-free MP3 tracks hosted on Cloudflare R2 for Ngam Feed.',
                      style: TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: _saving ? null : _showAddTrackDialog,
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, color: Colors.white, size: 16),
                label: const Text('Upload MP3'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFED0058),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: Color(0xFFED0058)))
              : _tracks.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const HugeIcon(
                              icon: HugeIcons.strokeRoundedMusicNote03,
                              color: Color(0xFFED0058),
                              size: 48,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Belum ada lagu dalam pustaka Feed.',
                              style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Tekan butang di bawah untuk muat naik fail MP3 terus ke Cloudflare R2.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white60, fontSize: 12.5),
                            ),
                            const SizedBox(height: 18),
                            ElevatedButton.icon(
                              onPressed: _saving ? null : _showAddTrackDialog,
                              icon: const HugeIcon(
                                icon: HugeIcons.strokeRoundedUpload01,
                                color: Colors.white,
                                size: 18,
                              ),
                              label: const Text(
                                'Upload Lagu MP3 (R2)',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFED0058),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                      itemCount: _tracks.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final row = _tracks[i];
                        final active = row['is_active'] == true;
                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF141824),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  gradient: const LinearGradient(
                                    colors: [Color(0xFFED0058), Color(0xFF7C3AED)],
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: const HugeIcon(
                                  icon: HugeIcons.strokeRoundedMusicNote03,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      (row['title'] ?? '').toString(),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${row['artist'] ?? 'Ngam Audio'} · ${row['mood'] ?? 'trending'} · ${row['duration_seconds'] ?? 30}s',
                                      style: const TextStyle(color: Colors.white60, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: active,
                                activeColor: const Color(0xFFED0058),
                                onChanged: (_) => _toggleActive(row),
                              ),
                              IconButton(
                                tooltip: 'Delete',
                                icon: const HugeIcon(
                                  icon: HugeIcons.strokeRoundedDelete02,
                                  color: Color(0xFFEF4444),
                                  size: 18,
                                ),
                                onPressed: () => _deleteTrack(row),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
