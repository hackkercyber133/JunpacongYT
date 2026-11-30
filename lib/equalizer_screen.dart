import 'package:flutter/material.dart';
import 'appearance.dart';
import 'appearance_screen.dart';
import 'equalizer_service.dart';

/// Layar Equalizer: preset, pita frekuensi, penguat bass, penguat volume.
class EqualizerScreen extends StatefulWidget {
  const EqualizerScreen({super.key});

  @override
  State<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends State<EqualizerScreen> {
  final svc = EqualizerService.instance;

  @override
  void initState() {
    super.initState();
    svc.loadPrefs();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([appearance, svc]),
      builder: (context, _) {
        final p = appearance.palette(context);
        final mq = MediaQuery.of(context);
        final active = svc.enabled && svc.ready;
        return Scaffold(
          backgroundColor: p.bg,
          body: ListView(
            padding: EdgeInsets.fromLTRB(
                16, mq.padding.top + 8, 16, mq.padding.bottom + 32),
            children: [
              const SettingTopBar('Equalizer'),
              SettingGroup(title: 'Umum', children: [
                SettingRow(
                  icon: Icons.equalizer_rounded,
                  title: 'Aktifkan equalizer',
                  desc: svc.ready
                      ? null
                      : 'Putar satu lagu dulu supaya pengaturan bisa dipakai. Pilihanmu tetap tersimpan.',
                  trailing: PillSwitch(
                    value: svc.enabled,
                    onChanged: (v) => svc.setEnabled(v),
                  ),
                  onTap: () => svc.setEnabled(!svc.enabled),
                ),
              ]),
              Opacity(
                opacity: active ? 1 : 0.45,
                child: IgnorePointer(
                  ignoring: !active,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Section(title: 'Preset', child: _presets(p)),
                      _Section(title: 'Pita frekuensi', child: _bands(p)),
                      _Section(title: 'Efek tambahan', child: _extras(p)),
                      SettingGroup(title: 'Kelola', children: [
                        SettingRow(
                          icon: Icons.bookmark_add_outlined,
                          title: 'Simpan sebagai preset',
                          desc:
                              'Simpan pengaturan pita sekarang. Tahan lama preset buatanmu untuk menghapus.',
                          trailing:
                              Icon(Icons.chevron_right_rounded, color: p.muted),
                          onTap: () => _saveDialog(p),
                        ),
                        SettingRow(
                          icon: Icons.restart_alt_rounded,
                          title: 'Setel ulang',
                          desc: 'Semua pita ke 0 dB, bass dan volume ke 0',
                          trailing:
                              Icon(Icons.chevron_right_rounded, color: p.muted),
                          onTap: svc.reset,
                        ),
                      ]),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  'Penguat volume menaikkan suara di atas batas normal, jadi pada lagu yang sudah keras bisa terdengar pecah. Turunkan kalau mulai terdengar kasar. Equalizer ikut bekerja untuk semua lagu yang diputar di aplikasi ini.',
                  style: appearance.text(size: 12.5, color: p.muted, height: 1.4),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ---- preset ----

  Widget _presets(AppPalette p) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [for (final pr in svc.allPresets) _chip(pr, p)],
    );
  }

  Widget _chip(EqPreset pr, AppPalette p) {
    final sel = svc.presetId == pr.id;
    return GestureDetector(
      onTap: () => svc.applyPreset(pr),
      onLongPress: pr.custom ? () => _confirmDelete(pr, p) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: sel ? appearance.accent : p.text.withAlpha(22),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (pr.custom) ...[
            Icon(Icons.bookmark_rounded,
                size: 14, color: sel ? appearance.onAccent : p.muted),
            const SizedBox(width: 5),
          ],
          Text(pr.name,
              style: appearance.text(
                  size: 13.5,
                  weight: FontWeight.w600,
                  color: sel ? appearance.onAccent : p.text)),
        ]),
      ),
    );
  }

  Future<void> _confirmDelete(EqPreset pr, AppPalette p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.groupAlt,
        title: Text('Hapus preset?',
            style: appearance.text(
                size: 18, weight: FontWeight.w700, color: p.text)),
        content: Text('Preset "${pr.name}" akan dihapus.',
            style: appearance.text(size: 14, color: p.muted, height: 1.4)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child:
                Text('Batal', style: appearance.text(size: 14, color: p.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Hapus',
                style: appearance.text(
                    size: 14,
                    weight: FontWeight.w700,
                    color: appearance.accent)),
          ),
        ],
      ),
    );
    if (ok == true) svc.deleteCustom(pr.id);
  }

  Future<void> _saveDialog(AppPalette p) async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.groupAlt,
        title: Text('Simpan preset',
            style: appearance.text(
                size: 18, weight: FontWeight.w700, color: p.text)),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: 24,
          style: appearance.text(size: 16, color: p.text),
          decoration: InputDecoration(
            hintText: 'Nama preset',
            hintStyle: appearance.text(size: 16, color: p.muted),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child:
                Text('Batal', style: appearance.text(size: 14, color: p.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: Text('Simpan',
                style: appearance.text(
                    size: 14,
                    weight: FontWeight.w700,
                    color: appearance.accent)),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) svc.saveCustom(name);
  }

  // ---- pita ----

  String _fmtHz(double f) {
    if (f >= 1000) {
      final k = f / 1000;
      final s = k >= 10 ? k.round().toString() : k.toStringAsFixed(1);
      return '${s.replaceAll('.', ',')}k';
    }
    return f.round().toString();
  }

  String _fmtDb(double v) {
    final r = (v * 10).round() / 10;
    final s = r == r.roundToDouble() ? r.round().toString() : r.toStringAsFixed(1);
    return r > 0 ? '+$s' : s;
  }

  Widget _bands(AppPalette p) {
    final n = svc.bandCount;
    if (n == 0) {
      return Text('Menunggu pemutar aktif…',
          style: appearance.text(size: 14, color: p.muted));
    }
    final g = svc.gains;
    final hz = svc.hz;
    return Column(children: [
      SizedBox(
        height: 84,
        width: double.infinity,
        child: CustomPaint(
          painter: _CurvePainter(
            gains: svc.effective(),
            min: svc.minDb,
            max: svc.maxDb,
            color: appearance.accent,
            grid: p.text.withAlpha(40),
          ),
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 236,
        child: Row(children: [
          for (var i = 0; i < n; i++)
            Expanded(
              child: Column(children: [
                Text(_fmtDb(g[i]),
                    style: appearance.text(
                        size: 11.5, weight: FontWeight.w600, color: p.text)),
                Expanded(
                  child: RotatedBox(
                    quarterTurns: 3,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 8),
                        overlayShape:
                            const RoundSliderOverlayShape(overlayRadius: 16),
                        activeTrackColor: appearance.accent,
                        inactiveTrackColor: p.text.withAlpha(40),
                        thumbColor: appearance.accent,
                        overlayColor: appearance.accent.withAlpha(30),
                      ),
                      child: Slider(
                        value: g[i].clamp(svc.minDb, svc.maxDb).toDouble(),
                        min: svc.minDb,
                        max: svc.maxDb,
                        onChanged: (v) => svc.setBand(i, v),
                      ),
                    ),
                  ),
                ),
                Text(_fmtHz(hz[i]),
                    style: appearance.text(size: 11.5, color: p.muted)),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 2),
      Text('Hz',
          style: appearance.text(size: 11, color: p.muted)),
    ]);
  }

  // ---- efek tambahan ----

  Widget _extras(AppPalette p) {
    return Column(children: [
      _valueSlider(
        p,
        icon: Icons.graphic_eq_rounded,
        title: 'Penguat bass',
        label: '${svc.bass.round()}%',
        value: svc.bass,
        min: 0,
        max: 100,
        divisions: 20,
        onChanged: svc.setBass,
      ),
      const SizedBox(height: 6),
      _valueSlider(
        p,
        icon: Icons.volume_up_rounded,
        title: 'Penguat volume',
        label: '+${svc.boost.toStringAsFixed(1).replaceAll('.', ',')} dB',
        value: svc.boost,
        min: 0,
        max: 10,
        divisions: 20,
        onChanged: svc.setBoost,
      ),
    ]);
  }

  Widget _valueSlider(
    AppPalette p, {
    required IconData icon,
    required String title,
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required void Function(double) onChanged,
  }) {
    return Column(children: [
      Row(children: [
        Icon(icon, color: p.text, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Text(title,
              style: appearance.text(
                  size: 15.5, weight: FontWeight.w600, color: p.text)),
        ),
        Text(label, style: appearance.text(size: 13.5, color: p.muted)),
      ]),
      SliderTheme(
        data: SliderTheme.of(context).copyWith(
          activeTrackColor: appearance.accent,
          inactiveTrackColor: p.text.withAlpha(40),
          thumbColor: appearance.accent,
          overlayColor: appearance.accent.withAlpha(30),
        ),
        child: Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ),
    ]);
  }
}

/// Kotak kartu berjudul (gaya sama dengan SettingGroup, isinya bebas).
class _Section extends StatelessWidget {
  final String title;
  final Widget child;
  const _Section({required this.title, required this.child});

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
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
          decoration: BoxDecoration(
            color: p.group,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: p.line.withAlpha(120)),
          ),
          child: child,
        ),
      ]),
    );
  }
}

