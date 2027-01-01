import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

// Diisi otomatis oleh workflow GitHub.
const _repo = String.fromEnvironment('REPO');
const _build = int.fromEnvironment('BUILD');

/// Saat aplikasi dibuka, cek apakah ada rilis yang lebih baru.
class UpdateCheck extends StatefulWidget {
  const UpdateCheck({super.key, required this.child});
  final Widget child;
  @override
  State<UpdateCheck> createState() => _UpdateCheckState();
}

class _UpdateCheckState extends State<UpdateCheck> {
  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    if (_repo.isEmpty) return;
    try {
      final r = await http
          .get(Uri.parse('https://api.github.com/repos/$_repo/releases/latest'))
          .timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return;
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final latest = int.tryParse('${j['tag_name']}'.split('-').last) ?? 0;
      final assets = j['assets'] as List;
      if (latest <= _build || assets.isEmpty || !mounted) return;
      final url = Uri.parse('${assets.first['browser_download_url']}');
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Update tersedia'),
          content: Text('Versi baru (build $latest) sudah siap.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Nanti')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Update')),
          ],
        ),
      );
      if (yes == true && mounted) await _install(url);
    } catch (_) {}
  }

  Future<void> _install(Uri url) async {
    // (byte terunduh, total byte, byte per detik)
    final progress = ValueNotifier<(int, int?, double)>((0, null, 0));
    final navigator = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: const Text('Mengunduh update…'),
        content: ValueListenableBuilder<(int, int?, double)>(
          valueListenable: progress,
          builder: (_, p, __) {
            final (got, total, speed) = p;
            final ratio = total != null && total > 0
                ? (got / total).clamp(0.0, 1.0).toDouble()
                : null;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(ratio == null ? '…' : '${(ratio * 100).floor()}%',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 32, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                LinearProgressIndicator(value: ratio),
                const SizedBox(height: 12),
                Text(total == null
                    ? _mb(got)
                    : '${_mb(got)} / ${_mb(total)}'),
                const SizedBox(height: 4),
                Text('Kecepatan: ${_speed(speed)}'),
              ],
            );
          },
        ),
      ),
    );
    final client = http.Client();
    String message = '';
    try {
      final res = await client.send(http.Request('GET', url));
      if (res.statusCode != 200) throw 'kode ${res.statusCode}';
      // Simpan di folder file aplikasi, bukan cache: cache bisa dibersihkan
      // sistem kapan saja sebelum pemasang sempat membukanya.
      final file =
          File('${(await getApplicationSupportDirectory()).path}/update.apk');
      if (file.existsSync()) file.deleteSync();
      final sink = file.openWrite();
      var got = 0;
      final total = res.contentLength;
      final clock = Stopwatch()..start();
      var lastMs = 0;
      var lastGot = 0;
      progress.value = (0, total, 0);
      await for (final chunk
          in res.stream.timeout(const Duration(seconds: 30))) {
        sink.add(chunk);
        got += chunk.length;
        // Perbarui tampilan tiap setengah detik agar angkanya stabil.
        final ms = clock.elapsedMilliseconds;
        if (ms - lastMs >= 500 || got == total) {
          final speed = ms > lastMs ? (got - lastGot) * 1000 / (ms - lastMs) : 0.0;
          progress.value = (got, total, speed);
          lastMs = ms;
          lastGot = got;
        }
      }
      await sink.close();
      if (!file.existsSync() ||
          (total != null && file.lengthSync() != total)) {
        throw 'unduhan tidak tersimpan utuh. Cek ruang penyimpanan, '
            'atau unduh lewat browser.';
      }
      navigator.pop();
      // Membuka layar pemasang Android.
      final opened = await OpenFilex.open(file.path);
      if (opened.type != ResultType.done) message = opened.message;
    } catch (e) {
      navigator.pop();
      message = '$e';
    } finally {
      client.close();
    }
    if (message.isNotEmpty && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Update gagal: $message')));
    }
  }

  static String _mb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  static String _speed(double bytesPerSecond) {
    final kb = bytesPerSecond / 1024;
    return kb >= 1024
        ? '${(kb / 1024).toStringAsFixed(1)} MB/s'
        : '${kb.toStringAsFixed(0)} KB/s';
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
