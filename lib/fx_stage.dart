import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'audio_handler.dart';

/// Urutan = assets/fx/v1.mp4 .. v9.mp4 (dari A.mp4 .. I.mp4).
enum FxPreset {
  angelDuel(Color(0xFFFF9A4D)),
  blueFall(Color(0xFF8FC8FF)),
  cosmicEntity(Color(0xFF3D8BFF)),
  angelStage(Color(0xFFFFC76B)),
  marbleStatue(Color(0xFFDDE8F0)),
  cyberWoman(Color(0xFF8FF3FF)),
  fallenAngel(Color(0xFFE8E8E8)),
  blueFall2(Color(0xFF8FC8FF)),
  vortexDrop(Color(0xFF4B5BFF));

  const FxPreset(this.color);
  final Color color;
  String get asset => 'assets/fx/v${index + 1}.mp4';
}

/// Mode 3D: video dipilih otomatis sesuai lagu, tanpa pilihan manual.
class FxStore extends ChangeNotifier {
  FxStore._() {
    _load();
  }
  static final i = FxStore._();

  /// true bila video sedang tampil (sampul disembunyikan).
  final active = ValueNotifier<bool>(false);
  SharedPreferences? _p;
  bool on = false;

  static const _keras = [
    FxPreset.vortexDrop,
    FxPreset.cyberWoman,
    FxPreset.blueFall,
    FxPreset.blueFall2,
    FxPreset.angelDuel,
    FxPreset.marbleStatue,
  ];
  static const _santai = [
    FxPreset.cosmicEntity,
    FxPreset.angelStage,
    FxPreset.fallenAngel,
    FxPreset.marbleStatue,
    FxPreset.angelDuel,
  ];
  static final _breakbeat = RegExp(
      r'break ?beat|breaks|break ?funk|jedag|jedug|\bjj\b|\bdj\b',
      caseSensitive: false);

  Future<void> _load() async {
    _p = await SharedPreferences.getInstance();
    on = _p?.getBool('fx_on') ?? false;
    notifyListeners();
  }

  void toggle() {
    on = !on;
    _p?.setBool('fx_on', on);
    notifyListeners();
  }

  FxPreset? presetFor(String id) {
    if (!on || id.isEmpty) return null;
    final item = audioHandler.mediaItem.value;
    final text = '${item?.title} ${item?.artist}';
    final list = _breakbeat.hasMatch(text) ? _keras : _santai;
    return list[id.codeUnits.fold<int>(0, (a, b) => a + b) % list.length];
  }
}

/// Layer 1 video, layer 2 overlay beat, layer 3 gradasi tepi.
class FxStage extends StatefulWidget {
  const FxStage({super.key, required this.songId});
  final String songId;
  @override
  State<FxStage> createState() => _FxStageState();
}

class _FxStageState extends State<FxStage> {
  VideoPlayerController? _video;
  FxPreset? _preset;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    FxStore.i.addListener(_apply);
    _apply();
  }

  @override
  void didUpdateWidget(FxStage old) {
    super.didUpdateWidget(old);
    if (old.songId != widget.songId) _apply();
  }

  Future<void> _apply() async {
    final next = FxStore.i.presetFor(widget.songId);
    if (next == _preset) return;
    _preset = next;
    final gen = ++_gen;
    await Future<void>.value(); // jangan ubah notifier saat sedang build
    VideoPlayerController? c;
    if (next != null) {
      c = VideoPlayerController.asset(next.asset,
          // Wajib: tanpa ini video bisa merebut fokus audio dari lagu.
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
      try {
        await c.initialize();
        await c.setVolume(0);
        await c.setLooping(true);
        await c.play();
      } catch (_) {
        await c.dispose(); // video belum ada / rusak: pakai sampul
        c = null;
      }
    }
    if (!mounted || gen != _gen) {
      await c?.dispose();
      return;
    }
    final old = _video;
    setState(() => _video = c);
    FxStore.i.active.value = c != null;
    // Buang video lama setelah crossfade selesai.
    Future.delayed(const Duration(milliseconds: 800), () => old?.dispose());
  }

  @override
  void dispose() {
    _gen++;
    FxStore.i.removeListener(_apply);
    _video?.dispose();
    // Ditunda: notifier tidak boleh diubah saat pohon widget dikunci.
    Future.microtask(() => FxStore.i.active.value = false);
    super.dispose();
  }

  Widget _fit(VideoPlayerController v, BoxFit fit) => FittedBox(
        fit: fit,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: v.value.size.width,
          height: v.value.size.height,
          child: VideoPlayer(v),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final v = _video;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 600),
      layoutBuilder: (cur, prev) =>
          Stack(fit: StackFit.expand, children: [...prev, if (cur != null) cur]),
      child: v == null
          ? const SizedBox.shrink()
          : Stack(key: ObjectKey(v), fit: StackFit.expand, children: [
              ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: _fit(v, BoxFit.cover),
              ),
              const ColoredBox(color: Color(0x80000000)),
              RepaintBoundary(child: _fit(v, BoxFit.contain)),
              if (_preset != null) BeatOverlay(color: _preset!.color),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0, .18, .85, 1],
                    colors: [
                      Color(0x99000000),
                      Color(0x00000000),
                      Color(0x00000000),
                      Color(0x66000000),
                    ],
                  ),
                ),
              ),
            ]),
    );
  }
}

class BeatOverlay extends StatefulWidget {
  const BeatOverlay({super.key, required this.color});
  final Color color;
  @override
  State<BeatOverlay> createState() => _BeatOverlayState();
}

class _BeatOverlayState extends State<BeatOverlay>
    with SingleTickerProviderStateMixin {
  static const _fx = MethodChannel('com.mady.junpacong/fx');
  final _level = ValueNotifier<double>(0);
  late final Ticker _ticker;
  Duration _last = Duration.zero, _polled = Duration.zero;
  double _target = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  void _tick(Duration now) {
    final dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (!_busy && now - _polled >= const Duration(milliseconds: 33)) {
      _polled = now;
      _poll();
    }
    // EMA bebas frame-rate: naik cepat, turun pelan (sama di 60/120 Hz).
    final rate = _target > _level.value ? 30.0 : 7.0;
    _level.value += (_target - _level.value) * (1 - math.exp(-rate * dt));
  }

  Future<void> _poll() async {
    _busy = true;
    try {
      final playing = audioHandler.playing;
      final v = await _fx.invokeListMethod<double>(
          'levels', {'playing': playing, 'speed': audioHandler.speed});
      final bass = (v != null && v.isNotEmpty) ? v[0] : 0.0;
      _target = playing ? bass.clamp(0.0, 1.0).toDouble() : 0;
    } catch (_) {
      _target = 0;
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _level.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(painter: _GlowPainter(_level, widget.color)),
        ),
      );
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.level, this.color) : super(repaint: level);
  final ValueNotifier<double> level;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final a = level.value.clamp(0.0, 1.0).toDouble();
    if (a < .01) return;
    final center = Offset(size.width / 2, size.height * .42);
    final r = size.width * (.45 + .35 * a);
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(colors: [
          color.withOpacity(.35 * a),
          color.withOpacity(0),
        ]).createShader(Rect.fromCircle(center: center, radius: r)),
    );
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.color != color;
}

