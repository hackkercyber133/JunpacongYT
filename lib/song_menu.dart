import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'ambient_screen.dart';
import 'appearance.dart';
import 'audio_handler.dart';
import 'equalizer_screen.dart';
import 'extras_store.dart';
import 'library_screen.dart' show SongList;
import 'lyrics_service.dart';
import 'mv_offline.dart';
import 'song.dart';
import 'sound_fx_service.dart';
import 'store.dart';
import 'theme.dart';
import 'video_service.dart';
import 'yt_service.dart';

const _bg = Color(0xFF202325);
const _tile = Color(0xFF3A3F42);
const _sub = Color(0xFFB8BDC0);
const _fxChannel = MethodChannel('com.mady.junpacong/fx');

/// Buka menu titik tiga lagu sebagai lembar dari bawah.
void showSongMenu(BuildContext context, Song song) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x99000000),
    builder: (_) => _SongMenu(song: song, host: context),
  );
}

String _cleanArtist(Song s) => LyricsService.guess(s).$1;

class _SongMenu extends StatefulWidget {
  final Song song;
  final BuildContext host;
  const _SongMenu({required this.song, required this.host});

  @override
  State<_SongMenu> createState() => _SongMenuState();
}

class _SongMenuState extends State<_SongMenu> {
  /// Dicek sejak menu dibuka, supaya saat tombol unduh ditekan sudah siap.
  late final Future<bool> _mvCheck =
      MvOffline.hasMv(s.id).catchError((Object _) => false);

  String? _album;
  bool _albumDone = false;

  Song get s => widget.song;
  BuildContext get host => widget.host;

  @override
  void initState() {
    super.initState();
    if (!Extras.isDownloaded(s.id)) _mvCheck; // mulai cek MV
    VideoService.album(s.id).then((a) {
      if (mounted) {
        setState(() {
          _album = a;
          _albumDone = true;
        });
      }
    });
  }

