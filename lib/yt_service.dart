import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'app_settings.dart';
import 'innertube.dart';
import 'innertube_search.dart';
import 'song.dart';

class YtService {
  // ⚠️ Jangan share API key ini ke orang lain
  static const _apiKey = 'AIzaSyBs34lhBXoKi1OpD5aXW6RxQqGlbYyqh5U';
  static const _base = 'https://www.googleapis.com/youtube/v3';

  static final YtService _i = YtService._();
  factory YtService() => _i;
  YtService._();

  final _yt = YoutubeExplode();

  /// Cari lagu pakai YouTube Data API v3
  Future<List<Song>> search(String query, {int max = 20}) async {
    // Jalur utama: InnerTube (tanpa kuota, tanpa youtube_explode).
    final inner = await _searchInner(query, max: max);
    if (inner.isNotEmpty) return inner;
    try {
      // ── 1. Search videos ──────────────────────────────────
      final searchUri = Uri.parse('$_base/search').replace(queryParameters: {
        'part': 'snippet',
        'type': 'video',
        'q': query,
        'maxResults': '$max',
        'regionCode': 'ID',
        'key': _apiKey,
      });

      final searchResp = await http.get(searchUri);
      if (searchResp.statusCode != 200) {
        // Quota habis atau key invalid → fallback ke scrape
        return _searchFallback(query);
      }

      final searchData =
          jsonDecode(searchResp.body) as Map<String, dynamic>;
      final items = (searchData['items'] as List?) ?? [];
      if (items.isEmpty) return [];

      // ── 2. Ambil durasi via videos.list ──────────────────
      final ids =
          items.map((e) => e['id']['videoId'] as String).join(',');

      final detailUri =
          Uri.parse('$_base/videos').replace(queryParameters: {
        'part': 'contentDetails',
        'id': ids,
        'key': _apiKey,
      });

      final detailResp = await http.get(detailUri);
      final Map<String, Duration> durations = {};
      if (detailResp.statusCode == 200) {
        final detailData =
            jsonDecode(detailResp.body) as Map<String, dynamic>;
        for (final d in (detailData['items'] as List? ?? [])) {
          durations[d['id'] as String] =
              _parseDuration(d['contentDetails']['duration'] as String? ?? '');
        }
      }

      // ── 3. Map ke Song ───────────────────────────────────
      return items.map((e) {
        final id = e['id']['videoId'] as String;
        final snippet = e['snippet'] as Map<String, dynamic>;
        final thumbs = snippet['thumbnails'] as Map<String, dynamic>?;
        final thumb = (thumbs?['medium']?['url'] ??
                'https://img.youtube.com/vi/$id/mqdefault.jpg')
            as String;

        return Song(
          id: id,
          title: _unescape(snippet['title'] as String? ?? 'Unknown'),
          artist: snippet['channelTitle'] as String? ?? 'Unknown',
          thumbnail: thumb,
          duration: durations[id] ?? Duration.zero,
        );
      }).toList();
    } catch (_) {
      return _searchFallback(query);
    }
  }

  /// Alasan kegagalan pencarian terakhir (untuk ditampilkan di layar).
  String? lastSearchError;

  Future<List<Song>> _searchInner(String query, {int max = 20}) async {
    final errors = <String>[];
    final res = await InnerTubeSearch.search(query, errors, max: max);
    lastSearchError = res.isEmpty ? errors.join(' | ') : null;
    return res
        .map((v) => Song(
              id: v.id,
              title: v.title,
              artist: v.channel,
              thumbnail: 'https://img.youtube.com/vi/${v.id}/mqdefault.jpg',
              duration: _parseClock(v.length),
            ))
        .toList();
  }

