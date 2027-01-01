import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'extras_store.dart';
import 'fb_auth.dart';
import 'song.dart';
import 'theme.dart';
import 'widgets.dart';

/// Tempel URL Firebase Realtime Database kamu di sini (tanpa "/" di akhir).
const playlistDbUrl =
    'https://kas-bersama-11f86-default-rtdb.asia-southeast1.firebasedatabase.app';

/// Berbagi playlist lewat kode undangan.
class PlaylistShare {
  static const _chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// Kirim isi playlist ke server. Kodenya tetap untuk playlist yang sama.
  static Future<String> publish(String name) async {
    if (playlistDbUrl.isEmpty) throw 'Server playlist belum diatur.';
    final p = await SharedPreferences.getInstance();
    var code = p.getString('code_$name');
    if (code == null) {
      final r = Random.secure();
      code = List.generate(8, (_) => _chars[r.nextInt(_chars.length)]).join();
    }
    final songs = Extras.playlists.value[name] ?? const <Song>[];
    final url = await fbUri(code);
    final res = await http
        .put(url,
            body: jsonEncode({
              'owner': fbUid,
              'name': name,
              'songs': [for (final s in songs) s.toJson()],
            }))
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) throw 'Gagal membagikan (${res.statusCode}).';
    await p.setString('code_$name', code);
    return code;
  }

  /// Perbarui di server kalau playlist ini pernah dibagikan.
  static Future<void> sync(String name) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (p.getString('code_$name') != null) await publish(name);
    } catch (_) {}
  }

  static Future<void> remove(String name) async {
    try {
      final p = await SharedPreferences.getInstance();
      final code = p.getString('code_$name');
      if (code == null) return;
      await p.remove('code_$name');
      await http.delete(await fbUri(code)).timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  static Future<(String, List<Song>)?> fetch(String code) async {
    if (playlistDbUrl.isEmpty) throw 'Server playlist belum diatur.';
    final res =
        await http.get(await fbUri(code)).timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) throw 'Gagal mengambil (${res.statusCode}).';
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    if (j == null) return null;
    return (
      j['name'] as String,
      [
        for (final s in (j['songs'] as List? ?? const []))
          Song.fromJson(s as Map<String, dynamic>)
      ],
    );
  }
}

void _say(BuildContext c, String m) {
  if (c.mounted) {
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
  }
}

Future<void> shareCode(BuildContext context, String name) async {
  try {
    final code = await PlaylistShare.publish(name);
    await Clipboard.setData(ClipboardData(text: code));
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Kode undangan (sudah disalin)'),
        content: SelectableText(code,
            style: const TextStyle(fontSize: 30, letterSpacing: 4)),
      ),
    );
  } catch (e) {
    if (context.mounted) _say(context, '$e');
  }
}

Future<void> joinByCode(BuildContext context) async {
  var typed = '';
  final code = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Masukkan kode playlist'),
      content: TextField(
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        onChanged: (v) => typed = v,
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, typed),
            child: const Text('Buka')),
      ],
    ),
  );
  final clean =
      (code ?? '').toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  if (clean.isEmpty) return;
  try {
    final found = await PlaylistShare.fetch(clean);
    if (!context.mounted) return;
    if (found == null) return _say(context, 'Kode tidak ditemukan.');
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => _SharedPage(found.$1, found.$2)));
  } catch (e) {
    if (context.mounted) _say(context, '$e');
  }
}

class _SharedPage extends StatelessWidget {
  const _SharedPage(this.name, this.songs);
  final String name;
  final List<Song> songs;

  Future<void> _save(BuildContext context) async {
    // Nama yang sudah dipakai tidak ditimpa.
    var target = name;
    for (var i = 2; Extras.playlists.value.containsKey(target); i++) {
      target = '$name ($i)';
    }
    await Extras.createPlaylist(target);
    for (final s in songs) {
      await Extras.addToPlaylist(target, s);
    }
    if (context.mounted) _say(context, 'Disimpan sebagai "$target"');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(backgroundColor: C.bg, title: Text(name), actions: [
          IconButton(
              tooltip: 'Simpan ke playlist saya',
              icon: const Icon(Icons.library_add_rounded),
              onPressed: () => _save(context)),
        ]),
        body: ListView.builder(
          itemCount: songs.length,
          itemBuilder: (ctx, i) => SongTile(
              song: songs[i], onTap: () => playAndOpen(ctx, songs[i], songs)),
        ),
      );
}
