import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme.dart';

enum ThemeModeSetting { auto, light, dark, black }

enum FontStyleSetting { standard, ios, iosRounded }

enum GlowLevel { off, soft, strong }

/// Kumpulan warna permukaan untuk satu mode tema.
class AppPalette {
  final Brightness brightness;
  final Color bg;
  final Color surface;
  final Color card;
  final Color group;
  final Color groupAlt;
  final Color active;
  final Color line;
  final Color text;
  final Color muted;

  const AppPalette({
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.card,
    required this.group,
    required this.groupAlt,
    required this.active,
    required this.line,
    required this.text,
    required this.muted,
  });

  bool get isLight => brightness == Brightness.light;

  static const dark = AppPalette(
    brightness: Brightness.dark,
    bg: Color(0xFF0B0D10),
    surface: Color(0xFF12151A),
    card: Color(0xFF1C2026),
    group: Color(0xFF16191F),
    groupAlt: Color(0xFF1E222A),
    active: Color(0xFF242830),
    line: Color(0xFF2B3036),
    text: Color(0xFFE6EBEF),
    muted: Color(0xFF9AA4AC),
  );

  static const black = AppPalette(
    brightness: Brightness.dark,
    bg: Color(0xFF000000),
    surface: Color(0xFF07080A),
    card: Color(0xFF111316),
    group: Color(0xFF0D0F12),
    groupAlt: Color(0xFF15181D),
    active: Color(0xFF1A1D22),
    line: Color(0xFF22262B),
    text: Color(0xFFEDF1F4),
    muted: Color(0xFF8E98A1),
  );

  static const light = AppPalette(
    brightness: Brightness.light,
    bg: Color(0xFFF4F6F8),
    surface: Color(0xFFFFFFFF),
    card: Color(0xFFEBEFF3),
    group: Color(0xFFFFFFFF),
    groupAlt: Color(0xFFF0F3F6),
    active: Color(0xFFE1E7ED),
    line: Color(0xFFD8DEE4),
    text: Color(0xFF11151A),
    muted: Color(0xFF5F6B76),
  );
}

class AccentPreset {
  final String name;
  final Color accent;
  final Color onAccent;
  const AccentPreset(this.name, this.accent, this.onAccent);
}

const accentPresets = <AccentPreset>[
  AccentPreset('Es biru', Color(0xFFA3CFE2), Color(0xFF0D3F50)),
  AccentPreset('Lavender', Color(0xFFC5B8F2), Color(0xFF2E2457)),
  AccentPreset('Mint', Color(0xFFA8DDC1), Color(0xFF0E3A27)),
  AccentPreset('Persik', Color(0xFFF2BFA3), Color(0xFF4A2411)),
  AccentPreset('Mawar', Color(0xFFF2A8C0), Color(0xFF4A1126)),
  AccentPreset('Madu', Color(0xFFF0D283), Color(0xFF3F3000)),
];

const _monthNames = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];

const _dayNames = [
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];

String fmtClock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

