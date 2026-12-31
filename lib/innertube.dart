import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'app_settings.dart';

// Alur ini mengikuti hasil bongkar APK Auralys (fork Metrolist, "InnerTubeX"):
//   1. Ambil config dari halaman watch (visitorData, signatureTimestamp).
//   2. Minta /youtubei/v1/player ke beberapa client SEKALIGUS (maks 8 dtk
//      per client), semuanya terikat ke visitorData yang sama.
//   3. Ambil URL audio langsung (tanpa cipher) dan pilih format terbaik
//      (utamakan audio asli / "acont=original", lalu mp4, lalu bitrate).
//   4. Unduh dengan header sesuai client (User-Agent dll).
// Bagian Auralys yang TIDAK ada di sini: SABR, pemecah cipher/nsig (QuickJS)
// dan DroidGuard, karena butuh mesin JS / protokol streaming terpisah.

/// Konfigurasi satu client InnerTube.
class ItClient {
  final String name;
  final int id;
  final String version;
  final String userAgent;
  final Map<String, dynamic> context;

  /// Pakai format gabungan (itag 18) saja, bukan adaptive.
  final bool muxedOnly;
  const ItClient(this.name, this.id, this.version, this.userAgent, this.context,
      {this.muxedOnly = false});

  /// Header untuk mengunduh media (meniru buildHeaders di Auralys).
  Map<String, String> get mediaHeaders => {
        'User-Agent': userAgent,
        'Accept': '*/*',
        'Accept-Language': 'en-US,en;q=0.9',
      };
}

/// Hasil: satu stream audio yang URL-nya langsung bisa diunduh.
class ItStream {
  final Uri url;
  final int size;
  final String mime; // mis. audio/mp4
  final Map<String, String> headers;
  final String client;
  final bool hasN; // URL punya parameter n (bisa kena throttle)
  const ItStream(this.url, this.size, this.mime, this.headers, this.client,
      {this.hasN = false});
}

/// Config halaman watch: identitas sesi anonim + versi player.
class WatchConfig {
  final String? visitorData;
  final String? sts;
  const WatchConfig(this.visitorData, this.sts);
}

class InnerTube {
  static const _endpoint =
      'https://www.youtube.com/youtubei/v1/player?prettyPrint=false';
  static const _webUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0';