  /// Fallback ke youtube_explode_dart jika API gagal / quota habis
  Future<List<Song>> _searchFallback(String query, {int max = 20}) async {
    try {
      final results = await _yt.search.search(query);
      return results
          .whereType<SearchVideo>()
          .take(max)
          .map((v) => Song(
                id: v.id.value,
                title: v.title,
                artist: v.author,
                thumbnail:
                    'https://img.youtube.com/vi/${v.id.value}/mqdefault.jpg',
                duration: _parseClock(v.duration),
              ))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// "3:45" atau "1:02:10" -> Duration
  Duration _parseClock(String? s) {
    if (s == null || s.isEmpty) return Duration.zero;
    final parts = s.split(':').map((e) => int.tryParse(e) ?? 0).toList();
    var sec = 0;
    for (final p in parts) {
      sec = sec * 60 + p;
    }
    return Duration(seconds: sec);
  }

  String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');

  /// Parse durasi ISO 8601 → Duration  (mis. "PT3M45S")
  Duration _parseDuration(String s) {
    final m = RegExp(r'PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?').firstMatch(s);
    if (m == null) return Duration.zero;
    return Duration(
      hours:   int.tryParse(m.group(1) ?? '') ?? 0,
      minutes: int.tryParse(m.group(2) ?? '') ?? 0,
      seconds: int.tryParse(m.group(3) ?? '') ?? 0,
    );
  }

  /// Pesan error terakhir (untuk ditampilkan saat lagu gagal diputar).
  String? lastError;


  // Cache URL stream per lagu (seperti StreamUrlCache di Auralys), supaya
  // memutar ulang lagu yang sama tidak perlu minta ke YouTube lagi.
  final _cache = <String, (YtAudioSource, DateTime)>{};

  DateTime _expiry(Uri u) {
    final e = int.tryParse(u.queryParameters['expire'] ?? '');
    final t = e != null
        ? DateTime.fromMillisecondsSinceEpoch(e * 1000)
        : DateTime.now().add(const Duration(hours: 1));
    return t.subtract(const Duration(minutes: 10));
  }

  /// Cari stream audio yang benar-benar bisa diunduh.
  /// Alur meniru Auralys: config watch page -> player request ke beberapa
  /// client sekaligus -> uji tiap kandidat dengan permintaan seukuran
  /// potongan asli sebelum dipakai.
  Future<YtAudioSource?> resolve(String videoId, {bool fresh = false}) async {
    if (!fresh) {
      final hit = _cache[videoId];
      if (hit != null && DateTime.now().isBefore(hit.$2)) return hit.$1;
    }
    _cache.remove(videoId);

    final attempts = <(List<YoutubeApiClient>?, Map<String, String>)>[
      ([YoutubeApiClient.ios], <String, String>{}),
      ([YoutubeApiClient.android], <String, String>{}),
      ([YoutubeApiClient.safari], <String, String>{}),
      (null, <String, String>{}),
    ];
    final errors = <String>[];

    final streams = await InnerTube.extract(videoId, errors);
    for (final s in streams) {
      final src = YtAudioSource(videoId, s.url, s.size, s.mime, s.headers,
          tag: s.client);
      final code = await src.probe();
      if (code < 400) {
        _cache[videoId] = (src, _expiry(s.url));
        return src;
      }
      errors.add('${s.client}${s.hasN ? "(n)" : ""}: HTTP $code');
    }

    // Jalur cadangan: youtube_explode_dart.
    for (final (clients, headers) in attempts) {
      final tag = clients == null ? 'default' : clients.first.toString();
      try {
        final manifest = clients == null
            ? await _yt.videos.streamsClient.getManifest(videoId)
            : await _yt.videos.streamsClient
                .getManifest(videoId, ytClients: clients);
        final audio = manifest.audioOnly.toList();
        if (audio.isEmpty) {
          errors.add('$tag: tidak ada audio');
          continue;
        }
        final m4a =
            audio.where((a) => a.container == StreamContainer.mp4).toList();
        final pool = m4a.isNotEmpty ? m4a : audio;
        pool.sort((a, b) => a.bitrate.compareTo(b.bitrate));
        final q = settings.b('a_dataSaver') ? 0 : settings.i('a_quality');
        final info =
            q == 0 ? pool.first : (q == 1 ? pool[pool.length ~/ 2] : pool.last);
        final src = YtAudioSource.fromInfo(videoId, info, headers, tag);
        final code = await src.probe();
        if (code < 400) return src;
        errors.add('$tag: HTTP $code');
      } catch (e) {
        errors.add('$tag: $e');
      }
    }
    lastError = errors.join(' | ');
    return null;
  }

  /// Saran pencarian saat mengetik (endpoint saran YouTube, tanpa kuota).
  Future<List<String>> suggest(String q) async {
    q = q.trim();
    if (q.isEmpty) return const [];
    try {
      final r = await http
          .get(Uri.https('suggestqueries.google.com', '/complete/search', {
            'client': 'firefox',
            'ds': 'yt',
            'hl': 'id',
            'q': q,
          }))
          .timeout(const Duration(seconds: 5));
      if (r.statusCode != 200) return const [];
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is List && j.length > 1 && j[1] is List) {
        return (j[1] as List).map((e) => '$e').take(8).toList();
      }
    } catch (_) {}
    return const [];
  }

  // ── Untuk beranda ───────────────────────────────────────
  /// Cari untuk beranda: pakai youtube_explode dulu (tidak memakai kuota
  /// YouTube Data API yang cuma ~100 pencarian/hari), API resmi cadangan.
  /// Kompilasi berjam-jam dan video terlalu pendek disaring.
  Future<List<Song>> feed(String query, {int max = 14}) async {
    var r = await _searchInner(query, max: 30);
    if (r.isEmpty) r = await _searchFallback(query, max: 30);
    if (r.isEmpty) r = await search(query, max: 30);
    final seen = <String>{};
    final unique = r.where((s) => seen.add(s.id)).toList();
    final songs = unique
        .where((s) =>
            s.duration == Duration.zero ||
            (s.duration >= const Duration(seconds: 70) &&
                s.duration <= const Duration(minutes: 9)))
        .toList();
    return (songs.length >= 4 ? songs : unique).take(max).toList();
  }
}

/// Sumber audio just_audio yang mengambil data YouTube per potongan kecil
/// (seperti yang dilakukan yt-dlp), karena YouTube menolak permintaan
/// tanpa batas ukuran (HTTP 403 / "Source error").
class YtAudioSource extends StreamAudioSource {
  final String videoId;
  // Tidak final: URL stream YouTube kadaluarsa (~6 jam) atau bisa ditolak
  // di tengah lagu (403/410), jadi kita ambil yang baru lalu coba lagi.
  Uri url;
  int _total;
  String mime;
  Map<String, String> headers;
  String tag; // nama client, untuk pesan error
  static final _http = http.Client();
  static const _chunk = 2 * 1024 * 1024;

