import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'app_settings.dart';
import 'chat_page.dart';
import 'extras_store.dart';
import 'playlist_share.dart';
import 'song.dart';
import 'store.dart';
import 'theme.dart';
import 'tools_page.dart';
import 'widgets.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  int _tab = settings.i('d_libChip'); // 0 semua, 1 disukai, 2 terakhir diputar

  static const _labels = ['Semua', 'Disukai', 'Terakhir'];
  bool _small = false;

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    // Ada jarak antara kedua batas supaya judul tidak berkedip.
    if (!_small && n.metrics.pixels > 60 && n.metrics.maxScrollExtent > 180) {
      setState(() => _small = true);
    } else if (_small && n.metrics.pixels <= 0) {
      setState(() => _small = false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AnimatedPadding(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.fromLTRB(
              24, top + (_small ? 8 : 30), 24, _small ? 6 : 12),
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            style: DefaultTextStyle.of(context).style.copyWith(
                fontSize: _small ? 22 : 36,
                fontWeight: FontWeight.w700,
                color: C.text,
                letterSpacing: -0.6),
            child: const Text('Pustaka'),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            itemCount: _labels.length,
            separatorBuilder: (_, __) => const SizedBox(width: 28),
            itemBuilder: (_, i) {
              final on = i == _tab;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _tab = i;
                  _small = false;
                }),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(_labels[i],
                        style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w500,
                            color: on ? C.text : C.muted)),
                    const SizedBox(height: 6),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      height: 3,
                      width: on ? 28 : 0,
                      decoration: BoxDecoration(
                        color: C.accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: switch (_tab) {
              1 => const SongList(
                  key: ValueKey('liked'),
                  source: _likedSource,
                  empty:
                      'Belum ada lagu yang disukai.\nKetuk ikon hati di pemutar.',
                ),
              2 => const SongList(
                  key: ValueKey('recent'),
                  source: _recentSource,
                  empty: 'Belum ada riwayat putar.',
                ),
              _ => _collection(),
            },
          ),
          ),
        ),
      ]),
    );
  }

  Widget _collection() {
    return ListView(
      key: const ValueKey('all'),
      padding: const EdgeInsets.only(top: 8, bottom: 200),
      children: [
        const SectionTitle('Koleksi'),
        AnimatedBuilder(
          animation: Listenable.merge([
            Store.liked,
            Store.recent,
            Extras.downloads,
          ]),
          builder: (_, __) => Column(children: [
            _row(Icons.favorite_rounded, 'Disukai',
                '${Store.liked.value.length} lagu', () => setState(() => _tab = 1)),
            _row(Icons.history_rounded, 'Terakhir diputar',
                '${Store.recent.value.length} lagu', () => setState(() => _tab = 2)),
            _row(
                Icons.download_done_rounded,
                'Diunduh',
                '${Extras.downloads.value.length} lagu (bisa diputar tanpa internet)',
                () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => SongListPage(
                          title: 'Diunduh',
                          source: Extras.downloads,
                          empty:
                              'Belum ada lagu yang diunduh.\nBuka menu titik tiga di pemutar lalu pilih Unduh.',
                        )))),
          ]),
        ),
        ValueListenableBuilder<List<Song>>(
          valueListenable: Extras.speedDial,
          builder: (ctx, dial, _) {
            if (dial.isEmpty) return const SizedBox.shrink();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SectionTitle('Speed dial'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Wrap(spacing: 12, runSpacing: 14, children: [
                  for (final s in dial)
                    GestureDetector(
                      onTap: () => playAndOpen(ctx, s, dial),
                      onLongPress: () => Extras.togglePin(s),
                      child: SizedBox(
                        width: 96,
                        child: Column(children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: SizedBox(
                              width: 96,
                              height: 96,
                              child: CachedNetworkImage(
                                imageUrl: s.thumbnail,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) =>
                                    const ColoredBox(color: C.muted),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(s.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 13, color: C.text)),
                        ]),
                      ),
                    ),
                ]),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Text('Tekan lama untuk melepas dari speed dial',
                    style: TextStyle(fontSize: 12, color: C.muted)),
              ),
            ]);
          },
        ),
        Builder(
            builder: (ctx) => _row(
                Icons.chat_bubble_rounded,
                'Chat',
                'Chat publik dan pribadi',
                () => Navigator.of(ctx).push(MaterialPageRoute<void>(
                    builder: (_) => const ChatHome())))),
        Builder(
            builder: (ctx) => _row(
                Icons.tune_rounded,
                'Fitur lainnya',
                'Unduhan, cadangan, dengar bareng',
                () => Navigator.of(ctx).push(MaterialPageRoute<void>(
                    builder: (_) => const ToolsPage())))),
        Builder(
            builder: (ctx) => _row(Icons.group_add_rounded,
                'Dengarkan bersama kawan', 'Masukkan kode playlist',
                () => joinByCode(ctx))),
        ValueListenableBuilder<Map<String, List<Song>>>(
          valueListenable: Extras.playlists,
          builder: (ctx, map, _) {
            if (map.isEmpty) return const SizedBox.shrink();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SectionTitle('Playlist'),
              for (final e in map.entries)
                _row(
                    Icons.queue_music_rounded,
                    e.key,
                    '${e.value.length} lagu',
                    () => Navigator.of(ctx).push(MaterialPageRoute<void>(
                        builder: (_) => _PlaylistPage(name: e.key)))),
            ]);
          },
        ),
      ],
    );
  }

  Widget _row(IconData icon, String title, String sub, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
        child: Row(children: [
          Icon(icon, color: C.text, size: 30),
          const SizedBox(width: 22),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(fontSize: 21, color: C.text)),
                const SizedBox(height: 2),
                Text(sub,
                    style: const TextStyle(fontSize: 14, color: C.muted)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: C.muted, size: 28),
        ]),
      ),
    );
  }
}

