import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Penguat volume 100-200% berbentuk cairan. Bisa digeser atau diketuk.
class LiquidBoost extends StatefulWidget {
  const LiquidBoost(
      {super.key,
      required this.value,
      required this.color,
      required this.onChanged});
  final double value;
  final Color color;
  final ValueChanged<double> onChanged;
  @override
  State<LiquidBoost> createState() => _LiquidBoostState();
}

class _LiquidBoostState extends State<LiquidBoost>
    with SingleTickerProviderStateMixin {
  late final _wave = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat();

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  // Posisi 100..200 sejajar dengan tengah label pertama..terakhir.
  void _drag(double x, double width) {
    final t = ((x / width - .1) / .8).clamp(0.0, 1.0).toDouble();
    final v = 100 + (t * 20).round() * 5.0;
    if (v != widget.value) widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _drag(d.localPosition.dx, w),
        onHorizontalDragUpdate: (d) => _drag(d.localPosition.dx, w),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TweenAnimationBuilder<double>(
            tween: Tween(end: (widget.value - 100) / 100),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            builder: (_, t, __) => RepaintBoundary(
              child: CustomPaint(
                size: Size(w, 56),
                painter: _LiquidPainter(_wave, t, widget.color),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            for (final p in const [100, 125, 150, 175, 200])
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onChanged(p.toDouble()),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 250),
                      style: TextStyle(
                        fontFamily: 'Nunito',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: widget.value == p ? widget.color : Colors.white54,
                      ),
                      child: Text('$p%', textAlign: TextAlign.center),
                    ),
                  ),
                ),
              ),
          ]),
        ]),
      );
    });
  }
}

class _LiquidPainter extends CustomPainter {
  _LiquidPainter(this.wave, this.t, this.color) : super(repaint: wave);
  final Animation<double> wave;
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final box = RRect.fromRectAndRadius(
        Offset.zero & s, Radius.circular(s.height / 2));
    canvas.clipRRect(box);
    canvas.drawRRect(box, Paint()..color = const Color(0x22FFFFFF));
    final edge = s.width * (.1 + .8 * t);
    for (final layer in const [(0.0, 8.0, .45), (math.pi, 5.0, 1.0)]) {
      final path = Path()..moveTo(0, 0);
      for (double y = 0; y <= s.height; y += 2) {
        final phase = y / s.height * 2 * math.pi +
            wave.value * 2 * math.pi +
            layer.$1;
        path.lineTo(edge + math.sin(phase) * layer.$2, y);
      }
      path
        ..lineTo(0, s.height)
        ..close();
      canvas.drawPath(path, Paint()..color = color.withOpacity(layer.$3));
    }
  }

  @override
  bool shouldRepaint(_LiquidPainter old) => old.t != t || old.color != color;
}