  YtAudioSource(this.videoId, this.url, this._total, this.mime, this.headers,
      {this.tag = ''});

  factory YtAudioSource.fromInfo(
          String videoId, AudioOnlyStreamInfo info, Map<String, String> h,
          String tag) =>
      YtAudioSource(
        videoId,
        info.url,
        info.size.totalBytes,
        info.container == StreamContainer.mp4 ? 'audio/mp4' : 'audio/webm',
        h,
        tag: tag,
      );

  Uri _ranged(int start, int endInclusive) {
    final u = url;
    return u.replace(queryParameters: {
      ...u.queryParameters,
      'range': '$start-$endInclusive',
    });
  }

  /// Uji dengan permintaan seukuran potongan asli (bukan 2 byte), karena
  /// YouTube kadang meloloskan permintaan kecil tapi menolak yang besar
  /// dengan 403. Hanya status yang dibaca, isinya langsung dibuang.
  Future<int> probe() async {
    try {
      final stop = _total < _chunk ? _total : _chunk;
      final req = http.Request('GET', _ranged(0, stop - 1))
        ..headers.addAll(headers);
      final r = await _http.send(req).timeout(const Duration(seconds: 12));
      final code = r.statusCode;
      final sub = r.stream.listen((_) {}, onError: (_) {});
      await sub.cancel();
      return code;
    } catch (_) {
      return 0;
    }
  }

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final from = start ?? 0;
    var stop = 0;
    late http.StreamedResponse resp;
    // Percobaan 1: URL sekarang. Kalau 403/410 (kadaluarsa/ditolak),
    // resolve ulang sekali lalu coba lagi.
    for (var attempt = 0; attempt < 2; attempt++) {
      stop = end ?? _total;
      if (stop > _total) stop = _total;
      if (stop - from > _chunk) stop = from + _chunk;

      final req = http.Request('GET', _ranged(from, stop - 1))
        ..headers.addAll(headers);
      resp = await _http.send(req).timeout(const Duration(seconds: 20));
      final code = resp.statusCode;
      if ((code == 403 || code == 410) && attempt == 0) {
        final fresh = await YtService().resolve(videoId, fresh: true);
        if (fresh != null) {
          url = fresh.url;
          _total = fresh._total;
          mime = fresh.mime;
          headers = fresh.headers;
          tag = fresh.tag;
          continue;
        }
      }
      break;
    }
    if (resp.statusCode >= 400) {
      YtService().lastError = 'HTTP ${resp.statusCode} saat mengunduh audio '
          '[$tag, byte $from-$stop/$_total]';
      throw Exception('HTTP ${resp.statusCode}');
    }
    return StreamAudioResponse(
      sourceLength: _total,
      contentLength: stop - from,
      offset: from,
      stream: resp.stream,
      contentType: mime,
    );
  }
}
