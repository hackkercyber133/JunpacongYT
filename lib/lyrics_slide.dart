import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'app_settings.dart';
import 'appearance.dart';
import 'audio_handler.dart';
import 'lyrics_service.dart';

/// Slide 2 layar pemutar: kaset yang berputar saat lagu diputar, dan di
/// bawahnya lirik yang ikut bergulir. Tombol di pojok kanan atas
/// menyembunyikan / menampilkan kaset (pilihan tersimpan).
class LyricsSlide extends StatefulWidget {
  final Lyrics? lyrics;
  final bool loading;
  final String title;
  final String artist;
  final AppPalette p;

  /// true kalau di belakangnya ada sampul penuh: beri latar gelap
  /// supaya teks tetap terbaca.
  final bool onDark;

  const LyricsSlide({
    super.key,
    required this.lyrics,
    required this.loading,
    required this.title,
    required this.artist,
    required this.p,
    required this.onDark,
  });

  @override
  State<LyricsSlide> createState() => _LyricsSlideState();
}

class _LyricsSlideState extends State<LyricsSlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: const Duration(seconds: 3));
  final ValueNotifier<double> _progress = ValueNotifier<double>(0);
  final ScrollController _sc = ScrollController();
  StreamSubscription<bool>? _playSub;
  StreamSubscription<Duration>? _posSub;
  List<GlobalKey> _keys = const [];
  int _active = -2;
  DateTime _hold = DateTime.fromMillisecondsSinceEpoch(0);
  late bool _cassette = settings.b('d_lyricCassette');

  @override
  void initState() {
    super.initState();
    _syncKeys();
    _playSub = audioHandler.playingStream.listen((on) {
      if (!mounted) return;
      if (on) {
        if (!_spin.isAnimating) _spin.repeat();
      } else {
        _spin.stop();
      }
    });
    _posSub = audioHandler.positionStream.listen(_onPos);
  }

  @override
  void didUpdateWidget(covariant LyricsSlide old) {
    super.didUpdateWidget(old);
    if (!identical(old.lyrics, widget.lyrics)) {
      _syncKeys();
      _active = -2;
      _hold = DateTime.fromMillisecondsSinceEpoch(0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _sc.hasClients) _sc.jumpTo(0);
      });
    }
  }

  @override
  void dispose() {
    _playSub?.cancel();
    _posSub?.cancel();
    _spin.dispose();
    _progress.dispose();
    _sc.dispose();
    super.dispose();
  }

  void _syncKeys() {
    final n = widget.lyrics?.length ?? 0;
    if (_keys.length != n) _keys = List.generate(n, (_) => GlobalKey());
  }

  void _onPos(Duration pos) {
    if (!mounted) return;
    final d = audioHandler.dur;
    if (d != null && d.inMilliseconds > 0) {
      _progress.value =
          (pos.inMilliseconds / d.inMilliseconds).clamp(0.0, 1.0).toDouble();
    }
    final l = widget.lyrics;
    if (l == null || !l.isSynced) return;
    final i = l.lineAt(LyricsDelay.shift(pos));
    if (i == _active) return;
    setState(() => _active = i);
    _scrollTo(i);
  }

  void _scrollTo(int i) {
    if (!settings.b('d_autoScrollLyric')) return;
    if (DateTime.now().isBefore(_hold)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || i < 0 || i >= _keys.length) return;
      final ctx = _keys[i].currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(ctx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic);
    });
  }

  Color get _fg => widget.onDark ? Colors.white : widget.p.text;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final showCassette = _cassette && c.maxHeight >= 300 && c.maxWidth >= 220;
      final cw = math.min(c.maxWidth - 48, c.maxHeight * 0.42 * 1.62);
      final ch = cw / 1.62;
      Widget body = Stack(children: [
        Column(children: [
          if (showCassette)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: _cassetteWidget(cw, ch),
            ),
          Expanded(child: _lyricArea()),
        ]),
        Positioned(top: 6, right: 8, child: _toggle()),
      ]);
      if (widget.onDark) {
        body = DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0x99000000),
            borderRadius: BorderRadius.circular(22),
          ),
          child: ClipRRect(
              borderRadius: BorderRadius.circular(22), child: body),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: body,
      );
    });
  }

  Widget _toggle() {
    return Material(
      color: _fg.withAlpha(widget.onDark ? 40 : 24),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          setState(() => _cassette = !_cassette);
          settings.set('d_lyricCassette', _cassette);
        },
        child: SizedBox(
          width: 38,
          height: 38,
          child: Icon(_cassette ? Icons.notes_rounded : Icons.album_rounded,
              color: _fg, size: 20),
        ),
      ),
    );
  }

  // ---- kaset ----

  Widget _cassetteWidget(double w, double h) {
    return SizedBox(
      width: w,
      height: h,
      child: Stack(children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _CassettePainter(
                spin: _spin,
                progress: _progress,
                accent: appearance.accent,
              ),
            ),
          ),
        ),
        Positioned(
          left: w * 0.11,
          right: w * 0.11,
          top: h * 0.14,
          height: h * 0.11,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: appearance.text(
                    size: h * 0.075,
                    weight: FontWeight.w800,
                    color: const Color(0xFF3A2E22))),
          ),
        ),
        Positioned(
          left: w * 0.11,
          right: w * 0.11,
          top: h * 0.245,
          height: h * 0.09,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(widget.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: appearance.text(
                    size: h * 0.058, color: const Color(0xFF6B5A47))),
          ),
        ),
      ]),
    );
  }

  // ---- lirik ----

  Widget _lyricArea() {
    final l = widget.lyrics;
    if (widget.loading && (l == null || l.isEmpty)) {
      return Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2, color: _fg),
        ),
      );
    }
    if (l == null || l.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            'Lirik belum tersedia untuk lagu ini.',
            textAlign: TextAlign.center,
            style:
                appearance.text(size: 14, color: _fg.withAlpha(170), height: 1.5),
          ),
        ),
      );
    }
    _syncKeys();
    return LayoutBuilder(builder: (context, c) {
      final pad = math.max(24.0, c.maxHeight / 2 - 24);
      return ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.black,
            Colors.black,
            Colors.transparent,
          ],
          stops: [0.0, 0.12, 0.88, 1.0],
        ).createShader(r),
        child: NotificationListener<UserScrollNotification>(
          onNotification: (n) {
            if (n.direction != ScrollDirection.idle) {
              _hold = DateTime.now().add(const Duration(seconds: 4));
            }
            return false;
          },
          child: SingleChildScrollView(
            controller: _sc,
            padding: EdgeInsets.fromLTRB(8, pad, 8, pad),
            child: Column(children: [
              for (var i = 0; i < l.length; i++) _line(l, i),
            ]),
          ),
        ),
      );
    });
  }

  Widget _line(Lyrics l, int i) {
    final text = l.lineText(i);
    final shown = text.isEmpty ? '♪' : text;
    final synced = l.isSynced;
    final on = synced && i == _active;
    final past = synced && i < _active;
    final color = !synced
        ? _fg.withAlpha(235)
        : (on ? _fg : _fg.withAlpha(past ? 90 : 130));
    final align = const [
      TextAlign.left,
      TextAlign.center,
      TextAlign.right
    ][settings.i('d_lyricAlign').clamp(0, 2).toInt()];
    return GestureDetector(
      key: _keys[i],
      behavior: HitTestBehavior.opaque,
      onTap: synced && settings.b('d_tapLyric')
          ? () => audioHandler.seek(l.synced[i].at)
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: SizedBox(
          width: double.infinity,
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 250),
            textAlign: align,
            style: appearance.text(
                size: on ? 25 : 21,
                weight: FontWeight.w800,
                color: color,
                height: 1.3),
            child: Text(shown),
          ),
        ),
      ),
    );
  }
}

