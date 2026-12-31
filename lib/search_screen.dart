import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'audio_handler.dart';
import 'cover_color.dart';
import 'detail_screen.dart';
import 'extras_store.dart';
import 'song.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';
import 'yt_service.dart';
import 'ytm_search.dart';

const _glass = Color(0x24FFFFFF);
const _glassOn = Color(0x4DFFFFFF);
const _glassLine = Color(0x1FFFFFFF);

/// Urutan bagian pada hasil "Semua" dan urutan chip filter.
const _order = [
  YtmKind.song,
  YtmKind.video,
  YtmKind.album,
  YtmKind.artist,
  YtmKind.playlist,
  YtmKind.podcast,
  YtmKind.episode,
  YtmKind.profile,
];

String _label(YtmKind k) {
  switch (k) {
    case YtmKind.song:
      return 'Lagu';
    case YtmKind.video:
      return 'Video';
    case YtmKind.album:
      return 'Album';
    case YtmKind.artist:
      return 'Artis';
    case YtmKind.playlist:
      return 'Playlist';
    case YtmKind.podcast:
      return 'Podcast';
    case YtmKind.episode:
      return 'Episode';
    case YtmKind.profile:
      return 'Profil';
  }
}

class SearchScreen extends StatefulWidget {
  /// Dipanggil saat tombol kembali ditekan di halaman awal pencarian
  /// (mis. pindah ke Beranda).
  final VoidCallback? onBack;
  const SearchScreen({super.key, this.onBack});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  Timer? _deb;
  int _sugTick = 0;
  List<String> _sugs = const [];
  bool _typing = false;

  /// false = YouTube, true = lagu terunduh di perangkat.
  bool _device = false;

  String _query = '';
  bool _searched = false;
  bool _loading = false;
  YtmResults? _all;
  YtmKind? _filter; // null = Semua
  final _byKind = <YtmKind, List<YtmItem>>{};
  final _kindLoading = <YtmKind>{};

  Color? _tone;
  String? _toneFor;
  StreamSubscription<MediaItem?>? _mediaSub;

