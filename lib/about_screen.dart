import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'theme.dart';

/// Halaman Tentang: banner video berputar, nama, media sosial, kredit.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  static const _devName = 'VP DEV';
  static const _creator = 'M.ADY AFRIANSAH';

  VideoPlayerController? _vc;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  Future<void> _initVideo() async {
    try {
      // mixWithOthers: video bisu ini tidak boleh merebut fokus audio
      // dari musik yang sedang diputar.
      final c = VideoPlayerController.asset(
        'assets/about.mp4',
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _vc = c;
      await c.initialize();
      await c.setVolume(0);
      await c.setLooping(true);
      await c.play();
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      // Gagal memutar video: poster gambar tetap tampil.
    }
  }

  @override
  void dispose() {
    _vc?.dispose();
    super.dispose();
  }

  Future<void> _open(String url, String handle) async {
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok && mounted) {
      Clipboard.setData(ClipboardData(text: handle));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Tidak bisa membuka tautan. $handle disalin.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final w = MediaQuery.of(context).size.width;
    return Scaffold(
      backgroundColor: C.bg,
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, top + 8, 16, 48),
        children: [
          _banner(w - 32),
          const SizedBox(height: 28),
          _label('Media sosial'),
          _card([
            _row(Icons.send_rounded, 'Telegram', '@bujanginm',
                () => _open('https://t.me/bujanginm', '@bujanginm')),
            const Divider(height: 1, indent: 20, endIndent: 20),
            _row(Icons.music_note_rounded, 'TikTok', '@xxii22_33',
                () => _open('https://www.tiktok.com/@xxii22_33', '@xxii22_33')),
          ]),
          const SizedBox(height: 28),
          _label('Kredit'),
          _card([
            _row(Icons.person_rounded, 'Pembuat', _creator, null),
            const Divider(height: 1, indent: 20, endIndent: 20),
            _row(Icons.lyrics_rounded, 'Lirik', 'LRCLIB', null),
            const Divider(height: 1, indent: 20, endIndent: 20),
            _row(Icons.graphic_eq_rounded, 'Sumber audio', 'YouTube', null),
          ]),
        ],
      ),
    );
  }

  Widget _banner(double width) {
    final h = width * 1.03; // ukuran kartu seperti contoh
    final vc = _vc;
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: SizedBox(
        width: width,
        height: h,
        child: Stack(fit: StackFit.expand, children: [
          Image.asset('assets/about_poster.jpg',
              fit: BoxFit.cover, alignment: const Alignment(0, -0.5)),
          if (_ready && vc != null)
            FittedBox(
              fit: BoxFit.cover,
              alignment: const Alignment(0, -0.5),
              clipBehavior: Clip.hardEdge,
              child: SizedBox(
                width: vc.value.size.width,
                height: vc.value.size.height,
                child: VideoPlayer(vc),
              ),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.35, 1.0],
                colors: [Color(0x99000000), Color(0x00000000), Color(0xEE0B0F14)],
              ),
            ),
          ),
          Positioned(
            top: 4,
            left: 4,
            child: Row(children: [
              IconButton(
                onPressed: () => Navigator.maybePop(context),
                icon: const Icon(Icons.arrow_back_rounded,
                    color: Colors.white, size: 28),
              ),
              const Text('Tentang',
                  style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                      color: Colors.white)),
            ]),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 22,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Text(_devName,
                        style: TextStyle(
                            fontSize: 38,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.5)),
                    SizedBox(height: 2),
                    Text('Pengembang',
                        style: TextStyle(fontSize: 16, color: Color(0xCCFFFFFF))),
                    SizedBox(height: 2),
                    Text(_creator,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Color(0xCCFFFFFF))),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 108,
                height: 108,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white24, width: 2),
                  image: const DecorationImage(
                    image: AssetImage('assets/about_avatar.jpg'),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
        child: Text(t, style: const TextStyle(fontSize: 15, color: C.muted)),
      );

  Widget _card(List<Widget> children) => Material(
        color: C.card,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: Column(children: children),
      );

  Widget _row(IconData icon, String title, String value, VoidCallback? onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        child: Row(children: [
          Icon(icon, color: C.text, size: 26),
          const SizedBox(width: 18),
          Expanded(
            child: Text(title,
                style: const TextStyle(fontSize: 18, color: C.text)),
          ),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.end,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, color: C.muted)),
          ),
        ]),
      ),
    );
  }
}
