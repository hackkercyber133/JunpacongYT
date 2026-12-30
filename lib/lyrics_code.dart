import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'app_settings.dart';
import 'audio_handler.dart';
import 'lyrics_service.dart';

// ── Warna ala editor kode ──────────────────────────────────
const _pals = <List<Color>>[
  [Color(0xFFFF9F43), Color(0xFFB07CFF), Color(0xFF3CC8FF)],
  [Color(0xFF3CC8FF), Color(0xFFFF9F43), Color(0xFF5EE6A8)],
  [Color(0xFF5EE6A8), Color(0xFFFF7AC6), Color(0xFFFFD84D)],
  [Color(0xFFFFD84D), Color(0xFF5B8CFF), Color(0xFFFF5470)],
  [Color(0xFFFF5470), Color(0xFFB07CFF), Color(0xFF3CC8FF)],
];
const _dot = Color(0xFF5B8CFF);
const _bracket = Color(0xFFE5C07B);
const _comment = Color(0xFF7C8B83);
const _ghost = Color(0xFF3B4454);
const _bg = Color(0xFF05070B);

Color _op(Color c, double o) =>
    c.withAlpha((o.clamp(0.0, 1.0) * 255).round());

class _Tok {
  final String t;
  final Color c;
  const _Tok(this.t, this.c);
}

int _syllables(String w) {
  final n = RegExp(r'[aeiouyáéíóúàèìòùâêîôûäëïöü]+', caseSensitive: false)
      .allMatches(w)
      .length;
  if (n > 0) return n;
  return math.max(1, (w.length / 3).round());
}

/// Satu baris lirik yang diubah menjadi 1-3 baris "kode".
class _Block {
  final List<List<_Tok>> rows;
  final List<int> starts; // jumlah karakter sebelum tiap baris
  final int chars;
  final List<int> ends; // posisi karakter di akhir tiap kata
  final List<double> sylls; // bobot suku kata tiap kata
  final double totalSyll;
  _Block._(this.rows, this.starts, this.chars, this.ends, this.sylls,
      this.totalSyll);

  factory _Block(List<List<_Tok>> rows, [List<String> words = const []]) {
    final starts = <int>[];
    final flat = StringBuffer();
    var n = 0;
    for (final r in rows) {
      starts.add(n);
      for (final t in r) {
        n += t.t.length;
        flat.write(t.t);
      }
    }
    final text = flat.toString();
    final ends = <int>[];
    var from = 0;
    for (final w in words) {
      final k = text.indexOf(w, from);
      if (k < 0) {
        from = math.min(n, from + w.length);
      } else {
        from = k + w.length;
      }
      ends.add(from);
    }
    if (ends.isNotEmpty) ends[ends.length - 1] = n; // sisa tanda baca ikut
    final sylls = [for (final w in words) _syllables(w).toDouble()];
    final total = sylls.fold<double>(0, (a, b) => a + b);
    return _Block._(rows, starts, n, ends, sylls, total);
  }

  int rowChars(int r) =>
      (r + 1 < starts.length ? starts[r + 1] : chars) - starts[r];

  /// Baris tempat kursor berada setelah [shown] karakter terketik.
  int cursorRow(int shown) {
    var r = 0;
    for (var i = 0; i < starts.length; i++) {
      if (starts[i] <= shown) r = i;
    }
    return r;
  }

  /// Warna huruf terakhir yang terketik (untuk cahaya kursor).
  Color colorAt(int shown) {
    var n = 0;
    Color last = Colors.white;
    for (final r in rows) {
      for (final t in r) {
        if (n < shown) last = t.c;
        n += t.t.length;
      }
    }
    return last;
  }

  static _Block intro() => _Block([
        [const _Tok('// ', _comment), const _Tok('♪ intro', _comment)],
      ]);

