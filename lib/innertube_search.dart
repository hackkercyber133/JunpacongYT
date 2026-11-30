import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

/// Satu hasil video mentah dari pencarian InnerTube.
class ItVideo {
  final String id;
  final String title;
  final String channel;
  final String? length; // "3:45"
  const ItVideo(this.id, this.title, this.channel, this.length);
}

/// Pencarian lewat endpoint InnerTube (yang sama dipakai situs YouTube),
/// tanpa kuota Data API dan tanpa youtube_explode. Dipakai sebagai jalur
/// utama pencarian dan beranda.
class InnerTubeSearch {
  static final _http = http.Client();

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/138.0.0.0 Safari/537.36';

  // Filter "hanya video" (protobuf yang sudah di-base64).
  static const _videoFilter = 'EgIQAQ%3D%3D';

  static const _attempts = <(String, String, String)>[
    // (nama, versi client, query tambahan pada URL)
    ('WEB', '2.20260115.01.00', ''),
    ('WEB', '2.20250925.01.00', '&key=AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8'),
    ('MWEB', '2.20260115.01.00', ''),
  ];

  /// Cari video. Kosong kalau semua percobaan gagal; alasannya masuk
  /// ke [errors].
  static Future<List<ItVideo>> search(String query, List<String> errors,
      {int max = 20}) async {
    for (final (name, ver, extra) in _attempts) {
      try {
        final uri = Uri.parse(
            'https://www.youtube.com/youtubei/v1/search?prettyPrint=false$extra');
        final body = jsonEncode({
          'context': {
            'client': {
              'clientName': name,
              'clientVersion': ver,
              'hl': 'id',
              'gl': 'ID',
            },
          },
          'query': query,
          'params': Uri.decodeComponent(_videoFilter),
        });
        final r = await _http
            .post(uri,
                headers: {
                  'Content-Type': 'application/json',
                  'User-Agent': _ua,
                  'Origin': 'https://www.youtube.com',
                  'X-Youtube-Client-Name': name == 'WEB' ? '1' : '2',
                  'X-Youtube-Client-Version': ver,
                  'Accept-Language': 'id-ID,id;q=0.9,en;q=0.8',
                },
                body: body)
            .timeout(const Duration(seconds: 12));
        if (r.statusCode != 200) {
          errors.add('search $name: HTTP ${r.statusCode}');
          continue;
        }
        final data = jsonDecode(utf8.decode(r.bodyBytes));
        final out = <ItVideo>[];
        _walk(data, out, max);
        if (out.isNotEmpty) return out;
        errors.add('search $name: tanpa hasil');
      } catch (e) {
        errors.add('search $name: $e');
      }
    }
    return const [];
  }

  // Telusuri seluruh JSON dan ambil setiap "videoRenderer" (tahan terhadap
  // perubahan susunan halaman hasil).
  static void _walk(dynamic node, List<ItVideo> out, int max) {
    if (out.length >= max) return;
    if (node is Map) {
      final v = node['videoRenderer'];
      if (v is Map) {
        final id = v['videoId'];
        final len = v['lengthText'] is Map
            ? (v['lengthText']['simpleText'] as String?)
            : null;
        // Tanpa durasi = siaran langsung / belum tayang: lewati.
        if (id is String && len != null && !out.any((e) => e.id == id)) {
          out.add(ItVideo(id, _text(v['title']) ?? 'Unknown',
              _text(v['ownerText']) ?? _text(v['longBylineText']) ?? 'Unknown', len));
        }
        return;
      }
      for (final c in node.values) {
        _walk(c, out, max);
        if (out.length >= max) return;
      }
    } else if (node is List) {
      for (final c in node) {
        _walk(c, out, max);
        if (out.length >= max) return;
      }
    }
  }

  static String? _text(dynamic t) {
    if (t is! Map) return null;
    if (t['simpleText'] is String) return t['simpleText'] as String;
    final runs = t['runs'];
    if (runs is List && runs.isNotEmpty) {
      return runs.map((e) => e is Map ? '${e['text'] ?? ''}' : '').join();
    }
    return null;
  }
}
