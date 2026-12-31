import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';
import 'audio_handler.dart';
import 'fb_auth.dart';

const _keep = Duration(days: 3);
const _part = 3 * 1024 * 1024;
const maxFile = 25 * 1024 * 1024;

bool expired(Object? t) =>
    t is int &&
    DateTime.now().millisecondsSinceEpoch - t > _keep.inMilliseconds;

/// Unggah berkas per potongan. Mengembalikan id media.
Future<String> uploadMedia(String room, File file) async {
  final bytes = await file.readAsBytes();
  if (bytes.length > maxFile) throw 'Berkas lebih dari 25 MB.';
  final id =
      '${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(1 << 31)}';
  Future<void> put(String path, Object body) async {
    final r = await http
        .put(await fbPath('media/$room/$id$path'), body: jsonEncode(body))
        .timeout(const Duration(seconds: 90));
    if (r.statusCode != 200) throw 'Gagal mengunggah (${r.statusCode})';
  }

  await fbPath('media'); // memastikan sudah login
  await put('', {'uid': fbUid, 't': {'.sv': 'timestamp'}});
  for (var i = 0; i * _part < bytes.length; i++) {
    final end = min(bytes.length, (i + 1) * _part);
    await put('/parts/p$i', base64Encode(bytes.sublist(i * _part, end)));
  }
  return id;
}

Future<File> _download(String room, String id, String ext) async {
  final file = File('${(await getTemporaryDirectory()).path}/$id.$ext');
  if (file.existsSync()) return file;
  final r = await http
      .get(await fbPath('media/$room/$id/parts'))
      .timeout(const Duration(seconds: 90));
  final parts = jsonDecode(r.body);
  if (r.statusCode != 200 || parts == null) throw 'Media sudah dihapus.';
  final out = BytesBuilder();
  for (var i = 0; parts['p$i'] != null; i++) {
    out.add(base64Decode(parts['p$i'] as String));
  }
  return file.writeAsBytes(out.takeBytes());
}

/// Hapus media yang umurnya lebih dari 3 hari (waktu ada di awal id).
Future<void> cleanMedia(String room) async {
  try {
    final r = await http.get(await fbPath('media/$room', '&shallow=true'));
    final keys = (jsonDecode(r.body) as Map<String, dynamic>?)?.keys ?? [];
    for (final k in keys) {
      if (expired(int.tryParse(k.split('_').first))) {
        await http.delete(await fbPath('media/$room/$k'));
      }
    }
  } catch (_) {}
}

/// Pilih foto atau video (video maksimal 30 detik).
Future<(File, String)?> pickMedia(BuildContext context) async {
  final choice = await showModalBottomSheet<(String, ImageSource)>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final o in const [
          ('Foto dari galeri', 'image', ImageSource.gallery),
          ('Ambil foto', 'image', ImageSource.camera),
          ('Video dari galeri', 'video', ImageSource.gallery),
          ('Rekam video', 'video', ImageSource.camera),
        ])
          ListTile(
              title: Text(o.$1),
              onTap: () => Navigator.pop(ctx, (o.$2, o.$3))),
      ]),
    ),
  );
  if (choice == null) return null;
  final (type, source) = choice;
  final picker = ImagePicker();
  final picked = type == 'image'
      ? await picker.pickImage(
          source: source, maxWidth: 1280, imageQuality: 70)
      : await picker.pickVideo(
          source: source, maxDuration: const Duration(seconds: 30));
  if (picked == null) return null;
  final file = File(picked.path);
  if (type == 'video') {
    final v = VideoPlayerController.file(file);
    await v.initialize();
    final seconds = v.value.duration.inSeconds;
    await v.dispose();
    if (seconds > 30) throw 'Video maksimal 30 detik.';
  }
  return (file, type);
}

/// Tekan untuk mulai merekam, tekan lagi untuk kirim.
class MicButton extends StatefulWidget {
  const MicButton({super.key, required this.onDone});
  final void Function(File) onDone;
  @override
  State<MicButton> createState() => _MicButtonState();
}

class _MicButtonState extends State<MicButton> {
  final _rec = AudioRecorder();
  bool _on = false;

  @override
  void dispose() {
    _rec.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_on) {
      final path = await _rec.stop();
      setState(() => _on = false);
      if (path != null) widget.onDone(File(path));
    } else if (await _rec.hasPermission()) {
      await audioHandler.pause();
      final dir = (await getTemporaryDirectory()).path;
      // Bitrate kecil: satu menit sekitar 180 KB.
      await _rec.start(
          const RecordConfig(
              encoder: AudioEncoder.aacLc,
              bitRate: 24000,
              sampleRate: 16000,
              numChannels: 1),
          path: '$dir/vn_${DateTime.now().millisecondsSinceEpoch}.m4a');
      if (mounted) setState(() => _on = true);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
      icon: Icon(_on ? Icons.stop_circle_rounded : Icons.mic_rounded,
          color: _on ? Colors.redAccent : null),
      onPressed: _toggle);
}

/// Isi pesan media: ketuk untuk memuat (hemat kuota).
class MediaBubble extends StatefulWidget {
  const MediaBubble(
      {super.key, required this.room, required this.id, required this.type});
  final String room, id, type;
  @override
  State<MediaBubble> createState() => _MediaBubbleState();
}

class _MediaBubbleState extends State<MediaBubble> {
  File? _file;
  VideoPlayerController? _player;
  bool _loading = false;
  String _error = '';

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    final p = _player;
    if (p != null) {
      if (p.value.position >= p.value.duration) await p.seekTo(Duration.zero);
      p.value.isPlaying ? await p.pause() : await p.play();
      return;
    }
    if (_loading || _file != null) return;
    setState(() => _loading = true);
    try {
      const ext = {'image': 'jpg', 'video': 'mp4', 'vn': 'm4a'};
      final file =
          await _download(widget.room, widget.id, ext[widget.type] ?? 'bin');
      if (widget.type != 'image') {
        final player = VideoPlayerController.file(file);
        await player.initialize();
        if (!mounted) return player.dispose();
        _player = player;
        await audioHandler.pause();
        await player.play();
      }
      _file = file;
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    try {
      widget.type == 'image'
          ? await Gal.putImage(_file!.path)
          : await Gal.putVideo(_file!.path);
      _done('Tersimpan di galeri.');
    } catch (e) {
      _done('Gagal menyimpan: $e');
    }
  }

  void _done(String m) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _player;
    Widget body;
    if (_error.isNotEmpty) {
      body = Text(_error);
    } else if (_loading) {
      body = const CircularProgressIndicator();
    } else if (_file != null && widget.type == 'image') {
      body = Image.file(_file!);
    } else if (p != null && widget.type == 'video') {
      body = AspectRatio(
          aspectRatio: p.value.aspectRatio, child: VideoPlayer(p));
    } else if (p != null) {
      body = ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: p,
        builder: (_, v, __) => Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
          Text(' ${v.position.toString().substring(2, 7)} / '
              '${v.duration.toString().substring(2, 7)}'),
        ]),
      );
    } else {
      const label = {
        'image': '📷 Ketuk untuk lihat foto',
        'video': '🎬 Ketuk untuk putar video',
        'vn': '🎤 Ketuk untuk putar VN',
      };
      body = Text(label[widget.type] ?? 'Media');
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      GestureDetector(onTap: _tap, child: body),
      if (_file != null && widget.type != 'vn')
        TextButton(onPressed: _save, child: const Text('Simpan ke galeri')),
    ]);
  }
}
