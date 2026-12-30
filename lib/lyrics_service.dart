import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'extras_store.dart';
import 'song.dart';
import 'yt_music_api.dart';

/// Satu kata (atau suku kata) berpenanda waktu, untuk lirik sinkron per kata.
class LyricWord {
  final Duration at;
  final Duration end;

  /// Teks kata; diakhiri spasi kalau di lirik asli ada jeda kata sesudahnya.
  final String text;
  const LyricWord(this.at, this.end, this.text);
}

class LyricLine {
  final Duration at;
  final String text;

  /// Kosong = lirik hanya sinkron per baris.
  final List<LyricWord> words;
  const LyricLine(this.at, this.text, [this.words = const []]);
}

/// Penundaan lirik (ms) untuk lagu yang sedang diputar. Positif = lirik
/// muncul lebih lambat (dipakai kalau lirik sudah jalan padahal lagu masih
/// intro). Tersimpan per lagu.
class LyricsDelay {
  static final ms = ValueNotifier<int>(0);
  static String? _id;

  static Future<void> forSong(String id) async {
    if (_id == id) return;
    _id = id;
    ms.value = 0;
    final v = await Extras.lyricDelay(id);
    if (_id == id) ms.value = v;
  }

  static Future<void> change(int deltaMs) async {
    final id = _id;
    if (id == null) return;
    final v = (ms.value + deltaMs).clamp(-30000, 60000).toInt();
    ms.value = v;
    await Extras.setLyricDelay(id, v);
  }

  static Future<void> reset() async {
    final id = _id;
    ms.value = 0;
    if (id != null) await Extras.setLyricDelay(id, 0);
  }

  /// Posisi lagu yang dipakai untuk mencari baris lirik.
  static Duration shift(Duration pos) {
    final d = pos - Duration(milliseconds: ms.value);
    return d.isNegative ? Duration.zero : d;
  }
}

/// Lirik satu lagu: berpenanda waktu ([synced]) kalau ada, kalau tidak
/// teks biasa ([plain]).
class Lyrics {
  final List<LyricLine> synced;
  final List<String> plain;

  /// Id sumber lirik ini (lihat [lyricsSourceIds]); kosong = tidak diketahui.
  final String source;
  const Lyrics({this.synced = const [], this.plain = const [], this.source = ''});

  Lyrics withSource(String id) =>
      Lyrics(synced: synced, plain: plain, source: id);

  bool get isSynced => synced.isNotEmpty;

  /// true kalau minimal satu baris punya penanda waktu per kata.
  bool get isWordSynced => synced.any((l) => l.words.isNotEmpty);
  bool get isEmpty => synced.isEmpty && plain.isEmpty;
  int get length => isSynced ? synced.length : plain.length;
  String lineText(int i) => isSynced ? synced[i].text : plain[i];

  /// Indeks baris yang sedang dinyanyikan pada posisi [pos] (-1 = belum mulai).
  int lineAt(Duration pos) {
    if (!isSynced) return -1;
    var lo = 0, hi = synced.length - 1, ans = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (synced[mid].at <= pos) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return ans;
  }
}

/// Sumber lirik yang bisa dipilih. 'auto' = pilih yang paling cocok.
const List<String> lyricsSourceIds = [
  'auto',
  'betterlyrics',
  'lrclib',
  'simpmusic',
  'kugou',
  'ytmusic',
];

String lyricsSourceName(String id) {
  switch (id) {
    case 'betterlyrics':
      return 'BetterLyrics';
    case 'lrclib':
      return 'LrcLib';
    case 'simpmusic':
      return 'SimpMusic';
    case 'kugou':
      return 'Kugou';
    case 'ytmusic':
      return 'YouTube Music';
    default:
      return 'Otomatis';
  }
}

class _Memo {
  final Lyrics? lyrics;
  final DateTime at;
  _Memo(this.lyrics, this.at);
}