  void _snack(String msg) {
    if (!host.mounted) return;
    ScaffoldMessenger.of(host)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Tutup menu, lalu jalankan [f].
  void _go(VoidCallback f) {
    Navigator.pop(context);
    f();
  }

  void _push(Widget page) {
    if (!host.mounted) return;
    Navigator.of(host).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  // ── aksi ────────────────────────────────────────────────

  Future<void> _radio() async {
    _snack('Memulai radio…');
    final n = await audioHandler.startRadio(s);
    _snack(n > 0
        ? 'Radio dimulai: $n lagu serupa masuk antrean'
        : 'Tidak menemukan lagu serupa, coba lagi nanti');
  }

  void _copyLink() {
    Clipboard.setData(ClipboardData(text: 'https://youtu.be/${s.id}'));
    _snack('Tautan YouTube disalin');
  }

  void _artist() {
    final a = _cleanArtist(s);
    _push(SearchResultsPage(title: a.isEmpty ? s.artist : a, query: a.isEmpty ? s.artist : a));
  }

  void _albumOpen() {
    final al = _album;
    if (al == null) {
      _snack('Album untuk lagu ini tidak diketahui');
      return;
    }
    _push(SearchResultsPage(title: al, query: '${_cleanArtist(s)} $al album'));
  }

  Future<void> _download() async {
    if (Extras.isDownloaded(s.id)) {
      await Extras.removeDownload(s.id);
      _snack('Unduhan dihapus');
      return;
    }
    if (Extras.progress.value.containsKey(s.id)) return;
    _snack('Memeriksa MV…');
    var mv = false;
    try {
      mv = await _mvCheck.timeout(const Duration(seconds: 3));
    } catch (_) {}
    if (mv) {
      if (!mounted) return;
      final pick = await showDialog<bool>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Unduh lagu'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Unduh musik saja'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Unduh musik + MV'),
            ),
          ],
        ),
      );
      if (pick == null) return; // ditutup: batal mengunduh
      mv = pick;
    }
    _snack('Mengunduh "${s.title}"…');
    try {
      await Extras.download(s, mv: mv);
      _snack('Terunduh, bisa diputar tanpa internet');
    } catch (_) {
      _snack('Gagal mengunduh lagu ini');
    }
  }

  Future<void> _systemEq() async {
    var ok = false;
    try {
      final r = await _fxChannel
          .invokeMethod<bool>('systemEq', {'session': audioHandler.audioSessionId ?? 0});
      ok = r ?? false;
    } catch (_) {}
    if (!ok) _snack('Perangkat ini tidak punya ekualiser sistem');
  }

  // ── build ───────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return DraggableScrollableSheet(
      initialChildSize: 0.92,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      expand: false,
      builder: (ctx, sc) => Container(
        decoration: const BoxDecoration(
          color: _bg,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: ListView(
          controller: sc,
          padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + bottom),
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 14, bottom: 18),
                width: 48,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.white38,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            _header(),
            const SizedBox(height: 16),
            _volume(),
            const SizedBox(height: 16),
            _chips(),
            const SizedBox(height: 16),
            _group([
              _Row(
                title: 'Lihat artis',
                sub: s.artist,
                icon: Icons.record_voice_over_rounded,
                onTap: () => _go(_artist),
              ),
              _Row(
                title: 'Lihat album',
                sub: _album ?? (_albumDone ? 'Tidak diketahui' : 'Mencari…'),
                icon: Icons.album_rounded,
                onTap: () => _go(_albumOpen),
              ),
              ValueListenableBuilder<List<Song>>(
                valueListenable: Store.liked,
                builder: (_, __, ___) {
                  final on = Store.isLiked(s.id);
                  return _Row(
                    title: on ? 'Hapus dari pustaka' : 'Tambah ke pustaka',
                    icon: on
                        ? Icons.library_add_check_rounded
                        : Icons.library_add_rounded,
                    onTap: () {
                      Store.toggleLike(s);
                      _snack(on
                          ? 'Dihapus dari pustaka'
                          : 'Ditambahkan ke pustaka');
                    },
                  );
                },
              ),
              ValueListenableBuilder<List<Song>>(
                valueListenable: Extras.speedDial,
                builder: (_, __, ___) {
                  final on = Extras.isPinned(s.id);
                  return _Row(
                    title: on ? 'Lepas dari speed dial' : 'Sematkan ke speed dial',
                    icon: on ? Icons.remove_rounded : Icons.add_rounded,
                    onTap: () {
                      Extras.togglePin(s);
                      _snack(on
                          ? 'Dilepas dari speed dial'
                          : 'Disematkan, lihat di Pustaka');
                    },
                  );
                },
              ),
            ]),
            const SizedBox(height: 16),
            AnimatedBuilder(
              animation: Listenable.merge([Extras.downloads, Extras.progress]),
              builder: (_, __) {
                final prog = Extras.progress.value[s.id];
                final done = Extras.isDownloaded(s.id);
                final label = prog != null
                    ? 'Mengunduh ${(prog * 100).round()}%'
                    : (done ? 'Terunduh (ketuk untuk hapus)' : 'Unduh');
                return _single(_Row(
                  title: label,
                  icon: done
                      ? Icons.download_done_rounded
                      : Icons.download_rounded,
                  onTap: _download,
                ));
              },
            ),
            const SizedBox(height: 16),
            _single(_Row(
              title: 'Dengar bersama',
              icon: Icons.group_rounded,
              onTap: () => _go(() => _listenTogether()),
            )),
            const SizedBox(height: 16),
            _group([
              _Row(
                title: 'Rincian',
                sub: 'Lihat detail lagu',
                icon: Icons.info_rounded,
                onTap: () => _go(_details),
              ),
              _Row(
                title: 'Mode ambient',
                sub: 'Lagu yang sedang diputar ditampilkan layar penuh dengan tenang',
                icon: Icons.fullscreen_rounded,
                onTap: () => _go(() => _push(const AmbientScreen())),
              ),
              _Row(
                title: 'Ekualiser',
                sub: 'Buka ekualiser audio',
                icon: Icons.equalizer_rounded,
                onTap: () => _go(() => _push(const EqualizerScreen())),
              ),
              _Row(
                title: 'Ekualiser sistem',
                sub: 'Buka Ekualiser Android bawaan',
                icon: Icons.graphic_eq_rounded,
                onTap: () => _go(_systemEq),
              ),
              ValueListenableBuilder<int>(
                valueListenable: audioHandler.soundStyle,
                builder: (_, cur, __) => _Row(
                  title: 'Gaya suara',
                  sub: kSoundStyleNames[cur.clamp(0, kSoundStyleNames.length - 1).toInt()],
                  icon: Icons.speed_rounded,
                  onTap: () => _go(_soundStyles),
                ),
              ),
              _Row(
                title: 'Lanjutan',
                sub: 'Sesuaikan tempo dan nada lagu',
                icon: Icons.tune_rounded,
                onTap: () => _go(_advanced),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Row(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 56,
          height: 56,
          child: CachedNetworkImage(
            imageUrl: s.thumbnail,
            fit: BoxFit.cover,
            errorWidget: (_, __, ___) => const ColoredBox(color: _tile),
          ),
        ),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: appearance.text(
                    size: 20, weight: FontWeight.w600, color: Colors.white)),
            const SizedBox(height: 2),
            Text(s.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: appearance.text(size: 16, color: _sub)),
          ],
        ),
      ),
    ]);
  }

  Widget _volume() {
    return Container(
      height: 76,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      decoration: BoxDecoration(
        color: _tile,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(children: [
        const Icon(Icons.volume_down_rounded, color: _sub, size: 24),
        Expanded(
          child: StreamBuilder<double>(
            stream: audioHandler.volumeStream,
            initialData: audioHandler.volume,
            builder: (_, snap) => SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 8,
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.white24,
                thumbColor: Colors.white,
                overlayShape: SliderComponentShape.noOverlay,
                thumbShape:
                    const RoundSliderThumbShape(enabledThumbRadius: 10),
              ),
              child: Slider(
                value: (snap.data ?? 1.0).clamp(0.0, 1.0).toDouble(),
                onChanged: audioHandler.setVolume,
              ),
            ),
          ),
        ),
        const Icon(Icons.volume_up_rounded, color: _sub, size: 24),
      ]),
    );
  }

  Widget _chips() {
    return LayoutBuilder(builder: (context, c) {
      final w = (c.maxWidth - 20) / 3;
      Widget chip(IconData i, String t, VoidCallback f) => SizedBox(
            width: w,
            child: Material(
              color: _tile,
              borderRadius: BorderRadius.circular(26),
              child: InkWell(
                borderRadius: BorderRadius.circular(26),
                onTap: f,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 6),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(i, color: Colors.white, size: 30),
                    const SizedBox(height: 8),
                    Text(t,
                        textAlign: TextAlign.center,
                        style: appearance.text(
                            size: 15, color: Colors.white, height: 1.2)),
                  ]),
                ),
              ),
            ),
          );
      return Wrap(spacing: 10, runSpacing: 10, children: [
        chip(Icons.radio_rounded, 'Mulai radio', () => _go(_radio)),
        chip(Icons.playlist_add_rounded, 'Tambah ke playlist',
            () => _go(() => showPlaylistPicker(host, s))),
        chip(Icons.link_rounded, 'Salin link', () => _go(_copyLink)),
        chip(Icons.share_rounded, 'Bagikan kartu lagu',
            () => _go(() => _shareCard())),
      ]);
    });
  }

  Widget _group(List<Widget> rows) {
    final out = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      out.add(rows[i]);
      if (i < rows.length - 1) {
        out.add(const Divider(
            height: 1, thickness: 1, indent: 20, color: Color(0x22FFFFFF)));
      }
    }
    return Container(
      decoration: BoxDecoration(
        color: _tile,
        borderRadius: BorderRadius.circular(28),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: out),
    );
  }

  Widget _single(Widget row) => Container(
        decoration: BoxDecoration(
          color: _tile,
          borderRadius: BorderRadius.circular(30),
        ),
        clipBehavior: Clip.antiAlias,
        child: row,
      );

  // ── lembar & dialog turunan ─────────────────────────────

  void _details() {
    if (!host.mounted) return;
    final dur = audioHandler.dur ?? s.duration;
    String row(String k, String v) => '$k\n$v';
    final lines = <String>[
      row('Judul', s.title),
      row('Artis', s.artist),
      row('Album', _album ?? 'Tidak diketahui'),
      row('Durasi', dur == Duration.zero ? '-' : fmtClock(dur)),
      row('ID video', s.id),
      row('Sumber', Extras.isDownloaded(s.id) ? 'Berkas lokal (unduhan)' : 'YouTube'),
    ];
    showDialog<void>(
      context: host,
      builder: (ctx) => AlertDialog(
        backgroundColor: _bg,
        title: Text('Rincian lagu',
            style: appearance.text(
                size: 20, weight: FontWeight.w700, color: Colors.white)),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.split('\n').first,
                          style: appearance.text(size: 12.5, color: _sub)),
                      const SizedBox(height: 2),
                      Text(l.substring(l.indexOf('\n') + 1),
                          style: appearance.text(
                              size: 16, color: Colors.white)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Tutup',
                style: appearance.text(size: 15, color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _soundStyles() {
    if (!host.mounted) return;
    const accent = Color(0xFF9ED8F5);
    showDialog<void>(
      context: host,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF202427),
        insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
              child: Text('Gaya suara',
                  textAlign: TextAlign.center,
                  style: appearance.text(size: 24, color: Colors.white)),
            ),
            Flexible(
              child: ValueListenableBuilder<int>(
                valueListenable: audioHandler.soundStyle,
                builder: (_, cur, __) => ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  children: [
                    for (var i = 0; i < kSoundStyleNames.length; i++)
                      InkWell(
                        onTap: () => audioHandler.setSoundStyle(i),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 10, 24, 10),
                          child: Row(children: [
                            Icon(
                              cur == i
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              color: cur == i ? accent : _sub,
                              size: 30,
                            ),
                            const SizedBox(width: 20),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(kSoundStyleNames[i],
                                      style: appearance.text(
                                          size: 22, color: Colors.white)),
                                  const SizedBox(height: 2),
                                  Text(kSoundStyleSubs[i],
                                      style: appearance.text(
                                          size: 16, color: _sub, height: 1.25)),
                                ],
                              ),
                            ),
                          ]),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Status 8D: sedang disiapkan / aktif / alasan gagal.
            ValueListenableBuilder<String?>(
              valueListenable: audioHandler.eightDStatus,
              builder: (_, s, __) {
                if (s == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
                  child: Text(
                    '8D: $s',
                    style: appearance.text(size: 14, color: accent, height: 1.3),
                  ),
                );
              },
            ),
            // Beri tahu terang-terangan kalau HP menolak sebagian efek,
            // supaya tidak dikira aplikasinya rusak.
            AnimatedBuilder(
              animation: SoundFxService.instance,
              builder: (_, __) {
                final fx = SoundFxService.instance;
                final bad = <String>[
                  if (fx.failed('reverb')) 'gema',
                  if (fx.failed('virt')) 'surround',
                  if (fx.failed('bass')) 'bass',
                  if (fx.panUnsupported) 'putaran 8D',
                ];
                if (bad.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                  child: Text(
                    'HP ini menolak efek: ${bad.join(', ')}. Tempo dan nada tetap bekerja. Detail ada di Efek suara > Diagnostik.',
                    style: appearance.text(size: 14, color: _sub, height: 1.3),
                  ),
                );
              },
            ),
            const Divider(height: 1, color: Colors.white12),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pop(ctx),
                style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 18)),
                child: Text('Oke',
                    style: appearance.text(
                        size: 22, weight: FontWeight.w600, color: accent)),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  void _advanced() {
    if (!host.mounted) return;
    showModalBottomSheet<void>(
      context: host,
      backgroundColor: _bg,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _slider('Tempo', audioHandler.tempo,
                (v) => audioHandler.setTempoPitch(t: v)),
            _slider('Nada', audioHandler.pitch,
                (v) => audioHandler.setTempoPitch(p: v)),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => audioHandler.setSoundStyle(0),
                child: Text('Atur ulang',
                    style: appearance.text(
                        size: 15, weight: FontWeight.w700, color: Colors.white)),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _slider(String label, ValueNotifier<double> n, void Function(double) f) {
    return ValueListenableBuilder<double>(
      valueListenable: n,
      builder: (_, v, __) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(label,
                style: appearance.text(
                    size: 17, weight: FontWeight.w600, color: Colors.white)),
            Text('${v.toStringAsFixed(2)}x',
                style: appearance.text(size: 15, color: _sub)),
          ]),
          SliderTheme(
            data: const SliderThemeData(
              activeTrackColor: Colors.white,
              inactiveTrackColor: Colors.white24,
              thumbColor: Colors.white,
            ),
            child: Slider(
              value: v.clamp(0.5, 2.0).toDouble(),
              min: 0.5,
              max: 2.0,
              divisions: 30,
              onChanged: f,
            ),
          ),
        ],
      ),
    );
  }

  void _listenTogether() {
    if (!host.mounted) return;
    showModalBottomSheet<void>(
      context: host,
      isScrollControlled: true,
      backgroundColor: _bg,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => _ListenTogether(song: s, host: host),
    );
  }

  void _shareCard() {
    if (!host.mounted) return;
    showDialog<void>(
      context: host,
      builder: (_) => _ShareCardDialog(song: s),
    );
  }
}

