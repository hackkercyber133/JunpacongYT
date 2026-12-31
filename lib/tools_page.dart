import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'audio_handler.dart';
import 'extras_store.dart';
import 'mv_offline.dart';
import 'playlist_share.dart';
import 'song.dart';
import 'theme.dart';
import 'username.dart';
import 'widgets.dart';

/// false kalau "hanya WiFi" aktif dan HP sedang tidak memakai WiFi.
Future<bool> canAutoDownload() async {
  final p = await SharedPreferences.getInstance();
  if (!(p.getBool('wifi_only') ?? false)) return true;
  final nets = await NetworkInterface.list();
  return nets.any((n) => n.name.startsWith('wlan'));
}

String _newCode() {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = Random.secure();
  return List.generate(10, (_) => chars[r.nextInt(chars.length)]).join();
}

Uri _url(String code) => Uri.parse('$playlistDbUrl/playlists/$code.json');

Future<void> _put(String code, Object data) async {
  final res = await http
      .put(_url(code), body: jsonEncode(data))
      .timeout(const Duration(seconds: 8));
  if (res.statusCode != 200) throw 'Server menolak (${res.statusCode})';
}

Future<dynamic> _get(String code) async {
  final res = await http.get(_url(code)).timeout(const Duration(seconds: 8));
  if (res.statusCode != 200) throw 'Server menolak (${res.statusCode})';
  return jsonDecode(utf8.decode(res.bodyBytes));
}

Future<String?> _ask(BuildContext context, String title) {
  var text = '';
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(autofocus: true, onChanged: (v) => text = v),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, text.trim()),
            child: const Text('OK')),
      ],
    ),
  );
}

/// Dengar bareng: host mengirim posisi lagu, pendengar mengikutinya.
class ListenSync {
  static final status = ValueNotifier<String>('');
  static Timer? _timer;
  static bool _busy = false;

  static void stop() {
    _timer?.cancel();
    status.value = '';
  }

