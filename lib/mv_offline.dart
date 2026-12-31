import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'mv_proxy.dart';
import 'video_service.dart';

/// MV tersimpan untuk lagu yang diunduh.
class MvOffline {
  static Future<File> _file(String id) async => File(
      '${(await getApplicationDocumentsDirectory()).path}/mv_$id.mp4');

  static Future<File?> get(String id) async {
    final f = await _file(id);
    return f.existsSync() ? f : null;
  }

  static Future<void> delete(String id) async {
    final f = await _file(id);
    if (f.existsSync()) await f.delete();
  }

  /// false kalau tidak ada video, atau videonya cuma gambar diam
  /// (bitrate-nya sangat kecil dibanding MV sungguhan).
  static Future<bool> hasMv(String id) async {
    var cands = await VideoService.fast(id);
    if (cands.isEmpty) cands = await VideoService.forClient(id, 0);
    if (cands.isEmpty) return false;
    final q = cands.first.url.queryParameters;
    final bytes = int.tryParse(q['clen'] ?? '');
    final seconds = double.tryParse(q['dur'] ?? '');
    if (bytes == null || seconds == null || seconds <= 0) return true;
    // itag 18 sudah berisi suara, jadi batasnya lebih tinggi.
    return bytes * 8 / seconds > (q['itag'] == '18' ? 200000 : 100000);
  }

  /// Unduh MV (kalau ada). Gagal tidak membatalkan unduhan lagunya.
  static Future<void> save(String id) async {
    await VideoService.loadQuality();
    if (VideoService.quality > 360) {
      for (final c in await VideoService.hd(id)) {
        if (await _fetch(id, c)) return;
      }
    }
    var cands = await VideoService.fast(id);
    for (var i = -1; i < VideoService.clientCount; i++) {
      if (i >= 0) cands = await VideoService.forClient(id, i);
      for (final c in cands) {
        if (await _fetch(id, c)) return;
      }
    }
  }

  static Future<bool> _fetch(String id, MvCandidate c) async {
    final client = http.Client();
    final part = File('${(await _file(id)).path}.part');
    try {
      final req = http.Request('GET', await MvProxy.wrap(c.url, c.headers))
        ..headers.addAll(c.headers);
      final r = await client.send(req).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return false;
      await r.stream
          .timeout(const Duration(seconds: 20))
          .pipe(part.openWrite());
      final size = await part.length();
      if (size == 0 || (r.contentLength != null && size != r.contentLength)) {
        return false;
      }
      await part.rename((await _file(id)).path);
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close();
      if (part.existsSync()) part.deleteSync();
    }
  }
}
