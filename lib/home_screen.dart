import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_settings.dart';
import 'audio_handler.dart';
import 'lyrics_service.dart';
import 'song.dart';
import 'store.dart';
import 'theme.dart';
import 'username.dart';
import 'widgets.dart';
import 'yt_service.dart';

enum _Kind { wide, square, list }

/// Satu baris rekomendasi di beranda (judul + hasil pencarian).
class _Sec {
  final String key;
  final String title;
  final String query;
  final _Kind kind;
  const _Sec(this.key, this.title, this.query, this.kind);
}

String get _year => '${DateTime.now().year}';

/// Skala ukuran beranda dari pengaturan (Tampilan > Ukuran beranda).
double get _tS => settings.i('d_hTitle').clamp(50, 130) / 100.0;
double get _cS => settings.i('d_hCard').clamp(50, 130) / 100.0;
double get _lS => settings.i('d_hList').clamp(50, 130) / 100.0;

/// Daftar baris tetap, urutannya mirip beranda Spotify: yang sedang ramai
/// dulu, lalu per suasana dan genre. Tiap baris baru dimuat saat
/// digulir ke sana (hemat kuota dan cepat tampil).
List<_Sec> _fixedSections() => [
      const _Sec('hits', 'Lagi ramai', 'top hits musik Indonesia', _Kind.wide),
      const _Sec('new', 'Rilis terbaru',
          'lagu baru Indonesia rilis terbaru', _Kind.list),
      _Sec('tiktok', 'Viral di TikTok', 'lagu viral tiktok $_year',
          _Kind.square),
      const _Sec('galau', 'Teman galau', 'lagu galau indonesia', _Kind.wide),
      const _Sec('pop', 'Pop Indonesia', 'pop indonesia terbaik', _Kind.square),
      const _Sec('chill', 'Buat santai', 'lofi chill playlist', _Kind.wide),
      const _Sec('dangdut', 'Dangdut & koplo', 'dangdut koplo terbaru',
          _Kind.list),
      const _Sec('indie', 'Indie senja', 'indie indonesia senja', _Kind.square),
      const _Sec('poppunk', 'Pop punk & rock', 'pop punk rock hits',
          _Kind.wide),
      const _Sec('global', 'Hits dunia', 'top global hits english',
          _Kind.square),
      const _Sec('hiphop', 'Hip hop', 'hip hop indonesia terbaru', _Kind.list),
      const _Sec('kpop', 'K-Pop', 'kpop hits terbaru', _Kind.wide),
      const _Sec('akustik', 'Akustik santai', 'akustik cover indonesia',
          _Kind.square),
      const _Sec('focus', 'Fokus & belajar', 'lofi study focus music',
          _Kind.wide),
      const _Sec('jazz', 'Jazz kafe', 'jazz cafe music', _Kind.square),
      const _Sec('gym', 'Semangat olahraga', 'workout gym motivation music',
          _Kind.list),
      const _Sec('nostalgia', 'Nostalgia 2000-an',
          'lagu nostalgia 2000an indonesia', _Kind.wide),
      const _Sec('sleep', 'Pengantar tidur', 'lagu pengantar tidur piano',
          _Kind.square),
    ];

/// Memuat + menyimpan hasil tiap baris (memori + disk 6 jam).
class _Feed {
  static final _mem = <String, Future<List<Song>>>{};
  static DateTime _noDiskBefore = DateTime.fromMillisecondsSinceEpoch(0);
  static const _ttl = Duration(hours: 6);

  static Future<List<Song>> load(_Sec s) {
    return _mem[s.key] ??= _fetch(s).then((l) {
      if (l.isEmpty) _mem.remove(s.key); // coba lagi nanti
      return l;
    });
  }

  static void reset() {
    _mem.clear();
    _noDiskBefore = DateTime.now();
  }

  static Future<List<Song>> _fetch(_Sec s) async {
    SharedPreferences? p;
    try {
      p = await SharedPreferences.getInstance();
    } catch (_) {}
    final k = 'feed_${s.key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_')}';
    if (p != null) {
      try {
        final raw = p.getString(k);
        final at = DateTime.fromMillisecondsSinceEpoch(p.getInt('${k}_ts') ?? 0);
        if (raw != null &&
            raw.isNotEmpty &&
            DateTime.now().difference(at) < _ttl &&
            at.isAfter(_noDiskBefore)) {
          final l = Song.decodeList(raw);
          if (l.isNotEmpty) return l;
        }
      } catch (_) {}
    }
    final list = await YtService().feed(s.query);
    if (list.isNotEmpty && p != null) {
      try {
        await p.setString(k, Song.encodeList(list));
        await p.setInt('${k}_ts', DateTime.now().millisecondsSinceEpoch);
      } catch (_) {}
    }
    return list;
  }
}

