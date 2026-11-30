import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'audio_handler.dart';
import 'mini_player.dart';
import 'song.dart';
import 'song_menu.dart';
import 'theme.dart';
import 'widgets.dart';
import 'ytm_search.dart';

/// Ketuk satu hasil: lagu / video / episode diputar, sisanya (album, artis,
/// playlist, podcast, profil) membuka halaman detailnya.
/// [siblings] = daftar tempat hasil itu berada, dipakai sebagai antrean.
void openYtmItem(BuildContext context, YtmItem it,
    [List<YtmItem> siblings = const []]) {
  if (it.playable) {
    final song = it.toSong();
    if (song == null) return;
    final queue = <Song>[];
    for (final s in siblings) {
      final x = s.playable ? s.toSong() : null;
      if (x != null) queue.add(x);
    }
    playAndOpen(context, song, queue.isEmpty ? [song] : queue);
    return;
  }
  if (it.browseId == null) return;
  Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => DetailScreen(item: it)));
}

/// Putar seluruh isi album / playlist / artis tanpa membuka halamannya.
Future<void> playYtmCollection(BuildContext context, YtmItem it,
    {bool shuffle = false}) async {
  final id = it.browseId;
  if (id == null) return;
  final messenger = ScaffoldMessenger.of(context);
  final page = await YtmSearch.browse(id, seed: it);
  if (!context.mounted) return;
  final songs = <Song>[];
  for (final t in page?.tracks ?? const <YtmItem>[]) {
    final s = t.toSong();
    if (s != null) songs.add(s);
  }
  if (songs.isEmpty) {
    messenger.showSnackBar(
        const SnackBar(content: Text('Tidak ada lagu yang bisa diputar')));
    return;
  }
  if (shuffle) {
    audioHandler.shuffle.value = true;
    songs.shuffle();
  }
  playAndOpen(context, songs.first, songs);
}

/// Menu titik tiga di hasil pencarian.
void showYtmItemMenu(BuildContext context, YtmItem it) {
  if (it.playable) {
    final s = it.toSong();
    if (s != null) showSongMenu(context, s);
    return;
  }
  final canPlay = it.kind != YtmKind.profile;
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: C.surface,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 8),
        ListTile(
          leading: Cover(it.thumb,
              size: 48,
              radius: (it.kind == YtmKind.artist || it.kind == YtmKind.profile)
                  ? 24
                  : 12),
          title: Text(it.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: C.text, fontSize: 17, fontWeight: FontWeight.w600)),
          subtitle: it.subtitle.isEmpty
              ? null
              : Text(it.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: C.muted)),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.open_in_new_rounded, color: C.text),
          title: const Text('Buka', style: TextStyle(color: C.text)),
          onTap: () {
            Navigator.pop(ctx);
            openYtmItem(context, it);
          },
        ),
        if (canPlay)
          ListTile(
            leading: const Icon(Icons.play_arrow_rounded, color: C.text),
            title: const Text('Putar semua', style: TextStyle(color: C.text)),
            onTap: () {
              Navigator.pop(ctx);
              playYtmCollection(context, it);
            },
          ),
        if (canPlay)
          ListTile(
            leading: const Icon(Icons.shuffle_rounded, color: C.text),
            title: const Text('Acak', style: TextStyle(color: C.text)),
            onTap: () {
              Navigator.pop(ctx);
              playYtmCollection(context, it, shuffle: true);
            },
          ),
        const SizedBox(height: 8),
      ]),
    ),
  );
}