  static void _every(Future<void> Function() job) {
    _timer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (_busy) return;
      _busy = true;
      try {
        await job();
      } catch (_) {}
      _busy = false;
    });
  }

  static void host() {
    stop();
    final code = _newCode();
    status.value = 'Kamu host. Kode: $code';
    _every(() async {
      final s = audioHandler.currentSong;
      if (s == null) return;
      final st = audioHandler.playbackState.value;
      await _put(code, {
        'song': s.toJson(),
        'pos': st.position.inMilliseconds,
        'playing': st.playing,
        'at': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  static void join(String code) {
    stop();
    status.value = 'Mengikuti $code';
    _every(() async {
      final j = await _get(code);
      if (j == null || j['song'] == null) return;
      final song = Song.fromJson(j['song'] as Map<String, dynamic>);
      final playing = j['playing'] == true;
      final age = DateTime.now().millisecondsSinceEpoch - (j['at'] as int);
      if (age > 15000) return; // host sudah berhenti mengirim
      final target = Duration(
          milliseconds: (j['pos'] as int) + (playing ? max(0, age) : 0));
      if (audioHandler.currentSong?.id != song.id) {
        await audioHandler.playSong(song, context: [song]);
      }
      final st = audioHandler.playbackState.value;
      if ((st.position - target).inMilliseconds.abs() > 2500) {
        await audioHandler.seek(target);
      }
      if (playing != st.playing) {
        // Tidak di-await: play() baru selesai saat lagu berhenti.
        unawaited(playing ? audioHandler.play() : audioHandler.pause());
      }
    });
  }
}

class ToolsPage extends StatefulWidget {
  const ToolsPage({super.key});
  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  bool _wifiOnly = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) {
        setState(() => _wifiOnly = p.getBool('wifi_only') ?? false);
      }
    });
  }

  void _say(String m) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    }
  }

  Future<void> _backup() async {
    try {
      final p = await SharedPreferences.getInstance();
      final code = p.getString('backup_code') ?? _newCode();
      await _put(code, {
        'backup': [
          for (final e in Extras.playlists.value.entries)
            {'name': e.key, 'songs': [for (final s in e.value) s.toJson()]}
        ]
      });
      await p.setString('backup_code', code);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Catat kode cadangan ini'),
          content: SelectableText(code, style: const TextStyle(fontSize: 26)),
        ),
      );
    } catch (e) {
      _say('Gagal mencadangkan: $e');
    }
  }

  Future<void> _restore() async {
    final code = await _ask(context, 'Kode cadangan');
    if (code == null || !RegExp(r'^[A-Za-z0-9]{10}$').hasMatch(code)) return;
    try {
      final list = (await _get(code.toUpperCase()))?['backup'] as List?;
      if (list == null) return _say('Cadangan tidak ditemukan.');
      for (final pl in list) {
        final name = pl['name'] as String;
        await Extras.createPlaylist(name);
        for (final s in (pl['songs'] as List? ?? const [])) {
          await Extras.addToPlaylist(
              name, Song.fromJson(s as Map<String, dynamic>));
        }
      }
      _say('${list.length} playlist dipulihkan.');
    } catch (e) {
      _say('Gagal memulihkan: $e');
    }
  }

  Widget _item(IconData icon, String title, VoidCallback onTap) =>
      ListTile(leading: Icon(icon), title: Text(title), onTap: onTap);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar:
            AppBar(backgroundColor: C.bg, title: const Text('Fitur lainnya')),
        body: ListView(children: [
          _item(Icons.person_rounded, 'Ganti username', () async {
            final name = await _ask(context, 'Username baru');
            if (name != null && name.isNotEmpty) await saveUsername(name);
          }),
          SwitchListTile(
            secondary: const Icon(Icons.wifi_rounded),
            title: const Text('Unduh otomatis hanya lewat WiFi'),
            value: _wifiOnly,
            onChanged: (v) async {
              setState(() => _wifiOnly = v);
              (await SharedPreferences.getInstance()).setBool('wifi_only', v);
            },
          ),
          _item(
              Icons.download_done_rounded,
              'Unduhan',
              () => Navigator.push(context,
                  MaterialPageRoute<void>(builder: (_) => const _Downloads()))),
          _item(Icons.cloud_upload_rounded, 'Cadangkan playlist', _backup),
          _item(Icons.cloud_download_rounded, 'Pulihkan playlist', _restore),
          const Divider(),
          ValueListenableBuilder<String>(
            valueListenable: ListenSync.status,
            builder: (_, s, __) => s.isEmpty
                ? const SizedBox.shrink()
                : ListTile(
                    title: SelectableText(s),
                    trailing: const TextButton(
                        onPressed: ListenSync.stop, child: Text('Berhenti')),
                  ),
          ),
          _item(Icons.podcasts_rounded, 'Mulai dengar bareng (jadi host)',
              ListenSync.host),
          _item(Icons.headphones_rounded, 'Ikut dengar bareng', () async {
            final c = await _ask(context, 'Kode dari host');
            if (c != null && RegExp(r'^[A-Za-z0-9]{10}$').hasMatch(c)) {
              ListenSync.join(c.toUpperCase());
            }
          }),
        ]),
      );
}

class _Downloads extends StatelessWidget {
  const _Downloads();

  Future<String> _size(String id) async {
    var bytes = 0;
    final path = await Extras.localPath(id);
    if (path != null) bytes += await File(path).length();
    final mv = await MvOffline.get(id);
    if (mv != null) bytes += await mv.length();
    final mb = (bytes / 1048576).toStringAsFixed(1);
    return '$mb MB${mv != null ? ' (termasuk MV)' : ''}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(backgroundColor: C.bg, title: const Text('Unduhan')),
        body: ValueListenableBuilder<List<Song>>(
          valueListenable: Extras.downloads,
          builder: (ctx, songs, _) => ListView(children: [
            for (final s in songs)
              ListTile(
                key: ValueKey(s.id),
                title: Text(s.title, maxLines: 1),
                subtitle: FutureBuilder<String>(
                    future: _size(s.id),
                    builder: (_, v) => Text(v.data ?? '…')),
                onTap: () => playAndOpen(ctx, s, songs),
                trailing: IconButton(
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () => Extras.removeDownload(s.id)),
              ),
          ]),
        ),
      );
}
