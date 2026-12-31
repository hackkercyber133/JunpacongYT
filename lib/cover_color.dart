import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'crumb.dart';

/// Mengambil warna dominan cover lalu menggelapkannya, dipakai sebagai
/// warna latar layar pemutar.
class CoverColor {
  static final _cache = <String, Color>{};

  static Future<Color?> tone(String url) async {
    if (url.isEmpty) return null;
    final hit = _cache[url];
    if (hit != null) return hit;
    Crumb.mark('cover.tone');
    try {
      final stream = CachedNetworkImageProvider(url)
          .resolve(const ImageConfiguration());
      final done = Completer<ui.Image>();
      late final ImageStreamListener l;
      l = ImageStreamListener((info, _) {
        if (!done.isCompleted) done.complete(info.image.clone());
        stream.removeListener(l);
      }, onError: (Object e, StackTrace? s) {
        if (!done.isCompleted) done.completeError(e);
        stream.removeListener(l);
      });
      stream.addListener(l);
      final img = await done.future.timeout(const Duration(seconds: 10));
      final w = img.width, h = img.height;
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      if (data == null) return null;

      final bytes = data.buffer.asUint8List();
      final total = w * h;
      final step = math.max(1, total ~/ 3000);
      double r = 0, g = 0, b = 0, sum = 0;
      for (var i = 0; i < total; i += step) {
        final o = i * 4;
        if (o + 3 >= bytes.length) break;
        final R = bytes[o], G = bytes[o + 1], B = bytes[o + 2], A = bytes[o + 3];
        if (A < 200) continue;
        final mx = math.max(R, math.max(G, B));
        final mn = math.min(R, math.min(G, B));
        if (mx < 25) continue; // abaikan hitam pekat
        final sat = (mx - mn) / mx;
        final wt = 0.15 + sat * sat * 3;
        r += R * wt;
        g += G * wt;
        b += B * wt;
        sum += wt;
      }
      if (sum == 0) return null;
      final avg = Color.fromARGB(
          255, (r / sum).round(), (g / sum).round(), (b / sum).round());
      final hsl = HSLColor.fromColor(avg);
      final tone = hsl
          .withLightness(0.15)
          .withSaturation(math.min(hsl.saturation, 0.55))
          .toColor();
      _cache[url] = tone;
      return tone;
    } catch (_) {
      return null;
    }
  }
}