class _Row extends StatelessWidget {
  final String title;
  final String? sub;
  final IconData icon;
  final VoidCallback onTap;
  const _Row({required this.title, this.sub, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 22, 16),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: appearance.text(size: 20, color: Colors.white)),
                if (sub != null) ...[
                  const SizedBox(height: 2),
                  Text(sub!,
                      style: appearance.text(
                          size: 16, color: _sub, height: 1.25)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Icon(icon, color: Colors.white, size: 28),
        ]),
      ),
    );
  }
}

// ── Dengar bersama ──────────────────────────────────────

class _ListenTogether extends StatefulWidget {
  final Song song;
  final BuildContext host;
  const _ListenTogether({required this.song, required this.host});

  @override
  State<_ListenTogether> createState() => _ListenTogetherState();
}

class _ListenTogetherState extends State<_ListenTogether> {
  final _ctl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  String get _code => 'JP:${widget.song.id}:${audioHandler.pos.inSeconds}';

  Future<void> _share() async {
    final s = widget.song;
    final t = audioHandler.pos.inSeconds;
    await Share.share(
        'Dengarkan bersamaku di Workfloow: ${s.title} - ${s.artist}\n'
        'Kode: $_code\n'
        'https://youtu.be/${s.id}?t=$t');
  }

  Future<void> _join() async {
    final raw = _ctl.text.trim();
    final m = RegExp(r'JP:([A-Za-z0-9_-]{11}):(\d+)').firstMatch(raw);
    String? id;
    var t = 0;
    if (m != null) {
      id = m.group(1);
      t = int.tryParse(m.group(2) ?? '') ?? 0;
    } else {
      final y = RegExp(r'(?:youtu\.be/|v=)([A-Za-z0-9_-]{11})').firstMatch(raw);
      id = y?.group(1);
      final tm = RegExp(r'[?&]t=(\d+)').firstMatch(raw);
      t = int.tryParse(tm?.group(1) ?? '') ?? 0;
    }
    if (id == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Kode tidak dikenali')));
      return;
    }
    setState(() => _busy = true);
    final song = await VideoService.songFromId(id);
    if (!mounted) return;
    if (song == null) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Lagu tidak ditemukan')));
      return;
    }
    Navigator.pop(context);
    await audioHandler.playSong(song, context: [song]);
    if (t > 0) await audioHandler.seek(Duration(seconds: t));
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, 0, 24, 16 + inset),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Dengar bersama',
              style: appearance.text(
                  size: 22, weight: FontWeight.w700, color: Colors.white)),
          const SizedBox(height: 6),
          Text(
              'Bagikan kode ini. Temanmu menempelkannya di sini dan lagu langsung diputar dari posisi yang sama. (Tidak tersambung langsung, jadi tiap orang mengontrol pemutarnya sendiri.)',
              style: appearance.text(size: 14, color: _sub, height: 1.4)),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: _tile, borderRadius: BorderRadius.circular(18)),
            child: SelectableText(_code,
                style: appearance.text(
                    size: 16, weight: FontWeight.w600, color: Colors.white)),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: FilledButton.tonal(
                onPressed: _share,
                child: const Text('Bagikan kode'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.tonal(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _code));
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Kode disalin')));
                },
                child: const Text('Salin'),
              ),
            ),
          ]),
          const SizedBox(height: 22),
          Text('Gabung dari kode teman',
              style: appearance.text(
                  size: 17, weight: FontWeight.w600, color: Colors.white)),
          const SizedBox(height: 8),
          TextField(
            controller: _ctl,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Tempel kode atau tautan YouTube',
              hintStyle: const TextStyle(color: _sub),
              filled: true,
              fillColor: _tile,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _busy ? null : _join,
              child: Text(_busy ? 'Memuat…' : 'Gabung'),
            ),
          ),
        ]),
      ),
    );
  }
}

