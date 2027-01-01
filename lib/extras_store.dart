import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'mv_offline.dart';
import 'playlist_share.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'song.dart';
import 'tools_page.dart';
import 'yt_service.dart';

/// Penyimpanan tambahan untuk menu pemutar: playlist buatan sendiri,
/// speed dial (lagu yang disematkan), dan lagu yang diunduh untuk offline.
class Extras {
  static const _kPlaylists = 'playlists_v1';
  static Future<void> _queue = Future.value();
  static const _kDial = 'speed_dial_v1';
  static const _kDownloads = 'downloads_v1';
  static const _kLyricOff = 'lyric_delay_';

  /// nama playlist -> isi
  static final playlists = ValueNotifier<Map<String, List<Song>>>({});
  static final speedDial = ValueNotifier<List<Song>>([]);
  static final downloads = ValueNotifier<List<Song>>([]);

  /// id lagu -> progres unduhan 0..1 (ada selama proses berjalan)
  static final progress = ValueNotifier<Map<String, double>>({});

  static String _dir = '';

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final pl = p.getString(_kPlaylists);
      if (pl != null && pl.isNotEmpty) {
        final raw = jsonDecode(pl) as Map<String, dynamic>;
        playlists.value = {
          for (final e in raw.entries)
            e.key: Song.decodeList(jsonEncode(e.value)),
        };
      }
      final d = p.getString(_kDial);
      if (d != null && d.isNotEmpty) speedDial.value = Song.decodeList(d);
      final dl = p.getString(_kDownloads);
      if (dl != null && dl.isNotEmpty) {
        // Buang yang filenya sudah tidak ada.
        final all = Song.decodeList(dl);
        final ok = <Song>[];
        for (final s in all) {
          final path = await _pathFor(s.id);
          if (File(path).existsSync()) ok.add(s);
        }
        downloads.value = ok;
      }
    } catch (_) {
      // data rusak: mulai dari kosong
    }
  }

  // ── Playlist ────────────────────────────────────────────

  static Future<void> _savePlaylists() async {
    try {
      final p = await SharedPreferences.getInstance();
      final out = <String, dynamic>{
        for (final e in playlists.value.entries)
          e.key: e.value.map((s) => s.toJson()).toList(),
      };
      await p.setString(_kPlaylists, jsonEncode(out));
    } catch (_) {}
  }

  static Future<void> createPlaylist(String name) async {
    final n = name.trim();
    if (n.isEmpty || playlists.value.containsKey(n)) return;
    playlists.value = {...playlists.value, n: <Song>[]};
    await _savePlaylists();
  }

  /// true = ditambahkan, false = sudah ada di playlist itu.
  static Future<bool> addToPlaylist(String name, Song s) async {
    final cur = playlists.value[name];
    if (cur == null) return false;
    if (cur.any((e) => e.id == s.id)) return false;
    playlists.value = {
      ...playlists.value,
      name: [...cur, s],
    };
    await _savePlaylists();
    // Unduh otomatis (musik saja) supaya bisa diputar offline, satu per satu.
    _queue = _queue.then((_) async {
      if (await canAutoDownload()) await download(s);
    }).catchError((Object _) {});
    PlaylistShare.sync(name);
    return true;
  }

  static Future<void> removeFromPlaylist(String name, String id) async {
    final cur = playlists.value[name];
    if (cur == null) return;
    playlists.value = {
      ...playlists.value,
      name: cur.where((e) => e.id != id).toList(),
    };
    await _savePlaylists();
    PlaylistShare.sync(name);
  }

  static Future<void> deletePlaylist(String name) async {
    final m = Map<String, List<Song>>.from(playlists.value)..remove(name);
    playlists.value = m;
    await _savePlaylists();
    PlaylistShare.remove(name);
  }

  // ── Speed dial ──────────────────────────────────────────

  static bool isPinned(String id) => speedDial.value.any((s) => s.id == id);

  static Future<void> togglePin(Song s) async {
    final list = List<Song>.from(speedDial.value);
    final i = list.indexWhere((e) => e.id == s.id);
    if (i >= 0) {
      list.removeAt(i);
    } else {
      list.insert(0, s);
      if (list.length > 9) list.removeRange(9, list.length);
    }
    speedDial.value = list;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kDial, Song.encodeList(list));
    } catch (_) {}
  }

  // ── Unduhan ─────────────────────────────────────────────

  static Future<String> _pathFor(String id) async {
    if (_dir.isEmpty) {
      final d = await getApplicationDocumentsDirectory();
      final dir = Directory('${d.path}/offline');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      _dir = dir.path;
    }
    return '$_dir/$id.m4a';
  }

  static bool isDownloaded(String id) => downloads.value.any((s) => s.id == id);

  /// Path file lokal kalau lagu sudah diunduh, kalau belum null.
  static Future<String?> localPath(String id) async {
    if (!isDownloaded(id)) return null;
    final p = await _pathFor(id);
    return File(p).existsSync() ? p : null;
  }

  /// Unduh audio lagu ke penyimpanan aplikasi. Lempar Exception kalau gagal.
  static Future<void> download(Song s, {bool mv = false}) async {
    if (isDownloaded(s.id) || progress.value.containsKey(s.id)) return;
    void setProg(double v) =>
        progress.value = {...progress.value, s.id: v};
    setProg(0);
    IOSink? sink;
    File? part;
    try {
      final src = await YtService().resolve(s.id);
      if (src == null) throw Exception(YtService().lastError ?? 'gagal');
      final path = await _pathFor(s.id);
      part = File('$path.part');
      sink = part.openWrite();
      var got = 0;
      int? total;
      while (true) {
        final r = await src.request(got, null);
        total ??= r.sourceLength;
        var chunkBytes = 0;
        await for (final c in r.stream) {
          sink.add(c);
          got += c.length;
          chunkBytes += c.length;
          if (total != null && total > 0) {
            setProg((got / total).clamp(0.0, 1.0).toDouble());
          }
        }
        if (chunkBytes == 0) break;
        if (total == null || got >= total) break;
      }
      await sink.flush();
      await sink.close();
      sink = null;
      await part.rename(path);
      final list = [s, ...downloads.value.where((e) => e.id != s.id)];
      downloads.value = list;
      final p = await SharedPreferences.getInstance();
      await p.setString(_kDownloads, Song.encodeList(list));
      // MV menyusul di belakang layar; lagunya sudah bisa dipakai.
      if (!mv) return;
      MvOffline.save(s.id).then((_) async {
        if (!isDownloaded(s.id)) await MvOffline.delete(s.id);
      }).catchError((Object _) {});
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (part != null && part.existsSync()) part.deleteSync();
      } catch (_) {}
      rethrow;
    } finally {
      final m = Map<String, double>.from(progress.value)..remove(s.id);
      progress.value = m;
    }
  }

  static Future<void> removeDownload(String id) async {
    await MvOffline.delete(id);
    try {
      final path = await _pathFor(id);
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
    final list = downloads.value.where((e) => e.id != id).toList();
    downloads.value = list;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kDownloads, Song.encodeList(list));
    } catch (_) {}
  }

  // ── Penundaan lirik per lagu (ms) ───────────────────────

  static Future<int> lyricDelay(String id) async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getInt('$_kLyricOff$id') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> setLyricDelay(String id, int ms) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (ms == 0) {
        await p.remove('$_kLyricOff$id');
      } else {
        await p.setInt('$_kLyricOff$id', ms);
      }
    } catch (_) {}
  }
}