/// Halaman detail album / playlist / artis / podcast / profil.
class DetailScreen extends StatefulWidget {
  final YtmItem item;
  const DetailScreen({super.key, required this.item});

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  YtmPage? _page;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final id = widget.item.browseId;
    final p = id == null
        ? null
        : await YtmSearch.browse(id, seed: widget.item);
    if (!mounted) return;
    setState(() {
      _page = p;
      _loading = false;
    });
  }

  List<Song> _songs() {
    final out = <Song>[];
    for (final t in _page?.tracks ?? const <YtmItem>[]) {
      final s = t.toSong();
      if (s != null) out.add(s);
    }
    return out;
  }

  void _play({bool shuffle = false}) {
    final songs = _songs();
    if (songs.isEmpty) return;
    if (shuffle) {
      audioHandler.shuffle.value = true;
      songs.shuffle();
    }
    playAndOpen(context, songs.first, songs);
  }

  bool get _round =>
      widget.item.kind == YtmKind.artist || widget.item.kind == YtmKind.profile;

  Widget _body() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.only(top: 60),
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    }
    final page = _page;
    if (page == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(28, 40, 28, 0),
        child: Column(children: [
          const Text('Tidak bisa memuat halaman ini',
              textAlign: TextAlign.center,
              style: TextStyle(color: C.muted, fontSize: 15)),
          if (YtmSearch.lastError != null) ...[
            const SizedBox(height: 8),
            Text(YtmSearch.lastError!,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: C.muted, fontSize: 11)),
          ],
          const SizedBox(height: 16),
          TextButton(onPressed: _load, child: const Text('Coba lagi')),
        ]),
      );
    }
    if (page.tracks.isEmpty && page.sections.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 48),
        child: Center(
          child: Text('Tidak ada isi yang bisa ditampilkan',
              style: TextStyle(color: C.muted, fontSize: 15)),
        ),
      );
    }
    final songs = _songs();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (songs.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
          child: Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _play,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Putar'),
                style: FilledButton.styleFrom(
                  backgroundColor: C.accent,
                  foregroundColor: C.onAccent,
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _play(shuffle: true),
                icon: const Icon(Icons.shuffle_rounded),
                label: const Text('Acak'),
                style: FilledButton.styleFrom(
                  backgroundColor: C.raised,
                  foregroundColor: C.text,
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                ),
              ),
            ),
          ]),
        ),
        for (final s in songs)
          SongTile(song: s, onTap: () => playAndOpen(context, s, songs)),
      ],
      for (final sec in page.sections) _carousel(sec),
    ]);
  }

  Widget _carousel(YtmSection sec) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (sec.title.isNotEmpty) SectionTitle(sec.title, scale: 0.8),
      SizedBox(
        height: 216,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          itemCount: sec.items.length,
          separatorBuilder: (_, __) => const SizedBox(width: 14),
          itemBuilder: (ctx, i) {
            final x = sec.items[i];
            final round =
                x.kind == YtmKind.artist || x.kind == YtmKind.profile;
            return GestureDetector(
              onTap: () => openYtmItem(ctx, x, sec.items),
              child: SizedBox(
                width: 150,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Cover(x.thumb, size: 150, radius: round ? 75 : 18),
                    const SizedBox(height: 8),
                    Text(x.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: C.text)),
                    if (x.subtitle.isNotEmpty)
                      Text(x.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              const TextStyle(fontSize: 13, color: C.muted)),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final page = _page;
    final title = (page != null && page.title.isNotEmpty) ? page.title : it.title;
    final thumb = (page != null && page.thumb.isNotEmpty) ? page.thumb : it.thumb;
    final sub = page?.subtitle ?? '';
    final meta = page?.meta ?? '';
    final bottom = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      body: StreamBuilder<MediaItem?>(
        stream: audioHandler.mediaItem,
        initialData: audioHandler.mediaItem.value,
        builder: (context, snap) {
          final hasSong = snap.data != null;
          return Stack(children: [
            Positioned.fill(
              child: SafeArea(
                bottom: false,
                child: ListView(
                  padding: EdgeInsets.only(bottom: hasSong ? 110 + bottom : 40),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                        child: IconButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(Icons.arrow_back_rounded,
                              color: C.text),
                        ),
                      ),
                    ),
                    Center(
                        child: Cover(thumb,
                            size: 220, radius: _round ? 110 : 26)),
                    const SizedBox(height: 18),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Text(title,
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              color: C.text,
                              letterSpacing: -0.3)),
                    ),
                    if (sub.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(28, 6, 28, 0),
                        child: Text(sub,
                            textAlign: TextAlign.center,
                            style:
                                const TextStyle(fontSize: 14, color: C.muted)),
                      ),
                    if (meta.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(28, 2, 28, 0),
                        child: Text(meta,
                            textAlign: TextAlign.center,
                            style:
                                const TextStyle(fontSize: 13, color: C.muted)),
                      ),
                    _body(),
                  ],
                ),
              ),
            ),
            if (hasSong)
              Positioned(
                left: 12,
                right: 12,
                bottom: bottom + 8,
                height: 64,
                child: const MiniPlayer(),
              ),
          ]);
        },
      ),
    );
  }
}