/// Dipanggil saat splash supaya beberapa baris pertama sudah jalan
/// sebelum beranda tampil.
void preloadHome() {
  for (final s in _fixedSections().take(3)) {
    _Feed.load(s);
  }
}

void resetHomeFeed() => _Feed.reset();

/// Tombol acak di beranda: putar campuran dari baris-baris teratas.
Future<void> playShuffleFeed(BuildContext context) async {
  final lists = await Future.wait(_fixedSections().take(4).map(_Feed.load));
  final all = <Song>[];
  final seen = <String>{};
  for (final s in lists.expand((l) => l)) {
    if (seen.add(s.id)) all.add(s);
  }
  if (all.isEmpty) return;
  audioHandler.shuffle.value = true;
  all.shuffle();
  if (!context.mounted) return;
  playAndOpen(context, all.first, all);
}

class HomeScreen extends StatefulWidget {
  final VoidCallback onAbout;
  const HomeScreen({super.key, required this.onAbout});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<_Sec> _sections = const [];
  List<Song> _quick = const [];

  @override
  void initState() {
    super.initState();
    _build();
  }

  /// Susun beranda: putar cepat + baris "untukmu" dari riwayat + baris tetap.
  void _build() {
    final recent = Store.recent.value;
    final liked = Store.liked.value;

    final seen = <String>{};
    final quick = <Song>[];
    for (final s in [...recent, ...liked]) {
      if (seen.add(s.id)) quick.add(s);
      if (quick.length >= 6) break;
    }

    // Artis yang sering didengar -> "Lebih banyak dari ...".
    final personal = <_Sec>[];
    final artists = <String>{};
    for (final s in recent) {
      final (artist, _) = LyricsService.guess(s);
      final a = artist.trim();
      if (a.length < 2 || a.toLowerCase() == 'unknown') continue;
      if (!artists.add(a.toLowerCase())) continue;
      personal.add(_Sec('artist_${a.toLowerCase()}', 'Lebih banyak dari $a',
          '$a lagu terbaik', personal.length.isEven ? _Kind.wide : _Kind.square));
      if (personal.length >= 3) break;
    }
    if (recent.isNotEmpty) {
      final (artist, title) = LyricsService.guess(recent.first);
      if (title.isNotEmpty) {
        personal.insert(
            0,
            _Sec('mirip_${recent.first.id}', 'Mirip "$title"',
                '$artist $title mix lagu serupa', _Kind.list));
      }
    }

    _quick = quick;
    _sections = [...personal, ..._fixedSections()];
  }

  Future<void> _refresh() async {
    resetHomeFeed();
    setState(_build);
    await Future<void>.delayed(const Duration(milliseconds: 600));
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 11) return 'Selamat pagi';
    if (h < 15) return 'Selamat siang';
    if (h < 18) return 'Selamat sore';
    return 'Selamat malam';
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final secs = _sections;
    final hasQuick = _quick.length >= 2;