/// Kurva respons gabungan semua pita.
class _CurvePainter extends CustomPainter {
  final List<double> gains;
  final double min;
  final double max;
  final Color color;
  final Color grid;
  const _CurvePainter({
    required this.gains,
    required this.min,
    required this.max,
    required this.color,
    required this.grid,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = gains.length;
    if (n == 0) return;
    final w = size.width;
    final h = size.height;
    double yOf(double db) => h - ((db - min) / (max - min)) * h;

    final zero = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, yOf(0)), Offset(w, yOf(0)), zero);

    final pts = [
      for (var i = 0; i < n; i++) Offset((i + 0.5) / n * w, yOf(gains[i]))
    ];
    final line = Path()..moveTo(0, pts.first.dy);
    line.lineTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < n - 1; i++) {
      final mid = Offset((pts[i].dx + pts[i + 1].dx) / 2,
          (pts[i].dy + pts[i + 1].dy) / 2);
      line.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
    }
    line.lineTo(pts.last.dx, pts.last.dy);
    line.lineTo(w, pts.last.dy);

    final fill = Path.from(line)
      ..lineTo(w, yOf(0))
      ..lineTo(0, yOf(0))
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withAlpha(90), color.withAlpha(10)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final dot = Paint()..color = color;
    for (final o in pts) {
      canvas.drawCircle(o, 3.5, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _CurvePainter old) =>
      old.gains != gains ||
      old.min != min ||
      old.max != max ||
      old.color != color;
}
