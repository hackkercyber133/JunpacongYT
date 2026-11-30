import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'app_settings.dart';
import 'appearance.dart';
import 'appearance_screen.dart';
import 'display_sections.dart';
import 'island_service.dart';

/// Pengaturan Dynamic Island: tampil di atas layar saat aplikasi
/// ditinggalkan selama musik diputar.
class IslandScreen extends StatefulWidget {
  const IslandScreen({super.key});

  @override
  State<IslandScreen> createState() => _IslandScreenState();
}

class _IslandScreenState extends State<IslandScreen>
    with WidgetsBindingObserver {
  bool _canDraw = true;
  bool _mic = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    IslandService.instance.endPreview();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Kembali dari layar izin sistem: cek ulang.
    if (s == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final ok = await IslandService.canDraw();
    final mic = await IslandService.micGranted();
    if (mounted) {
      setState(() {
        _canDraw = ok;
        _mic = mic;
      });
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _preview() async {
    final ok = await IslandService.instance.preview();
    if (!ok && mounted) {
      _snack('Izinkan "Tampilkan di atas aplikasi lain" dulu.');
    }
  }

  /// Letakkan kapsul tepat di lubang kamera depan: data layar asli dari
  /// native (Android 10+), cadangan dari info layar Flutter.
  Future<void> _fitCamera() async {
    final r = await IslandService.fitCamera();
    if (r != null) {
      settings.set('i_capH', r['capH']!.clamp(20, 48).toInt());
      settings.set('i_x', r['x']!.clamp(-200, 200).toInt());
      settings.set('i_top', r['top']!.clamp(-30, 140).toInt());
      _snack('Kapsul dipasang tepat di lubang kamera.');
      return;
    }
    if (!mounted) return;
    final mq = MediaQuery.of(context);
    final cut = mq.displayFeatures.where(
        (f) => f.type == ui.DisplayFeatureType.cutout && f.bounds.top < 140);
    if (cut.isEmpty) {
      _snack(
          'HP ini tidak punya lubang kamera yang terdeteksi. Atur dengan slider, atau tekan lama kapsulnya lalu seret.');
      return;
    }
    final bnd = cut.first.bounds;
    final scale = settings.i('i_scale') / 100.0;
    final hDp = (bnd.height + 8).clamp(24.0, 48.0);
    settings.set('i_capH', (hDp / scale).round().clamp(20, 48).toInt());
    settings.set(
        'i_x', (bnd.center.dx - mq.size.width / 2).round().clamp(-200, 200).toInt());
    settings.set('i_top',
        (bnd.center.dy - hDp / 2 - mq.padding.top).round().clamp(-30, 140).toInt());
    _snack('Kapsul dipasang di lubang kamera.');
  }

  void _resetPos() {
    settings.set('i_x', 0);
    settings.set('i_top', 6);
  }

  Future<void> _resetAll(AppPalette p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.groupAlt,
        title: Text('Atur ulang Dynamic Island?',
            style: appearance.text(
                size: 18, weight: FontWeight.w700, color: p.text)),
        content: Text('Semua pengaturan Dynamic Island kembali ke bawaan.',
            style: appearance.text(size: 14, color: p.muted)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Batal', style: appearance.text(size: 14, color: p.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Atur ulang',
                style: appearance.text(
                    size: 14,
                    weight: FontWeight.w700,
                    color: appearance.accent)),
          ),
        ],
      ),
    );
    if (ok == true) settings.resetPrefix('i_');
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([appearance, settings]),
      builder: (context, _) {
        final p = appearance.palette(context);
        final mq = MediaQuery.of(context);
        final on = settings.b('i_on');
        return Scaffold(
          backgroundColor: p.bg,
          body: ListView(
            padding: EdgeInsets.fromLTRB(
                16, mq.padding.top + 8, 16, mq.padding.bottom + 32),
            children: [
              const SettingTopBar('Dynamic Island'),
              SettingGroup(title: 'Dynamic Island', children: [
                swRow(Icons.smartphone_rounded, 'i_on', 'Tampilkan Dynamic Island',
                    desc:
                        'Muncul di bagian atas layar saat Junpacong ditinggalkan selama musik diputar'),
                SettingRow(
                  icon: _canDraw
                      ? Icons.check_rounded
                      : Icons.layers_outlined,
                  title: 'Tampilkan di atas aplikasi lain',
                  desc: _canDraw
                      ? 'Diizinkan'
                      : 'Belum diizinkan. Ketuk untuk membuka pengaturan izin.',
                  trailing: Icon(Icons.chevron_right_rounded, color: p.muted),
                  onTap: () => IslandService.requestPermission(),
                ),
                SettingRow(
                  icon: Icons.phonelink_setup_rounded,
                  title: 'Izin tambahan HP (Xiaomi, Oppo, Vivo)',
                  desc:
                      'Kalau island tidak muncul, buka info aplikasi lalu izinkan "Tampilkan jendela pop-up saat berjalan di latar belakang".',
                  trailing: Icon(Icons.chevron_right_rounded, color: p.muted),
                  onTap: () => IslandService.openAppInfo(),
                ),
              ]),
              _IslandPreview(palette: p),
              Padding(
                padding: const EdgeInsets.only(bottom: 22),
                child: SizedBox(
                  height: 48,
                  child: FilledButton.tonalIcon(
                    onPressed: _preview,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Coba tampilkan di layar'),
                  ),
                ),
              ),
              Opacity(
                opacity: on ? 1 : 0.55,
                child: Column(children: [
                  SettingGroup(title: 'Tampilan', children: [
                    choiceRow(context, Icons.palette_outlined, 'i_style', 'Gaya',
                        stacked: true),
                    sliderRow(context, Icons.crop_rounded, 'i_radius',
                        'Kelengkungan sudut',
                        min: 0, max: 100, step: 5, fmt: (v) => '$v%'),
                    sliderRow(context, Icons.contrast_rounded, 'i_opacity',
                        'Opasitas',
                        min: 30, max: 100, step: 5, fmt: (v) => '$v%'),
                  ]),
                  SettingGroup(title: 'Perilaku', children: [
                    sliderRow(context, Icons.timer_outlined, 'i_hold',
                        'Diciutkan otomatis setelah',
                        min: 1, max: 10, fmt: (v) => '$v dtk'),
                    choiceRow(context, Icons.touch_app_outlined, 'i_tap',
                        'Ketuk pada kapsul',
                        stacked: true),
                    swRow(Icons.vibration_rounded, 'i_haptic', 'Umpan balik getar'),
                    swRow(Icons.pause_circle_outline_rounded, 'i_paused',
                        'Tetap tampil saat dijeda',
                        desc: 'Kapsul tidak hilang ketika musik dijeda'),
                    SettingRow(
                      icon: Icons.gesture_rounded,
                      title: 'Gestur',
                      desc:
                          'Tekan lama kapsul lalu seret untuk memindahkan. Usap ke atas untuk menyembunyikannya sampai lagu berikutnya.',
                    ),
                  ]),
                  SettingGroup(title: 'Posisi dan ukuran', children: [
                    SettingRow(
                      icon: Icons.center_focus_strong_outlined,
                      title: 'Pas ke kamera depan',
                      desc: 'Tengahkan island tepat di lubang kamera',
                      trailing:
                          Icon(Icons.chevron_right_rounded, color: p.muted),
                      onTap: _fitCamera,
                    ),
                    sliderRow(context, Icons.swap_horiz_rounded, 'i_x',
                        'Geser ke samping',
                        min: -200, max: 200, step: 2, fmt: (v) => '$v dp'),
                    sliderRow(context, Icons.swap_vert_rounded, 'i_top',
                        'Jarak dari bilah status',
                        min: -30, max: 140, step: 2, fmt: (v) => '$v dp'),
                    sliderRow(context, Icons.zoom_out_map_rounded, 'i_scale',
                        'Ukuran',
                        min: 70, max: 140, step: 5, fmt: (v) => '$v%'),
                    SettingRow(
                      icon: Icons.restart_alt_rounded,
                      title: 'Atur ulang posisi',
                      desc: 'Kembalikan ke tengah, tepat di bawah bilah status',
                      trailing:
                          Icon(Icons.chevron_right_rounded, color: p.muted),
                      onTap: _resetPos,
                    ),
                  ]),
                  SettingGroup(title: 'Kapsul ringkas', children: [
                    sliderRow(context, Icons.fit_screen_outlined, 'i_capW',
                        'Lebar',
                        min: 80, max: 220, step: 5, fmt: (v) => '$v dp'),
                    sliderRow(context, Icons.height_rounded, 'i_capH', 'Tinggi',
                        min: 20, max: 48, fmt: (v) => '$v dp'),
                    swRow(Icons.graphic_eq_rounded, 'i_eqLive',
                        'Equalizer mengikuti suara',
                        desc:
                            'Batang bergerak sesuai musik asli. Butuh izin mikrofon agar Android mengizinkan pembacaan suara pemutar sendiri; tidak ada yang direkam.'),
                    if (settings.b('i_eqLive') && !_mic)
                      SettingRow(
                        icon: Icons.mic_none_rounded,
                        title: 'Izinkan akses suara untuk equalizer',
                        desc: 'Belum diizinkan. Tanpa izin, batang bergerak dengan animasi biasa.',
                        trailing:
                            Icon(Icons.chevron_right_rounded, color: p.muted),
                        onTap: () => IslandService.requestMic(),
                      ),
                  ]),
                  SettingGroup(title: 'Kartu diperluas', children: [
                    sliderRow(context, Icons.fit_screen_outlined, 'i_cardW',
                        'Lebar kartu',
                        min: 260, max: 420, step: 10, fmt: (v) => '$v dp'),
                    swRow(Icons.person_outline_rounded, 'i_artist',
                        'Tampilkan artis'),
                    swRow(Icons.linear_scale_rounded, 'i_progress',
                        'Tampilkan bilah progres',
                        desc: 'Disertai waktu berjalan dan sisa waktu'),
                    swRow(Icons.chat_outlined, 'i_lyric', 'Tampilkan lirik',
                        desc: 'Satu baris lirik berpenanda waktu, kalau ada'),
                    swRow(Icons.play_arrow_rounded, 'i_buttons',
                        'Tampilkan tombol'),
                  ]),
                  SettingGroup(title: 'Setel ulang', children: [
                    SettingRow(
                      icon: Icons.restart_alt_rounded,
                      title: 'Atur ulang Dynamic Island',
                      desc: 'Kembalikan semua pengaturan island ke bawaan',
                      trailing:
                          Icon(Icons.chevron_right_rounded, color: p.muted),
                      onTap: () => _resetAll(p),
                    ),
                  ]),
                ]),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Pratinjau kasar island dengan pengaturan saat ini (kapsul + kartu).
/// Bentuk dan warna mengikuti pengaturan; gambar aslinya dirender native.
class _IslandPreview extends StatelessWidget {
  final AppPalette palette;
  const _IslandPreview({required this.palette});

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final style = s.i('i_style');
    final light = style == 3;
    final base = switch (style) {
      1 => const Color(0xFF1B2128),
      2 => const Color(0xFF2A1F3D),
      3 => const Color(0xFFF3F5F7),
      _ => Colors.black,
    };
    final bg = base.withAlpha((255 * s.i('i_opacity') / 100).round());
    final fg = light ? const Color(0xFF101418) : Colors.white;
    final sub = light ? const Color(0xFF59626B) : const Color(0xFFB0B7BF);
    final ac = light ? const Color(0xFF2B6E8F) : appearance.accent;
    final sc = s.i('i_scale') / 100.0;
    final r = s.i('i_radius') / 100.0;
    final capW = s.i('i_capW') * sc;
    final capH = s.i('i_capH') * sc;
    final cardW = (s.i('i_cardW') * sc).clamp(120.0, 360.0).toDouble();

    Widget cover(double size, double rad) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(rad),
            gradient: const LinearGradient(
                colors: [Color(0xFFD16BE8), Color(0xFF3F7BE0)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight),
          ),
        );

    Widget bars(double h) => Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (final f in const [0.5, 0.9, 0.6, 1.0])
              Container(
                width: 3,
                height: h * f,
                margin: const EdgeInsets.symmetric(horizontal: 1),
                decoration: BoxDecoration(
                    color: ac, borderRadius: BorderRadius.circular(2)),
              ),
          ],
        );

    final capsule = Container(
      width: capW,
      height: capH,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(capH / 2 * r),
        border: style == 1 ? Border.all(color: Colors.white24) : null,
      ),
      child: Row(children: [
        cover(capH - 8, (capH - 8) * 0.3),
        const Spacer(),
        bars(capH * 0.42),
        const SizedBox(width: 8),
      ]),
    );

    final card = Container(
      width: cardW,
      padding: const EdgeInsets.fromLTRB(16 * 0.8, 14, 16 * 0.8, 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(30 * sc * r),
        border: style == 1 ? Border.all(color: Colors.white24) : null,
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          cover(46 * sc, 12),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Judul lagu',
                    maxLines: 1,
                    style: TextStyle(
                        color: fg,
                        fontSize: 14 * sc,
                        fontWeight: FontWeight.w700)),
                if (s.b('i_artist'))
                  Text('Artis',
                      style: TextStyle(color: sub, fontSize: 12 * sc)),
                if (s.b('i_lyric'))
                  Text('Contoh baris lirik',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: ac, fontSize: 11.5 * sc)),
              ],
            ),
          ),
          bars(16),
        ]),
        if (s.b('i_progress')) ...[
          const SizedBox(height: 10),
          Row(children: [
            Text('0:42', style: TextStyle(color: sub, fontSize: 10.5 * sc)),
            const SizedBox(width: 8),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                    value: 0.23,
                    minHeight: 4,
                    color: ac,
                    backgroundColor: fg.withAlpha(50)),
              ),
            ),
            const SizedBox(width: 8),
            Text('-2:38', style: TextStyle(color: sub, fontSize: 10.5 * sc)),
          ]),
        ],
        if (s.b('i_buttons')) ...[
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.skip_previous_rounded, color: fg, size: 26 * sc),
            const SizedBox(width: 14),
            Container(
              width: 40 * sc,
              height: 40 * sc,
              decoration: BoxDecoration(color: ac, shape: BoxShape.circle),
              child: Icon(Icons.pause_rounded,
                  color: light ? Colors.white : const Color(0xFF0D1B22),
                  size: 22 * sc),
            ),
            const SizedBox(width: 14),
            Icon(Icons.skip_next_rounded, color: fg, size: 26 * sc),
          ]),
        ],
      ]),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF39445A), Color(0xFF151A23)],
          ),
        ),
        child: Column(children: [
          capsule,
          const SizedBox(height: 14),
          card,
        ]),
      ),
    );
  }
}
