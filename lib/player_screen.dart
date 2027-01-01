import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'ambient_screen.dart';
import 'app_settings.dart';
import 'appearance.dart';
import 'audio_handler.dart';
import 'cover_color.dart';
import 'fx_stage.dart';
import 'liquid_boost.dart';
import 'lyrics_pane.dart';
import 'lyrics_service.dart';
import 'mv_slide.dart';
import 'queue_screen.dart';
import 'screen_rec.dart';
import 'song.dart';
import 'song_menu.dart';
import 'store.dart';

const _artistColor = Color(0xFFA9C0B8);
const _fxChannel = MethodChannel('com.mady.junpacong/fx');

/// Layar pemutar. Dua slide: slide 1 = sampul (atau lirik kalau tombol
/// lirik menyala), slide 2 = MV. Menu titik tiga membuka menu lagu lengkap.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  double? _drag;
  Color _tone = const Color(0xFF5A3A1E);
  String? _toneFor;
  String? _lyricsFor;
  Lyrics? _lyrics;
  bool _lyricsLoading = false;
  final PageController _pages = PageController();
  int _page = 0;
  late bool _lyricsOn = settings.b('d_lyricsOn');
  StreamSubscription<MediaItem?>? _sub;

  @override
  void initState() {
    super.initState();
    _onItem(audioHandler.mediaItem.value);
    _sub = audioHandler.mediaItem.listen(_onItem);
    LyricsService.revision.addListener(_onSourceChanged);
  }

  /// Pengguna memilih sumber lirik lain: muat ulang lirik lagu ini.
  void _onSourceChanged() {
    final id = audioHandler.mediaItem.value?.id;
    if (id == null || !mounted) return;
    _lyricsFor = null;
    setState(() {
      _lyrics = null;
      _lyricsLoading = true;
    });
    _loadLyrics(id);
  }

  @override
  void dispose() {
    LyricsService.revision.removeListener(_onSourceChanged);
    if (ScreenRec.on) ScreenRec.stop();
    _sub?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _onItem(MediaItem? item) {
    _updateTone(item);
    _loadLyrics(item?.id);
    if (item != null) LyricsDelay.forSong(item.id);
  }

  Future<void> _updateTone(MediaItem? item) async {
    final url = item?.artUri?.toString();
    if (url == null || url == _toneFor) return;
    _toneFor = url;
    final c = await CoverColor.tone(url);
    if (!mounted || _toneFor != url) return;
    if (c != null) setState(() => _tone = c);
  }

  Future<void> _loadLyrics(String? id) async {
    if (id == null || id == _lyricsFor) return;
    _lyricsFor = id;
    _lyrics = null;
    _lyricsLoading = true;
    final song = audioHandler.currentSong;
    if (song == null || song.id != id) {
      _lyricsLoading = false;
      return;
    }
    final l = await LyricsService.forSong(song);
    if (!mounted || _lyricsFor != id) return;
    setState(() {
      _lyrics = l;
      _lyricsLoading = false;
    });
  }

  // ── build ───────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return PopScope(
      canPop: !ScreenRec.on,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _stopRecord();
      },
      child: Scaffold(
      backgroundColor: Colors.black,
      body: StreamBuilder<MediaItem?>(
        stream: audioHandler.mediaItem,
        initialData: audioHandler.mediaItem.value,
        builder: (context, snap) {
          final item = snap.data;
          final hi = Color.lerp(_tone, Colors.black, 0.35)!;
          final lo = Color.lerp(_tone, Colors.black, 0.78)!;
          return Stack(children: [
            Positioned.fill(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 600),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [hi, lo],
                  ),
                ),
              ),
            ),
            Column(children: [
              Expanded(child: _top(item, mq)),
              SafeArea(top: false, child: _bottom(item)),
            ]),
          ]);
        },
      ),
    ),
    );
  }

  Widget _top(MediaItem? item, MediaQueryData mq) {
    final lyricsMode = _lyricsOn && _page == 0;
    return Stack(children: [
      if (_page == 0)
        Positioned.fill(child: FxStage(songId: item?.id ?? '')),
      PageView(
        controller: _pages,
        allowImplicitScrolling: true,
        onPageChanged: (i) => setState(() => _page = i),
        children: [
          _lyricsOn
              ? LyricsPane(lyrics: _lyrics, loading: _lyricsLoading)
              : ValueListenableBuilder<bool>(
                  valueListenable: FxStore.i.active,
                  builder: (_, on, __) =>
                      on ? const SizedBox.expand() : _cover(item),
                ),
          Padding(
            padding: EdgeInsets.only(top: mq.padding.top + 90, bottom: 64),
            child: Center(
              child: MvSlide(songId: item?.id ?? '', active: _page == 1),
            ),
          ),
        ],
      ),
      if (!lyricsMode)
        Positioned(top: 0, left: 0, right: 0, child: _header(item, mq)),
      if (!lyricsMode)
        Positioned(
            left: 0, right: 0, bottom: 10, child: Center(child: _pill())),
    ]);
  }

  Widget _cover(MediaItem? item) {
    final url = item?.artUri?.toString() ?? '';
    final fade = Color.lerp(_tone, Colors.black, 0.52)!;
    return Stack(fit: StackFit.expand, children: [
      _Art(url),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.28, 0.68, 1.0],
            colors: [
              const Color(0x99000000),
              const Color(0x00000000),
              const Color(0x00000000),
              fade,
            ],
          ),
        ),
      ),
    ]);
  }

  Widget _header(MediaItem? item, MediaQueryData mq) {
    const shadow = [Shadow(blurRadius: 10, color: Color(0x99000000))];
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 300) Navigator.pop(context);
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(22, mq.padding.top + 36, 22, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Sedang diputar',
              style: appearance.text(
                  size: 18, color: Colors.white).copyWith(shadows: shadow)),
          const SizedBox(height: 2),
          Text(item?.title ?? '—',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: appearance
                  .text(
                      size: 28,
                      weight: FontWeight.w700,
                      color: Colors.white,
                      style: FontStyle.italic)
                  .copyWith(shadows: shadow)),
        ]),
      ),
    );
  }

  Widget _pill() {
    Widget seg(String t, int i) {
      final on = _page == i;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _pages.animateToPage(i,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 86,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? const Color(0x33FFFFFF) : Colors.transparent,
            borderRadius: BorderRadius.circular(21),
            border: on ? Border.all(color: Colors.white24) : null,
          ),
          child: Text(t,
              style: appearance.text(
                  size: 17,
                  weight: FontWeight.w500,
                  color: on ? Colors.white : Colors.white70)),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0x33000000),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        seg('Audio', 0),
        seg('Video', 1),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            _pages.jumpToPage(0);
            FxStore.i.toggle();
            setState(() {});
          },
          child: SizedBox(
            width: 86,
            height: 42,
            child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                      FxStore.i.on
                          ? Icons.check_circle
                          : Icons.view_in_ar_rounded,
                      color: Colors.white70, size: 18),
                  const SizedBox(width: 5),
                  Text('3D',
                      style: appearance.text(
                          size: 17,
                          weight: FontWeight.w500,
                          color: Colors.white70)),
                ]),
          ),
        ),
      ]),
    );
  }

  Widget _bottom(MediaItem? item) {
    final compact = _lyricsOn && _page == 0;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      compact ? _metaCompact(item) : _meta(item),
      if (!compact)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
          child: NowLyricLine(lyrics: _lyrics),
        ),
      const SizedBox(height: 4),
      _seek(),
      _controls(),
      _volume(),
      _utility(item),
      const SizedBox(height: 6),
    ]);
  }

  // ── judul & tombol ──────────────────────────────────────

  Widget _meta(MediaItem? item) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 14, 22, 0),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _Marquee(
                text: item?.title ?? '—',
                style: appearance.text(
                    size: 24,
                    weight: FontWeight.w700,
                    color: Colors.white,
                    height: 1.2),
              ),
              const SizedBox(height: 2),
              Text(item?.artist ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: appearance.text(
                      size: 17, color: _artistColor, height: 1.2)),
            ],
          ),
        ),
        const SizedBox(width: 12),
        ValueListenableBuilder<List<Song>>(
          valueListenable: Store.liked,
          builder: (_, __, ___) {
            final song = audioHandler.currentSong;
            final liked = song != null && Store.isLiked(song.id);
            return _Circle(
              icon: liked
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              fg: liked ? appearance.accent : Colors.white,
              onTap: song == null ? null : () => Store.toggleLike(song),
            );
          },
        ),
        const SizedBox(width: 10),
        _Circle(
          icon: Icons.more_vert_rounded,
          fg: Colors.white,
          onTap: _openMenu,
        ),
      ]),
    );
  }

  Widget _metaCompact(MediaItem? item) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 57,
            height: 57,
            child: _Art(item?.artUri?.toString() ?? ''),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(item?.title ?? '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: appearance.text(
                      size: 22,
                      weight: FontWeight.w700,
                      color: Colors.white,
                      height: 1.2)),
              Text(item?.artist ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: appearance.text(
                      size: 17, color: _artistColor, height: 1.2)),
            ],
          ),
        ),
        IconButton(
          onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AmbientScreen())),
          icon: const Icon(Icons.fullscreen_rounded,
              color: Colors.white, size: 28),
        ),
        IconButton(
          onPressed: _openMenu,
          icon: const Icon(Icons.more_horiz_rounded,
              color: Colors.white, size: 28),
        ),
      ]),
    );
  }

  void _openMenu() {
    final song = audioHandler.currentSong;
    if (song == null) return;
    showSongMenu(context, song);
  }

  SliderThemeData _sliderTheme({double track = 4, double thumb = 6}) {
    return SliderThemeData(
      trackHeight: track,
      thumbShape: RoundSliderThumbShape(
          enabledThumbRadius: thumb, elevation: 0, pressedElevation: 0),
      overlayShape: SliderComponentShape.noOverlay,
      activeTrackColor: Colors.white,
      inactiveTrackColor: Colors.white24,
      thumbColor: Colors.white,
    );
  }

  Widget _seek() {
    return StreamBuilder<Duration?>(
      stream: audioHandler.durationStream,
      builder: (context, durSnap) {
        final dur = durSnap.data ?? audioHandler.dur ?? Duration.zero;
        return StreamBuilder<Duration>(
          stream: audioHandler.positionStream,
          builder: (context, posSnap) {
            final pos = posSnap.data ?? Duration.zero;
            final progress = dur.inMilliseconds > 0
                ? (pos.inMilliseconds / dur.inMilliseconds)
                    .clamp(0.0, 1.0)
                    .toDouble()
                : 0.0;
            final shown = _drag ?? progress;
            final shownPos = _drag != null
                ? Duration(milliseconds: (_drag! * dur.inMilliseconds).round())
                : pos;
            final left = dur > shownPos ? dur - shownPos : Duration.zero;
            return Column(children: [
              SliderTheme(
                data: _sliderTheme(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Slider(
                    value: shown,
                    onChanged: dur.inMilliseconds > 0
                        ? (v) => setState(() => _drag = v)
                        : null,
                    onChangeEnd: (v) {
                      audioHandler.seek(Duration(
                          milliseconds: (v * dur.inMilliseconds).round()));
                      setState(() => _drag = null);
                    },
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(fmtClock(shownPos),
                        style: appearance.text(
                            size: 13, color: Colors.white70)),
                    Text('-${fmtClock(left)}',
                        style: appearance.text(
                            size: 13, color: Colors.white70)),
                  ],
                ),
              ),
            ]);
          },
        );
      },
    );
  }

  Widget _controls() {
    final accent = appearance.accent;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        ValueListenableBuilder<bool>(
          valueListenable: audioHandler.shuffle,
          builder: (_, on, __) => IconButton(
            onPressed: audioHandler.toggleShuffle,
            icon: Icon(Icons.shuffle_rounded,
                color: on ? accent : Colors.white70, size: 28),
          ),
        ),
        IconButton(
          onPressed: () => audioHandler.skipToPrevious(),
          icon: const Icon(Icons.skip_previous_rounded,
              color: Colors.white, size: 46),
        ),
        StreamBuilder<PlaybackState>(
          stream: audioHandler.playbackState,
          builder: (context, snap) {
            final st = snap.data;
            final playing = st?.playing ?? false;
            final ps = st?.processingState;
            final busy = ps == AudioProcessingState.loading ||
                ps == AudioProcessingState.buffering;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => playing ? audioHandler.pause() : audioHandler.play(),
              child: SizedBox(
                width: 80,
                height: 80,
                child: Center(
                  child: busy
                      ? const SizedBox(
                          width: 38,
                          height: 38,
                          child: CircularProgressIndicator(
                              strokeWidth: 3, color: Colors.white),
                        )
                      : Icon(
                          playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 76),
                ),
              ),
            );
          },
        ),
        IconButton(
          onPressed: () => audioHandler.skipToNext(),
          icon: const Icon(Icons.skip_next_rounded,
              color: Colors.white, size: 46),
        ),
        ValueListenableBuilder<int>(
          valueListenable: audioHandler.repeat,
          builder: (_, mode, __) => IconButton(
            onPressed: audioHandler.cycleRepeat,
            icon: Icon(
                mode == 2 ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                color: mode > 0 ? accent : Colors.white70,
                size: 28),
          ),
        ),
      ]),
    );
  }

  Widget _volume() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 12, 0),
      child: Row(children: [
        const Icon(Icons.volume_mute_rounded, color: Colors.white70, size: 22),
        Expanded(
          child: StreamBuilder<double>(
            stream: audioHandler.volumeStream,
            initialData: audioHandler.volume,
            builder: (context, snap) => SliderTheme(
              data: _sliderTheme(track: 5, thumb: 0),
              child: Slider(
                value: (snap.data ?? 1.0).clamp(0.0, 1.0).toDouble(),
                onChanged: audioHandler.setVolume,
              ),
            ),
          ),
        ),
        const Icon(Icons.volume_up_rounded, color: Colors.white70, size: 22),
        IconButton(
          onPressed: _boostSheet,
          icon: Icon(Icons.rocket_launch_rounded,
              color: settings.i('a_volBoost') > 100
                  ? appearance.accent
                  : Colors.white,
              size: 23),
        ),
        IconButton(
          onPressed: _bluetooth,
          icon: const Icon(Icons.bluetooth_rounded,
              color: Colors.white, size: 24),
        ),
      ]),
    );
  }

  /// Penguat volume di atas batas volume HP.
  Future<void> _boostSheet() async {
    var value = settings.i('a_volBoost').clamp(100, 200).toDouble();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF202325),
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void apply(double v) {
            setSheet(() => value = v);
            settings.set('a_volBoost', v.round());
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('Penguat volume ${value.round()}%',
                    style: appearance.text(
                        size: 20,
                        weight: FontWeight.w700,
                        color: Colors.white)),
                const SizedBox(height: 16),
                LiquidBoost(
                  value: value,
                  color: appearance.accent,
                  onChanged: apply,
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 40, // tetap, supaya panel tidak naik turun
                  child: Text(
                  value > 150
                      ? 'Keras sekali. Jangan lama-lama pakai headset, bisa merusak pendengaran dan speaker.'
                      : 'Naikkan dulu volume HP sampai penuh, lalu tambah di sini.',
                  textAlign: TextAlign.center,
                  style: appearance.text(
                      size: 13,
                      color: value > 150 ? Colors.orangeAccent : Colors.white70),
                ),
                ),
              ]),
            ),
          );
        },
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _bluetooth() async {
    var ok = false;
    try {
      ok = await _fxChannel.invokeMethod<bool>('openBluetooth') ?? false;
    } catch (_) {}
    if (!ok) _snack('Pilih perangkat Bluetooth lewat pengaturan sistem.');
  }

  Widget _utility(MediaItem? item) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        _Tool(
          icon: Icons.lyrics_rounded,
          on: _lyricsOn,
          onTap: _toggleLyrics,
        ),
        _Tool(
          icon: Icons.format_list_bulleted_rounded,
          onTap: () => showQueueSheet(context),
        ),
        _Tool(
          icon: Icons.ios_share_rounded,
          onTap: () => _share(item),
        ),
        _Tool(
          icon: Icons.videocam_rounded,
          onTap: _record,
        ),
        _Tool(
          icon: Icons.bedtime_outlined,
          onTap: _sleep,
        ),
      ]),
    );
  }

  Future<void> _record() async {
    if (ScreenRec.on) return;
    _snack('Tekan tombol kembali untuk berhenti merekam.');
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    await ScreenRec.start();
    if (mounted) setState(() {});
  }

  Future<void> _stopRecord() async {
    final msg = await ScreenRec.stop();
    if (!mounted) return;
    setState(() {});
    _snack(msg);
  }

  void _toggleLyrics() {
    final v = !_lyricsOn;
    setState(() => _lyricsOn = v);
    settings.set('d_lyricsOn', v);
    if (_page != 0) {
      _pages.animateToPage(0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic);
    }
  }

  void _share(MediaItem? item) {
    if (item == null) return;
    Share.share('${item.title} - ${item.artist ?? ''}\nhttps://youtu.be/${item.id}');
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  void _sleep() {
    const options = [15, 30, 45, 60];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF202325),
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Timer tidur',
                  style: appearance.text(
                      size: 20, weight: FontWeight.w700, color: Colors.white)),
            ),
          ),
          for (final m in options)
            ListTile(
              title: Text('$m menit',
                  style: appearance.text(size: 16, color: Colors.white)),
              onTap: () {
                audioHandler.setSleep(Duration(minutes: m));
                Navigator.pop(ctx);
              },
            ),
          if (audioHandler.sleepUntil.value != null)
            ListTile(
              title: Text('Matikan timer',
                  style: appearance.text(size: 16, color: appearance.accent)),
              onTap: () {
                audioHandler.setSleep(null);
                Navigator.pop(ctx);
              },
            ),
        ]),
      ),
    );
  }
}

