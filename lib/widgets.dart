import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'audio_handler.dart';
import 'crumb.dart';
import 'player_screen.dart';
import 'song.dart';
import 'theme.dart';

void openPlayer(BuildContext context) {
  Crumb.mark('openPlayer');
  Navigator.of(context).push(PageRouteBuilder(
    transitionDuration: const Duration(milliseconds: 420),
    reverseTransitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (_, __, ___) => const PlayerScreen(),
    transitionsBuilder: (_, a, __, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
        CurvedAnimation(
          parent: a,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
      ),
      child: child,
    ),
  ));
}

void playAndOpen(BuildContext context, Song song, List<Song> queue) {
  audioHandler.playSong(song, context: queue);
  openPlayer(context);
}

class Cover extends StatelessWidget {
  final String url;
  final double size;
  final double radius;
  const Cover(this.url, {super.key, this.size = 48, this.radius = 14});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          fadeInDuration: const Duration(milliseconds: 150),
          placeholder: (_, __) => const ColoredBox(color: C.raised),
          errorWidget: (_, __, ___) => const ColoredBox(
            color: C.raised,
            child: Icon(Icons.music_note_rounded, color: C.muted),
          ),
        ),
      ),
    );
  }
}

/// Tombol bulat semi-transparan.
class RoundBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;
  final Color? bg;
  final Color? fg;
  const RoundBtn({
    super.key,
    required this.icon,
    this.onTap,
    this.size = 52,
    this.iconSize = 24,
    this.bg,
    this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg ?? const Color(0x24FFFFFF),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, color: fg ?? C.text, size: iconSize),
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final VoidCallback? onAction;
  final String action;
  final double scale;
  const SectionTitle(this.text,
      {super.key,
      this.onAction,
      this.action = 'Putar semua',
      this.scale = 1.0});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 14 + 16 * scale, 12, 8 + 4 * scale),
      child: Row(children: [
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 26 * scale,
              fontWeight: FontWeight.w700,
              color: C.text,
              letterSpacing: -0.3,
            ),
          ),
        ),
        if (onAction != null)
          TextButton(
            onPressed: onAction,
            child: Text(action,
                style: TextStyle(
                    color: C.accent,
                    fontSize: 15 * (0.6 + 0.4 * scale),
                    fontWeight: FontWeight.w600)),
          ),
      ]),
    );
  }
}

/// Kartu lagu lebar: gambar di atas, judul dan artis di bawah.
class SongCard extends StatelessWidget {
  final Song song;
  final VoidCallback onTap;
  final double width;
  final double scale;
  const SongCard(
      {super.key,
      required this.song,
      required this.onTap,
      this.width = 232,
      this.scale = 1.0});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26 * (0.6 + 0.4 * scale)),
          child: ColoredBox(
            color: C.card,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: width,
                  height: width * 0.58,
                  child: Stack(fit: StackFit.expand, children: [
                    CachedNetworkImage(
                      imageUrl: song.thumbnail,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => const ColoredBox(color: C.raised),
                      errorWidget: (_, __, ___) => const ColoredBox(
                        color: C.raised,
                        child: Icon(Icons.music_note_rounded, color: C.muted),
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0x99000000),
                        ),
                        child: const Icon(Icons.play_arrow_rounded,
                            color: Colors.white, size: 22),
                      ),
                    ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 16 * scale,
                              fontWeight: FontWeight.w600,
                              color: C.text)),
                      const SizedBox(height: 2),
                      Text(song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14 * scale, color: C.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SongTile extends StatelessWidget {
  final Song song;
  final VoidCallback onTap;
  final double scale;
  const SongTile(
      {super.key, required this.song, required this.onTap, this.scale = 1.0});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      initialData: audioHandler.mediaItem.value,
      builder: (context, snap) {
        final current = snap.data?.id == song.id;
        return InkWell(
          onTap: onTap,
          child: Padding(
            padding:
                EdgeInsets.symmetric(horizontal: 24, vertical: 8 * scale),
            child: Row(children: [
              Cover(song.thumbnail, size: 56 * scale, radius: 14 * scale),
              SizedBox(width: 16 * scale),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17 * scale,
                        fontWeight: FontWeight.w500,
                        color: current ? C.accent : C.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14 * scale, color: C.muted),
                    ),
                  ],
                ),
              ),
              if (song.duration > Duration.zero) ...[
                const SizedBox(width: 12),
                Text(
                  song.fmtDuration,
                  style: const TextStyle(fontSize: 13, color: C.muted),
                ),
              ],
            ]),
          ),
        );
      },
    );
  }
}
