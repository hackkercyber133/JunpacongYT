import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'audio_handler.dart';
import 'lyrics_service.dart';
import 'song.dart';
import 'theme.dart';
import 'yt_music_api.dart';

/// Lembar lirik dari bawah layar. Mengikuti lagu yang sedang diputar;
/// kalau lirik berpenanda waktu tersedia, baris aktif disorot dan ikut
/// bergulir (ketuk baris untuk loncat ke bagian itu).
void showLyrics(BuildContext context, Song song) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (_) => _LyricsSheet(song: song),
  );
}

class _LyricsSheet extends StatefulWidget {
  final Song song;
  const _LyricsSheet({required this.song});

  @override
  State<_LyricsSheet> createState() => _LyricsSheetState();
}

class _LyricsSheetState extends State<_LyricsSheet> {
  late Song _song = audioHandler.currentSong ?? widget.song;
  late Future<Lyrics?> _lyrics = LyricsService.forSong(_song);
  StreamSubscription<MediaItem?>? _sub;
  StreamSubscription<Duration>? _posSub;
  List<GlobalKey> _keys = const [];
  int _active = -2;

  @override
  void initState() {
    super.initState();
    _sub = audioHandler.mediaItem.listen((_) {
      final cur = audioHandler.currentSong;
      if (cur == null || cur.id == _song.id || !mounted) return;
      setState(() {
        _song = cur;
        _keys = const [];
        _active = -2;
        _lyrics = LyricsService.forSong(cur);
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _posSub?.cancel();
    super.dispose();
  }

  void _follow(Lyrics l) {
    _posSub?.cancel();
    if (!l.isSynced) return;
    _posSub = audioHandler.positionStream.listen((pos) {
      final i = l.lineAt(LyricsDelay.shift(pos));
      if (i == _active || !mounted) return;
      setState(() => _active = i);
      if (i >= 0 && i < _keys.length) {
        final ctx = _keys[i].currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(ctx,
              alignment: 0.35,
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeOutCubic);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height * 0.72;
    return SizedBox(
      height: h,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: C.text,
                    letterSpacing: -0.2)),
            const SizedBox(height: 2),
            Text(_song.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: C.muted)),
          ]),
        ),
        const Divider(),
        Expanded(
          child: FutureBuilder<Lyrics?>(
            future: _lyrics,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              }
              final l = snap.data;
              if (l == null || l.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      YtMusicApi.enabled
                          ? 'Lirik belum tersedia untuk lagu ini.'
                          : 'Lirik belum ditemukan untuk lagu ini.\nPeriksa koneksi internet, atau lagu ini memang belum punya lirik.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: C.muted, fontSize: 14, height: 1.5),
                    ),
                  ),
                );
              }
              if (_keys.length != l.length) {
                _keys = List.generate(l.length, (_) => GlobalKey());
                WidgetsBinding.instance
                    .addPostFrameCallback((_) => _follow(l));
              }
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < l.length; i++)
                      _line(l, i),
                  ],
                ),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _line(Lyrics l, int i) {
    final text = l.lineText(i);
    final shown = text.isEmpty ? '♪' : text;
    if (!l.isSynced) {
      return Padding(
        key: _keys[i],
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(shown,
            style: const TextStyle(
                color: C.text,
                fontSize: 22,
                height: 1.4,
                fontWeight: FontWeight.w700)),
      );
    }
    final on = i == _active;
    final past = i < _active;
    return InkWell(
      key: _keys[i],
      borderRadius: BorderRadius.circular(10),
      onTap: () => audioHandler.seek(l.synced[i].at),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 250),
          style: TextStyle(
            color: on
                ? C.text
                : (past ? const Color(0x889AA4AC) : const Color(0xCC9AA4AC)),
            fontSize: on ? 26 : 22,
            height: 1.35,
            fontWeight: FontWeight.w800,
          ),
          child: Text(shown),
        ),
      ),
    );
  }
}