/// Sampul: coba versi resolusi tinggi dulu, kalau tidak ada pakai aslinya.
class _Art extends StatelessWidget {
  final String url;
  const _Art(this.url);

  @override
  Widget build(BuildContext context) {
    const bg = ColoredBox(color: Color(0xFF2A2A2E));
    final hq = url.replaceFirst('mqdefault', 'maxresdefault');
    return CachedNetworkImage(
      imageUrl: hq,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      placeholder: (_, __) => bg,
      errorWidget: (_, __, ___) => CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        placeholder: (_, __) => bg,
        errorWidget: (_, __, ___) => const ColoredBox(
          color: Color(0xFF2A2A2E),
          child: Icon(Icons.music_note_rounded,
              color: Colors.white54, size: 96),
        ),
      ),
    );
  }
}

class _Circle extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final Color fg;
  const _Circle({required this.icon, required this.fg, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0x33FFFFFF),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 52,
          height: 52,
          child: Icon(icon, color: fg, size: 24),
        ),
      ),
    );
  }
}

class _Tool extends StatelessWidget {
  final IconData icon;
  final bool on;
  final VoidCallback onTap;
  const _Tool({required this.icon, required this.onTap, this.on = false});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 64,
        height: 46,
        decoration: BoxDecoration(
          color: on ? const Color(0x33FFFFFF) : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Icon(icon, color: Colors.white, size: 26),
      ),
    );
  }
}

