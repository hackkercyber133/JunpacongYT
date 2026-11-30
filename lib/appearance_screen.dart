import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'app_settings.dart';
import 'appearance.dart';
import 'audio_handler.dart';
import 'display_sections.dart';
import 'lockscreen_card.dart';
import 'mock_data.dart';
import 'song.dart';
import 'store.dart';

// ---------------------------------------------------------------------------
// Komponen kecil yang dipakai bersama
// ---------------------------------------------------------------------------

/// Saklar berbentuk pil dengan jalur dan jempol sendiri.
class PillSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const PillSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final p = appearance.palette(context);
    return Semantics(
      toggled: value,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          width: 54,
          height: 32,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: value ? appearance.accent : p.text.withAlpha(40),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: value ? appearance.onAccent : p.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SettingRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? desc;
  final Widget? trailing;
  final VoidCallback? onTap;
  const SettingRow({
    required this.icon,
    required this.title,
    this.desc,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = appearance.palette(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(children: [
          Icon(icon, color: p.text, size: 24),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: appearance.text(
                        size: 16, weight: FontWeight.w600, color: p.text)),
                if (desc != null) ...[
                  const SizedBox(height: 2),
                  Text(desc!,
                      style: appearance.text(
                          size: 12.5, color: p.muted, height: 1.3)),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ]),
      ),
    );
  }
}

class SettingGroup extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final bool inner;
  const SettingGroup({required this.title, required this.children, this.inner = false});

  @override
  Widget build(BuildContext context) {
    final p = appearance.palette(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          child: Text(title,
              style: appearance.text(
                  size: 13,
                  weight: FontWeight.w700,
                  color: p.muted,
                  letterSpacing: 0.4)),
        ),
        Container(
          decoration: BoxDecoration(
            color: inner ? p.groupAlt : p.group,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: p.line.withAlpha(120)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 58),
                  child: Divider(height: 1, color: p.line.withAlpha(140)),
                ),
              children[i],
            ],
          ]),
        ),
      ]),
    );
  }
}

class SettingTopBar extends StatelessWidget {
  final String title;
  const SettingTopBar(this.title);

  @override
  Widget build(BuildContext context) {
    final p = appearance.palette(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 16, 14),
      child: Row(children: [
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: Icon(Icons.arrow_back_rounded, color: p.text, size: 26),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(title,
              style: appearance.text(
                  size: 26,
                  weight: FontWeight.w700,
                  color: p.text,
                  letterSpacing: -0.4)),
        ),
      ]),
    );
  }
}

String themeModeName(ThemeModeSetting m) {
  switch (m) {
    case ThemeModeSetting.auto:
      return 'Otomatis';
    case ThemeModeSetting.light:
      return 'Terang';
    case ThemeModeSetting.dark:
      return 'Gelap';
    case ThemeModeSetting.black:
      return 'Hitam pekat';
  }
}

// ---------------------------------------------------------------------------
// Layar utama: Tampilan
// ---------------------------------------------------------------------------

class AppearanceSettingsScreen extends StatelessWidget {
  const AppearanceSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([appearance, settings]),
      builder: (context, _) {
        final p = appearance.palette(context);
        final mq = MediaQuery.of(context);
        return Scaffold(
          backgroundColor: p.bg,
          body: ListView(
            padding: EdgeInsets.fromLTRB(16, mq.padding.top + 8, 16,
                mq.padding.bottom + 32),
            children: [
              const SettingTopBar('Tampilan'),
              ...displaySections(context, p),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                child: Text('PRATINJAU LAYAR KUNCI',
                    style: appearance.text(
                        size: 13,
                        weight: FontWeight.w700,
                        color: p.muted,
                        letterSpacing: 0.4)),
              ),
              const _LockscreenPreview(),
            ],
          ),
        );
      },
    );
  }
}

