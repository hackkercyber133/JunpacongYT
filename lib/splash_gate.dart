import 'package:flutter/material.dart';
import 'audio_handler.dart';
import 'crumb.dart';
import 'extras_store.dart';
import 'home_screen.dart';
import 'island_service.dart';
import 'main_scaffold.dart';
import 'store.dart';
import 'theme.dart';
import 'updater.dart';
import 'username.dart';
import 'photo_splash.dart';

/// Layar pembuka: tampil singkat (~2,6 detik, animasi foto) sambil menyiapkan audio,
/// data lokal, dan feed beranda di belakang layar.
class SplashGate extends StatefulWidget {
  const SplashGate({super.key});

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate>
    with WidgetsBindingObserver {
  static const _minShow = Duration(milliseconds: 2600);
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Crumb.foreground(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      Crumb.foreground(false);
    }
  }

  Future<void> _boot() async {
    preloadHome();
    try {
      await Future.wait([
        initAudio(),
        Store.load(),
        Extras.load(),
        Future.delayed(_minShow),
      ]);
    } catch (_) {}
    try {
      IslandService.instance.init();
    } catch (_) {}
    if (mounted) setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      child: _ready
          ? const UserGate(key: ValueKey('app'), child: UpdateCheck(child: MainScaffold()))
          : const PhotoSplash(key: ValueKey('splash')),
    );
  }
}

