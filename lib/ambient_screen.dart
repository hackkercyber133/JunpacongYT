import 'dart:async';
import 'dart:ui' as ui;
import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'appearance.dart';
import 'audio_handler.dart';
import 'lyrics_service.dart';

/// Mode ambient: lagu yang sedang diputar tampil layar penuh dengan tenang,
/// sampul besar berlatar buram, dan baris lirik yang sedang dinyanyikan.
/// Ketuk layar untuk keluar.
class AmbientScreen extends StatefulWidget {
  const AmbientScreen({super.key});

  @override
  State<AmbientScreen> createState() => _AmbientScreenState();
}

class _AmbientScreenState extends State<AmbientScreen> {
  Lyrics? _lyrics;
  String? _lyricsFor;
  StreamSubscription<MediaItem?>? _sub;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _onItem(audioHandler.mediaItem.value);
    _sub = audioHandler.mediaItem.listen(_onItem);
  }

  @override
  void dispose() {
    _sub?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  Future<void> _onItem(MediaItem? item) async {
    final id = item?.id;
    if (id == null || id == _lyricsFor) return;
    _lyricsFor = id;
    if (mounted) setState(() => _lyrics = null);
    final song = audioHandler.currentSong;
    if (song == null || song.id != id) return;
    final l = await LyricsService.forSong(song);
    if (!mounted || _lyricsFor != id) return;
    setState(() => _lyrics = l);
  }

  String _line(Duration pos) {
    final l = _lyrics;
    if (l == null || l.isEmpty || !l.isSynced) return '';
    final i = l.lineAt(LyricsDelay.shift(pos));
    if (i < 0) return '';
    return l.synced[i].text;
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.pop(context),
        child: StreamBuilder<MediaItem?>(
          stream: audioHandler.mediaItem,
          initialData: audioHandler.mediaItem.value,
          builder: (context, snap) {
            final item = snap.data;
            final art = item?.artUri?.toString() ?? '';
            return Stack(fit: StackFit.expand, children: [
              if (art.isNotEmpty)
                ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                  child: CachedNetworkImage(
                    imageUrl: art,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              const ColoredBox(color: Color(0xAA000000)),
              SafeArea(
                child: Column(children: [
                  const Spacer(flex: 2),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: SizedBox(
                      width: w * 0.78,
                      height: w * 0.78,
                      child: CachedNetworkImage(
                        imageUrl: art,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => const ColoredBox(
                            color: Color(0xFF2A2A2E),
                            child: Icon(Icons.music_note_rounded,
                                color: Colors.white54, size: 80)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(item?.title ?? '',
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: appearance.text(
                            size: 26,
                            weight: FontWeight.w800,
                            color: Colors.white)),
                  ),
                  const SizedBox(height: 6),
                  Text(item?.artist ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          appearance.text(size: 17, color: Colors.white70)),
                  const Spacer(),
                  SizedBox(
                    height: 96,
                    child: StreamBuilder<Duration>(
                      stream: audioHandler.positionStream,
                      builder: (_, p) {
                        final t = _line(p.data ?? Duration.zero);
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 300),
                            child: Text(t,
                                key: ValueKey(t),
                                textAlign: TextAlign.center,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: appearance.text(
                                    size: 22,
                                    weight: FontWeight.w700,
                                    color: Colors.white,
                                    height: 1.3)),
                          ),
                        );
                      },
                    ),
                  ),
                  const Spacer(),
                ]),
              ),
            ]);
          },
        ),
      ),
    );
  }
}
