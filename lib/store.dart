import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'song.dart';

/// Penyimpanan lokal: lagu disukai, riwayat putar, hitungan putar
/// (untuk "Paling sering diputar" / "Artis favorit"), dan riwayat pencarian.
class Store {
  static final liked = ValueNotifier<List<Song>>([]);
  static final recent = ValueNotifier<List<Song>>([]);
  static final history = ValueNotifier<List<String>>([]);

  /// id lagu -> (lagu, jumlah putar, waktu putar terakhir dalam ms)
  static final _stats = <String, (Song, int, int)>{};

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final l = p.getString('liked_songs');
      final r = p.getString('recent_songs');
      if (l != null && l.isNotEmpty) liked.value = Song.decodeList(l);
      if (r != null && r.isNotEmpty) recent.value = Song.decodeList(r);
      final h = p.getStringList('search_history');
      if (h != null) history.value = h;
      final st = p.getString('play_stats');
      if (st != null && st.isNotEmpty) {
        final m = jsonDecode(st) as Map<String, dynamic>;
        for (final e in m.entries) {
          final v = e.value as Map<String, dynamic>;
          _stats[e.key] = (
            Song.fromJson(v['s'] as Map<String, dynamic>),
            (v['n'] as int?) ?? 1,
            (v['t'] as int?) ?? 0,
          );
        }
      }
    } catch (_) {
      // data rusak: mulai dari kosong
    }
  }

  // ── Statistik putar ─────────────────────────────────────

  /// Lagu yang paling sering diputar, terbanyak dulu.
  static List<Song> topSongs([int n = 6]) {
    final l = _stats.values.toList()
      ..sort((a, b) {
        final c = b.$2.compareTo(a.$2);
        return c != 0 ? c : b.$3.compareTo(a.$3);
      });
    return l.take(n).map((e) => e.$1).toList();
  }

  /// Artis yang paling sering didengar: (nama, gambar, jumlah putar).
  /// Gambar diambil dari lagu artis itu yang paling sering diputar.
  static List<(String, String, int)> topArtists([int n = 10]) {
    final total = <String, int>{};
    final best = <String, (Song, int)>{};
    for (final e in _stats.values) {
      final name = e.$1.artist.trim();
      if (name.length < 2 || name.toLowerCase() == 'unknown') continue;
      total[name] = (total[name] ?? 0) + e.$2;
      final b = best[name];
      if (b == null || e.$2 > b.$2) best[name] = (e.$1, e.$2);
    }
    final names = total.keys.toList()
      ..sort((a, b) => total[b]!.compareTo(total[a]!));
    return [
      for (final a in names.take(n)) (a, best[a]!.$1.thumbnail, total[a]!),
    ];
  }

  static Future<void> _saveStats() async {
    try {
      // Simpan paling banyak 300 lagu: buang yang paling jarang diputar.
      if (_stats.length > 300) {
        final keys = _stats.keys.toList()
          ..sort((a, b) => _stats[a]!.$2.compareTo(_stats[b]!.$2));
        for (final k in keys.take(_stats.length - 300)) {
          _stats.remove(k);
        }
      }
      final p = await SharedPreferences.getInstance();
      await p.setString(
        'play_stats',
        jsonEncode({
          for (final e in _stats.entries)
            e.key: {'s': e.value.$1.toJson(), 'n': e.value.$2, 't': e.value.$3},
        }),
      );
    } catch (_) {}
  }

  // ── Riwayat pencarian ───────────────────────────────────

  static Future<void> addHistory(String q) async {
    q = q.trim();
    if (q.isEmpty) return;
    final list = List<String>.from(history.value)
      ..removeWhere((e) => e.toLowerCase() == q.toLowerCase());
    list.insert(0, q);
    if (list.length > 12) list.removeRange(12, list.length);
    history.value = list;
    final p = await SharedPreferences.getInstance();
    await p.setStringList('search_history', list);
  }

  static Future<void> removeHistory(String q) async {
    final list = List<String>.from(history.value)..remove(q);
    history.value = list;
    final p = await SharedPreferences.getInstance();
    await p.setStringList('search_history', list);
  }

  static bool isLiked(String id) => liked.value.any((s) => s.id == id);

  static Future<void> toggleLike(Song s) async {
    final list = List<Song>.from(liked.value);
    final i = list.indexWhere((e) => e.id == s.id);
    if (i >= 0) {
      list.removeAt(i);
    } else {
      list.insert(0, s);
    }
    liked.value = list;
    final p = await SharedPreferences.getInstance();
    await p.setString('liked_songs', Song.encodeList(list));
  }

  static Future<void> addRecent(Song s) async {
    final list = List<Song>.from(recent.value)..removeWhere((e) => e.id == s.id);
    list.insert(0, s);
    if (list.length > 30) list.removeRange(30, list.length);
    final old = _stats[s.id];
    _stats[s.id] = (s, (old?.$2 ?? 0) + 1, DateTime.now().millisecondsSinceEpoch);
    recent.value = list;
    _saveStats();
    final p = await SharedPreferences.getInstance();
    await p.setString('recent_songs', Song.encodeList(list));
  }
}