String fmtTimeOfDay(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String fmtDate(DateTime t) =>
    '${_dayNames[t.weekday - 1]}, ${t.day} ${_monthNames[t.month - 1]}';

/// Pengendali tampilan terpusat. Semua layar baru (pemutar, antrean,
/// mini-player, pengaturan tampilan) mendengarkan objek ini lewat
/// AnimatedBuilder sehingga perubahan langsung terlihat.
class AppearanceController extends ChangeNotifier {
  ThemeModeSetting mode = ThemeModeSetting.dark;

  /// Indeks di [accentPresets]; -1 berarti memakai [customAccent].
  int presetIndex = 0;
  Color customAccent = const Color(0xFF7FB2FF);
  GlowLevel glow = GlowLevel.soft;
  FontStyleSetting fontStyle = FontStyleSetting.standard;

  /// 0 = tipis, 1 = tebal, 0.5 = bawaan.
  double fontWeight = 0.5;

  bool miniProgress = true;
  bool miniLike = true;
  bool coverFull = false;
  bool showVolume = true;
  bool showBluetooth = true;
  bool lyricSnippet = true;
  bool autoNext = true;

  static const _k = 'ap_';

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      mode = ThemeModeSetting.values[_idx(
          p.getInt('${_k}mode'), ThemeModeSetting.values.length, mode.index)];
      presetIndex = p.getInt('${_k}preset') ?? presetIndex;
      if (presetIndex >= accentPresets.length) presetIndex = 0;
      final c = p.getInt('${_k}custom');
      if (c != null) customAccent = Color(c);
      glow = GlowLevel.values[
          _idx(p.getInt('${_k}glow'), GlowLevel.values.length, glow.index)];
      fontStyle = FontStyleSetting.values[_idx(p.getInt('${_k}font'),
          FontStyleSetting.values.length, fontStyle.index)];
      fontWeight =
          (p.getDouble('${_k}weight') ?? fontWeight).clamp(0.0, 1.0).toDouble();
      miniProgress = p.getBool('${_k}miniProgress') ?? miniProgress;
      miniLike = p.getBool('${_k}miniLike') ?? miniLike;
      coverFull = p.getBool('${_k}coverFull') ?? coverFull;
      showVolume = p.getBool('${_k}showVolume') ?? showVolume;
      showBluetooth = p.getBool('${_k}showBluetooth') ?? showBluetooth;
      lyricSnippet = p.getBool('${_k}lyricSnippet') ?? lyricSnippet;
      autoNext = p.getBool('${_k}autoNext') ?? autoNext;
    } catch (_) {
      // data rusak: pakai bawaan
    }
    notifyListeners();
  }

  int _idx(int? v, int len, int fallback) =>
      (v == null || v < 0 || v >= len) ? fallback : v;

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('${_k}mode', mode.index);
      await p.setInt('${_k}preset', presetIndex);
      await p.setInt('${_k}custom', customAccent.toARGB32());
      await p.setInt('${_k}glow', glow.index);
      await p.setInt('${_k}font', fontStyle.index);
      await p.setDouble('${_k}weight', fontWeight);
      await p.setBool('${_k}miniProgress', miniProgress);
      await p.setBool('${_k}miniLike', miniLike);
      await p.setBool('${_k}coverFull', coverFull);
      await p.setBool('${_k}showVolume', showVolume);
      await p.setBool('${_k}showBluetooth', showBluetooth);
      await p.setBool('${_k}lyricSnippet', lyricSnippet);
      await p.setBool('${_k}autoNext', autoNext);
    } catch (_) {}
  }

  /// Ubah satu atau beberapa nilai sekaligus, lalu simpan dan beri tahu UI.
  void update(VoidCallback change) {
    change();
    notifyListeners();
    _save();
  }

  void resetFont() => update(() {
        fontStyle = FontStyleSetting.standard;
        fontWeight = 0.5;
      });

  void resetAll() => update(() {
        mode = ThemeModeSetting.dark;
        presetIndex = 0;
        glow = GlowLevel.soft;
        fontStyle = FontStyleSetting.standard;
        fontWeight = 0.5;
        miniProgress = true;
        miniLike = true;
        coverFull = false;
        showVolume = true;
        showBluetooth = true;
        lyricSnippet = true;
        autoNext = true;
      });

  // ---- warna ----

  Color get accent => (presetIndex >= 0 && presetIndex < accentPresets.length)
      ? accentPresets[presetIndex].accent
      : customAccent;

  Color get onAccent {
    if (presetIndex >= 0 && presetIndex < accentPresets.length) {
      return accentPresets[presetIndex].onAccent;
    }
    return customAccent.computeLuminance() > 0.45
        ? HSLColor.fromColor(customAccent).withLightness(0.12).toColor()
        : Colors.white;
  }

  AppPalette palette(BuildContext context) {
    switch (mode) {
      case ThemeModeSetting.light:
        return AppPalette.light;
      case ThemeModeSetting.dark:
        return AppPalette.dark;
      case ThemeModeSetting.black:
        return AppPalette.black;
      case ThemeModeSetting.auto:
        return MediaQuery.platformBrightnessOf(context) == Brightness.light
            ? AppPalette.light
            : AppPalette.dark;
    }
  }

  // ---- bayangan / glow ----

  List<BoxShadow> shadows(Color tint) {
    switch (glow) {
      case GlowLevel.off:
        return const [];
      case GlowLevel.soft:
        return [
          BoxShadow(
              color: tint.withAlpha(46),
              blurRadius: 24,
              offset: const Offset(0, 8)),
        ];
      case GlowLevel.strong:
        return [
          BoxShadow(
              color: tint.withAlpha(120),
              blurRadius: 36,
              spreadRadius: 2,
              offset: const Offset(0, 10)),
        ];
    }
  }

  Border? glowBorder(AppPalette p) {
    switch (glow) {
      case GlowLevel.off:
        return null;
      case GlowLevel.soft:
        return Border.all(color: p.text.withAlpha(30), width: 1);
      case GlowLevel.strong:
        return Border.all(color: accent.withAlpha(150), width: 1.5);
    }
  }

  // ---- font ----

  FontWeight _shift(FontWeight w) {
    final step = ((fontWeight - 0.5) * 4).round();
    final i = (FontWeight.values.indexOf(w) + step).clamp(0, 8).toInt();
    return FontWeight.values[i];
  }

  /// Keluarga font variabel yang dibundel di assets (null = font sistem).
  String? get _family {
    switch (fontStyle) {
      case FontStyleSetting.standard:
        return null;
      case FontStyleSetting.ios:
        return 'Inter';
      case FontStyleSetting.iosRounded:
        return 'Nunito';
    }
  }

  /// Nilai sumbu 'wght' untuk font variabel: bobot dasar digeser kontinu
  /// mengikuti slider (±200).
  double _wght(FontWeight w) {
    final base = (FontWeight.values.indexOf(w) + 1) * 100.0;
    return (base + (fontWeight - 0.5) * 400).clamp(100.0, 900.0).toDouble();
  }

  /// Gaya teks untuk layar baru: mengikuti keluarga font dan ketebalan
  /// yang dipilih di pengaturan.
  TextStyle text({
    double size = 14,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? height,
    double? letterSpacing,
    FontStyle? style,
  }) {
    final fam = _family;
    return TextStyle(
      fontFamily: fam,
      fontSize: size,
      fontWeight: _shift(weight),
      fontVariations: fam == null
          ? null
          : [FontVariation('wght', _wght(weight))],
      color: color,
      height: height,
      letterSpacing: letterSpacing,
      fontStyle: style,
    );
  }

  ThemeData themeData() {
    final base = buildTheme();
    final fam = _family;
    final tt = fam == null ? base.textTheme : base.textTheme.apply(fontFamily: fam);
    return base.copyWith(
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: _FadeUp(),
        TargetPlatform.iOS: _FadeUp(),
      }),
      textTheme: tt,
      colorScheme: base.colorScheme.copyWith(
        primary: accent,
        onPrimary: onAccent,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: accent,
        selectionHandleColor: accent,
      ),
    );
  }
}

class _FadeUp extends PageTransitionsBuilder {
  const _FadeUp();

  @override
  Widget buildTransitions<T>(
      PageRoute<T> route,
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child) {
    final a = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic);
    return FadeTransition(
      opacity: a,
      child: SlideTransition(
        position:
            Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(a),
        child: child,
      ),
    );
  }
}

final appearance = AppearanceController();
