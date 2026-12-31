import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'chat_media.dart';
import 'fb_auth.dart';
import 'theme.dart';
import 'username.dart';

const _last = '&orderBy=%22%24key%22&limitToLast=50';
const _now = {'.sv': 'timestamp'};

Future<Map<String, dynamic>> _read(String path, [String query = '']) async {
  final r = await http
      .get(await fbPath(path, query))
      .timeout(const Duration(seconds: 8));
  if (r.statusCode != 200) throw 'Gagal memuat (${r.statusCode})';
  return (jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>?) ?? {};
}

Future<void> _write(String path, Object body, {bool push = false}) async {
  final url = await fbPath(path);
  final data = jsonEncode(body);
  final r = await (push
          ? http.post(url, body: data)
          : http.put(url, body: data))
      .timeout(const Duration(seconds: 8));
  if (r.statusCode != 200) throw 'Gagal mengirim (${r.statusCode})';
}

/// Penanda pendek supaya nama yang sama bisa dibedakan.
String _tag(String name, String uid) => '$name #${uid.substring(0, 4)}';

void _open(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

class ChatHome extends StatefulWidget {
  const ChatHome({super.key});
  @override
  State<ChatHome> createState() => _ChatHomeState();
}

class _ChatHomeState extends State<ChatHome> {
  Map<String, dynamic> _inbox = {};
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await fbPath('users'); // memastikan sudah login
      final data = await _read('inbox/$fbUid');
      if (mounted) {
        setState(() {
          _inbox = data;
          _error = '';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(backgroundColor: C.bg, title: const Text('Chat')),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(children: [
            ListTile(
              leading: const Icon(Icons.public_rounded),
              title: const Text('Chat publik'),
              onTap: () => _open(context, const _Room()),
            ),
            const Divider(),
            if (_error.isNotEmpty) ListTile(title: Text(_error)),
            for (final e in _inbox.entries)
              ListTile(
                leading: const Icon(Icons.person_rounded),
                title: Text(_tag('${e.value['name']}', e.key)),
                onTap: () => _open(context,
                    _Room(other: e.key, otherName: '${e.value['name']}')),
              ),
          ]),
        ),
      );
}

/// other == null berarti ruang publik.
class _Room extends StatefulWidget {
  const _Room({this.other, this.otherName = ''});
  final String? other;
  final String otherName;
  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> {
  final _text = TextEditingController();
  List<Map<String, dynamic>> _messages = [];
  Set<String> _blocked = {};
  Timer? _timer;
  bool _busy = false;
  bool _sending = false;
  String _error = '';
  String _roomKey = '';

  @override
  void initState() {
    super.initState();
    _path().then((path) {
      _roomKey = path.split('/').last;
      cleanMedia(_roomKey);
    }).catchError((Object _) {});
    SharedPreferences.getInstance().then((p) {
      _blocked = {...?p.getStringList('blocked')};
      _load();
    });
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<String> _path() async {
    await fbPath('users');
    if (widget.other == null) return 'chat/public';
    final ids = [fbUid!, widget.other!]..sort();
    return 'chat/private/${ids.join('_')}';
  }

  Future<void> _load() async {
    if (_busy) return;
    _busy = true;
    try {
      final data = await _read(await _path(), _last);
      final keys = data.keys.toList()..sort();
      if (mounted) {
        setState(() {
          _messages = [
            for (final k in keys.reversed) data[k] as Map<String, dynamic>
          ];
          _error = '';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    _busy = false;
  }

  Future<void> _sendMedia(File file, String type) async {
    setState(() => _error = 'Mengunggah…');
    try {
      _roomKey = (await _path()).split('/').last;
      final id = await uploadMedia(_roomKey, file);
      const label = {'image': 'Foto', 'video': 'Video', 'vn': 'Pesan suara'};
      await _send(media: {'media': id, 'type': type}, label: label[type]);
      if (mounted) setState(() => _error = '');
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _attach() async {
    try {
      final picked = await pickMedia(context);
      if (picked != null) await _sendMedia(picked.$1, picked.$2);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _send({Map<String, String>? media, String? label}) async {
    final text = label ?? _text.text.trim();
    if (text.isEmpty || (media == null && _sending)) return;
    _sending = true;
    try {
      final path = await _path();
      final me = username.value;
      await _write(
          path, {'uid': fbUid, 'name': me, 'text': text, 't': _now, ...?media},
          push: true);
      if (media == null) _text.clear();
      final other = widget.other;
      if (other != null) {
        // Catat di daftar chat kedua orang.
        await _write('inbox/$other/$fbUid', {'name': me, 't': _now});
        await _write(
            'inbox/$fbUid/$other', {'name': widget.otherName, 't': _now});
      }
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    _sending = false;
  }

  void _actions(String uid, String name) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (widget.other == null)
            ListTile(
              leading: const Icon(Icons.lock_rounded),
              title: Text('Chat pribadi dengan $name'),
              onTap: () {
                Navigator.pop(sheet);
                _open(context, _Room(other: uid, otherName: name));
              },
            ),
          ListTile(
            leading: const Icon(Icons.block_rounded),
            title: Text('Blokir $name'),
            onTap: () async {
              Navigator.pop(sheet);
              setState(() => _blocked.add(uid));
              (await SharedPreferences.getInstance())
                  .setStringList('blocked', _blocked.toList());
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown =
        _messages.where((m) => !_blocked.contains(m['uid'])).toList();
    return Scaffold(
      appBar: AppBar(
          backgroundColor: C.bg,
          title: Text(widget.other == null ? 'Chat publik' : widget.otherName)),
      body: SafeArea(
        child: Column(children: [
          if (_error.isNotEmpty) Text(_error),
          Expanded(
            child: ListView.builder(
              reverse: true,
              itemCount: shown.length,
              itemBuilder: (_, i) {
                final m = shown[i];
                final uid = '${m['uid']}';
                final mine = uid == fbUid;
                return Align(
                  key: ValueKey('$uid${m['t']}'),
                  alignment:
                      mine ? Alignment.centerRight : Alignment.centerLeft,
                  child: GestureDetector(
                    onTap:
                        mine ? null : () => _actions(uid, '${m['name']}'),
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 280),
                      margin: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: mine ? Colors.blueGrey.shade700 : Colors.white12,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!mine)
                            Text(_tag('${m['name']}', uid),
                                style: const TextStyle(
                                    fontSize: 12, color: C.muted)),
                          if (m['media'] == null)
                            Text('${m['text']}',
                                style: const TextStyle(color: C.text))
                          else if (expired(m['t']))
                            const Text('Media sudah kedaluwarsa',
                                style: TextStyle(color: C.muted))
                          else if (_roomKey.isNotEmpty)
                            MediaBubble(
                                key: ValueKey(m['media']),
                                room: _roomKey,
                                id: '${m['media']}',
                                type: '${m['type']}'),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              IconButton(
                  icon: const Icon(Icons.attach_file_rounded),
                  onPressed: _attach),
              MicButton(onDone: (f) => _sendMedia(f, 'vn')),
              Expanded(
                child: TextField(
                  controller: _text,
                  maxLength: 500,
                  style: const TextStyle(color: C.text),
                  decoration: const InputDecoration(
                      hintText: 'Tulis pesan', counterText: ''),
                  onSubmitted: (_) => _send(),
                ),
              ),
              IconButton(
                  icon: const Icon(Icons.send_rounded), onPressed: () => _send()),
            ]),
          ),
        ]),
      ),
    );
  }
}
