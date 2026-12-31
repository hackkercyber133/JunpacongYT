import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'app_settings.dart';
import 'appearance.dart';
import 'audio_handler.dart';
import 'lyrics_code.dart';
import 'lyrics_service.dart';
import 'lyrics_source_sheet.dart';

/// Lirik besar untuk slide 1 layar pemutar (kalau tombol lirik menyala).
class LyricsPane extends StatefulWidget {
  final Lyrics? lyrics;
  final bool loading;
  const LyricsPane({super.key, required this.lyrics, required this.loading});

  @override
  State<LyricsPane> createState() => _LyricsPaneState();
}

class _LyricsPaneState extends State<LyricsPane> {
  final ScrollController _sc = ScrollController();
  StreamSubscription<Duration>? _posSub;
  List<GlobalKey> _keys = const [];
  int _active = -2;
  DateTime _hold = DateTime.fromMillisecondsSinceEpoch(0);

  /// true selama pengguna menggulir sendiri: tombol "Sinkron ulang" tampil.
  final ValueNotifier<bool> _resync = ValueNotifier<bool>(false);
  Timer? _resyncTimer;

  @override
  void initState() {
    super.initState();
    LyricsClock.ensure();
    _syncKeys();
    _posSub = audioHandler.positionStream.listen(_onPos);
    LyricsDelay.ms.addListener(_onDelay);
  }

  @override
  void didUpdateWidget(covariant LyricsPane old) {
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
    _resyncTimer?.cancel();
    _resync.dispose();
    LyricsDelay.ms.removeListener(_onDelay);
    _posSub?.cancel();
    _sc.dispose();
    super.dispose();
  }

  void _syncKeys() {
    final n = widget.lyrics?.length ?? 0;
    if (_keys.length != n) _keys = List.generate(n, (_) => GlobalKey());
  }

  void _onDelay() {
    _active = -2;
    _onPos(audioHandler.pos);
  }

  void _onPos(Duration pos) {
    if (!mounted) return;
    final l = widget.lyrics;
    if (l == null || !l.isSynced) return;
    final i = l.lineAt(LyricsDelay.shift(pos));
    if (i == _active) return;
    setState(() => _active = i);
    _scrollTo(i);
  }

  void _scrollTo(int i, {bool force = false}) {
    if (!force && !settings.b('d_autoScrollLyric')) return;
    if (!force && DateTime.now().isBefore(_hold)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || i < 0 || i >= _keys.length) return;
      final ctx = _keys[i].currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(ctx,
          alignment: 0.3,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lyrics;
    final top = MediaQuery.of(context).padding.top;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, top + 14, 24, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                final song = audioHandler.currentSong;
                if (song != null) {
                  showLyricSources(context, song);
                } else {
                  showLyricSync(context);
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                    child: Text(
                        l == null || l.isEmpty
                            ? 'Lirik'
                            : 'Lirik dari ${l.source.isEmpty ? 'LRCLIB' : lyricsSourceName(l.source)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: appearance.text(size: 16, color: Colors.white70)),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.keyboard_arrow_down_rounded,
                      color: Colors.white70, size: 22),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _modePill(),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: Stack(children: [
            Positioned.fill(child: _body(l)),
            Positioned(
              left: 0,
              right: 0,
              bottom: 14,
              child: Center(child: _resyncPill()),
            ),
          ]),
        ),
      ]),
    );
  }

  /// Muncul selagi pengguna menggulir sendiri; ketuk untuk kembali ke baris
  /// yang sedang dinyanyikan.
  Widget _resyncPill() {
    return ValueListenableBuilder<bool>(
      valueListenable: _resync,
      builder: (_, on, __) => IgnorePointer(
        ignoring: !on,
        child: AnimatedOpacity(
          opacity: on ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: GestureDetector(
            onTap: _doResync,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16),
              decoration: BoxDecoration(
                color: const Color(0xFF28404E),
                borderRadius: BorderRadius.circular(32),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.sync_rounded, color: Colors.white, size: 26),
                const SizedBox(width: 12),
                Text('Sinkron ulang',
                    style: appearance.text(size: 20, color: Colors.white)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  void _doResync() {
    _hold = DateTime.fromMillisecondsSinceEpoch(0);
    _resyncTimer?.cancel();
    _resync.value = false;
    final l = widget.lyrics;
    if (l == null || !l.isSynced) return;
    final i = l.lineAt(LyricsDelay.shift(audioHandler.pos));
    _active = i;
    _scrollTo(i < 0 ? 0 : i, force: true);
    setState(() {});
  }

  /// Pilihan Lirik 1 (biasa) / Lirik 2 (gaya kode).
  Widget _modePill() {
    final mode = settings.i('d_lyricMode').clamp(0, 1).toInt();
    Widget seg(String t, int m) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            settings.set('d_lyricMode', m);
            setState(() {});
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: mode == m ? Colors.white.withAlpha(70) : Colors.transparent,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(t,
                style: appearance.text(
                    size: 13,
                    weight: FontWeight.w700,
                    color: mode == m ? Colors.white : Colors.white60)),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(30),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        seg('Lirik 1', 0),
        seg('Lirik 2', 1),
      ]),
    );
  }

  Widget _body(Lyrics? l) {
    if (widget.loading && (l == null || l.isEmpty)) {
      return const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
        ),
      );
    }
    if (l == null || l.isEmpty) {
      return Center(
        child: Text('Lirik belum tersedia untuk lagu ini.',
            textAlign: TextAlign.center,
            style: appearance.text(
                size: 16, color: Colors.white70, height: 1.5)),
      );
    }
    if (settings.i('d_lyricMode') == 1) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: CodeLyrics(lyrics: l),
        ),
      );
    }
    _syncKeys();
    return LayoutBuilder(builder: (context, c) {
      final pad = math.max(24.0, c.maxHeight / 2);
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
          stops: [0.0, 0.06, 0.9, 1.0],
        ).createShader(r),
        child: NotificationListener<UserScrollNotification>(
          onNotification: (n) {
            if (n.direction != ScrollDirection.idle) {
              _hold = DateTime.now().add(const Duration(seconds: 4));
              if (l.isSynced) {
                _resync.value = true;
                _resyncTimer?.cancel();
                _resyncTimer = Timer(const Duration(seconds: 4), () {
                  if (mounted) _resync.value = false;
                });
              }
            }
            return false;
          },
          child: SingleChildScrollView(
            controller: _sc,
            padding: EdgeInsets.only(bottom: pad),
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
    final color = !synced
        ? Colors.white.withAlpha(230)
        : (on ? Colors.white : Colors.white.withAlpha(95));
    final align = const [
      TextAlign.left,
      TextAlign.center,
      TextAlign.right
    ][settings.i('d_lyricAlign').clamp(0, 2).toInt()];
    final style = appearance.text(
        size: 32, weight: FontWeight.w800, color: color, height: 1.25);
    final words = on ? lyricWords(l, i) : const <LyricWord>[];
    return GestureDetector(
      key: _keys[i],
      behavior: HitTestBehavior.opaque,
      onTap: synced && settings.b('d_tapLyric')
          ? () => audioHandler.seek(l.synced[i].at + Duration(milliseconds: LyricsDelay.ms.value))
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: SizedBox(
          width: double.infinity,
          child: on && words.isNotEmpty
              ? _WordLine(words: words, style: style, align: align)
              : AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 250),
                  textAlign: align,
                  style: style,
                  child: Text(shown),
                ),
        ),
      ),
    );
  }
}

