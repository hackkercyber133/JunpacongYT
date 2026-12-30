import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'appearance.dart';
import 'audio_handler.dart';
import 'liquid_navbar.dart';
import 'song.dart';
import 'store.dart';
import 'widgets.dart';

/// Mini-player kapsul kaca: cover bulat, judul, hati, tombol putar
/// berwarna aksen, dan lagu berikutnya. Warna aksen, bayangan, garis
/// progres dan tombol suka mengikuti pengaturan Tampilan.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appearance,
      builder: (context, _) {
        final accent = appearance.accent;
        final onAccent = appearance.onAccent;
        return StreamBuilder<MediaItem?>(
          stream: audioHandler.mediaItem,
          initialData: audioHandler.mediaItem.value,
          builder: (context, snap) {
            final item = snap.data;
            if (item == null) return const SizedBox.shrink();
            return GestureDetector(
              onTap: () => openPlayer(context),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(32),
                  boxShadow: appearance.shadows(accent),
                ),
                child: GlassPanel(
                  radius: 32,
                  child: Stack(alignment: Alignment.center, children: [
                    Row(children: [
                      const SizedBox(width: 10),
                      Cover(item.artUri?.toString() ?? '', size: 44, radius: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: appearance.text(
                                    size: 16,
                                    weight: FontWeight.w600,
                                    color: AppPalette.dark.text)),
                            Text(item.artist ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: appearance.text(
                                    size: 13, color: AppPalette.dark.muted)),
                          ],
                        ),
                      ),
                      if (appearance.miniLike)
                        ValueListenableBuilder<List<Song>>(
                          valueListenable: Store.liked,
                          builder: (_, __, ___) {
                            final song = audioHandler.currentSong;
                            final liked = song != null && Store.isLiked(song.id);
                            return IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints.tightFor(
                                  width: 38, height: 38),
                              onPressed: song == null
                                  ? null
                                  : () => Store.toggleLike(song),
                              icon: Icon(
                                liked
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                color: liked ? accent : AppPalette.dark.text,
                                size: 24,
                              ),
                            );
                          },
                        ),
                      StreamBuilder<PlaybackState>(
                        stream: audioHandler.playbackState,
                        builder: (context, ps) {
                          final st = ps.data;
                          final loading =
                              st?.processingState == AudioProcessingState.loading;
                          final playing = st?.playing ?? false;
                          return Material(
                            color: accent,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: loading
                                  ? null
                                  : () => playing
                                      ? audioHandler.pause()
                                      : audioHandler.play(),
                              child: SizedBox(
                                width: 46,
                                height: 46,
                                child: loading
                                    ? Padding(
                                        padding: const EdgeInsets.all(13),
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2.5, color: onAccent),
                                      )
                                    : Icon(
                                        playing
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        color: onAccent,
                                        size: 28),
                              ),
                            ),
                          );
                        },
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints.tightFor(width: 42, height: 42),
                        onPressed: () => audioHandler.skipToNext(),
                        icon: Icon(Icons.skip_next_rounded,
                            color: AppPalette.dark.text, size: 28),
                      ),
                      const SizedBox(width: 6),
                    ]),
                    if (appearance.miniProgress)
                      Positioned(
                        left: 30,
                        right: 30,
                        top: 0,
                        child: StreamBuilder<Duration>(
                          stream: audioHandler.positionStream,
                          builder: (context, pos) {
                            final total = audioHandler.dur?.inMilliseconds ?? 0;
                            final v = total > 0
                                ? ((pos.data?.inMilliseconds ?? 0) / total)
                                    .clamp(0.0, 1.0)
                                    .toDouble()
                                : 0.0;
                            return LinearProgressIndicator(
                              value: v,
                              minHeight: 2,
                              color: accent,
                              backgroundColor: Colors.transparent,
                            );
                          },
                        ),
                      ),
                  ]),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