// ── Kartu lagu ──────────────────────────────────────────

class _ShareCardDialog extends StatefulWidget {
  final Song song;
  const _ShareCardDialog({required this.song});

  @override
  State<_ShareCardDialog> createState() => _ShareCardDialogState();
}

class _ShareCardDialogState extends State<_ShareCardDialog> {
  final _key = GlobalKey();
  bool _busy = false;

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final b = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 3);
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/kartu_${widget.song.id}.png');
      await f.writeAsBytes(bd!.buffer.asUint8List());
      await Share.shareXFiles([XFile(f.path)],
          text: 'https://youtu.be/${widget.song.id}');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Gagal membuat kartu lagu')));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.song;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        RepaintBoundary(
          key: _key,
          child: Container(
            width: 300,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF5B3A1E), Color(0xFF1B1410)],
              ),
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: CachedNetworkImage(
                    imageUrl: s.thumbnail,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) =>
                        const ColoredBox(color: _tile),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(s.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: appearance.text(
                        size: 22, weight: FontWeight.w800, color: Colors.white)),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(s.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: appearance.text(size: 16, color: Colors.white70)),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Workfloow',
                    style: appearance.text(
                        size: 12,
                        weight: FontWeight.w700,
                        color: Colors.white54,
                        letterSpacing: 1.2)),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: _busy ? null : _share,
          icon: const Icon(Icons.share_rounded),
          label: Text(_busy ? 'Menyiapkan…' : 'Bagikan kartu'),
        ),
      ]),
    );
  }
}