/// Jam lirik yang dipakai untuk sorotan kata.
class LyricsClock {
  static void ensure() {}

  /// just_audio sudah menghaluskan posisi di antara dua kabar, ikut kecepatan
  /// putar, dan diam selagi buffering: lirik tidak bisa mendahului suara.
  static int nowMs() => audioHandler.pos.inMilliseconds;
}

/// Baris yang sedang dinyanyikan, disorot kata demi kata mengikuti vokal.
class _WordLine extends StatefulWidget {
  final List<LyricWord> words;
  final TextStyle style;
  final TextAlign align;
  const _WordLine(
      {required this.words, required this.style, required this.align});

  @override
  State<_WordLine> createState() => _WordLineState();
}

class _WordLineState extends State<_WordLine>
    with SingleTickerProviderStateMixin {
  late final Ticker _tick = createTicker((_) {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    LyricsClock.ensure();
    _tick.start();
  }

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = LyricsClock.nowMs() - LyricsDelay.ms.value;
    final spans = <InlineSpan>[];
    for (final w in widget.words) {
      final a = w.at.inMilliseconds;
      final e = w.end.inMilliseconds;
      final p = e <= a
          ? (t >= a ? 1.0 : 0.0)
          : ((t - a) / (e - a)).clamp(0.0, 1.0).toDouble();
      // Putih menyapu huruf demi huruf di dalam kata.
      final at = p * w.text.length;
      final full = at.floor();
      for (var k = 0; k < w.text.length;) {
        // Jangan memotong pasangan surrogate (emoji).
        final c = w.text.codeUnitAt(k);
        final n = (c >= 0xD800 && c <= 0xDBFF) ? 2 : 1;
        final part = k + n <= full
            ? 1.0
            : (k <= full ? ((at - k) / n).clamp(0.0, 1.0).toDouble() : 0.0);
        spans.add(TextSpan(
          text: w.text.substring(k, k + n > w.text.length ? w.text.length : k + n),
          style: TextStyle(
              color: Colors.white.withAlpha((95 + 160 * part).round())),
        ));
        k += n;
      }
    }
    return Text.rich(
      TextSpan(style: widget.style, children: spans),
      textAlign: widget.align,
    );
  }
}