/// Menggambar kaset: badan, label, jendela dengan dua gulungan pita yang
/// berputar. Pita di kiri menipis dan di kanan menebal sesuai progres lagu.
class _CassettePainter extends CustomPainter {
  final Animation<double> spin;
  final ValueListenable<double> progress;
  final Color accent;

  _CassettePainter({
    required this.spin,
    required this.progress,
    required this.accent,
  }) : super(repaint: Listenable.merge([spin, progress]));

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()..isAntiAlias = true;

    // bayangan
    paint
      ..color = const Color(0x66000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(0, 5, w, h - 2), Radius.circular(h * 0.07)),
        paint);
    paint.maskFilter = null;

    // badan
    final body =
        RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), Radius.circular(h * 0.07));
    paint.color = const Color(0xFF2D2D33);
    canvas.drawRRect(body, paint);
    paint
      ..color = const Color(0xFF45454D)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRRect(body, paint);
    paint.style = PaintingStyle.fill;

    // sekrup di empat sudut
    paint.color = const Color(0xFF5A5A64);
    for (final o in [
      Offset(w * 0.04, h * 0.07),
      Offset(w * 0.96, h * 0.07),
      Offset(w * 0.04, h * 0.93),
      Offset(w * 0.96, h * 0.93),
    ]) {
      canvas.drawCircle(o, h * 0.022, paint);
    }

    // label
    final label = RRect.fromRectAndRadius(
        Rect.fromLTRB(w * 0.06, h * 0.07, w * 0.94, h * 0.66),
        Radius.circular(h * 0.03));
    paint.color = const Color(0xFFEDE3C8);
    canvas.drawRRect(label, paint);
    canvas.save();
    canvas.clipRRect(label);
    paint.color = accent;
    canvas.drawRect(Rect.fromLTRB(w * 0.06, h * 0.07, w * 0.94, h * 0.125), paint);
    canvas.restore();

    // jendela
    final window = RRect.fromRectAndRadius(
        Rect.fromLTRB(w * 0.17, h * 0.36, w * 0.83, h * 0.64),
        Radius.circular(h * 0.14));
    paint.color = const Color(0xFF17171B);
    canvas.drawRRect(window, paint);

    // gulungan pita
    final prog = progress.value;
    final rot = spin.value * 2 * math.pi;
    final cy = h * 0.50;
    final left = Offset(w * 0.345, cy);
    final right = Offset(w * 0.655, cy);
    final rL = h * (0.075 + 0.055 * (1 - prog));
    final rR = h * (0.075 + 0.055 * prog);
    paint.color = const Color(0xFF3A2A20);
    canvas.drawCircle(left, rL, paint);
    canvas.drawCircle(right, rR, paint);
    _hub(canvas, left, h * 0.055, rot);
    _hub(canvas, right, h * 0.055, rot);

    // pita menuju kepala kaset
    final tape = Paint()
      ..color = const Color(0xFF3A2A20)
      ..strokeWidth = h * 0.012
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(left.dx, cy + rL), Offset(w * 0.37, h * 0.71), tape);
    canvas.drawLine(Offset(right.dx, cy + rR), Offset(w * 0.63, h * 0.71), tape);

    // bagian bawah (trapesium + lubang)
    final trap = Path()
      ..moveTo(w * 0.22, h * 0.70)
      ..lineTo(w * 0.78, h * 0.70)
      ..lineTo(w * 0.86, h)
      ..lineTo(w * 0.14, h)
      ..close();
    paint.color = const Color(0xFF1C1C21);
    canvas.drawPath(trap, paint);
    paint.color = const Color(0xFF0E0E10);
    canvas.drawCircle(Offset(w * 0.30, h * 0.87), h * 0.03, paint);
    canvas.drawCircle(Offset(w * 0.70, h * 0.87), h * 0.03, paint);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(w * 0.5, h * 0.87),
                width: w * 0.10,
                height: h * 0.07),
            Radius.circular(h * 0.015)),
        paint);
  }

  void _hub(Canvas canvas, Offset o, double r, double rot) {
    final p = Paint()..isAntiAlias = true;
    p.color = const Color(0xFFE9E9EC);
    canvas.drawCircle(o, r, p);
    p.color = const Color(0xFF17171B);
    canvas.drawCircle(o, r * 0.62, p);
    p
      ..color = const Color(0xFFE9E9EC)
      ..strokeWidth = r * 0.22
      ..strokeCap = StrokeCap.round;
    for (var k = 0; k < 6; k++) {
      final a = rot + k * math.pi / 3;
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(o + d * (r * 0.30), o + d * (r * 0.62), p);
    }
  }

  @override
  bool shouldRepaint(covariant _CassettePainter old) => old.accent != accent;
}
