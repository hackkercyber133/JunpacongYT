import 'dart:async';
import 'dart:convert';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'appearance.dart';
import 'audio_handler.dart';

const _fx = MethodChannel('com.mady.junpacong/fx');

/// Visualizer 3D layar penuh (assets/visual3d.html, WebGL).
/// Ketuk: tampilkan kontrol. Geser kiri / kanan: ganti model.
class Visual3DScreen extends StatefulWidget {
  const Visual3DScreen({super.key});

  @override
  State<Visual3DScreen> createState() => _Visual3DScreenState();
}

class _Visual3DScreenState extends State<Visual3DScreen>
    with WidgetsBindingObserver {
  late final WebViewController _web;
  StreamSubscription<MediaItem?>? _sub;
  Timer? _tick;
  Timer? _hide;
  bool _ready = false;
  bool _busy = false;
  bool _controls = true;
  String _label = '';
  String? _songId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _keepScreen(true);
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel('Vis', onMessageReceived: (m) {
        if (mounted) setState(() => _label = m.message);
      })
      ..setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
        _ready = true;
        _sendSong(audioHandler.mediaItem.value);
      }))
      ..loadFlutterAsset('assets/visual3d.html');
    _sub = audioHandler.mediaItem.listen(_sendSong);
    _start();
    _showControls();
  }

  Future<void> _keepScreen(bool on) async {
    try {
      await _fx.invokeMethod<bool>('keepScreen', on);
    } catch (_) {}
  }

  void _start() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(milliseconds: 33), (_) => _feed());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _tick?.cancel(); // di latar belakang tidak perlu menggambar
    }
  }

  Future<void> _js(String code) async {
    if (!_ready || !mounted) return;
    try {
      await _web.runJavaScript(code);
    } catch (_) {}
  }

  void _sendSong(MediaItem? item) {
    if (item == null || !_ready || item.id == _songId) return;
    _songId = item.id;
    _js('V.song(${jsonEncode(item.title)},'
        '${jsonEncode(item.artist ?? '')},${jsonEncode(item.id)})');
  }

  Future<void> _feed() async {
    if (_busy || !_ready) return;
    _busy = true;
    try {
      final playing = audioHandler.playing;
      final v = await _fx.invokeListMethod<double>(
          'levels', {'playing': playing, 'speed': audioHandler.speed});
      if (v != null && v.length == 4) {
        await _js('V.feed(${v[0]},${v[1]},${v[2]},${v[3]},${playing ? 1 : 0})');
      }
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  void _showControls() {
    _hide?.cancel();
    if (mounted) setState(() => _controls = true);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _controls = false);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _tick?.cancel();
    _hide?.cancel();
    _keepScreen(false);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(child: WebViewWidget(controller: _web)),
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (_controls) {
                _hide?.cancel();
                setState(() => _controls = false);
              } else {
                _showControls();
              }
            },
            onHorizontalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (v.abs() < 200) return;
              _js(v < 0 ? 'V.next()' : 'V.prev()');
              _showControls();
            },
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !_controls,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 300),
              opacity: _controls ? 1 : 0,
              child: _overlay(),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _button(IconData icon, VoidCallback onTap, {double size = 30}) {
    return IconButton(
      onPressed: () {
        onTap();
        _showControls();
      },
      icon: Icon(icon,
          color: Colors.white,
          size: size,
          shadows: const [Shadow(blurRadius: 12, color: Colors.black)]),
    );
  }

  Widget _overlay() {
    const shadow = [Shadow(blurRadius: 10, color: Colors.black)];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
        child: Column(children: [
          Row(children: [
            _button(Icons.keyboard_arrow_down_rounded,
                () => Navigator.pop(context), size: 34),
            Expanded(
              child: StreamBuilder<MediaItem?>(
                stream: audioHandler.mediaItem,
                initialData: audioHandler.mediaItem.value,
                builder: (_, snap) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(snap.data?.title ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: appearance
                            .text(
                                size: 20,
                                weight: FontWeight.w700,
                                color: Colors.white)
                            .copyWith(shadows: shadow)),
                    Text(_label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: appearance
                            .text(size: 13, color: Colors.white70)
                            .copyWith(shadows: shadow)),
                  ],
                ),
              ),
            ),
            _button(Icons.auto_awesome_rounded, () => _js('V.next()')),
          ]),
          const Spacer(),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _button(Icons.skip_previous_rounded,
                () => audioHandler.skipToPrevious(), size: 42),
            StreamBuilder<PlaybackState>(
              stream: audioHandler.playbackState,
              builder: (_, snap) {
                final playing = snap.data?.playing ?? audioHandler.playing;
                return _button(
                    playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    () => playing
                        ? audioHandler.pause()
                        : audioHandler.play(),
                    size: 60);
              },
            ),
            _button(Icons.skip_next_rounded,
                () => audioHandler.skipToNext(), size: 42),
          ]),
        ]),
      ),
    );
  }
}