  static const _genres = [
    'Pop',
    'Dangdut',
    'Hip Hop',
    'Rock',
    'Indie',
    'Santai',
    'Semangat',
    'Galau',
    'Akustik',
    'K-Pop',
    'Jazz',
    'Koplo',
    'Fokus',
    'Tidur',
  ];
  final _next = <YtmKind, String?>{}; // penanda halaman berikutnya
  final _moreLoading = <YtmKind>{};
  int _searchGen = 0;
  Future<void> _allDone = Future.value();
  /// Terisi = bawah daftar Lagu diisi radio YouTube Music dari lagu ini.
  String? _radioFrom;
  final _usedSeeds = <String>{}; // lagu yang radionya sudah diambil

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'''[\s\-_.,:;!?()\[\]"']+'''), ' ')
      .trim();

  /// Artis yang jelas dimaksud: hasil teratas berjudul persis seperti yang
  /// dicari, atau nama artisnya ikut diketik. Kata umum ("pop") tidak disaring.
  String? _anchorFor(String q, List<YtmItem> songs) {
    if (songs.isEmpty) return null;
    final first = songs.first;
    final artist = _norm(first.artist.split(RegExp(r',|&| dan ')).first);
    if (artist.isEmpty) return null;
    final query = _norm(q);
    final exact = _norm(first.title) == query;
    final named = ' $query '.contains(' $artist ');
    return exact || named ? artist : null;
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (mounted) setState(() {});
    });
    _mediaSub = audioHandler.mediaItem.listen(_updateTone);
    _updateTone(audioHandler.mediaItem.value);
  }

  @override
  void dispose() {
    _deb?.cancel();
    _mediaSub?.cancel();
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Warna latar atas mengikuti sampul lagu yang sedang diputar.
  Future<void> _updateTone(MediaItem? item) async {
    final url = item?.artUri?.toString();
    if (url == null || url == _toneFor) return;
    _toneFor = url;
    final c = await CoverColor.tone(url);
    if (!mounted || _toneFor != url) return;
    if (c != null) setState(() => _tone = c);
  }

  // ── Aksi ────────────────────────────────────────────────

  Future<void> _search(String q) async {
    q = q.trim();
    if (q.isEmpty) return;
    _focus.unfocus();
    _deb?.cancel();
    Store.addHistory(q);
    final gen = ++_searchGen;
    setState(() {
      _typing = false;
      _sugs = const [];
      _query = q;
      _searched = true;
      _loading = true;
      _filter = null;
      _all = null;
      _byKind.clear();
      _kindLoading.clear();
      _next.clear();
      _moreLoading.clear();
      _radioFrom = null;
      _usedSeeds.clear();
    });
    _allDone = _loadAll(q, gen);
    // Langsung tampilkan daftar Lagu (seperti chip "Lagu" dipilih).
    await _pick(YtmKind.song);
  }

  Future<void> _loadAll(String q, int gen) async {
    var res = await YtmSearch.searchAll(q);
    if (!mounted || gen != _searchGen) return;
    if (res == null || res.isEmpty) {
      // Cadangan: pencarian video biasa (hanya lagu).
      final songs = await YtService().search(q);
      if (!mounted || gen != _searchGen) return;
      if (songs.isNotEmpty) res = YtmResults.songsOnly(songs);
    }
    setState(() {
      _all = res;
      _loading = false;
    });
  }

  Future<void> _pick(YtmKind? k) async {
    setState(() => _filter = k);
    if (k == null || _byKind.containsKey(k) || _kindLoading.contains(k)) {
      return;
    }
    final q = _query;
    final gen = _searchGen;
    setState(() => _kindLoading.add(k));
    final r = await YtmSearch.searchPage(q, k);
    if (!mounted || gen != _searchGen) return;
    var items = r?.items ?? const <YtmItem>[];
    if (items.isEmpty) {
      await _allDone;
      if (!mounted || gen != _searchGen) return;
      items = _all?.of(k) ?? const <YtmItem>[];
    }
    var next = r?.next;
    final anchor = k == YtmKind.song ? _anchorFor(q, items) : null;
    final seed = anchor == null ? null : items.first.videoId;
    if (seed != null) {
      final (songs, token) = await YtmSearch.radio(seed);
      if (!mounted || gen != _searchGen) return;
      // Radio gagal: biarkan hasil pencarian apa adanya.
      if (songs.isNotEmpty) {
        // Atas: lagu yang dicari / dari artisnya. Bawah: lanjutan radio.
        final head = items
            .where((e) => ' ${_norm(e.artist)} '.contains(' $anchor '))
            .toList();
        final seen = {for (final e in head) e.videoId};
        items = [
          ...head,
          ...songs.where((e) => seen.add(e.id)).map(YtmItem.fromSong),
        ];
        next = token;
        _radioFrom = seed;
        _usedSeeds.add(seed);
      }
    }
    setState(() {
      _byKind[k] = items;
      _next[k] = next;
      _kindLoading.remove(k);
    });
  }

  /// Muat halaman berikutnya saat daftar digulir mendekati bawah.
  Future<void> _more(YtmKind k) async {
    var token = _next[k];
    // Tab Lagu tidak pernah habis; jenis lain berhenti di halaman terakhir.
    final endless = k == YtmKind.song;
    if (_moreLoading.contains(k) || (token == null && !endless)) return;
    // Halaman habis: sambung dengan radio dari lagu paling bawah.
    String? newSeed;
    if (token == null) {
      for (final e in (_byKind[k] ?? const <YtmItem>[]).reversed) {
        final id = e.videoId;
        if (id != null && !_usedSeeds.contains(id)) {
          newSeed = id;
          break;
        }
      }
      if (newSeed == null) return;
    }
    final gen = _searchGen;
    setState(() => _moreLoading.add(k));
    List<YtmItem>? page; // null = gagal jaringan
    String? next;
    final seed = k == YtmKind.song ? (newSeed ?? _radioFrom) : null;
    if (seed != null) {
      final (songs, t) = await YtmSearch.radio(seed, token: token);
      if (songs.isNotEmpty) page = songs.map(YtmItem.fromSong).toList();
      next = t;
    } else {
      final r = await YtmSearch.searchPage(_query, k, token: token);
      page = r?.items;
      next = r?.next;
    }
    if (!mounted || gen != _searchGen) return;
    final got = page;
    final used = newSeed;
    setState(() {
      _moreLoading.remove(k);
      if (got == null) return; // dicoba lagi saat digulir
      if (used != null) {
        _radioFrom = used;
        _usedSeeds.add(used);
      }
      final old = _byKind[k] ?? const <YtmItem>[];
      final seen = {for (final e in old) e.videoId ?? e.browseId};
      final fresh =
          got.where((e) => seen.add(e.videoId ?? e.browseId)).toList();
      _byKind[k] = [...old, ...fresh];
      _next[k] = fresh.isEmpty ? null : next;
    });
  }

  void _onChanged(String v) {
    setState(() => _typing = true);
    _deb?.cancel();
    if (_device) return;
    if (v.trim().isEmpty) {
      setState(() => _sugs = const []);
      return;
    }
    _deb = Timer(const Duration(milliseconds: 220), () async {
      final tick = ++_sugTick;
      final r = await YtService().suggest(v);
      if (!mounted || tick != _sugTick) return;
      setState(() => _sugs = r);
    });
  }

  void _setText(String s) {
    _ctrl.text = s;
    _ctrl.selection = TextSelection.collapsed(offset: s.length);
  }

  /// Kembali ke halaman awal pencarian (hasil dibuang).
  void _reset() {
    _deb?.cancel();
    _ctrl.clear();
    setState(() {
      _typing = false;
      _sugs = const [];
      _all = null;
      _searched = false;
      _loading = false;
      _filter = null;
      _byKind.clear();
      _kindLoading.clear();
      _next.clear();
      _moreLoading.clear();
      _searchGen++;
    });
  }

  void _back() {
    if (_searched && !_device) {
      _reset();
      return;
    }
    if (_focus.hasFocus) {
      _focus.unfocus();
      return;
    }
    widget.onBack?.call();
  }

  void _clearText() {
    _reset();
    _focus.requestFocus();
  }

  // ── Tampilan ────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final showSugs = !_device &&
        _typing &&
        _ctrl.text.trim().isNotEmpty &&
        _sugs.isNotEmpty;
    final top = _tone == null
        ? C.bg
        : HSLColor.fromColor(_tone!).withLightness(0.26).toColor();

    return Scaffold(
      backgroundColor: C.bg,
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 600),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [top, C.bg],
            stops: const [0.0, 0.5],
          ),
        ),
        // Material transparan: supaya efek sentuh (ink) tampil di atas gradien.
        child: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            bottom: false,
            child: Column(children: [
              _searchBar(),
              if (!_searched || _device)
                _tabs()
              else if (!showSugs)
                _chips(),
              Expanded(child: _body(showSugs)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _searchBar() {
    final hasText = _ctrl.text.isNotEmpty;
    return Container(
      height: 58,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: _glass,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: _glassLine),
      ),
      child: Row(children: [
        IconButton(
          onPressed: _back,
          icon: const Icon(Icons.arrow_back_rounded, color: C.text),
        ),
        if (!hasText && !_searched)
          const Padding(
            padding: EdgeInsets.only(right: 10),
            child: Icon(Icons.search_rounded, color: C.muted, size: 24),
          ),
        // Key wajib: ikon cari di kiri hilang begitu ada teks, sehingga daftar
        // anak Row berubah. Tanpa key, Flutter membuat ulang TextField (fokus
        // lepas, keyboard menutup) tepat setelah huruf pertama diketik.
        Expanded(
          key: const ValueKey('search_field'),
          child: TextField(
            controller: _ctrl,
            focusNode: _focus,
            textInputAction: TextInputAction.search,
            onSubmitted: (v) {
              if (_device) {
                _focus.unfocus();
              } else {
                _search(v);
              }
            },
            onChanged: _onChanged,
            cursorColor: C.accent,
            style: const TextStyle(color: C.text, fontSize: 18),
            decoration: const InputDecoration(
              border: InputBorder.none,
              isDense: true,
              contentPadding: EdgeInsets.zero,
              hintText: 'Cari lagu, album, artis…',
              hintStyle: TextStyle(color: C.muted, fontSize: 18),
            ),
          ),
        ),
        if (hasText)
          IconButton(
            onPressed: _clearText,
            icon: const Icon(Icons.close_rounded, color: C.muted),
          )
        else
          const SizedBox(width: 12),
      ]),
    );
  }

  /// Pilihan sumber: YouTube / Perangkat.
  Widget _tabs() {
    Widget tab(String text, bool on, VoidCallback tap) => Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: tap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? _glassOn : Colors.transparent,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Text(text,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: on ? C.text : C.muted)),
            ),
          ),
        );
    return Container(
      height: 48,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _glass,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: _glassLine),
      ),
      child: Row(children: [
        tab('YouTube', !_device, () => setState(() => _device = false)),
        tab('Perangkat', _device, () => setState(() => _device = true)),
      ]),
    );
  }

  /// Chip filter jenis hasil.
  Widget _chips() {
    Widget chip(String text, bool on, VoidCallback tap) => Padding(
          padding: const EdgeInsets.only(right: 10),
          child: Material(
            color: on ? _glassOn : _glass,
            shape: const StadiumBorder(),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: tap,
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 22),
                alignment: Alignment.center,
                child: Text(text,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                        color: on ? C.text : C.muted)),
              ),
            ),
          ),
        );
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(left: 16, right: 6),
        children: [
          chip('Semua', _filter == null, () => _pick(null)),
          for (final k in _order) chip(_label(k), _filter == k, () => _pick(k)),
        ],
      ),
    );
  }

  Widget _body(bool showSugs) {
    if (_device) return _deviceBody();
    if (showSugs) return _suggestions();
    if (_searched) return _resultsBody();
    return _landing();
  }

  // ── Saran & riwayat ─────────────────────────────────────

  Widget _sugRow(String text, {IconData icon = Icons.search_rounded, VoidCallback? onRemove}) {
    return InkWell(
      onTap: () {
        _setText(text);
        _search(text);
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 8, 4),
        child: Row(children: [
          Icon(icon, color: C.muted, size: 22),
          const SizedBox(width: 16),
          Expanded(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17, color: C.text)),
          ),
          if (onRemove != null)
            IconButton(
              tooltip: 'Hapus dari riwayat',
              onPressed: onRemove,
              icon: const Icon(Icons.close_rounded, color: C.muted, size: 20),
            ),
          IconButton(
            tooltip: 'Isi ke kolom cari',
            onPressed: () {
              _setText(text);
              _onChanged(text);
              _focus.requestFocus();
            },
            icon: const Icon(Icons.north_west_rounded,
                color: C.muted, size: 20),
          ),
        ]),
      ),
    );
  }

  Widget _suggestions() {
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 200),
      itemCount: _sugs.length,
      itemBuilder: (_, i) => _sugRow(_sugs[i]),
    );
  }

  // ── Halaman awal ────────────────────────────────────────

  Widget _landing() {
    return ListView(
      padding: const EdgeInsets.only(bottom: 200),
      children: [
        if (_focus.hasFocus && _ctrl.text.isEmpty)
          ValueListenableBuilder<List<String>>(
            valueListenable: Store.history,
            builder: (_, h, __) => Column(children: [
              for (final q in h)
                _sugRow(q,
                    icon: Icons.history_rounded,
                    onRemove: () => Store.removeHistory(q)),
            ]),
          ),
        ValueListenableBuilder<List<Song>>(
          valueListenable: Store.recent,
          builder: (ctx, recent, _) {
            final top = Store.topSongs(6);
            final artists = Store.topArtists(10);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (recent.isNotEmpty) ...[
                  const SectionTitle('Terakhir diputar'),
                  _recentRow(ctx, recent),
                ],
                if (top.isNotEmpty) ...[
                  const SectionTitle('Paling sering diputar'),
                  for (var i = 0; i < top.length; i++) _rankTile(ctx, top, i),
                ],
                if (artists.isNotEmpty) ...[
                  const SectionTitle('Artis favorit'),
                  _artistRow(artists),
                ],
              ],
            );
          },
        ),
        const SectionTitle('Jelajahi semua'),
        _genreGrid(),
      ],
    );
  }

  Widget _recentRow(BuildContext ctx, List<Song> recent) {
    return SizedBox(
      height: 232,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        itemCount: recent.length,
        separatorBuilder: (_, __) => const SizedBox(width: 16),
        itemBuilder: (_, i) => GestureDetector(
          onTap: () => playAndOpen(ctx, recent[i], recent),
          child: SizedBox(
            width: 168,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Cover(recent[i].thumbnail, size: 168, radius: 26),
                const SizedBox(height: 10),
                Text(recent[i].title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: C.text)),
                Text(recent[i].artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, color: C.muted)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _rankTile(BuildContext ctx, List<Song> list, int i) {
    final s = list[i];
    return InkWell(
      onTap: () => playAndOpen(ctx, s, list),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 7, 24, 7),
        child: Row(children: [
          SizedBox(
            width: 32,
            child: Text('${i + 1}',
                style: const TextStyle(fontSize: 18, color: C.muted)),
          ),
          Cover(s.thumbnail, size: 64, radius: 12),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, color: C.text)),
                const SizedBox(height: 2),
                Text(s.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, color: C.muted)),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  Widget _artistRow(List<(String, String, int)> artists) {
    return SizedBox(
      height: 142,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        itemCount: artists.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (_, i) {
          final (name, thumb, _) = artists[i];
          return GestureDetector(
            onTap: () {
              _setText(name);
              _search(name);
            },
            child: SizedBox(
              width: 96,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Cover(thumb, size: 96, radius: 48),
                  const SizedBox(height: 8),
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: C.text)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _genreGrid() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 2.3,
        children: [
          for (final g in _genres)
            Material(
              color: C.card,
              borderRadius: BorderRadius.circular(26),
              child: InkWell(
                borderRadius: BorderRadius.circular(26),
                onTap: () {
                  _setText(g);
                  _search('$g musik');
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(g,
                        style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w500,
                            color: C.text)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── Hasil pencarian ─────────────────────────────────────

  Widget _spinner() => const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      );

  Widget _message(String text, [String? why]) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: C.muted, fontSize: 15)),
          if (why != null && why.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(why,
                textAlign: TextAlign.center,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: C.muted, fontSize: 11)),
          ],
        ]),
      ),
    );
  }

  Widget _tile(YtmItem it, List<YtmItem> group) => _ResultTile(
        item: it,
        onTap: () => _open(it, group),
        onMore: () => showYtmItemMenu(context, it),
      );

  /// Lagu / video dari pencarian dilanjutkan radio; sisanya seperti biasa.
  void _open(YtmItem it, List<YtmItem> group) {
    final song = it.toSong();
    if (song != null &&
        (it.kind == YtmKind.song || it.kind == YtmKind.video)) {
      audioHandler.playWithRadio(song);
      openPlayer(context);
      return;
    }
    openYtmItem(context, it, group);
  }

  Widget _resultsBody() {
    final why = YtmSearch.lastError ?? YtService().lastSearchError;
    final k = _filter;
    if (k == null) {
      if (_loading) return _spinner();
      final all = _all;
      if (all == null || all.isEmpty) {
        return _message('Tidak ada hasil untuk "$_query"', why);
      }
      final children = <Widget>[];
      final main = all.top;
      if (main != null) {
        final group = [main, ...all.topExtras];
        children.add(const SectionTitle('Hasil teratas'));
        for (final it in group) {
          children.add(_tile(it, group));
        }
      }
      for (final kind in _order) {
        final list = all.of(kind);
        if (list.isEmpty) continue;
        children.add(SectionTitle(_label(kind)));
        for (final it in list) {
          children.add(_tile(it, list));
        }
      }
      return ListView(
        padding: const EdgeInsets.only(bottom: 200),
        children: children,
      );
    }
    if (_kindLoading.contains(k) && !_byKind.containsKey(k)) return _spinner();
    final items = _byKind[k] ?? const <YtmItem>[];
    if (items.isEmpty) {
      return _message('Tidak ada ${_label(k).toLowerCase()} untuk "$_query"');
    }
    final loadingMore = _moreLoading.contains(k);
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 600) {
          _more(k);
        }
        return false;
      },
      child: ListView.builder(
        key: ValueKey('$_searchGen-$k'),
        padding: const EdgeInsets.only(bottom: 200),
        itemCount: items.length + (loadingMore ? 1 : 0),
        itemBuilder: (_, i) => i < items.length
            ? _tile(items[i], items)
            : SizedBox(height: 56, child: _spinner()),
      ),
    );
  }

  // ── Perangkat (lagu terunduh) ───────────────────────────

  Widget _deviceBody() {
    return ValueListenableBuilder<List<Song>>(
      valueListenable: Extras.downloads,
      builder: (ctx, list, _) {
        if (list.isEmpty) {
          return _message(
              'Belum ada lagu di perangkat.\nUnduh lagu lewat menu titik tiga supaya muncul di sini dan bisa diputar tanpa internet.');
        }
        final q = _ctrl.text.trim().toLowerCase();
        final shown = q.isEmpty
            ? list
            : list
                .where((s) =>
                    s.title.toLowerCase().contains(q) ||
                    s.artist.toLowerCase().contains(q))
                .toList();
        if (shown.isEmpty) {
          return _message('Tidak ada lagu "${_ctrl.text.trim()}" di perangkat');
        }
        return ListView(
          padding: const EdgeInsets.only(bottom: 200),
          children: [
            SectionTitle(q.isEmpty ? 'Lagu di perangkat' : 'Lagu'),
            for (final s in shown)
              SongTile(song: s, onTap: () => playAndOpen(ctx, s, shown)),
          ],
        );
      },
    );
  }
}