// ── Playlist ────────────────────────────────────────────

/// Pilih playlist (atau buat baru) lalu tambahkan lagu ke sana.
void showPlaylistPicker(BuildContext context, Song song) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: _bg,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => _PlaylistPicker(song: song, host: context),
  );
}

class _PlaylistPicker extends StatelessWidget {
  final Song song;
  final BuildContext host;
  const _PlaylistPicker({required this.song, required this.host});

  void _snack(String m) {
    if (!host.mounted) return;
    ScaffoldMessenger.of(host)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _create(BuildContext context) async {
    final ctl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _bg,
        title: const Text('Playlist baru', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctl,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
              hintText: 'Nama playlist', hintStyle: TextStyle(color: _sub)),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, ctl.text.trim()),
              child: const Text('Buat')),
        ],
      ),
    );
    ctl.dispose();
    if (name == null || name.isEmpty) return;
    await Extras.createPlaylist(name);
    final ok = await Extras.addToPlaylist(name, song);
    _snack(ok ? 'Ditambahkan ke "$name"' : 'Sudah ada di "$name"');
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ValueListenableBuilder<Map<String, List<Song>>>(
        valueListenable: Extras.playlists,
        builder: (ctx, map, _) => ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: ListView(shrinkWrap: true, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text('Tambah ke playlist',
                  style: appearance.text(
                      size: 22, weight: FontWeight.w700, color: Colors.white)),
            ),
            ListTile(
              leading: const Icon(Icons.add_rounded, color: Colors.white),
              title: const Text('Playlist baru',
                  style: TextStyle(color: Colors.white, fontSize: 17)),
              onTap: () => _create(ctx),
            ),
            for (final e in map.entries)
              ListTile(
                leading:
                    const Icon(Icons.queue_music_rounded, color: Colors.white),
                title: Text(e.key,
                    style: const TextStyle(color: Colors.white, fontSize: 17)),
                subtitle: Text('${e.value.length} lagu',
                    style: const TextStyle(color: _sub)),
                onTap: () async {
                  final ok = await Extras.addToPlaylist(e.key, song);
                  _snack(ok
                      ? 'Ditambahkan ke "${e.key}"'
                      : 'Sudah ada di "${e.key}"');
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
          ]),
        ),
      ),
    );
  }
}

// ── Hasil pencarian (artis / album) ─────────────────────

class SearchResultsPage extends StatefulWidget {
  final String title;
  final String query;
  const SearchResultsPage({super.key, required this.title, required this.query});

  @override
  State<SearchResultsPage> createState() => _SearchResultsPageState();
}

class _SearchResultsPageState extends State<SearchResultsPage> {
  final _n = ValueNotifier<List<Song>>([]);
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    YtService().search(widget.query, max: 30).then((r) {
      if (!mounted) return;
      _n.value = r;
      setState(() => _loading = false);
    }).catchError((Object _) {
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  void dispose() {
    _n.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: C.bg,
        surfaceTintColor: Colors.transparent,
        title: Text(widget.title,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SongList(
              source: _n, empty: 'Tidak ada hasil.', bottomPad: 40),
    );
  }
}