/// Kartu layar kunci yang memakai lagu yang sedang diputar, atau lagu
/// contoh kalau belum ada yang diputar.
class _LockscreenPreview extends StatelessWidget {
  const _LockscreenPreview();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 26, 16, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1B2733), Color(0xFF0B0F14)],
        ),
      ),
      child: StreamBuilder<MediaItem?>(
        stream: audioHandler.mediaItem,
        initialData: audioHandler.mediaItem.value,
        builder: (context, mi) {
          return StreamBuilder<PlaybackState>(
            stream: audioHandler.playbackState,
            builder: (context, ps) {
              return ValueListenableBuilder<List<Song>>(
                valueListenable: Store.liked,
                builder: (context, _, __) {
                  final real = audioHandler.currentSong;
                  final song = real ?? kMockSongs.first;
                  final dur = audioHandler.dur ?? song.duration;
                  return LockscreenCard(
                    song: song,
                    now: DateTime.now(),
                    playing: real != null && (ps.data?.playing ?? false),
                    liked: real != null && Store.isLiked(real.id),
                    shuffle: audioHandler.shuffle.value,
                    position: real != null
                        ? audioHandler.pos
                        : const Duration(seconds: 26),
                    duration: dur,
                    onPrevious: real == null ? null : audioHandler.skipToPrevious,
                    onPlayPause: real == null
                        ? null
                        : () => (ps.data?.playing ?? false)
                            ? audioHandler.pause()
                            : audioHandler.play(),
                    onNext: real == null ? null : audioHandler.skipToNext,
                    onShuffle: real == null ? null : audioHandler.toggleShuffle,
                    onLike: real == null ? null : () => Store.toggleLike(real),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Layar: Tema & Warna
// ---------------------------------------------------------------------------

class ThemeColorScreen extends StatelessWidget {
  const ThemeColorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appearance,
      builder: (context, _) {
        final p = appearance.palette(context);
        final mq = MediaQuery.of(context);
        return Scaffold(
          backgroundColor: p.bg,
          body: ListView(
            padding: EdgeInsets.fromLTRB(16, mq.padding.top + 8, 16,
                mq.padding.bottom + 32),
            children: [
              const SettingTopBar('Tema & Warna'),
              _layoutPreview(p),
              const SizedBox(height: 22),
              SettingGroup(title: 'Mode tema', children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final m in ThemeModeSetting.values)
                        _modeCircle(p, m),
                    ],
                  ),
                ),
              ]),
              SettingGroup(title: 'Warna', children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Wrap(spacing: 12, runSpacing: 12, children: [
                    _customSwatch(context, p),
                    for (var i = 0; i < accentPresets.length; i++)
                      _presetCard(p, i),
                  ]),
                ),
              ]),
              SettingGroup(title: 'Bayangan & cahaya', children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(children: [
                    for (final g in GlowLevel.values) ...[
                      if (g != GlowLevel.off) const SizedBox(width: 12),
                      Expanded(child: _glowCard(p, g)),
                    ],
                  ]),
                ),
              ]),
              SettingGroup(title: 'Font', children: [_fontSection(context, p)]),
            ],
          ),
        );
      },
    );
  }

  // ---- pratinjau tata letak ----

  Widget _layoutPreview(AppPalette p) {
    final accent = appearance.accent;
    Widget line(double w, Color c) => Container(
        width: w,
        height: 6,
        margin: const EdgeInsets.only(top: 6),
        decoration:
            BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)));
    return Container(
      height: 168,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.bg,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: p.line),
        boxShadow: appearance.shadows(accent),
      ),
      child: Row(children: [
        Expanded(
          flex: 5,
          child: Column(children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(18),
                  border: appearance.glowBorder(p),
                ),
                child: Row(children: [
                  Container(
                    width: 54,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      gradient: LinearGradient(
                          colors: [accent, accent.withAlpha(110)]),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        line(80, p.text.withAlpha(200)),
                        line(54, p.muted),
                        line(100, p.text.withAlpha(40)),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(19),
                border: Border.all(color: p.line),
              ),
              child: Row(children: [
                Container(
                    width: 24,
                    height: 24,
                    decoration:
                        BoxDecoration(color: p.active, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Expanded(child: line(60, p.muted)),
                Container(
                    width: 26,
                    height: 26,
                    decoration:
                        BoxDecoration(color: accent, shape: BoxShape.circle),
                    child: Icon(Icons.play_arrow_rounded,
                        size: 18, color: appearance.onAccent)),
              ]),
            ),
          ]),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 3,
          child: Column(children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: p.active,
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  // ---- mode ----

  Widget _modeCircle(AppPalette p, ThemeModeSetting m) {
    final selected = appearance.mode == m;
    final fill = {
      ThemeModeSetting.auto: p.card,
      ThemeModeSetting.light: const Color(0xFFF4F6F8),
      ThemeModeSetting.dark: const Color(0xFF1C2026),
      ThemeModeSetting.black: const Color(0xFF000000),
    }[m]!;
    final iconColor =
        m == ThemeModeSetting.light ? const Color(0xFF11151A) : Colors.white;
    Widget? icon;
    if (selected) {
      icon = Icon(Icons.check_rounded, color: iconColor, size: 26);
    } else if (m == ThemeModeSetting.auto) {
      icon = Icon(Icons.sync_rounded, color: p.text, size: 24);
    }
    return GestureDetector(
      onTap: () => appearance.update(() => appearance.mode = m),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: fill,
            border: Border.all(
              color: selected ? appearance.accent : p.line,
              width: selected ? 2.5 : 1,
            ),
          ),
          child: icon,
        ),
        const SizedBox(height: 8),
        Text(themeModeName(m),
            style: appearance.text(
                size: 11.5,
                weight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? p.text : p.muted)),
      ]),
    );
  }

  // ---- warna ----

  Widget _customSwatch(BuildContext context, AppPalette p) {
    final selected = appearance.presetIndex < 0;
    return GestureDetector(
      onTap: () => _pickCustom(context, p),
      child: SizedBox(
        width: 88,
        child: Column(children: [
          Container(
            width: 88,
            height: 64,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const SweepGradient(colors: [
                Color(0xFFFF5F6D),
                Color(0xFFFFC371),
                Color(0xFF7BE495),
                Color(0xFF4FC3F7),
                Color(0xFF9575CD),
                Color(0xFFFF5F6D),
              ]),
              border: Border.all(
                  color: selected ? p.text : Colors.transparent, width: 2.5),
            ),
            child: Icon(selected ? Icons.check_rounded : Icons.colorize_rounded,
                color: Colors.white, size: 26),
          ),
          const SizedBox(height: 6),
          Text('Kustom',
              style: appearance.text(
                  size: 11.5,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? p.text : p.muted)),
        ]),
      ),
    );
  }

  Widget _presetCard(AppPalette p, int i) {
    final pr = accentPresets[i];
    final selected = appearance.presetIndex == i;
    return GestureDetector(
      onTap: () => appearance.update(() => appearance.presetIndex = i),
      child: SizedBox(
        width: 88,
        child: Column(children: [
          Container(
            width: 88,
            height: 64,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                  color: selected ? pr.accent : p.line,
                  width: selected ? 2.5 : 1),
            ),
            child: Column(children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: pr.accent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: selected
                      ? Icon(Icons.check_rounded, color: pr.onAccent, size: 20)
                      : null,
                ),
              ),
              const SizedBox(height: 5),
              Row(children: [
                Expanded(
                    child: Container(
                        height: 8,
                        decoration: BoxDecoration(
                            color: pr.accent.withAlpha(120),
                            borderRadius: BorderRadius.circular(4)))),
                const SizedBox(width: 4),
                Expanded(
                    child: Container(
                        height: 8,
                        decoration: BoxDecoration(
                            color: pr.onAccent,
                            borderRadius: BorderRadius.circular(4)))),
              ]),
            ]),
          ),
          const SizedBox(height: 6),
          Text(pr.name,
              style: appearance.text(
                  size: 11.5,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? p.text : p.muted)),
        ]),
      ),
    );
  }

  Future<void> _pickCustom(BuildContext context, AppPalette p) async {
    final start = HSVColor.fromColor(appearance.accent);
    var h = start.hue, s = start.saturation, v = start.value;
    final picked = await showDialog<Color>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final c = HSVColor.fromAHSV(1, h, s, v).toColor();
        Widget slider(String label, double value, double max,
            ValueChanged<double> on) {
          return Row(children: [
            SizedBox(
              width: 60,
              child: Text(label,
                  style: appearance.text(size: 12.5, color: p.muted)),
            ),
            Expanded(
              child: Slider(
                value: value.clamp(0.0, max).toDouble(),
                max: max,
                activeColor: c,
                onChanged: (x) => setS(() => on(x)),
              ),
            ),
          ]);
        }

        return AlertDialog(
          backgroundColor: p.groupAlt,
          title: Text('Warna kustom',
              style: appearance.text(
                  size: 18, weight: FontWeight.w700, color: p.text)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              height: 56,
              decoration: BoxDecoration(
                color: c,
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            const SizedBox(height: 12),
            slider('Rona', h, 360, (x) => h = x),
            slider('Jenuh', s, 1, (x) => s = x),
            slider('Terang', v, 1, (x) => v = x),
          ]),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Batal',
                  style: appearance.text(size: 14, color: p.muted)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, c),
              child: Text('Pilih',
                  style: appearance.text(
                      size: 14, weight: FontWeight.w700, color: c)),
            ),
          ],
        );
      }),
    );
    if (picked != null) {
      appearance.update(() {
        appearance.presetIndex = -1;
        appearance.customAccent = picked;
      });
    }
  }

  // ---- bayangan ----

  Widget _glowCard(AppPalette p, GlowLevel g) {
    final selected = appearance.glow == g;
    final accent = appearance.accent;
    List<BoxShadow> shadow = const [];
    Border? border;
    String label = 'Mati';
    switch (g) {
      case GlowLevel.off:
        shadow = const [];
        border = null;
        label = 'Mati';
        break;
      case GlowLevel.soft:
        shadow = [
          BoxShadow(
              color: accent.withAlpha(46),
              blurRadius: 16,
              offset: const Offset(0, 5))
        ];
        border = Border.all(color: p.text.withAlpha(30));
        label = 'Lembut';
        break;
      case GlowLevel.strong:
        shadow = [
          BoxShadow(
              color: accent.withAlpha(120),
              blurRadius: 22,
              spreadRadius: 1,
              offset: const Offset(0, 6))
        ];
        border = Border.all(color: accent.withAlpha(150), width: 1.5);
        label = 'Kuat';
        break;
    }
    return GestureDetector(
      onTap: () => appearance.update(() => appearance.glow = g),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: selected ? accent : Colors.transparent, width: 2),
        ),
        child: Column(children: [
          Container(
            height: 48,
            decoration: BoxDecoration(
              color: p.bg,
              borderRadius: BorderRadius.circular(14),
              border: border,
              boxShadow: shadow,
            ),
          ),
          const SizedBox(height: 10),
          Text(label,
              style: appearance.text(
                  size: 13,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? p.text : p.muted)),
        ]),
      ),
    );
  }

  // ---- font ----

  Widget _fontSection(BuildContext context, AppPalette p) {
    final accent = appearance.accent;
    String name(FontStyleSetting f) {
      switch (f) {
        case FontStyleSetting.standard:
          return 'Default';
        case FontStyleSetting.ios:
          return 'iOS (SF Pro)';
        case FontStyleSetting.iosRounded:
          return 'iOS Rounded';
      }
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Junpacong',
                style: appearance.text(
                    size: 30,
                    weight: FontWeight.w700,
                    color: p.text,
                    letterSpacing: -0.5)),
            const SizedBox(height: 6),
            Text('Musik tanpa iklan, kapan saja dan di mana saja.',
                style: appearance.text(size: 15, color: p.muted, height: 1.35)),
            const SizedBox(height: 10),
            Text('Aa Bb Cc 0123456789',
                style: appearance.text(
                    size: 18, weight: FontWeight.w600, color: p.text)),
          ]),
        ),
        const SizedBox(height: 16),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final f in FontStyleSetting.values)
            GestureDetector(
              onTap: () => appearance.update(() => appearance.fontStyle = f),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: appearance.fontStyle == f ? accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                      color: appearance.fontStyle == f ? accent : p.line),
                ),
                child: Text(name(f),
                    style: appearance.text(
                        size: 13.5,
                        weight: FontWeight.w600,
                        color: appearance.fontStyle == f
                            ? appearance.onAccent
                            : p.text)),
              ),
            ),
        ]),
        const SizedBox(height: 18),
        Row(children: [
          Text('Tipis', style: appearance.text(size: 12.5, color: p.muted)),
          Expanded(
            child: Slider(
              value: appearance.fontWeight,
              activeColor: accent,
              inactiveColor: p.text.withAlpha(40),
              onChanged: (v) =>
                  appearance.update(() => appearance.fontWeight = v),
            ),
          ),
          Text('Tebal', style: appearance.text(size: 12.5, color: p.muted)),
        ]),
        const SizedBox(height: 6),
        OutlinedButton(
          onPressed: appearance.resetFont,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            foregroundColor: p.text,
            side: BorderSide(color: p.line),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26)),
          ),
          child: Text('Atur ulang font',
              style: appearance.text(
                  size: 15, weight: FontWeight.w600, color: p.text)),
        ),
      ]),
    );
  }
}
