import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _paper = Color(0xFFF4EEDF);
const _ink = Color(0xFF26231F);

/// Animasi pembuka: foto utuh (tanpa dipotong) muncul mengikuti cairan
/// yang naik, lalu nama aplikasi.
class PhotoSplash extends StatefulWidget {
  const PhotoSplash({super.key});
  @override
  State<PhotoSplash> createState() => _PhotoSplashState();
}

class _PhotoSplashState extends State<PhotoSplash>
    with SingleTickerProviderStateMixin {
  static const _photo = AssetImage('assets/intro.jpg');
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2200));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Mulai setelah foto siap, supaya animasinya tidak kosong di awal.
    precacheImage(_photo, context).whenComplete(() {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent),
      child: ColoredBox(
        color: _paper,
        child: SafeArea(
          child: Column(children: [
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: 900 / 1600,
                  child: AnimatedBuilder(
                    animation: _c,
                    builder: (_, child) => ClipPath(
                      clipper: _Liquid(const Interval(0, .72,
                              curve: Curves.easeInOutSine)
                          .transform(_c.value)),
                      child: child,
                    ),
                    child: const Image(image: _photo, fit: BoxFit.contain),
                  ),
                ),
              ),
            ),
            FadeTransition(
              opacity: CurvedAnimation(
                  parent: _c,
                  curve: const Interval(.65, .95, curve: Curves.easeOut)),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Text('Workfloow',
                    style: TextStyle(
                      fontFamily: 'Nunito',
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                      decoration: TextDecoration.none,
                    )),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Liquid extends CustomClipper<Path> {
  _Liquid(this.p);
  final double p;

  @override
  Path getClip(Size size) {
    // Gelombang mengecil sampai rata saat foto sudah penuh.
    final amp = 26 * math.sin(math.pi * p);
    final level = size.height * (1 - p);
    final path = Path()..moveTo(0, size.height);
    for (var i = 0; i <= 40; i++) {
      final f = i / 40;
      path.lineTo(size.width * f,
          level + amp * math.sin(f * math.pi * 3 + p * 12));
    }
    return path
      ..lineTo(size.width, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_Liquid old) => old.p != p;
}
