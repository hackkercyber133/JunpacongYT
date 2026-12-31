import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'about_screen.dart';
import 'app_settings.dart';
import 'audio_handler.dart';
import 'audio_settings_screen.dart';
import 'battery_service.dart';
import 'appearance.dart';
import 'crumb.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'liquid_navbar.dart';
import 'mini_player.dart';
import 'search_screen.dart';
import 'theme.dart';
import 'widgets.dart';
import 'you_screen.dart';

class MainScaffold extends StatefulWidget {
  const MainScaffold({super.key});

  @override
  State<MainScaffold> createState() => _MainScaffoldState();
}

class _MainScaffoldState extends State<MainScaffold> {
  static const _navH = 64.0;
  static const _miniH = 64.0;
  static const _gap = 10.0;

  int _idx = settings.i('d_startTab');
  bool _collapsed = false;
  double _overlayH = 90;
  late final List<Widget> _screens;

  @override
  void initState() {
    super.initState();
    _screens = [
      HomeScreen(onAbout: _showAbout),
      SearchScreen(onBack: () => setState(() => _idx = 0)),
      const LibraryScreen(),
      YouScreen(onAbout: _showAbout),
    ];
    audioHandler.failTick.addListener(_onFail);
    WidgetsBinding.instance.addPostFrameCallback((_) => _askBattery());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = Crumb.previousCrash;
      if (c == null || !mounted) return;
      Crumb.consumePrevious();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 12),
        margin: EdgeInsets.fromLTRB(16, 0, 16, _overlayH + 8),
        content: Text('Aplikasi sempat berhenti mendadak.\nTahap terakhir: $c',
            maxLines: 4, overflow: TextOverflow.ellipsis),
      ));
    });
  }

  @override
  void dispose() {
    audioHandler.failTick.removeListener(_onFail);
    super.dispose();
  }

  void _onFail() {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        margin: EdgeInsets.fromLTRB(16, 0, 16, _overlayH + 8),
        content: Text(
          'Lagu ini tidak bisa diputar.\n${_short(audioHandler.lastError)}',
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
        ),
      ));
  }

  String _short(String? e) {
    if (e == null) return '';
    final one = e.replaceAll(RegExp(r'\s+'), ' ');
    return one.length > 160 ? '${one.substring(0, 160)}…' : one;
  }

  /// Sekali saja: minta izin tanpa batasan baterai supaya musik dan alarm
  /// tidak dimatikan sistem saat aplikasi di latar belakang.
  Future<void> _askBattery() async {
    if (settings.b('a_batteryAsked')) return;
    final svc = BatteryService.instance;
    if (await svc.refresh()) {
      settings.set('a_batteryAsked', true);
      return;
    }
    if (!mounted) return;
    final p = appearance.palette(context);
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.groupAlt,
        title: Text('Izinkan tanpa batasan baterai?',
            style: appearance.text(
                size: 18, weight: FontWeight.w700, color: p.text)),
        content: Text(
            'Supaya musik tidak berhenti sendiri dan alarm tetap berbunyi saat aplikasi di latar belakang, izinkan Workfloow berjalan tanpa batasan baterai.',
            style: appearance.text(size: 14, color: p.muted, height: 1.4)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Nanti', style: appearance.text(size: 14, color: p.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Izinkan',
                style: appearance.text(
                    size: 14,
                    weight: FontWeight.w700,
                    color: appearance.accent)),
          ),
        ],
      ),
    );
    settings.set('a_batteryAsked', true);
    if (go == true && mounted) await requestBatteryPermission(context, p);
  }

  void _showAbout() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const AboutScreen()));
  }

  bool _onScroll(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (!settings.b('d_shrinkNav')) return false;
    if (n.direction == ScrollDirection.reverse && !_collapsed) {
      setState(() => _collapsed = true);
    } else if (n.direction == ScrollDirection.forward && _collapsed) {
      setState(() => _collapsed = false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final b = mq.padding.bottom + 8;
    final w = mq.size.width;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: StreamBuilder<MediaItem?>(
        stream: audioHandler.mediaItem,
        initialData: audioHandler.mediaItem.value,
        builder: (context, snap) {
          final hasSong = snap.data != null;
          final collapsed = _collapsed && hasSong;
          final overlayH = hasSong ? b + _navH + _gap + _miniH : b + _navH;
          _overlayH = overlayH;
          const dur = Duration(milliseconds: 420);
          const curve = Curves.easeOutCubic;

          return Stack(children: [
            Positioned.fill(
              child: NotificationListener<UserScrollNotification>(
                onNotification: _onScroll,
                child: _FadeStack(index: _idx, children: _screens),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: overlayH + 28,
              child: const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x000B0F14), Color(0xE60B0F14)],
                    ),
                  ),
                ),
              ),
            ),
            if (_idx == 0)
              Positioned(
                right: 16,
                bottom: overlayH + 10,
                child: RoundBtn(
                  icon: Icons.shuffle_rounded,
                  size: 56,
                  bg: C.raised,
                  onTap: () => playShuffleFeed(context),
                ),
              ),
            if (hasSong)
              AnimatedPositioned(
                duration: dur,
                curve: curve,
                left: collapsed ? 12 + _navH + 10 : 12,
                right: 12,
                bottom: collapsed ? b : b + _navH + _gap,
                height: _miniH,
                child: const MiniPlayer(),
              ),
            AnimatedPositioned(
              duration: dur,
              curve: curve,
              left: 12,
              bottom: b,
              width: collapsed ? _navH : w - 24,
              height: _navH,
              child: LiquidDock(
                selected: _idx,
                collapsed: collapsed,
                fullWidth: w - 24,
                onTap: (i) => setState(() {
                  _idx = i;
                  _collapsed = false;
                }),
                onExpand: () => setState(() => _collapsed = false),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _FadeStack extends StatefulWidget {
  final int index;
  final List<Widget> children;
  const _FadeStack({required this.index, required this.children});

  @override
  State<_FadeStack> createState() => _FadeStackState();
}

class _FadeStackState extends State<_FadeStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 260), value: 1);

  @override
  void didUpdateWidget(covariant _FadeStack old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: CurvedAnimation(parent: _c, curve: Curves.easeOut),
        child: IndexedStack(index: widget.index, children: widget.children),
      );
}

class _InfoRow extends StatelessWidget {
  final String label, value;
  const _InfoRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(children: [
        Text(label, style: const TextStyle(color: C.muted, fontSize: 14)),
        const Spacer(),
        Text(value,
            style: const TextStyle(
                color: C.text, fontSize: 14, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}