/// Satu baris hasil: gambar, judul, subjudul, dan tombol titik tiga.
class _ResultTile extends StatelessWidget {
  final YtmItem item;
  final VoidCallback onTap;
  final VoidCallback onMore;
  const _ResultTile({
    required this.item,
    required this.onTap,
    required this.onMore,
  });

  Widget _thumb() {
    final video = item.kind == YtmKind.video;
    final w = video ? 100.0 : 56.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(video ? 10 : 14),
      child: SizedBox(
        width: w,
        height: 56,
        child: CachedNetworkImage(
          imageUrl: item.thumb,
          fit: BoxFit.cover,
          fadeInDuration: const Duration(milliseconds: 150),
          placeholder: (_, __) => const ColoredBox(color: C.raised),
          errorWidget: (_, __, ___) => const ColoredBox(
            color: C.raised,
            child: Icon(Icons.music_note_rounded, color: C.muted),
          ),
        ),
      ),
    );
  }

  Widget _badge() => Container(
        width: 16,
        height: 16,
        margin: const EdgeInsets.only(right: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: C.muted,
          borderRadius: BorderRadius.circular(4),
        ),
        child: const Text('E',
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: C.bg,
                height: 1)),
      );

  Widget _row(bool current) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 7, 6, 7),
        child: Row(children: [
          _thumb(),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w500,
                        color: current ? C.accent : C.text)),
                if (item.subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Row(children: [
                    if (item.videoId != null)
                      ValueListenableBuilder<List<Song>>(
                        valueListenable: Store.liked,
                        builder: (_, __, ___) => Store.isLiked(item.videoId!)
                            ? const Padding(
                                padding: EdgeInsets.only(right: 6),
                                child: Icon(Icons.favorite_rounded,
                                    size: 16, color: C.muted),
                              )
                            : const SizedBox.shrink(),
                      ),
                    if (item.explicit) _badge(),
                    Flexible(
                      child: Text(item.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              const TextStyle(fontSize: 14, color: C.muted)),
                    ),
                  ]),
                ],
              ],
            ),
          ),
          IconButton(
            onPressed: onMore,
            icon: const Icon(Icons.more_vert_rounded, color: C.text),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!item.playable) return _row(false);
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      initialData: audioHandler.mediaItem.value,
      builder: (context, snap) => _row(snap.data?.id == item.videoId),
    );
  }
}
