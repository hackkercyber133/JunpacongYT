import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Palet warna Junpacong: gelap kebiruan dengan aksen biru muda
/// (mengikuti tampilan Auralys).
class C {
  static const bg = Color(0xFF0B0F14);
  static const surface = Color(0xFF14181D);
  static const card = Color(0xFF202427);
  static const raised = Color(0xFF2A2F33);
  static const line = Color(0xFF2B3036);
  static const text = Color(0xFFE6EBEF);
  static const muted = Color(0xFF9AA4AC);
  static const accent = Color(0xFFA3CFE2);
  static const onAccent = Color(0xFF0D3F50);
}

ThemeData buildTheme() {
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: C.bg,
    colorScheme: const ColorScheme.dark(
      primary: C.accent,
      onPrimary: C.onAccent,
      surface: C.surface,
      onSurface: C.text,
    ),
    splashColor: const Color(0x14FFFFFF),
    highlightColor: Colors.transparent,
    dividerTheme: const DividerThemeData(color: C.line, thickness: 1, space: 1),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: C.accent),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: C.accent,
      selectionHandleColor: C.accent,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: C.raised,
      contentTextStyle: const TextStyle(color: C.text, fontSize: 14),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
}

/// Logo: huruf J yang ujungnya kepala not musik.
class LogoMark extends StatelessWidget {
  final double size;
  const LogoMark({super.key, this.size = 32});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _LogoPainter()),
    );
  }
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    const top = 0.155, sx = 0.65, y1 = 0.565, r = 0.24;
    final head = Offset((sx - r - 0.03) * s, (y1 + r) * s);

    final path = Path()
      ..moveTo(sx * s, top * s)
      ..lineTo(sx * s, y1 * s)
      ..arcTo(
        Rect.fromCircle(center: Offset((sx - r) * s, y1 * s), radius: r * s),
        0,
        math.pi / 2,
        false,
      )
      ..lineTo(head.dx, head.dy);

    canvas.drawPath(
      path,
      Paint()
        ..color = C.text
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.13 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(head, 0.105 * s, Paint()..color = C.accent);
  }

  @override
  bool shouldRepaint(_) => false;
}