  /// Urutan prioritas (sama dengan jalur "visitor-backed normal audio"
  /// milik Auralys). ANDROID_VR 1.65.10 sengaja TIDAK dipakai: di katalog
  /// Auralys ditandai "semua itag kena CDN 403 setelah 1 MiB".
  static const clients = <ItClient>[
    ItClient(
      'VISIONOS',
      101,
      '1.02',
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
          '(KHTML, like Gecko) Version/26.0 Safari/605.1.15',
      {
        'clientName': 'VISIONOS',
        'clientVersion': '1.02',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
        'osName': 'visionOS',
        'osVersion': '26.5.23O471',
        'hl': 'en',
        'gl': 'US',
      },
    ),
    ItClient(
      'VISIONOS_0_1',
      101,
      '0.1',
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 14_6) AppleWebKit/605.1.15 '
          '(KHTML, like Gecko) Version/17.5 Safari/605.1.15',
      {
        'clientName': 'VISIONOS',
        'clientVersion': '0.1',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice14,1',
        'osName': 'visionOS',
        'osVersion': '1.3.21O771',
        'hl': 'en',
        'gl': 'US',
      },
    ),
    // Cadangan terakhir: format gabungan (itag 18), tanpa PO token.
    ItClient(
      'ANDROID',
      3,
      '21.26.364',
      'com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip',
      {
        'clientName': 'ANDROID',
        'clientVersion': '21.26.364',
        'androidSdkVersion': 30,
        'osName': 'Android',
        'osVersion': '11',
        'hl': 'en',
        'gl': 'US',
      },
      muxedOnly: true,
    ),
  ];

  static final _http = http.Client();

  // ── Sesi / config ──────────────────────────────────────────

  static WatchConfig? _cfg;
  static String? _cfgVideo;
  static DateTime _cfgAt = DateTime.fromMillisecondsSinceEpoch(0);

  static final _reVisitor =
      RegExp(r'"(?:VISITOR_DATA|visitorData)"\s*:\s*"([^"]+)"');
  static final _reSts1 = RegExp(r'(?:signatureTimestamp|sts)"?\s*:\s*([0-9]{5})');
  static final _reSts2 = RegExp(r'"STS":\s*([0-9]{5})');

  /// Ambil visitorData + signatureTimestamp dari halaman watch.
  static Future<WatchConfig> fetchConfig(String videoId) async {
    final now = DateTime.now();
    if (_cfg != null &&
        now.difference(_cfgAt) < const Duration(minutes: 10) &&
        (_cfg!.visitorData ?? '').isNotEmpty) {
      return _cfg!;
    }
    String? vd;
    String? sts;
    try {
      final r = await _http.get(
        Uri.parse('https://www.youtube.com/watch?v=$videoId'
            '&bpctr=9999999999&has_verified=1'),
        headers: {
          'User-Agent': _webUa,
          'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Accept-Language': 'en-US,en;q=0.9',
          'Cookie': 'SOCS=CAI; PREF=hl=en&gl=US',
        },
      ).timeout(const Duration(seconds: 12));
      if (r.statusCode == 200) {
        final html = utf8.decode(r.bodyBytes, allowMalformed: true);
        vd = _reVisitor.firstMatch(html)?.group(1);
        sts = _reSts1.firstMatch(html)?.group(1) ??
            _reSts2.firstMatch(html)?.group(1);
      }
    } catch (_) {}
    if (vd == null || vd.isEmpty) vd = await fetchVisitorData();
    final cfg = WatchConfig(vd, sts);
    if (vd != null && vd.isNotEmpty) {
      _cfg = cfg;
      _cfgVideo = videoId;
      _cfgAt = now;
    }
    return cfg;
  }

  /// visitorData baru: service worker dulu, lalu halaman beranda.
  static Future<String?> fetchVisitorData() async {
    try {
      final r = await _http.get(
        Uri.parse('https://www.youtube.com/sw.js_data'),
        headers: {
          'User-Agent': _webUa,
          'Accept': 'application/json,text/plain,*/*',
          'Accept-Language': 'en-US,en;q=0.9',
        },
      ).timeout(const Duration(seconds: 10));
      if (r.statusCode == 200) {
        var body = utf8.decode(r.bodyBytes, allowMalformed: true);
        if (body.startsWith(")]}'")) body = body.substring(4);
        try {
          final j = jsonDecode(body);
          final v = j[0][2][0][0][13];
          if (v is String && v.isNotEmpty) return v;
        } catch (_) {}
        final m = RegExp(r'"(Cg[A-Za-z0-9_%\-]{10,})"').firstMatch(body);
        if (m != null) return m.group(1);
      }
    } catch (_) {}
    try {
      final r = await _http.get(
        Uri.parse('https://music.youtube.com'),
        headers: {
          'User-Agent': _webUa,
          'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Accept-Language': 'en-US,en;q=0.9',
        },
      ).timeout(const Duration(seconds: 10));
      final html = utf8.decode(r.bodyBytes, allowMalformed: true);
      return _reVisitor.firstMatch(html)?.group(1);
    } catch (_) {
      return null;
    }
  }

  // ── Request player ─────────────────────────────────────────

  static Future<Map<String, dynamic>> _post(
      String videoId, ItClient c, WatchConfig cfg) async {
    final ctx = Map<String, dynamic>.from(c.context);
    if (cfg.visitorData != null) ctx['visitorData'] = cfg.visitorData;
    final body = jsonEncode({
      'videoId': videoId,
      'contentCheckOk': true,
      'racyCheckOk': true,
      'context': {'client': ctx},
      'playbackContext': {
        'contentPlaybackContext': {
          'html5Preference': 'HTML5_PREF_WANTS',
          if (cfg.sts != null) 'signatureTimestamp': int.tryParse(cfg.sts!),
        },
      },
    });
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': c.userAgent,
      'X-Goog-Api-Format-Version': '1',
      'X-YouTube-Client-Name': '${c.id}',
      'X-YouTube-Client-Version': c.version,
      'Origin': 'https://www.youtube.com',
      'Accept-Language': 'en-US,en;q=0.9',
      if (cfg.visitorData != null) 'X-Goog-Visitor-Id': cfg.visitorData!,
    };
    final r = await _http
        .post(Uri.parse(_endpoint), headers: headers, body: body)
        .timeout(const Duration(seconds: 8)); // anggaran 8 dtk/client
    if (r.statusCode != 200) throw Exception('player HTTP ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  static bool _approvedMediaUrl(Uri u) =>
      u.scheme == 'https' &&
      (u.host == 'googlevideo.com' || u.host.endsWith('.googlevideo.com')) &&
      u.path == '/videoplayback';

  static bool _hasDrm(Map<String, dynamic> m) {
    for (final k in m.keys) {
      final l = k.toLowerCase();
      if (l.contains('drm') || l.contains('contentprotection')) return true;
    }
    return false;
  }

  /// Skor format: audio asli > dubbing, mp4 > webm, bitrate tinggi.
  static int _score(Map<String, dynamic> m) {
    var s = 0;
    final url = Uri.tryParse(m['url'] as String? ?? '');
    final xtags = url?.queryParameters['xtags'] ?? '';
    if (xtags.contains('acont=original')) s += 1000;
    if (xtags.contains('acont=dubbed') || xtags.contains('acont=descriptive')) {
      s -= 5000;
    }
    final track = m['audioTrack'];
    if (track is Map && track['audioIsDefault'] == false) s -= 2000;
    if ((m['mimeType'] as String? ?? '').contains('mp4')) s += 500;
    final kbps = ((m['bitrate'] as num?) ?? 0).toInt() ~/ 1000;
    final q = settings.b('a_dataSaver') ? 0 : settings.i('a_quality');
    // Tinggi: bitrate terbesar. Sedang: dekat 128 kbps. Rendah: terkecil.
    s += q == 2 ? kbps : (q == 1 ? -(kbps - 128).abs() : -kbps);
    return s;
  }

  static ItStream _pick(Map<String, dynamic> data, ItClient c) {
    final status = data['playabilityStatus']?['status'];
    if (status != 'OK') {
      final reason = data['playabilityStatus']?['reason'] ?? '';
      throw Exception('playability $status $reason'.trim());
    }
    final sd = data['streamingData'] as Map<String, dynamic>?;
    if (sd == null) throw Exception('tanpa streamingData');

    final adaptive = (sd['adaptiveFormats'] as List?) ?? [];
    final progressive = (sd['formats'] as List?) ?? [];
    var pool = <Map<String, dynamic>>[];
    if (!c.muxedOnly) {
      for (final f in adaptive) {
        final m = f as Map<String, dynamic>;
        if ((m['mimeType'] as String? ?? '').startsWith('audio/') &&
            m['url'] is String &&
            !_hasDrm(m)) {
          pool.add(m);
        }
      }
    }
    if (pool.isEmpty) {
      for (final f in progressive) {
        final m = f as Map<String, dynamic>;
        if (m['url'] is String &&
            (m['mimeType'] as String? ?? '').startsWith('video/mp4') &&
            !_hasDrm(m)) {
          pool.add(m);
        }
      }
    }
    if (pool.isEmpty) {
      final sabr = sd['serverAbrStreamingUrl'] != null;
      throw Exception(sabr
          ? 'hanya SABR (belum didukung)'
          : 'tidak ada audio dengan URL langsung');
    }
    pool.sort((a, b) => _score(a).compareTo(_score(b)));
    final best = pool.last;

    final url = Uri.parse(best['url'] as String);
    if (!_approvedMediaUrl(url)) throw Exception('URL media tidak dikenal');
    final size = int.tryParse('${best['contentLength'] ?? ''}') ??
        int.tryParse(url.queryParameters['clen'] ?? '') ??
        0;
    if (size <= 0) throw Exception('ukuran stream tidak diketahui');
    final mime = (best['mimeType'] as String).split(';').first;
    return ItStream(url, size, mime, c.mediaHeaders,
        c.muxedOnly ? '${c.name}/18' : c.name,
        hasN: url.queryParameters.containsKey('n'));
  }

  /// URL video MP4 (H.264, maks 720p) langsung dari respons player, untuk MV.
  /// Semua client diminta sekaligus. 480p didahulukan supaya cepat tampil.
  static Future<List<(Uri, Map<String, String>, String)>> videos(
      String videoId) async {
    final cfg = await fetchConfig(videoId);
    final results = await Future.wait(clients.map((c) async {
      final out = <(int, Uri, Map<String, String>, String)>[];
      try {
        final data = await _post(videoId, c, cfg);
        if (data['playabilityStatus']?['status'] != 'OK') return out;
        final sd = data['streamingData'] as Map<String, dynamic>?;
        if (sd == null) return out;
        final list = (c.muxedOnly ? sd['formats'] : sd['adaptiveFormats'])
                as List? ??
            const [];
        for (final f in list) {
          final m = f as Map<String, dynamic>;
          final mime = m['mimeType'] as String? ?? '';
          final raw = m['url'];
          final h = (m['height'] as num?)?.toInt() ?? 0;
          if (raw is! String || _hasDrm(m)) continue;
          if (!mime.startsWith('video/mp4') || !mime.contains('avc1')) continue;
          if (h > 720) continue;
          final url = Uri.parse(raw);
          if (!_approvedMediaUrl(url)) continue;
          // Makin kecil makin diutamakan: dekat 360p.
          out.add(((h - 360).abs(), url, c.mediaHeaders, '${c.name} ${h}p'));
        }
      } catch (_) {}
      out.sort((a, b) => a.$1.compareTo(b.$1));
      return out.take(1).toList();
    }));
    return [
      for (final r in results)
        for (final e in r) (e.$2, e.$3, e.$4),
    ];
  }

  /// Minta semua client sekaligus; kembalikan kandidat sesuai urutan
  /// prioritas. Alasan gagal tiap client dicatat di [errors].
  static Future<List<ItStream>> extract(
      String videoId, List<String> errors) async {
    final cfg = await fetchConfig(videoId);
    if ((cfg.visitorData ?? '').isEmpty) {
      errors.add('visitorData kosong (tidak bisa ambil dari YouTube)');
    }
    final results = await Future.wait(clients.map((c) async {
      try {
        final data = await _post(videoId, c, cfg);
        return _pick(data, c);
      } catch (e) {
        errors.add('${c.name}: $e');
        return null;
      }
    }));
    return results.whereType<ItStream>().toList();
  }
}
