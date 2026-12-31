import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'extras_store.dart';
import 'song.dart';
import 'yt_service.dart';

/// 8D sungguhan yang dihitung di dalam aplikasi (EightD.kt), tidak memakai
/// efek audio bawaan HP. Karena itu hasilnya sama di semua merek / ROM.
///
/// Alur: audio lagu diunduh (atau berkas unduhan dipakai), diolah native jadi
/// WAV 8D, lalu pemutar berpindah ke WAV itu di posisi yang sama. WAV disimpan
/// di cache; hanya lagu terakhir yang disimpan.
class EightD {
  EightD._();

  static const _ch = MethodChannel('com.mady.junpacong/fx');

  /// Pesan galat terakhir, untuk ditampilkan kalau 8D gagal disiapkan.
  static String? lastError;

  static String _dir = '';

  static Future<String> _dirPath() async {
    if (_dir.isEmpty) {
      final t = await getTemporaryDirectory();
      final d = Directory('${t.path}/eight_d');
      if (!d.existsSync()) d.createSync(recursive: true);
      _dir = d.path;
    }
    return _dir;
  }

  /// Path WAV 8D lagu ini kalau sudah pernah dibuat, kalau belum null.
  static Future<String?> cached(String id) async {
    try {
      final f = File('${await _dirPath()}/$id.wav');
      if (f.existsSync() && f.lengthSync() > 1024) return f.path;
    } catch (_) {}
    return null;
  }

  /// Hentikan render yang sedang berjalan di native.
  static Future<void> cancel() async {
    try {
      await _ch.invokeMethod<bool>('cancel8d');
    } catch (_) {}
  }

  /// Buang berkas lagu lain supaya cache tidak menumpuk.
  static Future<void> _cleanup(String keepId) async {
    try {
      for (final e in Directory(await _dirPath()).listSync()) {
        final name = e.uri.pathSegments.isEmpty ? '' : e.uri.pathSegments.last;
        if (name.startsWith(keepId)) continue;
        try {
          e.deleteSync();
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Unduh audio lagu ke [path]. false kalau gagal atau dibatalkan.
  static Future<bool> _fetch(
      String id, String path, bool Function() stale) async {
    final src = await YtService().resolve(id);
    if (src == null) {
      lastError =
          'sumber: ${YtService().lastError ?? 'audio tidak ditemukan'}';
      return false;
    }
    final f = File(path);
    final sink = f.openWrite();
    var ok = true;
    try {
      var got = 0;
      int? total;
      while (true) {
        if (stale()) {
          ok = false;
          break;
        }
        final r = await src.request(got, null);
        total ??= r.sourceLength;
        var chunk = 0;
        await for (final c in r.stream) {
          sink.add(c);
          got += c.length;
          chunk += c.length;
        }
        if (chunk == 0) break;
        if (total == null || got >= total) break;
      }
      await sink.flush();
    } catch (e) {
      lastError = 'unduh gagal: $e';
      ok = false;
    } finally {
      try {
        await sink.close();
      } catch (_) {}
    }
    if (!ok) {
      try {
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
    return ok;
  }

  /// Buat WAV 8D untuk [s]. Mengembalikan path-nya, atau null kalau gagal atau
  /// [stale] menjadi true (dibatalkan). Bedakan keduanya lewat [stale].
  static Future<String?> render(Song s,
      {required bool Function() stale, double period = 8.0}) async {
    lastError = null;
    try {
      final hit = await cached(s.id);
      if (hit != null) return hit;
      final dir = await _dirPath();
      await _cleanup(s.id);

      var srcPath = await Extras.localPath(s.id);
      var temp = false;
      if (srcPath == null) {
        srcPath = '$dir/${s.id}.src';
        temp = true;
        if (!await _fetch(s.id, srcPath, stale)) return null;
      }
      if (stale()) {
        if (temp) _rm(srcPath);
        return null;
      }

      final part = '$dir/${s.id}.wav.part';
      final r = await _ch.invokeMapMethod<String, dynamic>(
          'render8d', {'src': srcPath, 'out': part, 'period': period});
      if (temp) _rm(srcPath);
      if (r == null || r['ok'] != true) {
        lastError = 'olah audio: ${r?['msg'] ?? 'gagal'}';
        _rm(part);
        return null;
      }
      if (stale()) {
        _rm(part);
        return null;
      }
      final fin = '$dir/${s.id}.wav';
      await File(part).rename(fin);
      return fin;
    } catch (e) {
      lastError = '$e';
      return null;
    }
  }

  static void _rm(String p) {
    try {
      final f = File(p);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
}
