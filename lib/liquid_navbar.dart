import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'theme.dart';

/// Panel kaca (blur + tepi tipis) untuk dock dan mini-player.
class GlassPanel extends StatelessWidget {
  final Widget child;
  final double radius;
  const GlassPanel({super.key, required this.child, this.radius = 34});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            color: const Color(0xB31A1F24),
            border: Border.all(color: const Color(0x24FFFFFF), width: 1),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x1AFFFFFF), Color(0x05FFFFFF)],
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _TabSpec {
  final IconData on, off;
  final String label;
  const _TabSpec(this.on, this.off, this.label);
}

/// Dock navigasi kaca. Penanda tab berupa "blob" cair yang bergerak dengan
/// pegas dan melar mengikuti kecepatan saat pindah tab. Saat [collapsed]
/// dock mengecil jadi lingkaran berisi ikon tab aktif.
class LiquidDock extends StatefulWidget {
  final int selected;
  final bool collapsed;
  final double fullWidth;
  final ValueChanged<int> onTap;
  final VoidCallback onExpand;

  const LiquidDock({
    super.key,
    required this.selected,
    required this.collapsed,
    required this.fullWidth,
    required this.onTap,
    required this.onExpand,
  });

  @override
  State<LiquidDock> createState() => _LiquidDockState();
}

class _LiquidDockState extends State<LiquidDock>
    with SingleTickerProviderStateMixin {
  static const _tabs = [
    _TabSpec(Icons.home_rounded, Icons.home_outlined, 'Beranda'),
    _TabSpec(Icons.search_rounded, Icons.search_rounded, 'Cari'),
    _TabSpec(Icons.library_music_rounded, Icons.library_music_outlined,
        'Pustaka'),
    _TabSpec(Icons.person_rounded, Icons.person_outline_rounded, 'Kamu'),
  ];
  static const _spring =
      SpringDescription(mass: 1, stiffness: 240, damping: 14);

  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: widget.selected.toDouble(),
  );

  @override
  void didUpdateWidget(LiquidDock old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      _c.animateWith(SpringSimulation(
        _spring,
        _c.value,
        widget.selected.toDouble(),
        _c.velocity,
      ));
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final collapsed = widget.collapsed;
    final cur = _tabs[widget.selected];
    return GlassPanel(
      radius: 34,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            ignoring: collapsed,
            child: AnimatedOpacity(
              opacity: collapsed ? 0 : 1,
              duration: const Duration(milliseconds: 220),
              child: OverflowBox(
                minWidth: widget.fullWidth,
                maxWidth: widget.fullWidth,
                child: _row(widget.fullWidth),
              ),
            ),
          ),
          IgnorePointer(
            ignoring: !collapsed,
            child: AnimatedOpacity(
              opacity: collapsed ? 1 : 0,
              duration: const Duration(milliseconds: 220),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  widget.onExpand();
                },
                child: Center(child: Icon(cur.on, color: C.text, size: 28)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(double w) {
    const pad = 8.0;
    final tabW = (w - pad * 2) / _tabs.length;
    return Stack(
      children: [
        AnimatedBuilder(
          animation: _c,
          builder: (_, __) {
            final stretch =
                1.0 + (_c.velocity.abs() * 0.07).clamp(0.0, 0.5).toDouble();
            final bw = (tabW - 6) * stretch;
            final bh = 50 / (1 + (stretch - 1) * 0.5);
            final cx = pad + (_c.value + 0.5) * tabW;
            return Positioned(
              left: cx - bw / 2,
              top: (64 - bh) / 2,
              width: bw,
              height: bh,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0x2EFFFFFF),
                  borderRadius: BorderRadius.circular(30),
                ),
              ),
            );
          },
        ),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: pad),
            child: Row(children: [
              for (var i = 0; i < _tabs.length; i++) Expanded(child: _tab(i)),
            ]),
          ),
        ),
      ],
    );
  }

  Widget _tab(int i) {
    final t = _tabs[i];
    final sel = widget.selected == i;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onTap(i);
      },
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(sel ? t.on : t.off, size: 25, color: sel ? C.text : C.muted),
          const SizedBox(height: 3),
          Text(
            t.label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
              color: sel ? C.text : C.muted,
            ),
          ),
        ],
      ),
    );
  }
}