/// Waktu per kata untuk baris [i]. Kalau sumbernya punya waktu per kata,
/// itu yang dipakai. Kalau cuma per baris, waktunya diperkirakan: rentang
/// sampai baris berikutnya dibagi menurut jumlah suku kata, dan dibatasi
/// supaya jeda musik tidak membuat sorotan jadi lambat sekali.
List<LyricWord> lyricWords(Lyrics l, int i) {
  if (!l.isSynced || i < 0 || i >= l.synced.length) return const [];
  final line = l.synced[i];
  if (line.words.isNotEmpty) return line.words;
  final parts =
      line.text.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) return const [];
  final vowels = RegExp(r'[aeiouAEIOU]+');
  final weight = [
    for (final p in parts) math.max(1, vowels.allMatches(p).length)
  ];
  final total = weight.fold<int>(0, (a, b) => a + b);
  final start = line.at.inMilliseconds;
  var j = i + 1;
  while (j < l.synced.length && l.synced[j].at <= line.at) {
    j++;
  }
  final gap = j < l.synced.length
      ? l.synced[j].at.inMilliseconds - start
      : total * 320;
  final sung = math.max(1, math.min((gap * 0.92).round(), total * 520));
  final out = <LyricWord>[];
  var used = 0;
  for (var k = 0; k < parts.length; k++) {
    final a = start + sung * used ~/ total;
    used += weight[k];
    final b = start + sung * used ~/ total;
    out.add(LyricWord(Duration(milliseconds: a), Duration(milliseconds: b),
        k == parts.length - 1 ? parts[k] : '${parts[k]} '));
  }
  return out;
}

/// Satu baris lirik berjalan di bawah judul pada layar pemutar.
class NowLyricLine extends StatelessWidget {
  final Lyrics? lyrics;
  const NowLyricLine({super.key, required this.lyrics});

  @override
  Widget build(BuildContext context) {
    final l = lyrics;
    if (l == null || !l.isSynced) return const SizedBox(height: 30);
    return SizedBox(
      height: 30,
      width: double.infinity,
      child: StreamBuilder<Duration>(
        stream: audioHandler.positionStream,
        builder: (context, _) {
          final i = l.lineAt(LyricsDelay.shift(audioHandler.pos));
          final words = lyricWords(l, i);
          if (words.isEmpty) return const SizedBox.shrink();
          return FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: _WordLine(
              words: words,
              style: appearance.text(
                  size: 18, weight: FontWeight.w600, color: Colors.white),
              align: TextAlign.left,
            ),
          );
        },
      ),
    );
  }
}

/// Lembar penyetel waktu lirik. Dipakai kalau lirik sudah jalan padahal
/// lagu masih intro (tunda) atau sebaliknya (percepat). Tersimpan per lagu.
void showLyricSync(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF202325),
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: ValueListenableBuilder<int>(
          valueListenable: LyricsDelay.ms,
          builder: (_, ms, __) {
            String fmt(int v) => v.abs() >= 1000
                ? '${(v.abs() / 1000).toStringAsFixed(2).replaceAll('.', ',')} dtk'
                : '${v.abs()} ms';
            final label = ms == 0
                ? 'Tepat waktu'
                : (ms > 0
                    ? 'Lirik ditunda ${fmt(ms)}'
                    : 'Lirik dipercepat ${fmt(ms)}');
            Widget btn(String t, int d) => Expanded(
                  child: FilledButton.tonal(
                    onPressed: () => LyricsDelay.change(d),
                    child: Text(t),
                  ),
                );
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Sinkronisasi lirik',
                    style: appearance.text(
                        size: 22, weight: FontWeight.w700, color: Colors.white)),
                const SizedBox(height: 6),
                Text(
                    'Kalau lirik sudah jalan padahal lagu masih intro, tunda lirik. Kalau lirik telat, percepat. Headphone Bluetooth bisa membuat suara terdengar 0,1 sampai 0,3 dtk lebih lambat dari posisi lagu; kalau lirik terasa terlalu cepat dibanding suara, coba tunda 100 sampai 200 ms.',
                    style: appearance.text(
                        size: 14, color: const Color(0xFFB8BDC0), height: 1.4)),
                const SizedBox(height: 16),
                Center(
                  child: Text(label,
                      style: appearance.text(
                          size: 18,
                          weight: FontWeight.w700,
                          color: Colors.white)),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  btn('Tunda +50 ms', 50),
                  const SizedBox(width: 8),
                  btn('Tunda +100 ms', 100),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  btn('Cepat −50 ms', -50),
                  const SizedBox(width: 8),
                  btn('Cepat −100 ms', -100),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  btn('Tunda +0,5 dtk', 500),
                  const SizedBox(width: 8),
                  btn('Cepat −0,5 dtk', -500),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  btn('Tunda +3 dtk', 3000),
                  const SizedBox(width: 8),
                  btn('Cepat −3 dtk', -3000),
                ]),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: LyricsDelay.reset,
                    child: const Text('Atur ulang'),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
