import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'appearance.dart';
import 'song.dart';

/// Kartu gaya layar kunci / widget: jam dan tanggal besar di atas, kartu
/// media membulat di bawahnya. Murni tampilan: semua data dan aksi
/// diberikan dari luar sehingga bisa dipakai ulang di mana saja.
class LockscreenCard extends StatelessWidget {
  final Song song;
  final bool playing;
  final bool liked;
  final bool shuffle;
  final Duration position;
  final Duration duration;
  final DateTime now;
  final VoidCallback? onPrevious;
  final VoidCallback? onPlayPause;
  final VoidCallback? onNext;
  final VoidCallback? onShuffle;
  final VoidCallback? onLike;

  const LockscreenCard({
    super.key,
    required this.song,
    required this.now,
    this.playing = false,
    this.liked = false,
    this.shuffle = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.onPrevious,
    this.onPlayPause,
    this.onNext,
    this.onShuffle,
    this.onLike,
  });

  @override
  Widget build(BuildContext context) {
    final accent = appearance.accent;
    final total = duration > Duration.zero ? duration : song.duration;
    final progress = total.inMilliseconds > 0
        ? (position.inMilliseconds / total.inMilliseconds)
            .clamp(0.0, 1.0)
            .toDouble()
        : 0.0;
    final left = total > position ? total - position : Duration.zero;
    const fg = Color(0xFFF1F4F7);
    const sub = Color(0xFFA9B3BC);

    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text(fmtTimeOfDay(now),
          style: appearance.text(
              size: 68, weight: FontWeight.w300, color: fg, height: 1.0)),
      const SizedBox(height: 6),
      Text(fmtDate(now),
          style:
              appearance.text(size: 16, weight: FontWeight.w500, color: sub)),
      const SizedBox(height: 22),
      Container(
        height: 160,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          color: const Color(0xFF1A1F25),
          border: Border.all(color: const Color(0x24FFFFFF)),
          boxShadow: appearance.shadows(accent),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(30),
          child: Stack(children: [
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 170,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) => const LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [Color(0x00FFFFFF), Color(0x99FFFFFF)],
                ).createShader(r),
                child: CachedNetworkImage(
                  imageUrl: song.thumbnail,
                  fit: BoxFit.cover,
                  placeholder: (_, __) =>
                      const ColoredBox(color: Color(0xFF2A3038)),
                  errorWidget: (_, __, ___) => const ColoredBox(
                    color: Color(0xFF2A3038),
                    child: Icon(Icons.music_note_rounded,
                        color: Color(0xFF6F7B86), size: 56),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 90),
                    child: Text(song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: appearance.text(
                            size: 17, weight: FontWeight.w700, color: fg)),
                  ),
                  const SizedBox(height: 2),
                  Padding(
                    padding: const EdgeInsets.only(right: 90),
                    child: Text(song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: appearance.text(size: 13, color: sub)),
                  ),
                  const Spacer(),
                  Row(children: [
                    _btn(Icons.skip_previous_rounded, fg, 28, onPrevious),
                    _btn(
                        playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        fg,
                        34,
                        onPlayPause),
                    _btn(Icons.skip_next_rounded, fg, 28, onNext),
                    _btn(Icons.shuffle_rounded, shuffle ? accent : sub, 22,
                        onShuffle),
                    _btn(
                        liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        liked ? accent : sub,
                        22,
                        onLike),
                  ]),
                  const SizedBox(height: 4),
                  Row(children: [
                    Text(fmtClock(position),
                        style: appearance.text(size: 11, color: sub)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 3,
                          color: fg,
                          backgroundColor: const Color(0x33FFFFFF),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('-${fmtClock(left)}',
                        style: appearance.text(size: 11, color: sub)),
                  ]),
                ],
              ),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _btn(IconData icon, Color color, double size, VoidCallback? onTap) {
    return Expanded(
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: SizedBox(
          height: 38,
          child: Center(child: Icon(icon, color: color, size: size)),
        ),
      ),
    );
  }
}