/// Lirik dari beberapa sumber (LRCLIB, BetterLyrics, SimpMusic, Kugou,
/// YouTube Music). Tiap lagu bisa memilih sumbernya sendiri.
///
/// LRCLIB (gratis, tanpa kunci, tanpa server sendiri).
/// Server Workfloow (JP_API) dipakai hanya sebagai cadangan.
class LyricsService {
  static const _host = 'lrclib.net';
  static const _headers = {
    'User-Agent': 'Workfloow/1.0 (aplikasi musik Android)',
    'Accept': 'application/json',
  };
  static final _http = http.Client();
  // ── Pilihan sumber per lagu ─────────────────────────────────

  /// Naik tiap pilihan sumber berubah; layar pemutar mendengarkan ini dan
  /// memuat ulang lirik.
  static final revision = ValueNotifier<int>(0);
  static final _choice = <String, String>{};
  static const _kChoice = 'lyrsrc_';

  /// Sumber yang dipilih untuk lagu ini ('auto' kalau belum pernah memilih).
  static Future<String> choiceFor(String songId) async {
    final m = _choice[songId];
    if (m != null) return m;
    var v = 'auto';
    try {
      final p = await SharedPreferences.getInstance();
      v = p.getString('$_kChoice$songId') ?? 'auto';
    } catch (_) {}
    if (!lyricsSourceIds.contains(v)) v = 'auto';
    _choice[songId] = v;
    return v;
  }

  static Future<void> choose(String songId, String src) async {
    if (!lyricsSourceIds.contains(src)) src = 'auto';
    _choice[songId] = src;
    _auto.remove(songId);
    try {
      final p = await SharedPreferences.getInstance();
      if (src == 'auto') {
        await p.remove('$_kChoice$songId');
      } else {
        await p.setString('$_kChoice$songId', src);
      }
    } catch (_) {}
    revision.value++;
  }

  // ── Pengambilan lirik ───────────────────────────────────────

  static final _auto = <String, Lyrics?>{};
  static final _autoInflight = <String, Future<Lyrics?>>{};
  static final _memo = <String, _Memo>{};
  static final _memoInflight = <String, Future<Lyrics?>>{};

  /// Lirik lagu ini dari sumber yang dipilih (atau otomatis).
  static Future<Lyrics?> forSong(Song s) async {
    final src = await choiceFor(s.id);
    return forSource(s, src);
  }

  static Future<Lyrics?> forSource(Song s, String src) {
    if (src != 'auto') return fetchOne(s, src);
    if (_auto.containsKey(s.id)) return Future.value(_auto[s.id]);
    return _autoInflight[s.id] ??= _loadAuto(s).then((v) {
      // Jangan simpan kegagalan jaringan permanen: hanya hasil nyata.
      if (v != null) _auto[s.id] = v;
      _autoInflight.remove(s.id);
      return v;
    });
  }

  /// Otomatis: semua sumber dicari bersamaan. Pemenangnya sumber berprioritas
  /// tertinggi yang punya lirik berpenanda waktu; kalau tidak ada, lirik
  /// biasa dari sumber berprioritas tertinggi.
  static Future<Lyrics?> _loadAuto(Song s) async {
    const order = ['betterlyrics', 'lrclib', 'simpmusic', 'kugou', 'ytmusic'];
    final futs = {for (final id in order) id: fetchOne(s, id)};
    // Utamakan yang punya waktu per kata: paling pas dengan nyanyiannya.
    for (final id in order) {
      final l = await futs[id];
      if (l != null && l.isWordSynced) return l;
    }
    for (final id in order) {
      final l = await futs[id];
      if (l != null && l.isSynced) return l;
    }
    for (final id in order) {
      final l = await futs[id];
      if (l != null && !l.isEmpty) return l;
    }
    return null;
  }

  /// Lirik dari satu sumber tertentu. Hasil kosong diingat 5 menit supaya
  /// membuka daftar sumber berkali-kali tidak mengulang permintaan jaringan.
  static Future<Lyrics?> fetchOne(Song s, String id) {
    final key = '${s.id}|$id';
    final m = _memo[key];
    if (m != null &&
        (m.lyrics != null ||
            DateTime.now().difference(m.at) < const Duration(minutes: 5))) {
      return Future.value(m.lyrics);
    }
    final running = _memoInflight[key];
    if (running != null) return running;
    final f = () async {
      Lyrics? v;
      try {
        v = await _fetch(s, id);
      } catch (_) {
        v = null;
      }
      _memo[key] = _Memo(v, DateTime.now());
      _memoInflight.remove(key);
      return v;
    }();
    _memoInflight[key] = f;
    return f;
  }

