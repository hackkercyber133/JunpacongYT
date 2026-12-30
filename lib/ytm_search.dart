import 'dart:convert';
import 'package:http/http.dart' as http;
import 'song.dart';

/// Jenis hasil pencarian YouTube Music.
enum YtmKind { song, video, album, artist, playlist, podcast, episode, profile }

/// Satu hasil (lagu, video, album, artis, playlist, podcast, episode, profil).
class YtmItem {
  final YtmKind kind;
  final String title;

  /// Teks kedua yang sudah siap tampil, mis. "Guns N' Roses • 5:55".
  final String subtitle;
  final String thumb;

  /// Ada untuk lagu / video / episode (bisa diputar).
  final String? videoId;

  /// Ada untuk album / artis / playlist / podcast / profil (bisa dibuka).
  final String? browseId;
  final String artist;
  final Duration duration;
  final bool explicit;

  const YtmItem({
    required this.kind,
    required this.title,
    this.subtitle = '',
    this.thumb = '',
    this.videoId,
    this.browseId,
    this.artist = '',
    this.duration = Duration.zero,
    this.explicit = false,
  });

  bool get playable =>
      videoId != null &&
      (kind == YtmKind.song ||
          kind == YtmKind.video ||
          kind == YtmKind.episode);

  factory YtmItem.fromSong(Song s) => YtmItem(
        kind: YtmKind.song,
        title: s.title,
        subtitle: s.duration > Duration.zero
            ? '${s.artist} • ${_fmt(s.duration)}'
            : s.artist,
        thumb: s.thumbnail,
        videoId: s.id,
        artist: s.artist,
        duration: s.duration,
      );

  Song? toSong() {
    final id = videoId;
    if (id == null) return null;
    return Song(
      id: id,
      title: title,
      artist: artist.isEmpty ? 'Unknown' : artist,
      thumbnail: ytmResize(thumb, 544),
      duration: duration,
    );
  }
}

/// Hasil pencarian "Semua": hasil teratas + satu daftar per jenis.
class YtmResults {
  final YtmItem? top;
  final List<YtmItem> topExtras;
  final Map<YtmKind, List<YtmItem>> sections;
  const YtmResults(this.top, this.topExtras, this.sections);

  List<YtmItem> of(YtmKind k) => sections[k] ?? const <YtmItem>[];

  bool get isEmpty => top == null && sections.values.every((l) => l.isEmpty);

  factory YtmResults.songsOnly(List<Song> songs) => YtmResults(
        null,
        const [],
        {YtmKind.song: songs.map(YtmItem.fromSong).toList()},
      );
}

/// Satu potongan hasil pencarian + penanda halaman berikutnya.
class YtmPageOfItems {
  final List<YtmItem> items;
  final String? next;
  const YtmPageOfItems(this.items, this.next);
}

/// Halaman detail album / playlist / artis / podcast / profil.
class YtmPage {
  final String title;
  final String subtitle;
  final String meta;
  final String thumb;
  final List<YtmItem> tracks;
  final List<YtmSection> sections;
  const YtmPage({
    required this.title,
    this.subtitle = '',
    this.meta = '',
    this.thumb = '',
    this.tracks = const [],
    this.sections = const [],
  });
}

class YtmSection {
  final String title;
  final List<YtmItem> items;
  const YtmSection(this.title, this.items);
}

/// Ganti ukuran gambar googleusercontent (=w60-h60 -> =w544-h544).
String ytmResize(String url, int px) {
  if (!(url.contains('googleusercontent.com') || url.contains('ggpht.com'))) {
    return url;
  }
  final wh = RegExp(r'=w\d+-h\d+');
  if (wh.hasMatch(url)) return url.replaceFirst(wh, '=w$px-h$px');
  final s = RegExp(r'=s\d+');
  if (s.hasMatch(url)) return url.replaceFirst(s, '=s$px');
  return url;
}

