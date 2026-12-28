import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import '../../../core/services/admin_env_service.dart';
import '../../../core/services/r2_storage_service.dart';
import '../../../core/utils/mp3_metadata_parser.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/ngam_network_image.dart';

/// Admin view to manage royalty-free Feed Music Library (`public.feed_music_tracks`).
/// Features direct Cloudflare R2 MP3 upload, automatic audio duration detection,
/// live waveform preview/trimmer, search, active toggle, edit, and delete.
class FeedMusicLibraryView extends StatefulWidget {
  final VoidCallback? onBack;
  final bool standalone;

  const FeedMusicLibraryView({
    super.key,
    this.onBack,
    this.standalone = false,
  });

  @override
  State<FeedMusicLibraryView> createState() => _FeedMusicLibraryViewState();
}

class _FeedMusicLibraryViewState extends State<FeedMusicLibraryView> {
  static const Color _accent = Color(0xFFED0058);

  SupabaseClient get _db => AdminEnvService.instance.client;
  final _searchCtrl = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  String? _error;
  String _searchQuery = '';
  List<Map<String, dynamic>> _tracks = [];

  // List-row live audio preview player
  VideoPlayerController? _listPreviewCtrl;
  int _listPreviewToken = 0;
  String? _playingRowId;
  bool _loadingRowPreview = false;

  @override
  void initState() {
    super.initState();
    _loadTracks();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _stopListPreview();
    super.dispose();
  }

  String _fmtSec(int sec) {
    final s = sec < 0 ? 0 : sec;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Future<void> _stopListPreview() async {
    _listPreviewToken++;
    final c = _listPreviewCtrl;
    _listPreviewCtrl = null;
    if (c != null) {
      try {
        await c.pause();
        await c.dispose();
      } catch (_) {}
    }
  }

  Future<void> _toggleListPreview(Map<String, dynamic> row) async {
    final id = row['id'].toString();
    if (_playingRowId == id) {
      await _stopListPreview();
      if (mounted) setState(() => _playingRowId = null);
      return;
    }

    final url = (row['audio_url'] ?? '').toString().trim();
    if (url.isEmpty) return;

    await _stopListPreview();
    if (!mounted) return;
    final token = ++_listPreviewToken;
    setState(() {
      _playingRowId = id;
      _loadingRowPreview = true;
    });

    VideoPlayerController? ctrl;
    try {
      ctrl = VideoPlayerController.networkUrl(Uri.parse(url));
      _listPreviewCtrl = ctrl;
      await ctrl.initialize();
      if (!mounted || token != _listPreviewToken || _listPreviewCtrl != ctrl) {
        try {
          await ctrl.pause();
          await ctrl.dispose();
        } catch (_) {}
        return;
      }
      final startSec = (row['clip_start_seconds'] as num?)?.toInt() ?? 0;
      if (startSec > 0 && startSec < ctrl.value.duration.inSeconds) {
        await ctrl.seekTo(Duration(seconds: startSec));
      }
      await ctrl.setLooping(true);
      await ctrl.setVolume(1.0);
      if (!mounted || token != _listPreviewToken || _listPreviewCtrl != ctrl) {
        await _stopListPreview();
        return;
      }
      await ctrl.play();
      if (mounted) setState(() => _loadingRowPreview = false);
    } catch (_) {
      if (ctrl != null && _listPreviewCtrl != ctrl) {
        try {
          await ctrl.pause();
          await ctrl.dispose();
        } catch (_) {}
      }
      await _stopListPreview();
      if (mounted) {
        setState(() {
          _playingRowId = null;
          _loadingRowPreview = false;
        });
        showGlassToast(
          context,
          'Gagal memainkan pratonton audio.',
          isError: true,
        );
      }
    }
  }

  Future<void> _loadTracks() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _db
          .from('feed_music_tracks')
          .select()
          .order('created_at', ascending: false)
          .limit(100);
      if (mounted) {
        setState(() {
          _tracks = (rows as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Gagal memuatkan pustaka lagu: $e';
        });
      }
    }
  }