// ValueListenable statis supaya SongList bisa dibuat `const`.
const _likedSource = _StoreSource(true);
const _recentSource = _StoreSource(false);

class _StoreSource implements ValueListenable<List<Song>> {
  final bool liked;
  const _StoreSource(this.liked);

  ValueNotifier<List<Song>> get _n => liked ? Store.liked : Store.recent;

  @override
  List<Song> get value => _n.value;
  @override
  void addListener(VoidCallback listener) => _n.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => _n.removeListener(listener);
}

class SongList extends StatelessWidget {
  final ValueListenable<List<Song>> source;
  final String empty;
  final double bottomPad;
  const SongList({
    super.key,
    required this.source,
    required this.empty,
    this.bottomPad = 200,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<Song>>(
      valueListenable: source,
      builder: (ctx, songs, _) {
        if (songs.isEmpty) {
          return Center(
            child: Text(empty,
                textAlign: TextAlign.center,
                style: const TextStyle(color: C.muted, fontSize: 15, height: 1.6)),
          );
        }
        return ListView.builder(
          padding: EdgeInsets.only(top: 8, bottom: bottomPad),
          itemCount: songs.length,
          itemBuilder: (_, i) => SongTile(
            song: songs[i],
            onTap: () => playAndOpen(ctx, songs[i], songs),
          ),
        );
      },
    );
  }
}

/// Halaman penuh berisi daftar lagu (dipakai dari tab Kamu).
class SongListPage extends StatelessWidget {
  final String title;
  final ValueListenable<List<Song>> source;
  final String empty;
  const SongListPage(
      {super.key, required this.title, required this.source, required this.empty});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: C.bg,
        surfaceTintColor: Colors.transparent,
        title: Text(title,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
      ),
      body: SongList(source: source, empty: empty, bottomPad: 40),
    );
  }
}

/// Sumber daftar lagu siap pakai untuk halaman lain.
ValueListenable<List<Song>> get likedSource => Store.liked;
ValueListenable<List<Song>> get recentSource => Store.recent;

/// Isi satu playlist buatan sendiri.
class _PlaylistPage extends StatelessWidget {
  final String name;
  const _PlaylistPage({required this.name});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: C.bg,
        surfaceTintColor: Colors.transparent,
        title: Text(name,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'Bagikan kode',
            icon: const Icon(Icons.share_rounded),
            onPressed: () => shareCode(context, name),
          ),
          IconButton(
            tooltip: 'Hapus playlist',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: () async {
              await Extras.deletePlaylist(name);
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
      body: ValueListenableBuilder<Map<String, List<Song>>>(
        valueListenable: Extras.playlists,
        builder: (ctx, map, _) {
          final songs = map[name] ?? const <Song>[];
          if (songs.isEmpty) {
            return const Center(
              child: Text(
                  'Playlist masih kosong.\nTambahkan lewat menu titik tiga di pemutar.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: C.muted, fontSize: 15, height: 1.6)),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.only(top: 8, bottom: 40),
            itemCount: songs.length,
            itemBuilder: (_, i) => Dismissible(
              key: ValueKey('${name}_${songs[i].id}'),
              direction: DismissDirection.endToStart,
              background: const ColoredBox(
                color: Color(0x55FF4444),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: EdgeInsets.only(right: 24),
                    child: Icon(Icons.delete_rounded, color: Colors.white),
                  ),
                ),
              ),
              onDismissed: (_) => Extras.removeFromPlaylist(name, songs[i].id),
              child: SongTile(
                song: songs[i],
                onTap: () => playAndOpen(ctx, songs[i], songs),
              ),
            ),
          );
        },
      ),
    );
  }
}