String _fmt(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

// ── Pembantu JSON ─────────────────────────────────────────

dynamic _dig(dynamic n, List<Object> path) {
  var cur = n;
  for (final p in path) {
    if (cur is Map && p is String) {
      cur = cur[p];
    } else if (cur is List && p is int) {
      cur = (p >= 0 && p < cur.length) ? cur[p] : null;
    } else {
      return null;
    }
  }
  return cur;
}

Map? _m(dynamic v) => v is Map ? v : null;

String _runs(dynamic runs) => runs is List
    ? runs.map((e) => e is Map ? '${e['text'] ?? ''}' : '').join()
    : '';

/// Cari nilai pertama untuk [key] di seluruh JSON (urut dokumen).
dynamic _find(dynamic n, String key) {
  if (n is Map) {
    if (n.containsKey(key)) return n[key];
    for (final v in n.values) {
      final r = _find(v, key);
      if (r != null) return r;
    }
  } else if (n is List) {
    for (final v in n) {
      final r = _find(v, key);
      if (r != null) return r;
    }
  }
  return null;
}

Duration _clock(String s) {
  var sec = 0;
  for (final p in s.split(':')) {
    sec = sec * 60 + (int.tryParse(p.trim()) ?? 0);
  }
  return Duration(seconds: sec);
}

bool _isClock(String s) => RegExp(r'^\d{1,2}(:\d{2}){1,2}$').hasMatch(s.trim());

bool _isCount(String s) => RegExp(
        r'\b(plays?|views?|likes?|subscribers?|songs?|episodes?)\b',
        caseSensitive: false)
    .hasMatch(s);

const _labels = {
  'song',
  'video',
  'album',
  'single',
  'ep',
  'artist',
  'playlist',
  'podcast',
  'episode',
  'profile',
};

/// Pecah deretan "runs" subjudul pada pemisah " • ".
List<List<Map>> _segments(List runs) {
  final segs = <List<Map>>[];
  var cur = <Map>[];
  for (final r in runs) {
    if (r is! Map) continue;
    final t = '${r['text'] ?? ''}';
    if (t.trim() == '•') {
      if (cur.isNotEmpty) segs.add(cur);
      cur = <Map>[];
    } else {
      cur.add(r);
    }
  }
  if (cur.isNotEmpty) segs.add(cur);
  return segs;
}

String _segText(List<Map> seg) => seg.map((r) => '${r['text'] ?? ''}').join();

bool _isArtistRun(Map run) {
  final b = _m(_m(run['navigationEndpoint'])?['browseEndpoint']);
  final id = b?['browseId'];
  final pt = _dig(b, [
    'browseEndpointContextSupportedConfigs',
    'browseEndpointContextMusicConfig',
    'pageType',
  ]);
  return (id is String && id.startsWith('UC')) ||
      pt == 'MUSIC_PAGE_TYPE_ARTIST' ||
      pt == 'MUSIC_PAGE_TYPE_LIBRARY_ARTIST' ||
      pt == 'MUSIC_PAGE_TYPE_USER_CHANNEL';
}

YtmKind? _kindOfPage(String pt) {
  switch (pt) {
    case 'MUSIC_PAGE_TYPE_ALBUM':
    case 'MUSIC_PAGE_TYPE_AUDIOBOOK':
      return YtmKind.album;
    case 'MUSIC_PAGE_TYPE_ARTIST':
    case 'MUSIC_PAGE_TYPE_LIBRARY_ARTIST':
      return YtmKind.artist;
    case 'MUSIC_PAGE_TYPE_PLAYLIST':
      return YtmKind.playlist;
    case 'MUSIC_PAGE_TYPE_USER_CHANNEL':
      return YtmKind.profile;
    case 'MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE':
      return YtmKind.podcast;
    case 'MUSIC_PAGE_TYPE_NON_MUSIC_AUDIO_TRACK_PAGE':
      return YtmKind.episode;
  }
  return null;
}

YtmKind? _kindOfBrowseId(String id) {
  if (id.startsWith('MPRE')) return YtmKind.album;
  if (id.startsWith('MPLAUC') || id.startsWith('UC')) return YtmKind.artist;
  if (id.startsWith('VL')) return YtmKind.playlist;
  if (id.startsWith('MPSP')) return YtmKind.podcast;
  if (id.startsWith('MPED')) return YtmKind.episode;
  return null;
}

bool _hasExplicit(dynamic badges) =>
    badges != null && jsonEncode(badges).contains('MUSIC_EXPLICIT_BADGE');

String _bestThumb(dynamic thumbs, String? fallback) {
  if (thumbs is List && thumbs.isNotEmpty) {
    final last = thumbs.last;
    final u = last is Map ? last['url'] : null;
    if (u is String && u.isNotEmpty) return u;
  }
  return fallback ?? '';
}

/// Bentuk satu hasil dari potongan-potongan JSON-nya.
YtmItem? _mk({
  required String title,
  required List subRuns,
  dynamic thumbs,
  Map? nav,
  Map? playNav,
  String? videoIdHint,
  bool explicit = false,
  Duration? fixed,
  String? fallbackArtist,
  String? fallbackThumb,
  bool episodeHint = false,
}) {
  if (title.trim().isEmpty) return null;

  final browse = _m(nav?['browseEndpoint']);
  final watch = _m(nav?['watchEndpoint']) ?? _m(playNav?['watchEndpoint']);
  final browseId = browse?['browseId'] as String?;
  final pageType = _dig(browse, [
    'browseEndpointContextSupportedConfigs',
    'browseEndpointContextMusicConfig',
    'pageType',
  ]) as String?;
  final vtype = _dig(watch, [
    'watchEndpointMusicSupportedConfigs',
    'watchEndpointMusicConfig',
    'musicVideoType',
  ]) as String?;
  final videoId = (watch?['videoId'] ?? videoIdHint) as String?;

  // ── Jenis ──
  YtmKind? kind;
  if (vtype == 'MUSIC_VIDEO_TYPE_PODCAST_EPISODE') kind = YtmKind.episode;
  if (kind == null && pageType != null) kind = _kindOfPage(pageType);
  if (kind == null && browseId != null) kind = _kindOfBrowseId(browseId);
  if (kind == null && videoId != null) {
    kind = (vtype == 'MUSIC_VIDEO_TYPE_OMV' || vtype == 'MUSIC_VIDEO_TYPE_UGC')
        ? YtmKind.video
        : YtmKind.song;
  }
  if (kind == null) return null;
  if (episodeHint && videoId != null && kind != YtmKind.episode) {
    kind = YtmKind.episode;
  }
  final needsVideo = kind == YtmKind.song ||
      kind == YtmKind.video ||
      kind == YtmKind.episode;
  if (needsVideo && videoId == null) return null;
  if (!needsVideo && browseId == null) return null;

  // ── Subjudul ──
  final segs = _segments(subRuns);
  String label = '';
  if (segs.isNotEmpty) {
    final first = _segText(segs.first).trim();
    if (segs.first.length == 1 && _labels.contains(first.toLowerCase())) {
      label = first;
      segs.removeAt(0);
    }
  }
  final texts = [for (final s in segs) _segText(s).trim()];
  final linked = <String>[
    for (final s in segs)
      for (final r in s)
        if (_isArtistRun(r)) '${r['text'] ?? ''}',
  ];
  String firstPlain() {
    for (final t in texts) {
      if (t.isNotEmpty && !_isClock(t) && !_isCount(t)) return t;
    }
    return '';
  }

  final clockText = texts.lastWhere(_isClock, orElse: () => '');
  final dur = (fixed != null && fixed > Duration.zero)
      ? fixed
      : (clockText.isNotEmpty ? _clock(clockText) : Duration.zero);
  final durText = dur > Duration.zero ? _fmt(dur) : '';

  String artist;
  if (linked.isNotEmpty) {
    artist = linked.join(', ');
  } else if (fallbackArtist != null && fallbackArtist.isNotEmpty) {
    artist = fallbackArtist;
  } else {
    artist = firstPlain();
  }

  String sub;
  switch (kind) {
    case YtmKind.song:
      sub = [artist, durText].where((e) => e.isNotEmpty).join(' • ');
      break;
    case YtmKind.video:
      final views = texts.firstWhere(
          (t) => t.toLowerCase().contains('view'),
          orElse: () => '');
      sub = [artist, views, durText].where((e) => e.isNotEmpty).join(' • ');
      break;
    case YtmKind.album:
      final year = texts.lastWhere(
          (t) => RegExp(r'^\d{4}$').hasMatch(t),
          orElse: () => '');
      final tag = (label.isNotEmpty && label.toLowerCase() != 'album')
          ? label
          : '';
      sub = [tag, artist, year].where((e) => e.isNotEmpty).join(' • ');
      if (sub.isEmpty) sub = texts.join(' • ');
      break;
    case YtmKind.episode:
      sub = texts.join(' • ');
      artist = texts.length >= 2 ? texts.last : artist;
      break;
    case YtmKind.playlist:
    case YtmKind.podcast:
      sub = texts.join(' • ');
      break;
    case YtmKind.artist:
    case YtmKind.profile:
      sub = '';
      artist = title;
      break;
  }

  var thumb = _bestThumb(thumbs, fallbackThumb);
  if (thumb.isEmpty && videoId != null) {
    thumb = 'https://img.youtube.com/vi/$videoId/mqdefault.jpg';
  }
  thumb = ytmResize(thumb, 256);

  return YtmItem(
    kind: kind,
    title: title,
    subtitle: sub,
    thumb: thumb,
    videoId: needsVideo ? videoId : null,
    browseId: needsVideo ? null : browseId,
    artist: artist,
    duration: dur,
    explicit: explicit,
  );
}

/// Baris daftar (musicResponsiveListItemRenderer): hasil cari + lagu di
/// halaman album / playlist / artis.
YtmItem? _listItem(Map r, {String? fallbackArtist, String? fallbackThumb}) {
  final cols = r['flexColumns'];
  List runsOf(int i) {
    final t = _dig(cols, [
      i,
      'musicResponsiveListItemFlexColumnRenderer',
      'text',
      'runs',
    ]);
    return t is List ? t : const [];
  }

  final fixedRuns = _dig(r, [
    'fixedColumns',
    0,
    'musicResponsiveListItemFixedColumnRenderer',
    'text',
    'runs',
  ]);
  return _mk(
    title: _runs(runsOf(0)),
    subRuns: runsOf(1),
    thumbs: _dig(r, [
      'thumbnail',
      'musicThumbnailRenderer',
      'thumbnail',
      'thumbnails',
    ]),
    nav: _m(r['navigationEndpoint']),
    playNav: _m(_dig(r, [
      'overlay',
      'musicItemThumbnailOverlayRenderer',
      'content',
      'musicPlayButtonRenderer',
      'playNavigationEndpoint',
    ])),
    videoIdHint: _dig(r, ['playlistItemData', 'videoId']) as String?,
    explicit: _hasExplicit(r['badges']),
    fixed: fixedRuns is List ? _clock(_runs(fixedRuns)) : null,
    fallbackArtist: fallbackArtist,
    fallbackThumb: fallbackThumb,
  );
}

/// Kartu carousel (musicTwoRowItemRenderer): album / single / video / artis.
YtmItem? _twoRow(Map r, {String? fallbackArtist}) => _mk(
      title: _runs(_dig(r, ['title', 'runs'])),
      subRuns: (_dig(r, ['subtitle', 'runs']) as List?) ?? const [],
      thumbs: _dig(r, [
        'thumbnailRenderer',
        'musicThumbnailRenderer',
        'thumbnail',
        'thumbnails',
      ]),
      nav: _m(r['navigationEndpoint']),
      explicit: _hasExplicit(r['subtitleBadges']),
      fallbackArtist: fallbackArtist,
    );

/// Baris episode podcast (musicMultiRowListItemRenderer).
YtmItem? _multiRow(Map r, {String? fallbackThumb}) => _mk(
      title: _runs(_dig(r, ['title', 'runs'])),
      subRuns: (_dig(r, ['subtitle', 'runs']) as List?) ?? const [],
      thumbs: _dig(r, [
        'thumbnail',
        'musicThumbnailRenderer',
        'thumbnail',
        'thumbnails',
      ]),
      nav: _m(r['onTap']),
      fallbackThumb: fallbackThumb,
      episodeHint: true,
    );

YtmItem? _entry(Map c, {String? fallbackArtist, String? fallbackThumb}) {
  final a = _m(c['musicResponsiveListItemRenderer']);
  if (a != null) {
    return _listItem(a,
        fallbackArtist: fallbackArtist, fallbackThumb: fallbackThumb);
  }
  final b = _m(c['musicTwoRowItemRenderer']);
  if (b != null) return _twoRow(b, fallbackArtist: fallbackArtist);
  final d = _m(c['musicMultiRowListItemRenderer']);
  if (d != null) return _multiRow(d, fallbackThumb: fallbackThumb);
  return null;
}

/// Klien pencarian & penjelajahan YouTube Music (endpoint InnerTube
/// WEB_REMIX, sama dengan yang dipakai situs music.youtube.com).
/// Tanpa kunci API berbayar dan tanpa kuota.
class YtmSearch {
  static final _http = http.Client();

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/138.0.0.0 Safari/537.36';

  // Parameter filter jenis hasil (sama dengan yang dipakai situsnya).
  static const _filters = <YtmKind, String>{
    YtmKind.song: 'EgWKAQIIAWoMEA4QChADEAQQCRAF',
    YtmKind.video: 'EgWKAQIQAWoMEA4QChADEAQQCRAF',
    YtmKind.album: 'EgWKAQIYAWoMEA4QChADEAQQCRAF',
    YtmKind.artist: 'EgWKAQIgAWoMEA4QChADEAQQCRAF',
    YtmKind.playlist: 'Eg-KAQwIABAAGAAgACgBMABqChAEEAMQCRAFEAo%3D',
    YtmKind.profile: 'EgWKAQJYAWoMEA4QChADEAQQCRAF',
    YtmKind.podcast: 'EgWKAQJQAWoMEA4QChADEAQQCRAF',
    YtmKind.episode: 'EgWKAQJIAWoMEA4QChADEAQQCRAF',
  };

  /// Alasan kegagalan terakhir (untuk ditampilkan kalau hasil kosong).
  static String? lastError;

  static String get _version {
    final d = DateTime.now().toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '1.${d.year}${two(d.month)}${two(d.day)}.01.00';
  }

  static Future<dynamic> _post(String endpoint, Map<String, dynamic> extra,
      {String? token}) async {
    final errors = <String>[];
    // Percobaan 1 tanpa kunci, percobaan 2 dengan kunci web YouTube Music.
    final page = token == null
        ? ''
        : '&ctoken=${Uri.encodeQueryComponent(token)}'
            '&continuation=${Uri.encodeQueryComponent(token)}&type=next';
    for (final key in const [
      '',
      '&key=AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30',
    ]) {
      try {
        final uri = Uri.parse(
            'https://music.youtube.com/youtubei/v1/$endpoint?prettyPrint=false$key$page');
        final ver = _version;
        final r = await _http
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'User-Agent': _ua,
                'Origin': 'https://music.youtube.com',
                'Referer': 'https://music.youtube.com/',
                'X-Youtube-Client-Name': '67',
                'X-Youtube-Client-Version': ver,
                'Accept-Language': 'en-US,en;q=0.9',
                'Cookie': 'SOCS=CAI',
              },
              body: jsonEncode({
                'context': {
                  'client': {
                    'clientName': 'WEB_REMIX',
                    'clientVersion': ver,
                    'hl': 'en',
                    'gl': 'ID',
                  },
                },
                ...extra,
              }),
            )
            .timeout(const Duration(seconds: 15));
        if (r.statusCode != 200) {
          errors.add('$endpoint: HTTP ${r.statusCode}');
          continue;
        }
        lastError = null;
        return jsonDecode(utf8.decode(r.bodyBytes));
      } catch (e) {
        errors.add('$endpoint: $e');
      }
    }
    lastError = errors.join(' | ');
    return null;
  }

  /// Pencarian "Semua". null = gagal terhubung.
  static Future<YtmResults?> searchAll(String q) async {
    final d = await _post('search', {'query': q});
    if (d == null) return null;
    return _parseSearch(d);
  }

  /// Pencarian satu jenis saja (chip Lagu / Video / Album / ...).
  /// null = gagal terhubung.
  static Future<List<YtmItem>?> searchKind(String q, YtmKind kind) async {
    final d = await _post('search', {'query': q, 'params': _filters[kind]});
    if (d == null) return null;
    final res = _parseSearch(d);
    return [
      if (res.top != null && res.top!.kind == kind) res.top!,
      ...res.of(kind),
    ];
  }

  /// Satu halaman hasil untuk satu jenis. Halaman pertama: [token] kosong.
  /// Halaman berikutnya: isi [token] dari halaman sebelumnya.
  /// null = gagal terhubung.
  static Future<YtmPageOfItems?> searchPage(String q, YtmKind kind,
      {String? token}) async {
    final d = await _post(
      'search',
      {'query': q, 'params': _filters[kind]},
      token: token,
    );
    if (d == null) return null;

    final items = <YtmItem>[];
    String? next;
    void take(List contents) {
      for (final c in contents) {
        if (c is! Map) continue;
        final t = _dig(c, [
          'continuationItemRenderer',
          'continuationEndpoint',
          'continuationCommand',
          'token',
        ]);
        if (t is String) next = t;
        final it = _entry(c);
        if (it != null && it.kind == kind) items.add(it);
      }
    }

    void visit(dynamic n) {
      if (n is Map) {
        for (final e in n.entries) {
          final k = '${e.key}';
          final v = e.value;
          if ((k == 'musicShelfRenderer' || k == 'musicShelfContinuation') &&
              v is Map) {
            take(v['contents'] as List? ?? const []);
            final t = _dig(v,
                ['continuations', 0, 'nextContinuationData', 'continuation']);
            if (t is String) next = t;
            continue;
          }
          if (k == 'appendContinuationItemsAction' && v is Map) {
            take(v['continuationItems'] as List? ?? const []);
            continue;
          }
          visit(v);
        }
      } else if (n is List) {
        for (final c in n) {
          visit(c);
        }
      }
    }

    visit(d);
    return YtmPageOfItems(items, next);
  }

  /// Radio YouTube Music: daftar "Berikutnya" untuk [videoId], urutannya sama
  /// dengan yang dipakai situs music.youtube.com. Kosong = gagal.
  static Future<(List<Song>, String?)> radio(String videoId,
      {String? token}) async {
    final d = await _post(
      'next',
      {
        'videoId': videoId,
        'playlistId': 'RDAMVM$videoId',
        'isAudioOnly': true,
        'enablePersistentPlaylistPanel': true,
        'tunerSettingValue': 'AUTOMIX_SETTING_NORMAL',
      },
      token: token,
    );
    if (d == null) return (<Song>[], null);
    final panel = _find(d, 'playlistPanelRenderer') ??
        _find(d, 'playlistPanelContinuation');
    if (panel is! Map) return (<Song>[], null);

    final out = <Song>[];
    for (final c in (panel['contents'] as List? ?? const [])) {
      if (c is! Map) continue;
      final v = _m(c['playlistPanelVideoRenderer']) ??
          _m(_dig(c, [
            'playlistPanelVideoWrapperRenderer',
            'primaryRenderer',
            'playlistPanelVideoRenderer',
          ]));
      final id = v?['videoId'];
      if (v == null || id is! String) continue;
      final title = _runs(_dig(v, ['title', 'runs']));
      if (title.isEmpty) continue;
      final segs =
          _segments((_dig(v, ['longBylineText', 'runs']) as List?) ?? const []);
      final artist = segs.isEmpty ? '' : _segText(segs.first).trim();
      final thumb =
          _bestThumb(_dig(v, ['thumbnail', 'thumbnails']), null);
      out.add(Song(
        id: id,
        title: title,
        artist: artist.isEmpty ? 'Unknown' : artist,
        thumbnail: thumb.isEmpty
            ? 'https://img.youtube.com/vi/$id/mqdefault.jpg'
            : ytmResize(thumb, 544),
        duration: _clock(_runs(_dig(v, ['lengthText', 'runs']))),
      ));
    }

    final next = _dig(panel,
            ['continuations', 0, 'nextRadioContinuationData', 'continuation']) ??
        _dig(panel,
            ['continuations', 0, 'nextContinuationData', 'continuation']);
    return (out, next is String ? next : null);
  }

  static void _visitShelves(dynamic n, void Function(String, Map) f) {
    if (n is Map) {
      for (final e in n.entries) {
        final k = '${e.key}';
        final v = e.value;
        if ((k == 'musicCardShelfRenderer' || k == 'musicShelfRenderer') &&
            v is Map) {
          f(k, v);
          continue;
        }
        _visitShelves(v, f);
      }
    } else if (n is List) {
      for (final c in n) {
        _visitShelves(c, f);
      }
    }
  }

  static YtmResults _parseSearch(dynamic data) {
    YtmItem? top;
    final extras = <YtmItem>[];
    final sections = <YtmKind, List<YtmItem>>{};

    _visitShelves(data, (key, shelf) {
      if (key == 'musicCardShelfRenderer') {
        if (top != null) return;
        final titleRuns = (_dig(shelf, ['title', 'runs']) as List?) ?? const [];
        final nav = _m(_dig(titleRuns, [0, 'navigationEndpoint'])) ??
            _m(shelf['onTap']);
        top = _mk(
          title: _runs(titleRuns),
          subRuns: (_dig(shelf, ['subtitle', 'runs']) as List?) ?? const [],
          thumbs: _dig(shelf, [
            'thumbnail',
            'musicThumbnailRenderer',
            'thumbnail',
            'thumbnails',
          ]),
          nav: nav,
          explicit: _hasExplicit(shelf['subtitleBadges']),
        );
        if (top != null) {
          for (final c in (shelf['contents'] as List? ?? const [])) {
            if (c is! Map) continue;
            final it = _entry(c);
            if (it != null) extras.add(it);
          }
        }
        return;
      }
      for (final c in (shelf['contents'] as List? ?? const [])) {
        if (c is! Map) continue;
        final it = _entry(c);
        if (it != null) sections.putIfAbsent(it.kind, () => []).add(it);
      }
    });
    return YtmResults(top, extras, sections);
  }

  /// Buka halaman album / playlist / artis / podcast / profil.
  /// null = gagal terhubung.
  static Future<YtmPage?> browse(String browseId, {YtmItem? seed}) async {
    final d = await _post('browse', {'browseId': browseId});
    if (d == null) return null;
    return _parsePage(d, seed);
  }

  static YtmPage _parsePage(dynamic data, YtmItem? seed) {
    Map? h;
    for (final k in const [
      'musicResponsiveHeaderRenderer',
      'musicDetailHeaderRenderer',
      'musicImmersiveHeaderRenderer',
      'musicVisualHeaderRenderer',
      'musicHeaderRenderer',
    ]) {
      final v = _find(data, k);
      if (v is Map) {
        h = v;
        break;
      }
    }

    var title = seed?.title ?? '';
    var subtitle = '';
    var meta = '';
    var thumb = seed?.thumb ?? '';
    String? fbArtist;
    if (h != null) {
      final t = _runs(_dig(h, ['title', 'runs']));
      if (t.isNotEmpty) title = t;
      final strap = _runs(_dig(h, ['straplineTextOne', 'runs']));
      final sub = _runs(_dig(h, ['subtitle', 'runs']));
      subtitle = [strap, sub].where((e) => e.isNotEmpty).join(' • ');
      meta = _runs(_dig(h, ['secondSubtitle', 'runs']));
      final th = _find(h, 'thumbnails');
      final u = _bestThumb(th, null);
      if (u.isNotEmpty) thumb = ytmResize(u, 544);
      if (strap.isNotEmpty) fbArtist = strap;
    }
    fbArtist ??= (seed != null &&
            (seed.kind == YtmKind.artist || seed.kind == YtmKind.profile))
        ? seed.title
        : null;
    if (seed != null && (seed.kind == YtmKind.album) && fbArtist == null) {
      fbArtist = seed.artist;
    }

    final tracks = <YtmItem>[];
    final sections = <YtmSection>[];
    final seen = <String>{};

    void shelf(Map v, bool carousel) {
      final items = <YtmItem>[];
      for (final c in (v['contents'] as List? ?? const [])) {
        if (c is! Map) continue;
        final it = _entry(c, fallbackArtist: fbArtist, fallbackThumb: thumb);
        if (it != null) items.add(it);
      }
      if (items.isEmpty) return;
      final name = carousel
          ? _runs(_dig(v, [
              'header',
              'musicCarouselShelfBasicHeaderRenderer',
              'title',
              'runs',
            ]))
          : _runs(_dig(v, ['title', 'runs']));
      if (carousel) {
        sections.add(YtmSection(name, items));
        return;
      }
      final others = <YtmItem>[];
      for (final it in items) {
        if (it.playable) {
          if (seen.add(it.videoId!)) tracks.add(it);
        } else {
          others.add(it);
        }
      }
      if (others.isNotEmpty) sections.add(YtmSection(name, others));
    }

    void visit(dynamic n) {
      if (n is Map) {
        for (final e in n.entries) {
          final k = '${e.key}';
          final v = e.value;
          if ((k == 'musicShelfRenderer' || k == 'musicPlaylistShelfRenderer') &&
              v is Map) {
            shelf(v, false);
            continue;
          }
          if (k == 'musicCarouselShelfRenderer' && v is Map) {
            shelf(v, true);
            continue;
          }
          visit(v);
        }
      } else if (n is List) {
        for (final c in n) {
          visit(c);
        }
      }
    }

    visit(data);
    return YtmPage(
      title: title,
      subtitle: subtitle,
      meta: meta,
      thumb: thumb,
      tracks: tracks,
      sections: sections,
    );
  }
}
