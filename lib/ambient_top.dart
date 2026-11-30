import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'audio_handler.dart';
import 'cover_color.dart';
import 'theme.dart';

/// Warna latar atas yang mengikuti sampul lagu yang sedang diputar.
/// Dipakai bersama oleh Beranda, Pustaka (dan Cari) supaya gradien cokelat /
/// biru / merah di bagian atas layar sama di semua halaman.
class AmbientTone {
  AmbientTone._();

  static final color = ValueNotifier<Color?>(null);
  static String? _for;
  static bool _started = false;

  static void start() {
    if (_started) return;
    _started = true;
    audioHandler.mediaItem.listen(_update);
    _update(audioHandler.mediaItem.value);
  }

  static Future<void> _update(MediaItem? item) async {
    final url = item?.artUri?.toString();
    if (url == null || url == _for) return;
    _for = url;
    final c = await CoverColor.tone(url);
    if (_for != url) return;
    if (c != null) color.value = c;
  }
}

/// Latar gradien (warna sampul di atas, memudar ke warna dasar). Warna
/// berpindah halus saat lagu berganti.
class AmbientBackground extends StatelessWidget {
  final Widget child;
  const AmbientBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Color?>(
      valueListenable: AmbientTone.color,
      child: child,
      builder: (context, tone, child) {
        final top = tone == null
            ? C.bg
            : HSLColor.fromColor(tone).withLightness(0.26).toColor();
        return AnimatedContainer(
          duration: const Duration(milliseconds: 600),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [top, C.bg],
              stops: const [0.0, 0.5],
            ),
          ),
          child: child,
        );
      },
    );
  }
}