  static Future<Lyrics?> _fetch(Song s, String id) async {
    final Lyrics? l;
    switch (id) {
      case 'betterlyrics':
        l = await _betterLyrics(s);
      case 'lrclib':
        l = await _load(s);
      case 'simpmusic':
        l = await _simpMusic(s);
      case 'kugou':
        l = await _kugou(s);
      case 'ytmusic':
        l = await _fallback(s);
      default:
        l = null;
    }
    if (l == null || l.isEmpty) return null;
    return l.withSource(id);
  }

  // ── Tebak artis + judul dari judul video YouTube ─────────────
  static (String, String) guess(Song s) {
    var t = s.title;
    t = t.replaceAll(RegExp(r'[\(\[\{【「『].*?[\)\]\}】」』]'), ' ');
    t = t.split('|').first;
    t = t.replaceAll(
        RegExp(
            r'\b(official|music video|lyric video|lyrics|lirik|video klip|video|audio|mv|hd|hq|4k)\b',
            caseSensitive: false),
        ' ');
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();

    var artist = s.artist
        .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
        .replaceAll(RegExp(r'VEVO$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*(Official|Music)$', caseSensitive: false), '')
        .trim();

    final m = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$').firstMatch(t);
    if (m != null) {
      artist = m.group(1)!.trim();
      t = m.group(2)!.trim();
    }
    t = t
        .replaceAll(RegExp(r'\s+(feat\.?|ft\.?|featuring)\s.*$',
            caseSensitive: false), '')
        .replaceAll(RegExp(r'^[\s\-–—"“”]+|[\s\-–—"“”]+$'), '')
        .trim();
    return (artist, t);
  }

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\u00C0-\uFFFF ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static Future<dynamic> _get(String path, Map<String, String> q) async {
    try {
      final r = await _http
          .get(Uri.https(_host, path, q), headers: _headers)
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      return jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  static Future<Lyrics?> _load(Song s) async {
    final (artist, title) = guess(s);
    if (title.isEmpty) return null;

    // 1. Cocokkan persis (artis + judul + durasi).
    final secs = s.duration.inSeconds;
    final exact = await _get('/api/get', {
      'artist_name': artist,
      'track_name': title,
      if (secs > 0) 'duration': '$secs',
    });
    var l = _closeEnough(exact, secs) ? _fromItem(exact) : null;
    if (l != null) return l;

    // 2. Pencarian: artis + judul, lalu judul saja.
    for (final q in <Map<String, String>>[
      {'track_name': title, 'artist_name': artist},
      {'q': '$artist $title'},
      {'q': title},
    ]) {
      final res = await _get('/api/search', q);
      if (res is List) {
        l = _best(res, s, title);
        if (l != null) return l;
      }
    }
    return null;
  }

  /// Hasil LRCLIB hanya dipercaya kalau durasinya dekat dengan audio.
  /// Durasi jauh = versi lain (intro / live / remix), waktunya pasti meleset.
  static bool _closeEnough(dynamic e, int secs) {
    if (e is! Map) return false;
    final d = (e['duration'] as num?)?.toInt() ?? 0;
    if (secs <= 0 || d <= 0) return true;
    return (secs - d).abs() <= _maxDrift;
  }

  /// Selisih durasi terbesar (detik) yang masih dianggap lagu yang sama.
  static const _maxDrift = 3;

  static Lyrics? _best(List res, Song s, String title) {
    final want = _norm(title);
    final secs = s.duration.inSeconds;
    Map? bestSync;
    var bestSyncScore = -1;
    Map? bestPlain;
    var bestPlainScore = -1;
    for (final e in res) {
      if (e is! Map) continue;
      if (e['instrumental'] == true) continue;
      final hasSync = (e['syncedLyrics'] as String?)?.trim().isNotEmpty ?? false;
      final hasPlain = (e['plainLyrics'] as String?)?.trim().isNotEmpty ?? false;
      if (!hasSync && !hasPlain) continue;
      final name = _norm('${e['trackName'] ?? e['name'] ?? ''}');
      final nameOk = name == want || name.contains(want) || want.contains(name);
      if (!nameOk || name.isEmpty) continue;
      final d = (e['duration'] as num?)?.toInt() ?? 0;
      final known = secs > 0 && d > 0;
      final diff = known ? (secs - d).abs() : 0;
      var score = 100 - diff.clamp(0, 60);
      if (name == want) score += 50;
      // Lirik berpenanda waktu hanya dipakai kalau durasinya dekat dengan
      // audio yang diputar. Durasi jauh berarti versi lain (intro / live /
      // remix) dan waktunya pasti meleset: lirik jalan sebelum lagu bernyanyi.
      if (hasSync && (!known || diff <= _maxDrift)) {
        if (score > bestSyncScore) {
          bestSyncScore = score;
          bestSync = e;
        }
      } else if (hasPlain) {
        if (score > bestPlainScore) {
          bestPlainScore = score;
          bestPlain = e;
        }
      }
    }
    if (bestSync != null) return _fromItem(bestSync);
    if (bestPlain != null) {
      final plain = _plain(bestPlain['plainLyrics'] as String?);
      if (plain.isNotEmpty) return Lyrics(plain: plain);
    }
    return null;
  }

  static Lyrics? _fromItem(dynamic e) {
    if (e is! Map) return null;
    if (e['instrumental'] == true) return null;
    final sync = _parseLrc(e['syncedLyrics'] as String?);
    if (sync.isNotEmpty) return Lyrics(synced: sync);
    final plain = _plain(e['plainLyrics'] as String?);
    if (plain.isNotEmpty) return Lyrics(plain: plain);
    return null;
  }

  static List<String> _plain(String? t) => (t ?? '')
      .split('\n')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  static final _ts = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');

  static final _wordTag = RegExp(r'<\d{1,3}:\d{2}(?:[.:]\d{1,3})?>');
  static final _offsetTag =
      RegExp(r'^\s*\[offset:\s*([+-]?\d+)\s*\]', caseSensitive: false);

  static List<LyricLine> _parseLrc(String? src) {
    if (src == null || src.trim().isEmpty) return const [];
    final out = <LyricLine>[];
    var offsetMs = 0;
    for (final raw in src.split('\n')) {
      final off = _offsetTag.firstMatch(raw);
      if (off != null) {
        // [offset:+500] = lirik tampil 500 ms lebih awal dari penandanya.
        offsetMs = int.tryParse(off.group(1)!) ?? 0;
        continue;
      }
      final ms = _ts.allMatches(raw).toList();
      if (ms.isEmpty) continue;
      final text =
          raw.substring(ms.last.end).replaceAll(_wordTag, '').trim();
      for (final m in ms) {
        final min = int.parse(m.group(1)!);
        final sec = int.parse(m.group(2)!);
        var frac = m.group(3) ?? '0';
        final msec = int.parse(frac.padRight(3, '0').substring(0, 3));
        final at = Duration(minutes: min, seconds: sec, milliseconds: msec);
        out.add(LyricLine(at, text));
      }
    }
    if (offsetMs != 0) {
      for (var i = 0; i < out.length; i++) {
        final t = out[i].at - Duration(milliseconds: offsetMs);
        out[i] = LyricLine(t.isNegative ? Duration.zero : t, out[i].text);
      }
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  // ── BetterLyrics (TTML, sinkron per kata) ───────────────────

  static Future<dynamic> _getUri(Uri uri,
      {Duration timeout = const Duration(seconds: 12)}) async {
    try {
      final r = await _http.get(uri, headers: _headers).timeout(timeout);
      if (r.statusCode != 200) return null;
      return jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  static Future<Lyrics?> _betterLyrics(Song s) async {
    final (artist, title) = guess(s);
    if (title.isEmpty) return null;
    final secs = s.duration.inSeconds;
    final j = await _getUri(Uri.https('lyrics-api.boidu.dev', '/getLyrics', {
      's': title,
      'a': artist,
      if (secs > 0) 'd': '$secs',
    }));
    if (j is! Map) return null;
    final ttml = j['ttml'] ?? j['lyrics'];
    if (ttml is! String || ttml.trim().isEmpty) return null;
    final lines = _parseTtml(ttml);
    return lines.isEmpty ? null : Lyrics(synced: lines);
  }

  static final _tP = RegExp(r'<p\b([^>]*)>([\s\S]*?)</p>');
  static final _tBg = RegExp(
      r'<span\b[^>]*x-bg[^>]*>(?:\s*<span\b[^>]*>[^<]*</span>)*\s*</span>');
  static final _tSpan = RegExp(r'<span\b([^>]*)>([^<]*)</span>');
  static final _tBegin = RegExp(r'\bbegin="([^"]+)"');
  static final _tEnd = RegExp(r'\bend="([^"]+)"');
  static final _tTag = RegExp(r'<[^>]*>');

  /// Waktu TTML: "12.5", "1:02.500", "00:01:02.500", "1500ms", "12.5s".
  static Duration? _ttmlTime(String? v) {
    if (v == null) return null;
    var t = v.trim();
    if (t.isEmpty) return null;
    if (t.endsWith('ms')) {
      final x = double.tryParse(t.substring(0, t.length - 2));
      return x == null ? null : Duration(milliseconds: x.round());
    }
    if (t.endsWith('s')) t = t.substring(0, t.length - 1);
    var secs = 0.0;
    for (final part in t.split(':')) {
      final x = double.tryParse(part);
      if (x == null) return null;
      secs = secs * 60 + x;
    }
    return Duration(milliseconds: (secs * 1000).round());
  }

  static String _xml(String t) => t
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAllMapped(RegExp(r'&#(\d+);'),
          (m) => String.fromCharCode(int.tryParse(m.group(1)!) ?? 63))
      .replaceAll('&amp;', '&');

  static List<LyricLine> _parseTtml(String src) {
    final out = <LyricLine>[];
    for (final m in _tP.allMatches(src)) {
      final attrs = m.group(1) ?? '';
      final begin = _ttmlTime(_tBegin.firstMatch(attrs)?.group(1));
      if (begin == null) continue;
      final lineEnd = _ttmlTime(_tEnd.firstMatch(attrs)?.group(1));
      // Vokal latar (x-bg) dibuang supaya baris utama tetap bersih.
      final inner = (m.group(2) ?? '').replaceAll(_tBg, '');

      final words = <LyricWord>[];
      var last = 0;
      for (final sm in _tSpan.allMatches(inner)) {
        final gap = inner.substring(last, sm.start);
        last = sm.end;
        // Spasi di antara dua span = batas kata; tanpa spasi = suku kata
        // dari kata yang sama.
        if (gap.isNotEmpty && gap.trim().isEmpty && words.isNotEmpty) {
          final w = words.removeLast();
          words.add(LyricWord(w.at, w.end, '${w.text} '));
        }
        final sa = sm.group(1) ?? '';
        final wb = _ttmlTime(_tBegin.firstMatch(sa)?.group(1));
        if (wb == null) continue;
        final we = _ttmlTime(_tEnd.firstMatch(sa)?.group(1)) ??
            lineEnd ??
            wb + const Duration(milliseconds: 300);
        final txt = _xml(sm.group(2) ?? '');
        if (txt.isEmpty) continue;
        words.add(LyricWord(wb, we, txt));
      }

      if (words.isNotEmpty) {
        final text = words.map((w) => w.text).join().trim();
        if (text.isEmpty) continue;
        out.add(LyricLine(begin, text, words));
      } else {
        final text = _xml(inner.replaceAll(_tTag, '')).trim();
        if (text.isEmpty) continue;
        out.add(LyricLine(begin, text));
      }
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  // ── SimpMusic (berdasarkan ID video YouTube) ────────────────

  static Future<Lyrics?> _simpMusic(Song s) async {
    final j = await _getUri(
        Uri.https('api-lyrics.simpmusic.org', '/v1/${Uri.encodeComponent(s.id)}'),
        timeout: const Duration(seconds: 10));
    if (j is! Map) return null;
    final data = j['data'];
    final List items =
        data is List ? data : (data is Map ? [data] : const []);
    Lyrics? plain;
    for (final e in items) {
      if (e is! Map) continue;
      final sync = _parseLrc(e['syncedLyrics'] as String?);
      if (sync.isNotEmpty) return Lyrics(synced: sync);
      final p = _plain(e['plainLyrics'] as String?);
      if (p.isNotEmpty) plain ??= Lyrics(plain: p);
    }
    return plain;
  }

  // ── Kugou (LRC per baris) ───────────────────────────────────

  static Future<Lyrics?> _kugou(Song s) async {
    final (artist, title) = guess(s);
    if (title.isEmpty) return null;
    final kw = artist.isEmpty ? title : '$artist $title';
    final secs = s.duration.inSeconds;
    final want = _norm(title);

    // 1. Cari lagunya untuk mendapat hash (hanya yang judulnya cocok).
    String? hash;
    var bestDiff = 1 << 30;
    final sr = await _getUri(Uri.https('mobileservice.kugou.com',
        '/api/v3/search/song', {
      'version': '9108',
      'plat': '0',
      'pagesize': '8',
      'showtype': '0',
      'keyword': kw,
    }));
    final dataMap = sr is Map ? sr['data'] : null;
    final infos = dataMap is Map ? dataMap['info'] : null;
    if (infos is List) {
      for (final e in infos) {
        if (e is! Map) continue;
        final h = e['hash'];
        if (h is! String || h.isEmpty) continue;
        final name = _norm('${e['songname'] ?? ''}');
        if (name.isEmpty || !(name.contains(want) || want.contains(name))) {
          continue;
        }
        final d = (e['duration'] as num?)?.toInt() ?? 0;
        if (secs > 0 && d > 0) {
          final diff = (secs - d).abs();
          if (diff > 8) continue;
          if (diff < bestDiff) {
            bestDiff = diff;
            hash = h;
          }
        } else {
          hash ??= h;
        }
      }
    }
    if (hash == null) return null;

    // 2. Cari lirik untuk hash itu.
    final lr = await _getUri(Uri.https('lyrics.kugou.com', '/search', {
      'ver': '1',
      'man': 'yes',
      'client': 'pc',
      'keyword': kw,
      if (secs > 0) 'duration': '${secs * 1000}',
      'hash': hash,
    }));
    final cands = lr is Map ? lr['candidates'] : null;
    if (cands is! List || cands.isEmpty) return null;
    Map? pick;
    for (final c in cands) {
      if (c is! Map) continue;
      final d = (c['duration'] as num?)?.toInt() ?? 0;
      if (secs > 0 && d > 0 && (secs * 1000 - d).abs() > 8000) continue;
      pick = c;
      break;
    }
    if (pick == null) return null;
    final id = '${pick['id']}';
    final key = '${pick['accesskey']}';

    // 3. Unduh lirik (base64, format LRC).
    final dl = await _getUri(Uri.https('lyrics.kugou.com', '/download', {
      'ver': '1',
      'client': 'pc',
      'id': id,
      'accesskey': key,
      'fmt': 'lrc',
      'charset': 'utf8',
    }));
    final content = dl is Map ? dl['content'] : null;
    if (content is! String || content.isEmpty) return null;
    try {
      var text = utf8.decode(base64.decode(content));
      if (text.startsWith('\uFEFF')) text = text.substring(1);
      final lines = _parseLrc(text);
      return lines.isEmpty ? null : Lyrics(synced: lines);
    } catch (_) {
      return null;
    }
  }

  static Future<Lyrics?> _fallback(Song s) async {
    if (!YtMusicApi.enabled) return null;
    final t = await YtMusicApi.lyrics(s.id);
    final p = _plain(t);
    return p.isEmpty ? null : Lyrics(plain: p);
  }
}