  /// "pain is never permanent" -> pain.is_never(permanent);
  static _Block from(String text, int i) {
    final cleaned = text
        .toLowerCase()
        .replaceAll(RegExp(r"['’`]"), '')
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ');
    final words =
        cleaned.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (words.isEmpty) {
      return _Block([
        [const _Tok('// ', _comment), const _Tok('♪', _comment)],
      ]);
    }
    final pal = _pals[i % _pals.length];
    final per = words.length <= 4
        ? words.length
        : (words.length <= 12 ? 4 : (words.length / 3).ceil());
    final rows = <List<_Tok>>[];
    for (var s = 0; s < words.length; s += per) {
      final w = words.sublist(s, math.min(words.length, s + per));
      rows.add(_chunk(w, s == 0, s + per >= words.length, pal));
    }
    return _Block(rows, words);
  }

  static List<_Tok> _chunk(
      List<String> w, bool first, bool last, List<Color> pal) {
    final toks = <_Tok>[];
    void add(String t, Color c) => toks.add(_Tok(t, c));
    final mid =
        w.length > 2 ? w.sublist(first ? 1 : 0, w.length - 1) : <String>[];
    if (first) {
      add(w[0], pal[0]);
      if (w.length == 1) {
        add('()', _bracket);
      } else {
        add('.', _dot);
        if (w.length == 2) {
          add(w[1], pal[1]);
          add('()', _bracket);
        } else {
          add(mid.join('_'), pal[1]);
          add('(', _bracket);
          add(w.last, pal[2]);
          add(')', _bracket);
        }
      }
    } else {
      add('.', _dot);
      if (w.length == 1) {
        add(w[0], pal[1]);
        add('()', _bracket);
      } else {
        add(mid.isEmpty ? w[0] : mid.join('_'), pal[1]);
        add('(', _bracket);
        add(w.last, pal[2]);
        add(')', _bracket);
      }
    }
    if (last) add(';', _dot);
    return toks;
  }
}

/// Garis halus seperti pemindaian layar monitor.
class _Scanlines extends CustomPainter {
  const _Scanlines();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0x0AFFFFFF)
      ..strokeWidth = 1;
    for (var y = 0.0; y < size.height; y += 3) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Lirik gaya kode di layar "monitor":
///  - ketikan per kata, mengikuti tempo vokal (bobot suku kata, dan laju
///    nyanyi lagu itu sendiri), kata mendarat tepat di ketukannya;
///  - kamera menggeser dan memiringkan diri mengikuti arah ketikan;
///  - fokus tajam hanya di sekitar kursor, tepi layar buram (depth of field);
///  - cahaya kursor, kilap kaca, vinyet, dan garis pemindaian.
class CodeLyrics extends StatefulWidget {
  final Lyrics lyrics;
  const CodeLyrics({super.key, required this.lyrics});

  @override
  State<CodeLyrics> createState() => _CodeLyricsState();
}