    // Ukuran beranda bisa diubah langsung dari pengaturan, jadi daftar
    // dibangun ulang tiap pengaturan berubah (data feed tetap dari cache).
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) => Scaffold(
        body: RefreshIndicator(
          color: C.accent,
          backgroundColor: C.raised,
          onRefresh: _refresh,
          child: ListView.builder(
            padding: EdgeInsets.only(top: top + 14, bottom: 200),
            itemCount: 2 + secs.length,
            itemBuilder: (ctx, i) {
              if (i == 0) return _header();
              if (i == 1) {
                return hasQuick ? _quickGrid(ctx) : const SizedBox.shrink();
              }
              final s = secs[i - 2];
              return _SectionView(
                  key: ValueKey(s.key), sec: s, retryOnEmpty: i == 2);
            },
          ),
        ),
      ),
    );
  }

  Widget _header() => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_greeting(),
                    style: TextStyle(fontSize: 14 * _tS, color: C.muted)),
                ValueListenableBuilder<String>(
                  valueListenable: username,
                  builder: (_, name, __) => Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 28 * _tS,
                          fontWeight: FontWeight.w800,
                          color: C.text,
                          letterSpacing: -0.5)),
                ),
              ],
            ),
          ),
        ]),
      );

  /// Kisi "putar cepat" di atas, seperti Spotify: lagu yang baru
  /// diputar / disukai, sekali ketuk langsung putar.
  Widget _quickGrid(BuildContext ctx) {
    final cs = _cS;
    final cover = 52 * cs;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12 + 10 * cs, 20, 0),
      child: GridView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10 * (0.6 + 0.4 * cs),
          mainAxisExtent: cover,
        ),
        children: [
          for (final s in _quick)
            Material(
              color: C.card,
              borderRadius: BorderRadius.circular(14 * (0.6 + 0.4 * cs)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => playAndOpen(ctx, s, _quick),
                child: Row(children: [
                  Cover(s.thumbnail, size: cover, radius: 0),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(s.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13.5 * cs,
                            height: 1.2,
                            fontWeight: FontWeight.w600,
                            color: C.text)),
                  ),
                  const SizedBox(width: 8),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

/// Satu baris rekomendasi: dimuat sendiri saat pertama tampil.
class _SectionView extends StatelessWidget {
  final _Sec sec;
  final bool retryOnEmpty;
  const _SectionView({super.key, required this.sec, this.retryOnEmpty = false});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Song>>(
      future: _Feed.load(sec),
      builder: (ctx, snap) {
        if (snap.connectionState != ConnectionState.done) return _skeleton();
        final songs = snap.data ?? const <Song>[];
        if (songs.isEmpty) {
          return retryOnEmpty ? _error(ctx) : const SizedBox.shrink();
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SectionTitle(sec.title,
              scale: _tS,
              onAction: () => playAndOpen(ctx, songs.first, songs)),
          switch (sec.kind) {
            _Kind.wide => _wideRow(ctx, songs),
            _Kind.square => _squareRow(ctx, songs),
            _Kind.list => Column(children: [
                for (final s in songs.take(5))
                  SongTile(
                      song: s,
                      scale: _lS,
                      onTap: () => playAndOpen(ctx, s, songs)),
              ]),
          },
        ]);
      },
    );
  }

  Widget _skeleton() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(sec.title, scale: _tS),
          SizedBox(
            height: 150 * _cS,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 24),
              children: [
                for (var i = 0; i < 3; i++)
                  Container(
                    width: 150 * _cS,
                    margin: const EdgeInsets.only(right: 14),
                    decoration: BoxDecoration(
                      color: C.card,
                      borderRadius: BorderRadius.circular(22 * _cS),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );

  Widget _error(BuildContext ctx) => Padding(
        padding: const EdgeInsets.only(top: 80, left: 32, right: 32),
        child: Column(children: [
          const Text('Belum bisa memuat lagu.\nPeriksa koneksi internet kamu.',
              textAlign: TextAlign.center,
              style: TextStyle(color: C.muted, fontSize: 15, height: 1.5)),
          const SizedBox(height: 12),
          const Text('Tarik ke bawah untuk mencoba lagi',
              style: TextStyle(color: C.muted, fontSize: 13)),
        ]),
      );

  Widget _wideRow(BuildContext ctx, List<Song> songs) {
    final cs = _cS;
    final width = 232.0 * cs;
    return SizedBox(
      height: width * 0.58 + 26 + 52 * cs,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        itemCount: songs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (c, i) => SongCard(
          song: songs[i],
          width: width,
          scale: cs,
          onTap: () => playAndOpen(c, songs[i], songs),
        ),
      ),
    );
  }

  Widget _squareRow(BuildContext ctx, List<Song> songs) {
    final cs = _cS;
    final size = 160.0 * cs;
    return SizedBox(
      height: size + 28 + 34 * cs,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        itemCount: songs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (c, i) => GestureDetector(
          onTap: () => playAndOpen(c, songs[i], songs),
          child: SizedBox(
            width: size,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Cover(songs[i].thumbnail, size: size, radius: 22 * cs),
                const SizedBox(height: 10),
                Text(songs[i].title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15 * cs,
                        fontWeight: FontWeight.w600,
                        color: C.text)),
                Text(songs[i].artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13 * cs, color: C.muted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