  Future<void> _showTrackDialog({Map<String, dynamic>? existing}) async {
    await _stopListPreview();
    if (mounted) setState(() => _playingRowId = null);
    if (!mounted) return;

    final isEdit = existing != null;
    final titleCtrl =
        TextEditingController(text: (existing?['title'] ?? '').toString());
    final artistCtrl = TextEditingController(
      text: (existing?['artist'] ?? 'Ngam Audio').toString(),
    );
    final audioCtrl =
        TextEditingController(text: (existing?['audio_url'] ?? '').toString());
    final coverCtrl =
        TextEditingController(text: (existing?['cover_url'] ?? '').toString());

    int clipStartSec = (existing?['clip_start_seconds'] as num?)?.toInt() ?? 0;
    int clipDurSec = (existing?['duration_seconds'] as num?)?.toInt() ?? 30;
    int detectedTotalSec = math.max(clipDurSec, 30);

    String mood = (existing?['mood'] ?? 'trending').toString();
    if (!const ['trending', 'chill', 'upbeat', 'cafe'].contains(mood)) {
      mood = 'trending';
    }

    bool uploadingAudio = false;
    String? uploadError;

    // Dialog live audio probe & preview controller
    VideoPlayerController? dlgAudioCtrl;
    bool probingAudio = false;
    bool dlgPlaying = false;
    double dlgPlayhead = clipStartSec.toDouble();

    Future<void> stopDlgAudio() async {
      final c = dlgAudioCtrl;
      dlgAudioCtrl = null;
      if (c != null) {
        try {
          await c.pause();
          await c.dispose();
        } catch (_) {}
      }
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        bool didInitialProbe = false;
        return StatefulBuilder(
          builder: (ctx, setDlg) {
            Future<void> probeAudioUrl(String url, {bool autoPlay = false}) async {
              final clean = url.trim();
              if (clean.isEmpty) return;
              await stopDlgAudio();
              if (!ctx.mounted) return;
              setDlg(() {
                probingAudio = true;
                dlgPlaying = false;
                uploadError = null;
              });
              try {
                final c = VideoPlayerController.networkUrl(Uri.parse(clean));
                dlgAudioCtrl = c;
                await c.initialize();
                await c.setLooping(true);
                await c.setVolume(1.0);
                final realDur = c.value.duration.inSeconds;
                final total = realDur > 1 ? realDur : 30;

                if (!isEdit) {
                  clipDurSec = math.min(30, total);
                  clipStartSec = 0;
                } else {
                  if (clipDurSec > total) clipDurSec = total;
                  if (clipStartSec + clipDurSec > total) {
                    clipStartSec = math.max(0, total - clipDurSec);
                  }
                }
                detectedTotalSec = total;
                dlgPlayhead = clipStartSec.toDouble();

                if (clipStartSec > 0) {
                  await c.seekTo(Duration(seconds: clipStartSec));
                }

                c.addListener(() {
                  if (dlgAudioCtrl != c || !c.value.isInitialized || !ctx.mounted) {
                    return;
                  }
                  final pos = c.value.position.inMilliseconds / 1000.0;
                  final endSec = math.min(detectedTotalSec, clipStartSec + clipDurSec);
                  if (c.value.isPlaying && pos >= endSec) {
                    c.seekTo(Duration(seconds: clipStartSec));
                    return;
                  }
                  if ((pos - dlgPlayhead).abs() >= 0.15 ||
                      dlgPlaying != c.value.isPlaying) {
                    setDlg(() {
                      dlgPlayhead = pos.clamp(0.0, detectedTotalSec.toDouble());
                      dlgPlaying = c.value.isPlaying;
                    });
                  }
                });

                if (autoPlay) {
                  await c.play();
                }

                if (ctx.mounted) {
                  setDlg(() {
                    probingAudio = false;
                    dlgPlaying = c.value.isPlaying;
                  });
                }
              } catch (_) {
                await stopDlgAudio();
                if (ctx.mounted) {
                  setDlg(() {
                    probingAudio = false;
                    dlgPlaying = false;
                  });
                }
              }
            }

            if (!didInitialProbe && audioCtrl.text.trim().isNotEmpty) {
              didInitialProbe = true;
              Future.microtask(() => probeAudioUrl(audioCtrl.text));
            }

            final waveRng = math.Random((audioCtrl.text + titleCtrl.text).hashCode);
            final waveBars = List<double>.generate(
              38,
              (i) => (0.45 + 0.35 * math.sin(i * 0.5) + (waveRng.nextDouble() - 0.5) * 0.3)
                  .clamp(0.2, 1.0),
            );
            final endSec = math.min(detectedTotalSec, clipStartSec + clipDurSec);
            final presets = <int>{
              if (detectedTotalSec >= 15) 15,
              if (detectedTotalSec >= 30) 30,
              if (detectedTotalSec >= 45) 45,
              if (detectedTotalSec >= 60) 60,
              detectedTotalSec,
            }.toList()
              ..sort();

            return AlertDialog(
              backgroundColor: const Color(0xFF141824),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Text(
                isEdit ? 'Sunting Lagu Feed' : 'Muat Naik Lagu Baru',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Direct Cloudflare R2 Upload Button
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
                                    // Ekstrak metadata ID3v2 (tajuk, artis & gambar cover) secara automatik
                                    final meta = Mp3Metadata.parse(bytes);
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
                                    String? uploadedCoverUrl;
                                    if (meta.coverBytes != null && coverCtrl.text.trim().isEmpty) {
                                      try {
                                        final coverMime = meta.coverMimeType ?? 'image/jpeg';
                                        final coverExt = coverMime.contains('png') ? 'png' : 'jpg';
                                        final baseName = f.name.replaceAll(RegExp(r'\.[^.]+$'), '');
                                        uploadedCoverUrl = await R2StorageService().uploadMedia(
                                          bytes: meta.coverBytes!,
                                          fileName: '${baseName}_cover.$coverExt',
                                          folder: 'feed_music_covers',
                                          mimeType: coverMime,
                                        );
                                      } catch (_) {}
                                    }
                                    setDlg(() {
                                      audioCtrl.text = url;
                                      if (titleCtrl.text.trim().isEmpty) {
                                        titleCtrl.text = (meta.title != null && meta.title!.isNotEmpty)
                                            ? meta.title!
                                            : f.name.replaceAll(RegExp(r'\.[^.]+$'), '');
                                      }
                                      if (meta.artist != null &&
                                          meta.artist!.isNotEmpty &&
                                          (artistCtrl.text.trim().isEmpty ||
                                              artistCtrl.text.trim() == 'Ngam Audio')) {
                                        artistCtrl.text = meta.artist!;
                                      }
                                      if (uploadedCoverUrl != null && uploadedCoverUrl.isNotEmpty) {
                                        coverCtrl.text = uploadedCoverUrl;
                                      }
                                      uploadingAudio = false;
                                    });
                                    await probeAudioUrl(url, autoPlay: true);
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
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: _accent,
                                  ),
                                )
                              : const HugeIcon(
                                  icon: HugeIcons.strokeRoundedUpload01,
                                  color: _accent,
                                  size: 16,
                                ),
                          label: Text(
                            uploadingAudio
                                ? 'Memuat naik ke Cloudflare R2...'
                                : 'Pilih & Upload Fail MP3 (R2)',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                            side: const BorderSide(color: _accent),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      if (uploadError != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          uploadError!,
                          style: const TextStyle(color: Color(0xFFEF4444), fontSize: 11.5),
                        ),
                      ],
                      const SizedBox(height: 12),

                      // Interactive Audio Preview + Waveform Trimmer (auto-detected duration!)
                      if (audioCtrl.text.trim().isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.045),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: _accent.withValues(alpha: 0.35)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  GestureDetector(
                                    onTap: probingAudio || dlgAudioCtrl == null
                                        ? null
                                        : () async {
                                            final c = dlgAudioCtrl!;
                                            if (c.value.isPlaying) {
                                              await c.pause();
                                              setDlg(() => dlgPlaying = false);
                                            } else {
                                              await c.seekTo(Duration(seconds: clipStartSec));
                                              await c.play();
                                              setDlg(() => dlgPlaying = true);
                                            }
                                          },
                                    child: Container(
                                      width: 34,
                                      height: 34,
                                      decoration: const BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: LinearGradient(
                                          colors: [_accent, Color(0xFF9333EA)],
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: probingAudio
                                          ? const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                            )
                                          : HugeIcon(
                                              icon: dlgPlaying
                                                  ? HugeIcons.strokeRoundedPause
                                                  : HugeIcons.strokeRoundedPlay,
                                              color: Colors.white,
                                              size: 18,
                                            ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Klip Lalai: ${_fmtSec(clipStartSec)} – ${_fmtSec(endSec)} (${clipDurSec}s)',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text(
                                          'Seret gelombang untuk pilih bahagian · Penuh ${_fmtSec(detectedTotalSec)}',
                                          style: const TextStyle(
                                            color: Colors.white54,
                                            fontSize: 10.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final w = constraints.maxWidth;
                                  final sFrac = detectedTotalSec > 0
                                      ? clipStartSec / detectedTotalSec
                                      : 0.0;
                                  final dFrac = detectedTotalSec > 0
                                      ? (clipDurSec / detectedTotalSec).clamp(0.06, 1.0)
                                      : 1.0;
                                  final pFrac = detectedTotalSec > 0
                                      ? (dlgPlayhead / detectedTotalSec).clamp(0.0, 1.0)
                                      : 0.0;

                                  void scrub(double dx, bool playAfter) async {
                                    final maxStart =
                                        math.max(0, detectedTotalSec - clipDurSec);
                                    final target = ((dx / w).clamp(0.0, 1.0) *
                                            detectedTotalSec)
                                        .round()
                                        .clamp(0, maxStart);
                                    setDlg(() {
                                      clipStartSec = target;
                                      dlgPlayhead = target.toDouble();
                                    });
                                    final c = dlgAudioCtrl;
                                    if (c != null && c.value.isInitialized) {
                                      await c.seekTo(Duration(seconds: target));
                                      if (playAfter && !c.value.isPlaying) {
                                        await c.play();
                                        if (ctx.mounted) setDlg(() => dlgPlaying = true);
                                      }
                                    }
                                  }

                                  return GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTapDown: (d) => scrub(d.localPosition.dx, true),
                                    onHorizontalDragUpdate: (d) =>
                                        scrub(d.localPosition.dx, false),
                                    onHorizontalDragEnd: (_) =>
                                        scrub(w * sFrac, true),
                                    child: SizedBox(
                                      height: 44,
                                      width: w,
                                      child: Stack(
                                        alignment: Alignment.centerLeft,
                                        children: [
                                          Positioned(
                                            left: w * sFrac,
                                            width: (w * dFrac).clamp(14.0, w),
                                            top: 2,
                                            bottom: 2,
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color: _accent.withValues(alpha: 0.2),
                                                borderRadius: BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: _accent,
                                                  width: 1.3,
                                                ),
                                              ),
                                            ),
                                          ),
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: List.generate(waveBars.length, (i) {
                                              final bf = i / (waveBars.length - 1);
                                              final inside =
                                                  bf >= sFrac && bf <= (sFrac + dFrac);
                                              return Container(
                                                width: math.max(
                                                  2.0,
                                                  (w / waveBars.length) - 2.2,
                                                ),
                                                height: 8 + waveBars[i] * 26,
                                                decoration: BoxDecoration(
                                                  color: inside
                                                      ? (bf <= pFrac
                                                          ? Colors.white
                                                          : const Color(0xFFF472B6))
                                                      : Colors.white24,
                                                  borderRadius: BorderRadius.circular(99),
                                                ),
                                              );
                                            }),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: presets.map((sec) {
                                  final active = clipDurSec == sec;
                                  return GestureDetector(
                                    onTap: () {
                                      setDlg(() {
                                        clipDurSec = sec;
                                        final maxStart =
                                            math.max(0, detectedTotalSec - clipDurSec);
                                        if (clipStartSec > maxStart) {
                                          clipStartSec = maxStart;
                                        }
                                      });
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: active
                                            ? _accent
                                            : Colors.white.withValues(alpha: 0.08),
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                      child: Text(
                                        sec == detectedTotalSec ? 'Penuh' : '${sec}s',
                                        style: TextStyle(
                                          color: active ? Colors.white : Colors.white70,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],

                      _field(titleCtrl, 'Tajuk Lagu (cth. Lofi Plant Vibes) *'),
                      const SizedBox(height: 10),
                      _field(artistCtrl, 'Artis / Label'),
                      const SizedBox(height: 10),
                      _field(audioCtrl, 'Cloudflare R2 MP3/M4A URL *'),
                      const SizedBox(height: 10),
                      _field(coverCtrl, 'URL Gambar Kulit (pilihan)'),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: mood,
                        dropdownColor: const Color(0xFF1C2233),
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'Kategori / Mood',
                          labelStyle:
                              const TextStyle(color: Colors.white60, fontSize: 12),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.05),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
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
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Batal', style: TextStyle(color: Colors.white60)),
                ),
                ElevatedButton(
                  onPressed: () {
                    if (titleCtrl.text.trim().isEmpty ||
                        audioCtrl.text.trim().isEmpty) {
                      return;
                    }
                    Navigator.pop(ctx, true);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    foregroundColor: Colors.white,
                  ),
                  child: Text(isEdit ? 'Kemaskini' : 'Simpan Lagu'),
                ),
              ],
            );
          },
        );
      },
    );

    await stopDlgAudio();

    if (ok == true) {
      setState(() => _saving = true);
      try {
        final payload = {
          'title': titleCtrl.text.trim(),
          'artist': artistCtrl.text.trim().isEmpty
              ? 'Ngam Audio'
              : artistCtrl.text.trim(),
          'audio_url': audioCtrl.text.trim(),
          'cover_url':
              coverCtrl.text.trim().isEmpty ? null : coverCtrl.text.trim(),
          'clip_start_seconds': clipStartSec,
          'duration_seconds': clipDurSec > 0 ? clipDurSec : 30,
          'mood': mood,
        };
        if (isEdit) {
          await _db
              .from('feed_music_tracks')
              .update(payload)
              .eq('id', existing['id'].toString());
        } else {
          await _db.from('feed_music_tracks').insert({
            ...payload,
            'is_active': true,
            'created_by': _db.auth.currentUser?.id,
          });
        }
        await _loadTracks();
        if (mounted) {
          showGlassToast(
            context,
            isEdit ? 'Lagu berjaya dikemas kini.' : 'Lagu baru berjaya disimpan.',
            type: GlassToastType.success,
          );
        }
      } catch (e) {
        if (mounted) {
          showGlassToast(context, 'Ralat menyimpan lagu: $e', isError: true);
        }
      } finally {
        if (mounted) setState(() => _saving = false);
      }
    }

    titleCtrl.dispose();
    artistCtrl.dispose();
    audioCtrl.dispose();
    coverCtrl.dispose();
  }

  Widget _field(TextEditingController ctrl, String label) {
    return TextField(
      controller: ctrl,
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
    try {
      await _db
          .from('feed_music_tracks')
          .update({'is_active': next}).eq('id', id);
      if (mounted) {
        showGlassToast(
          context,
          next ? 'Trek diaktifkan pada Ngam Feed.' : 'Trek dinyahaktifkan.',
          type: GlassToastType.success,
        );
      }
      await _loadTracks();
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'Gagal menukar status trek: $e', isError: true);
      }
    }
  }

  Future<void> _deleteTrack(Map<String, dynamic> row) async {
    final title = (row['title'] ?? 'Lagu ini').toString();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141827),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Padam Lagu Feed?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Adakah anda pasti mahu memadam "$title" daripada pustaka muzik Feed?',
          style: const TextStyle(color: Colors.white70, height: 1.4),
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
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Padam'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final id = row['id'].toString();
    try {
      if (_playingRowId == id) {
        await _stopListPreview();
        if (mounted) setState(() => _playingRowId = null);
      }
      await _db.from('feed_music_tracks').delete().eq('id', id);
      if (mounted) {
        showGlassToast(
          context,
          'Lagu "$title" telah dipadam.',
          type: GlassToastType.warning,
        );
      }
      await _loadTracks();
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'Gagal memadam lagu: $e', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchQuery.trim().toLowerCase();
    final visible = q.isEmpty
        ? _tracks
        : _tracks.where((t) {
            return (t['title'] ?? '').toString().toLowerCase().contains(q) ||
                (t['artist'] ?? '').toString().toLowerCase().contains(q) ||
                (t['mood'] ?? '').toString().toLowerCase().contains(q);
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.standalone)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 8, 8),
            child: Row(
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
                    'Pustaka Muzik Feed',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Clean single-row toolbar
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 6, 0, 12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Cari lagu, artis atau mood...',
                    hintStyle:
                        const TextStyle(color: Colors.white38, fontSize: 12.5),
                    prefixIcon: const Padding(
                      padding: EdgeInsets.all(12),
                      child: HugeIcon(
                        icon: HugeIcons.strokeRoundedSearch01,
                        color: Colors.white54,
                        size: 17,
                      ),
                    ),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.06),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: 'Muat semula senarai lagu',
                child: InkWell(
                  onTap: _loading ? null : _loadTracks,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 44,
                    height: 44,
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
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _saving ? null : () => _showTrackDialog(),
                icon: const HugeIcon(
                  icon: HugeIcons.strokeRoundedUpload01,
                  color: Colors.white,
                  size: 16,
                ),
                label: const Text(
                  'Upload MP3',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: _accent))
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
                              onPressed: _loadTracks,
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
                  : visible.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const HugeIcon(
                                  icon: HugeIcons.strokeRoundedMusicNote03,
                                  color: _accent,
                                  size: 48,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  _tracks.isEmpty
                                      ? 'Belum ada lagu dalam pustaka Feed.'
                                      : 'Tiada lagu sepadan dengan carian.',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Muat naik fail MP3 terus ke Cloudflare R2 dan pilih bahagian lagu secara visual.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Colors.white60, fontSize: 12.5),
                                ),
                                const SizedBox(height: 18),
                                ElevatedButton.icon(
                                  onPressed:
                                      _saving ? null : () => _showTrackDialog(),
                                  icon: const HugeIcon(
                                    icon: HugeIcons.strokeRoundedUpload01,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    'Upload Lagu MP3 (R2)',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _accent,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 22,
                                      vertical: 14,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          color: _accent,
                          backgroundColor: const Color(0xFF141824),
                          onRefresh: _loadTracks,
                          child: ListView.separated(
                            padding: const EdgeInsets.only(top: 4, bottom: 120),
                            itemCount: visible.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (_, i) {
                              final row = visible[i];
                              final id = row['id'].toString();
                              final active = row['is_active'] == true;
                              final isPlaying = _playingRowId == id;
                              final startSec =
                                  (row['clip_start_seconds'] as num?)?.toInt() ??
                                      0;
                              final durSec =
                                  (row['duration_seconds'] as num?)?.toInt() ??
                                      30;
                              final coverUrl =
                                  (row['cover_url'] ?? '').toString().trim();

                              return Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF141824),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: isPlaying
                                        ? _accent.withValues(alpha: 0.6)
                                        : Colors.white.withValues(alpha: 0.08),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    GestureDetector(
                                      onTap: () => _toggleListPreview(row),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: SizedBox(
                                          width: 46,
                                          height: 46,
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              Container(
                                                decoration: const BoxDecoration(
                                                  gradient: LinearGradient(
                                                    colors: [
                                                      _accent,
                                                      Color(0xFF7C3AED),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                              if (coverUrl.isNotEmpty)
                                                NgamNetworkImage(
                                                  imageUrl: coverUrl,
                                                  width: 46,
                                                  height: 46,
                                                  cacheWidth: 160,
                                                  fit: BoxFit.cover,
                                                ),
                                              Container(
                                                color: Colors.black
                                                    .withValues(alpha: 0.35),
                                                alignment: Alignment.center,
                                                child: isPlaying &&
                                                        _loadingRowPreview
                                                    ? const SizedBox(
                                                        width: 18,
                                                        height: 18,
                                                        child:
                                                            CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                          color: Colors.white,
                                                        ),
                                                      )
                                                    : HugeIcon(
                                                        icon: isPlaying
                                                            ? HugeIcons
                                                                .strokeRoundedPause
                                                            : HugeIcons
                                                                .strokeRoundedPlay,
                                                        color: Colors.white,
                                                        size: 20,
                                                      ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            (row['title'] ?? '').toString(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            '${row['artist'] ?? 'Ngam Audio'} · ${row['mood'] ?? 'trending'} · ${_fmtSec(startSec)}–${_fmtSec(startSec + durSec)} (${durSec}s)',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white60,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Sunting',
                                      icon: const HugeIcon(
                                        icon:
                                            HugeIcons.strokeRoundedPencilEdit02,
                                        color: Color(0xFF38BDF8),
                                        size: 18,
                                      ),
                                      onPressed: () =>
                                          _showTrackDialog(existing: row),
                                    ),
                                    Switch(
                                      value: active,
                                      activeThumbColor: _accent,
                                      onChanged: (_) => _toggleActive(row),
                                    ),
                                    IconButton(
                                      tooltip: 'Padam',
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
        ),
      ],
    );
  }
}