/// Teks satu baris yang bergulir pelan kalau terlalu panjang.
class _Marquee extends StatefulWidget {
  final String text;
  final TextStyle style;
  const _Marquee({required this.text, required this.style});

  @override
  State<_Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<_Marquee> {
  final _c = ScrollController();
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void didUpdateWidget(covariant _Marquee old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _gen++;
      if (_c.hasClients) _c.jumpTo(0);
      WidgetsBinding.instance.addPostFrameCallback((_) => _run());
    }
  }

  @override
  void dispose() {
    _gen++;
    _c.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final g = ++_gen;
    try {
      await Future<void>.delayed(const Duration(seconds: 2));
      while (mounted && g == _gen) {
        if (!_c.hasClients) return;
        final max = _c.position.maxScrollExtent;
        if (max <= 0) return;
        final ms = (max * 28).round().clamp(1200, 20000).toInt();
        await _c.animateTo(max,
            duration: Duration(milliseconds: ms), curve: Curves.linear);
        if (!mounted || g != _gen) return;
        await Future<void>.delayed(const Duration(seconds: 1));
        if (!mounted || g != _gen) return;
        if (_c.hasClients) _c.jumpTo(0);
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    } catch (_) {
      // dibatalkan saat widget dibuang
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: _c,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child:
          Text(widget.text, maxLines: 1, softWrap: false, style: widget.style),
    );
  }
}
