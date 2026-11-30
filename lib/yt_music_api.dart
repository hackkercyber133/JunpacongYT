import 'dart:convert';
import 'package:http/http.dart' as http;
import 'song.dart';

/// Client backend Junpacong (FastAPI + ytmusicapi).
///
/// URL diisi saat build: --dart-define=JP_API=https://xxx.onrender.com
/// Kalau kosong atau server tidak bisa dihubungi, semua fungsi mengembalikan
/// null / list kosong dan aplikasi memakai cara lama (YtService).
class YtMusicApi {
  static const _base = String.fromEnvironment('JP_API');
  static const _key = String.fromEnvironment('JP_KEY');
  static bool get enabled => _base.isNotEmpty;

  static final _http = http.Client();

  static Future<dynamic> _get(String path, Map<String, String> q,
      {Duration timeout = const Duration(seconds: 20)}) async {
    if (!enabled) return null;
    try {
      final uri = Uri.parse(_base).replace(path: path, queryParameters: q);
      final r = await _http
          .get(uri, headers: {if (_key.isNotEmpty) 'x-api-key': _key})
          .timeout(timeout);
      if (r.statusCode != 200) return null;
      return jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  static Duration _clock(String? s) {
    if (s == null || s.isEmpty) return Duration.zero;
    var sec = 0;
    for (final p in s.split(':')) {
      sec = sec * 60 + (int.tryParse(p) ?? 0);
    }
    return Duration(seconds: sec);
  }

  static List<Song> _songs(dynamic list) {
    final out = <Song>[];
    for (final e in (list as List? ?? const [])) {
      if (e is! Map) continue;
      final id = e['videoId'] as String?;
      final title = e['title'] as String?;
      if (id == null || title == null) continue;
      final artists = ((e['artists'] ?? []) as List).join(', ');
      out.add(Song(
        id: id,
        title: title,
        artist: artists.isEmpty ? 'Unknown' : artists,
        thumbnail:
            (e['thumbnail'] as String?) ?? 'https://img.youtube.com/vi/$id/mqdefault.jpg',
        duration: _clock(e['duration'] as String?),
      ));
    }
    return out;
  }

  /// Cari lagu di katalog YouTube Music. null = backend tidak tersedia.
  static Future<List<Song>?> search(String q, {int limit = 20}) async {
    final d = await _get('/search', {'q': q, 'filter': 'songs', 'limit': '$limit'});
    if (d == null) return null;
    return _songs(d['results']);
  }

  /// Tangga lagu per negara. null = backend tidak tersedia.
  static Future<List<Song>?> chart({String country = 'ID'}) async {
    final d = await _get('/charts', {'country': country});
    if (d is! Map) return null;
    for (final k in const ['songs', 'videos', 'trending']) {
      final l = _songs(d[k]);
      if (l.isNotEmpty) return l;
    }
    return <Song>[];
  }

  /// Lagu serupa untuk autoplay.
  static Future<List<Song>> next(String videoId, {int limit = 25}) async {
    final d = await _get('/next/$videoId', {'limit': '$limit'});
    if (d == null) return <Song>[];
    return _songs(d['tracks']);
  }

  /// Lirik teks biasa. null = tidak ada / gagal.
  static Future<String?> lyrics(String videoId) async {
    final d = await _get('/lyrics/$videoId', {});
    if (d is! Map) return null;
    final t = d['lyrics'] as String?;
    return (t == null || t.trim().isEmpty) ? null : t;
  }
}
