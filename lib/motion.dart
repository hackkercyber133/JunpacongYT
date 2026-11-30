import 'package:flutter/material.dart';

/// Kilau yang menyapu bagian "kerangka" (skeleton) saat data dimuat.
class Shimmer extends StatefulWidget {
  final Widget child;
  const Shimmer({super.key, required this.child});

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (Rect rect) {
            final dx = rect.width * (_c.value * 3 - 1.5);
            return LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: const [
                Color(0x00FFFFFF),
                Color(0x2EFFFFFF),
                Color(0x00FFFFFF),
              ],
              stops: const [0.3, 0.5, 0.7],
              transform: _SlideGradient(dx),
            ).createShader(rect);
          },
          child: child,
        );
      },
    );
  }
}

class _SlideGradient extends GradientTransform {
  final double dx;
  const _SlideGradient(this.dx);

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(dx, 0, 0);
}

/// Kotak abu-abu penanda tempat konten (dibungkus [Shimmer]).
class SkeletonBox extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;
  const SkeletonBox({super.key, this.width, required this.height, this.radius = 10});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0x24FFFFFF),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Beberapa baris daftar kerangka (gambar kecil + dua garis teks).
class SkeletonRows extends StatelessWidget {
  final int count;
  const SkeletonRows({super.key, this.count = 8});

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: ListView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 14),
        itemCount: count,
        itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(children: [
            const SkeletonBox(width: 56, height: 56, radius: 14),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 120.0 + (i % 3) * 50, height: 14, radius: 7),
                  const SizedBox(height: 9),
                  SkeletonBox(width: 70.0 + (i % 4) * 22, height: 11, radius: 6),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Muncul pelan dari bawah. Dengan [animKey], animasi hanya diputar sekali
/// per kunci, jadi item yang tergulir keluar lalu masuk lagi tidak
/// beranimasi ulang.
class FadeSlideIn extends StatefulWidget {
  final Widget child;
  final int delayMs;
  final double dy;
  final String? animKey;
  const FadeSlideIn({
    super.key,
    required this.child,
    this.delayMs = 0,
    this.dy = 22,
    this.animKey,
  });

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  static final _played = <String>{};

  late final AnimationController _c;
  late final Animation<double> _a;

  @override
  void initState() {
    super.initState();
    const dur = 380;
    final total = dur + widget.delayMs;
    _c = AnimationController(vsync: this, duration: Duration(milliseconds: total));
    _a = CurvedAnimation(
      parent: _c,
      curve: Interval(widget.delayMs / total, 1.0, curve: Curves.easeOutCubic),
    );
    final k = widget.animKey;
    if (k != null && _played.contains(k)) {
      _c.value = 1;
    } else {
      if (k != null) _played.add(k);
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _a,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _a.value.clamp(0.0, 1.0).toDouble(),
        child: Transform.translate(
          offset: Offset(0, (1 - _a.value) * widget.dy),
          child: child,
        ),
      ),
    );
  }
}

/// Tombol yang mengecil sedikit saat ditekan (umpan balik sentuh).
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress});

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