class _CodeLyricsState extends State<CodeLyrics>
    with TickerProviderStateMixin {
  late final Ticker _ticker;
  late final AnimationController _sway =
      AnimationController(vsync: this, duration: const Duration(seconds: 14))
        ..repeat();
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 520), value: 1);
  late final AnimationController _kick = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 260), value: 1);

  late List<_Block> _blocks;
  List<double> _sung = const []; // lama vokal tiap baris (ms)
  String _key = '';
  Duration _last = Duration.zero;

  int _a = 0; // indeks blok aktif (0 = intro)
  double _cur = 0; // posisi kamera (indeks blok, pecahan)
  int _shown = 0; // karakter terketik pada blok aktif
  bool _cursorOn = true;
  double _cx = 0; // posisi x kursor di dalam baris (px)
  int _cRow = 0;
  double _camX = 0; // geser horizontal kamera (px)
  int _word = -1;
  Color _glow = Colors.white;

  double _fs = 0;
  double _charW = 14;
  double _innerW = 300;

  // Jam sinkron halus: posisi pemutar dikoreksi pelan-pelan, tidak loncat.
  double _clockMs = 0;
  bool _clockInit = false;

  /// Lirik dimajukan sedikit supaya kata mendarat tepat saat dinyanyikan
  /// (menutup jeda frame + render, dan stempel LRC yang biasanya agak telat).
  static const double _lead = 70;

  double _smoothPos(double dt) {
    final raw = audioHandler.pos.inMicroseconds / 1000.0;
    if (!audioHandler.playing || !_clockInit) {
      _clockMs = raw;
      _clockInit = true;
      return _clockMs;
    }
    final predicted = _clockMs + dt * 1000.0 * audioHandler.tempo.value;
    final err = raw - predicted;
    if (err.abs() > 350) {
      _clockMs = raw; // loncat nyata: seek atau ganti lagu
    } else {
      _clockMs = predicted + err * (1 - math.exp(-dt * 10));
    }
    return _clockMs;
  }

  @override
  void initState() {
    super.initState();
    _rebuild();
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void didUpdateWidget(covariant CodeLyrics old) {
    super.didUpdateWidget(old);
    if (!identical(old.lyrics, widget.lyrics)) {
      _rebuild();
      _key = '';
      _a = 0;
      _cur = 0;
      _shown = 0;
      _camX = 0;
      _word = -1;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _sway.dispose();
    _pulse.dispose();
    _kick.dispose();
    super.dispose();
  }

  void _rebuild() {
    final l = widget.lyrics;
    _blocks = [
      if (l.isSynced) _Block.intro(),
      for (var i = 0; i < l.length; i++) _Block.from(l.lineText(i), i),
    ];
    _sung = _computeSung();
  }

  double _gapOf(int i) {
    final l = widget.lyrics;
    final n = l.synced.length;
    final s = l.synced[i].at.inMilliseconds;
    final e = i + 1 < n ? l.synced[i + 1].at.inMilliseconds : s + 5000;
    return math.max(1, e - s).toDouble();
  }

  /// Perkiraan lama vokal tiap baris: laju nyanyi lagu ini (suku kata per
  /// milidetik, diambil dari baris-baris yang rapat) dikali jumlah suku
  /// kata, dibatasi jarak ke baris berikutnya (sisanya = jeda / instrumen).
  List<double> _computeSung() {
    final l = widget.lyrics;
    if (!l.isSynced) return const [];
    final n = l.synced.length;
    final rates = <double>[];
    for (var i = 0; i < n; i++) {
      final s = _blocks[i + 1].totalSyll;
      final g = _gapOf(i);
      if (s > 0 && g > 600 && g <= 5500) rates.add(s / g);
    }
    rates.sort();
    final med = rates.isEmpty ? 0.0045 : rates[rates.length ~/ 2];
    final rate = med.clamp(0.0025, 0.009).toDouble();
    return [
      for (var i = 0; i < n; i++)
        math.min(_gapOf(i) * 0.94,
            math.max(600.0, _blocks[i + 1].totalSyll / rate)),
    ];
  }

  /// Karakter yang sudah terketik (pecahan) dan kata yang sedang diketik.
  (double, int) _typed(_Block b, int idx, double p) {
    final sung = _sung[idx];
    if (p <= 0) return (0.0, -1);
    if (p >= sung) return (b.chars.toDouble(), b.ends.length - 1);
    if (b.ends.isEmpty || b.totalSyll <= 0) {
      return (p / sung * b.chars, 0);
    }
    var acc = 0.0;
    for (var k = 0; k < b.ends.length; k++) {
      final t0 = acc / b.totalSyll * sung;
      acc += b.sylls[k];
      final t1 = acc / b.totalSyll * sung;
      if (p < t1) {
        final u = ((p - t0) / (t1 - t0)).clamp(0.0, 1.0).toDouble();
        // Huruf kata diketik merata di ~85% slotnya (bukan meledak di awal
        // lalu diam), jadi irama ketikan terasa halus dan mengikuti vokal.
        final v = Curves.easeOutSine.transform((u / 0.85).clamp(0.0, 1.0));
        final from = k == 0 ? 0 : b.ends[k - 1];
        return (from + v * (b.ends[k] - from), k);
      }
    }
    return (b.chars.toDouble(), b.ends.length - 1);
  }

  void _onTick(Duration elapsed) {
    final l = widget.lyrics;
    if (!l.isSynced || !mounted) return;
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.001, 0.25).toDouble();
    _last = elapsed;

    final clock = _smoothPos(dt);
    final posMs =
        math.max(0.0, clock - LyricsDelay.ms.value + _lead);
    final idx = l.lineAt(Duration(microseconds: (posMs * 1000).round())); // -1 = intro
    final a = idx + 1;
    final n = l.synced.length;
    final hasNext = idx + 1 < n;
    final startMs = idx < 0 ? 0 : l.synced[idx].at.inMilliseconds;
    var nextMs = hasNext
        ? l.synced[idx + 1].at.inMilliseconds
        : (audioHandler.dur?.inMilliseconds ?? 0);
    if (nextMs <= startMs + 1500) nextMs = startMs + 5000;

    final blk = _blocks[a];
    var typedF = blk.chars.toDouble();
    var word = -1;
    if (idx >= 0) {
      final r = _typed(blk, idx, posMs - startMs);
      typedF = r.$1;
      word = r.$2;
    }
    final shown = typedF.floor();

    // Kamera meluncur ke baris berikutnya tepat sebelum baris itu mulai.
    var cur = a.toDouble();
    if (hasNext) {
      const glide = 460.0;
      final g = ((posMs - (nextMs - glide)) / glide).clamp(0.0, 1.0);
      cur += Curves.easeInOutCubic.transform(g);
    }

    // Kamera menggeser ke samping mengikuti kursor (tracking).
    final row = blk.cursorRow(shown);
    final col = (typedF - blk.starts[row]).clamp(0.0, blk.rowChars(row).toDouble());
    final cxRaw = col * _charW;
    final rowW = blk.rowChars(row) * _charW + 24;
    final target = rowW > _innerW
        ? (cxRaw - _innerW * 0.62).clamp(0.0, rowW - _innerW).toDouble()
        : 0.0;
    _camX += (target - _camX) * (1 - math.exp(-dt * 6.5));
    if ((target - _camX).abs() < 0.3) _camX = target;
    // Titik fokus/cahaya mengikuti kursor dengan halus (bukan loncat per huruf).
    var cx = _cx + (cxRaw - _cx) * (1 - math.exp(-dt * 18));
    if ((cxRaw - cx).abs() < 0.2) cx = cxRaw;

    _cx = cx;
    final typing = typedF < blk.chars;
    final on = typing || (elapsed.inMilliseconds ~/ 530).isEven;
    final key =
        '$a|$shown|$on|${(cur * 1000).round()}|${(_camX * 4).round()}|${(cx * 4).round()}';
    if (key == _key) return;
    _key = key;
    if (a != _a) _pulse.forward(from: 0);
    if (word != _word) {
      _word = word;
      if (word >= 0) _kick.forward(from: 0);
    }
    setState(() {
      _a = a;
      _shown = shown;
      _cur = cur;
      _cursorOn = on;
      _cx = cx;
      _cRow = row;
      _glow = blk.colorAt(shown);
    });
  }

  void _seekTo(int block) {
    if (!settings.b('d_tapLyric')) return;
    final l = widget.lyrics;
    if (!l.isSynced) return;
    if (block <= 0) {
      audioHandler.seek(Duration.zero);
      return;
    }
    audioHandler.seek(
        l.synced[block - 1].at + Duration(milliseconds: LyricsDelay.ms.value));
  }

  // ── Gambar ──────────────────────────────────────────────

  TextStyle _style(double fs) => TextStyle(
        fontFamily: 'monospace',
        fontFamilyFallback: const ['RobotoMono', 'Droid Sans Mono', 'Courier New'],
        fontSize: fs,
        fontWeight: FontWeight.w700,
        height: 1.0,
        decoration: TextDecoration.none,
      );

  double _measure(double fs) {
    final tp = TextPainter(
      text: TextSpan(text: 'M' * 20, style: _style(fs)),
      textDirection: TextDirection.ltr,
    )..layout();
    return tp.width / 20;
  }

  Widget _rowText(List<_Tok> toks, int shown, bool cursor, double fs) {
    final typed = <InlineSpan>[];
    final ghost = <InlineSpan>[];
    var left = shown;
    Color last = Colors.white;
    for (final t in toks) {
      final take = math.min(left, t.t.length);
      if (take > 0) {
        typed.add(TextSpan(
            text: t.t.substring(0, take), style: TextStyle(color: t.c)));
        last = t.c;
      }
      if (take < t.t.length) {
        ghost.add(TextSpan(
            text: t.t.substring(take),
            style: const TextStyle(color: _ghost)));
      }
      left -= take;
    }
    return RichText(
      softWrap: false,
      text: TextSpan(style: _style(fs), children: [
        ...typed,
        if (cursor)
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              width: math.max(3.0, fs * 0.11),
              height: fs * 1.18,
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(2),
                boxShadow: [BoxShadow(color: _op(last, 0.95), blurRadius: 12)],
              ),
            ),
          ),
        ...ghost,
      ]),
    );
  }

  Widget _content(_Block b, int shown, bool cursor, double fs, double rowH,
      {double camX = 0, bool fit = false}) {
    final cr = cursor ? b.cursorRow(shown) : -1;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var r = 0; r < b.rows.length; r++)
          SizedBox(
            height: rowH,
            child: () {
              final text = _rowText(
                b.rows[r],
                (shown - b.starts[r]).clamp(0, 1 << 20).toInt(),
                r == cr && _cursorOn,
                fs,
              );
              if (fit) {
                return Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: text,
                  ),
                );
              }
              return ClipRect(
                child: OverflowBox(
                  alignment: Alignment.centerLeft,
                  minWidth: 0,
                  maxWidth: double.infinity,
                  child: Transform.translate(
                      offset: Offset(-camX, 0), child: text),
                ),
              );
            }(),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lyrics;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth, h = c.maxHeight;
      final fs = (w / 15.5).clamp(17.0, 26.0).toDouble();
      if (fs != _fs) {
        _fs = fs;
        _charW = _measure(fs);
      }
      _innerW = w - 56;
      final rowH = fs * 1.7;
      final gap = fs * 1.0;
      return ColoredBox(
        color: _bg,
        child: l.isSynced ? _synced(w, h, fs, rowH, gap) : _plain(fs, rowH, gap),
      );
    });
  }

  Widget _plain(double fs, double rowH, double gap) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
      itemCount: _blocks.length,
      itemBuilder: (_, i) => Padding(
        padding: EdgeInsets.only(bottom: gap),
        child: _content(_blocks[i], _blocks[i].chars, false, fs, rowH, fit: true),
      ),
    );
  }

  Widget _synced(double w, double h, double fs, double rowH, double gap) {
    final dof = settings.b('d_blurLines');
    final n = _blocks.length;
    final ys = <double>[];
    var y = 0.0;
    for (final b in _blocks) {
      ys.add(y);
      y += b.rows.length * rowH + gap;
    }
    double center(int j) => ys[j] + _blocks[j].rows.length * rowH / 2;
    final f = _cur.floor().clamp(0, n - 1).toInt();
    final fr = (_cur - f).clamp(0.0, 1.0).toDouble();
    final cam = center(f) + (center(math.min(f + 1, n - 1)) - center(f)) * fr;
    final offset = h * 0.45 - cam;

    // Tiap baris punya lapisan sendiri (RepaintBoundary). Saat mengetik hanya
    // baris aktif yang digambar ulang; saat kamera meluncur, lapisan baris
    // lain cukup digeser (tidak digambar ulang dari nol).
    final kids = <Widget>[];
    final from = math.max(0, _cur.floor() - 7);
    final to = math.min(n - 1, _cur.ceil() + 7);
    for (var j = from; j <= to; j++) {
      final b = _blocks[j];
      final d = j - _cur;
      final t = (1 - d.abs()).clamp(0.0, 1.0).toDouble();
      var alpha = 0.24 + 0.76 * t;
      alpha *= 1 - ((d.abs() - 2) / 5).clamp(0.0, 1.0) * 0.85;
      final scale = 0.88 + 0.12 * t;
      final shown = j < _a ? b.chars : (j == _a ? _shown : 0);
      final active = j == _a;

      // Latar kaca baris: lapisan terpisah, hanya digambar ulang saat t berubah.
      final bg = RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _op(Colors.white, 0.08 * t),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _op(Colors.white, 0.10 * t)),
            boxShadow: t > 0.05
                ? [
                    BoxShadow(
                        color: _op(Colors.black, 0.5 * t),
                        blurRadius: 18,
                        offset: const Offset(0, 8))
                  ]
                : null,
          ),
        ),
      );

      Widget child = Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: bg),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: _content(b, shown, active, fs, rowH,
                camX: active ? _camX : 0),
          ),
        ],
      );
      child = Transform.scale(
        scale: scale,
        alignment: Alignment.centerLeft,
        child: Opacity(opacity: alpha.clamp(0.0, 1.0).toDouble(), child: child),
      );
      if (dof) {
        // Buram bertingkat menurut jarak dari baris aktif (murah: tiap baris
        // di lapisan sendiri). Baris aktif tajam.
        final sigma = (1.5 * d.abs()).clamp(0.0, 3.6).toDouble();
        child = ImageFiltered(
          enabled: sigma > 0.25,
          imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: child,
        );
      }
      kids.add(Positioned(
        left: 14,
        right: 14,
        top: ys[j] + offset,
        height: b.rows.length * rowH,
        child: RepaintBoundary(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _seekTo(j),
            child: child,
          ),
        ),
      ));
    }

    // Titik fokus = kursor.
    final fx = (28 + _cx - _camX).clamp(30.0, w - 30).toDouble();
    final fy = (ys[_a] + offset + _cRow * rowH + rowH / 2)
        .clamp(40.0, h - 40)
        .toDouble();

    final focused = Stack(clipBehavior: Clip.none, children: kids);

    final trackX = fx / w - 0.5;

    return Stack(children: [
      Positioned.fill(
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: Listenable.merge([_sway, _pulse, _kick]),
            child: Stack(children: [
              // Cahaya kursor di "layar".
              Positioned(
                left: fx - 150,
                top: fy - 150,
                width: 300,
                height: 300,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        colors: [_op(_glow, 0.20), _op(_glow, 0)],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(child: focused),
            ]),
            builder: (_, child) {
              final s = math.sin(_sway.value * 2 * math.pi);
              final line = 1 - Curves.easeOutCubic.transform(_pulse.value);
              final word = 1 - Curves.easeOutCubic.transform(_kick.value);
              final m = Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateX(-0.18 + 0.012 * s)
                ..rotateY(0.07 - 0.14 * trackX + 0.02 * s)
                ..scale(1 + 0.018 * line + 0.003 * word);
              return Transform(
                  alignment: Alignment.center, transform: m, child: child);
            },
          ),
        ),
      ),
      // Garis pemindaian.
      const Positioned.fill(
        child: IgnorePointer(
          child: RepaintBoundary(child: CustomPaint(painter: _Scanlines())),
        ),
      ),
      // Vinyet tepi layar.
      Positioned.fill(
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: 1.15,
                colors: [_op(_bg, 0), _op(_bg, 0), _op(_bg, 0.78)],
                stops: const [0.0, 0.55, 1.0],
              ),
            ),
          ),
        ),
      ),
      // Kilap kaca monitor (pantulan lembut dari kiri atas).
      Positioned.fill(
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  _op(Colors.white, 0.085),
                  _op(Colors.white, 0.0),
                  _op(Colors.white, 0.0),
                  _op(Colors.white, 0.03),
                ],
                stops: const [0.0, 0.32, 0.7, 1.0],
              ),
            ),
          ),
        ),
      ),
      // Bingkai kaca.
      Positioned.fill(
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: _op(Colors.white, 0.09), width: 1.5),
            ),
          ),
        ),
      ),
    ]);
  }
}
