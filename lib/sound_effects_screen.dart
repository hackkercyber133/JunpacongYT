import 'package:flutter/material.dart';
import 'appearance.dart';
import 'appearance_screen.dart';
import 'equalizer_screen.dart';
import 'equalizer_service.dart';
import 'sound_fx_service.dart';

/// Layar "Efek suara": equalizer, bass boost, surround, reverb, dan profil.
class SoundEffectsScreen extends StatefulWidget {
  const SoundEffectsScreen({super.key});

  @override
  State<SoundEffectsScreen> createState() => _SoundEffectsScreenState();
}

class _SoundEffectsScreenState extends State<SoundEffectsScreen> {
  final fx = SoundFxService.instance;
  final eq = EqualizerService.instance;

  @override
  void initState() {
    super.initState();
    fx.loadPrefs();
    eq.loadPrefs();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([appearance, fx, eq]),
      builder: (context, _) {
        final p = appearance.palette(context);
        final mq = MediaQuery.of(context);
        final preset =
            eq.presetId == 'manual' ? 'Manual' : (eq.byId(eq.presetId)?.name ?? 'Normal');
        return Scaffold(
          backgroundColor: p.bg,
          body: ListView(
            padding: EdgeInsets.fromLTRB(
                16, mq.padding.top + 8, 16, mq.padding.bottom + 32),
            children: [
              const SettingTopBar('Efek suara'),
              SettingGroup(title: 'Equalizer', children: [
                SettingRow(
                  icon: Icons.equalizer_rounded,
                  title: 'Equalizer',
                  desc: eq.enabled
                      ? 'Aktif · $preset'
                      : 'Nonaktif. Preset, pita frekuensi, dan penguat volume',
                  trailing: Icon(Icons.chevron_right_rounded, color: p.muted),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const EqualizerScreen())),
                ),
              ]),
              _FxCard(
                icon: Icons.speaker_rounded,
                title: 'Bass boost',
                desc: 'Menebalkan suara bass lewat efek bawaan Android.',
                supported: fx.support?['bass'],
                problem: fx.problemText('bass'),
                on: fx.bassOn,
                onToggle: fx.setBassOn,
                child: _slider(p, fx.bassStrength, '${fx.bassStrength.round()}%',
                    fx.setBassStrength),
              ),
              _FxCard(
                icon: Icons.surround_sound_rounded,
                title: 'Surround (virtualizer)',
                desc:
                    'Memperluas panggung suara. Paling terasa di headphone atau earphone.',
                supported: fx.support?['virt'],
                problem: fx.problemText('virt'),
                on: fx.virtOn,
                onToggle: fx.setVirtOn,
                child: _slider(p, fx.virtStrength, '${fx.virtStrength.round()}%',
                    fx.setVirtStrength),
              ),
              _FxCard(
                icon: Icons.meeting_room_outlined,
                title: 'Reverb',
                desc: 'Menambah gema ruangan. Pilih ukuran ruangannya.',
                supported: fx.support?['reverb'],
                problem: fx.problemText('reverb'),
                on: fx.reverbOn,
                onToggle: fx.setReverbOn,
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < reverbNames.length; i++)
                    _chip(p, reverbNames[i], fx.reverbOn && fx.reverbPreset == i,
                        () => fx.setReverbPreset(i)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                child: Text('DINAMIKA (ANDROID 9+)',
                    style: appearance.text(
                        size: 13,
                        weight: FontWeight.w700,
                        color: p.muted,
                        letterSpacing: 0.4)),
              ),
              _FxCard(
                icon: Icons.compress_rounded,
                title: 'Kompresor',
                desc:
                    'Merapatkan beda suara pelan dan keras, jadi lagu terdengar lebih padat dan bertenaga.',
                supported: fx.support?['dyn'],
                problem: fx.problemText('dyn'),
                on: fx.compOn,
                onToggle: fx.setCompOn,
                child: Column(children: [
                  _vSlider(p, 'Ambang', fx.compThr, -40, -6, 34,
                      '${fx.compThr.round()} dB', fx.setCompThr),
                  _vSlider(p, 'Rasio', fx.compRatio, 1.5, 10, 17,
                      '${fx.compRatio.toStringAsFixed(1).replaceAll('.', ',')}:1', fx.setCompRatio),
                  _vSlider(p, 'Penguat akhir', fx.compGain, 0, 12, 12,
                      '+${fx.compGain.round()} dB', fx.setCompGain),
                ]),
              ),
              _FxCard(
                icon: Icons.vertical_align_top_rounded,
                title: 'Limiter',
                desc:
                    'Menahan puncak suara supaya tidak pecah, berguna kalau equalizer atau penguat volume tinggi.',
                supported: fx.support?['dyn'],
                problem: fx.problemText('dyn'),
                on: fx.limOn,
                onToggle: fx.setLimOn,
                child: _vSlider(p, 'Ambang', fx.limThr, -12, 0, 24,
                    '${fx.limThr.toStringAsFixed(1).replaceAll('.', ',')} dB', fx.setLimThr),
              ),
              _FxCard(
                icon: Icons.auto_awesome_rounded,
                title: 'Clarity',
                desc: 'Menjernihkan dan menambah kilau di nada tinggi (vokal, hi-hat).',
                supported: fx.support?['dyn'],
                problem: fx.problemText('dyn'),
                on: fx.clarOn,
                onToggle: fx.setClarOn,
                child: _vSlider(p, 'Kekuatan', fx.clar, 0, 100, 20,
                    '${fx.clar.round()}%', fx.setClar),
              ),
              SettingGroup(title: 'Profil', children: [
                SettingRow(
                  icon: Icons.headphones_rounded,
                  title: 'Profil efek suara',
                  desc: 'Simpan dan pakai kombinasi semua efek sekaligus',
                  trailing: Icon(Icons.chevron_right_rounded, color: p.muted),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const SoundProfilesScreen())),
                ),
                SettingRow(
                  icon: Icons.restart_alt_rounded,
                  title: 'Setel ulang semua efek',
                  desc: 'Matikan semua efek dan ratakan equalizer',
                  trailing: Icon(Icons.chevron_right_rounded, color: p.muted),
                  onTap: () => fx.resetAll(),
                ),
              ]),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  'Efek ini memakai mesin audio bawaan Android, jadi ketersediaan dan kuatnya bisa beda tiap HP. Kalau satu efek tidak terdengar, kemungkinan HP-mu membatasinya. Kompresor, limiter, dan Clarity butuh Android 9 ke atas. Efek baru bisa dipakai setelah satu lagu diputar.',
                  style: appearance.text(size: 12.5, color: p.muted, height: 1.4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 16, 10, 24),
                child: SelectableText(
                  'Diagnostik efek\n${fx.diagText}',
                  style: appearance.text(size: 12, color: p.muted, height: 1.4),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _slider(AppPalette p, double v, String label, void Function(double) on) {
    return Row(children: [
      Expanded(
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: appearance.accent,
            inactiveTrackColor: p.text.withAlpha(40),
            thumbColor: appearance.accent,
            overlayColor: appearance.accent.withAlpha(30),
          ),
          child: Slider(value: v.clamp(0.0, 100.0).toDouble(), min: 0, max: 100, divisions: 20, onChanged: on),
        ),
      ),
      SizedBox(
        width: 44,
        child: Text(label,
            textAlign: TextAlign.right,
            style: appearance.text(size: 13.5, color: p.muted)),
      ),
    ]);
  }

  /// Slider berlabel (nama di kiri, nilai di kanan) untuk parameter dinamika.
  Widget _vSlider(AppPalette p, String name, double v, double min, double max,
      int divisions, String label, void Function(double) on) {
    return Column(children: [
      Row(children: [
        Expanded(
          child: Text(name,
              style: appearance.text(
                  size: 14, weight: FontWeight.w600, color: p.text)),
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
          value: v.clamp(min, max).toDouble(),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: on,
        ),
      ),
    ]);
  }

  Widget _chip(AppPalette p, String text, bool sel, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: sel ? appearance.accent : p.text.withAlpha(22),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text,
            style: appearance.text(
                size: 13.5,
                weight: FontWeight.w600,
                color: sel ? appearance.onAccent : p.text)),
      ),
    );
  }
}

/// Kartu satu efek: judul + saklar, isi (slider / pilihan) di bawahnya.
class _FxCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String desc;

  /// null = belum diketahui, false = HP tidak mendukung.
  final bool? supported;
  final String? problem;
  final bool on;
  final ValueChanged<bool> onToggle;
  final Widget child;

  const _FxCard({
    required this.icon,
    required this.title,
    required this.desc,
    required this.supported,
    this.problem,
    required this.on,
    required this.onToggle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final p = appearance.palette(context);
    // Efek yang sedang aktif tidak boleh terkunci, supaya selalu bisa dimatikan.
    final ok = supported == true || on;
    final note = problem ??
        (supported == null
            ? 'Putar satu lagu dulu supaya efek ini bisa dipakai.'
            : (supported == false ? 'Efek ini tidak didukung di HP ini.' : null));
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Opacity(
        opacity: ok ? 1 : 0.5,
        child: IgnorePointer(
          ignoring: !ok,
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
            decoration: BoxDecoration(
              color: p.group,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: p.line.withAlpha(120)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon, color: p.text, size: 24),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: appearance.text(
                              size: 16, weight: FontWeight.w600, color: p.text)),
                      const SizedBox(height: 2),
                      Text(note ?? desc,
                          style: appearance.text(
                              size: 12.5, color: p.muted, height: 1.3)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                PillSwitch(value: on, onChanged: onToggle),
              ]),
              const SizedBox(height: 8),
              Opacity(
                opacity: on ? 1 : 0.55,
                child: child,
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Daftar profil efek suara: bawaan dan buatan sendiri.
class SoundProfilesScreen extends StatefulWidget {
  const SoundProfilesScreen({super.key});

  @override
  State<SoundProfilesScreen> createState() => _SoundProfilesScreenState();
}

class _SoundProfilesScreenState extends State<SoundProfilesScreen> {
  final fx = SoundFxService.instance;
  final eq = EqualizerService.instance;

  @override
  void initState() {
    super.initState();
    fx.loadPrefs();
    eq.loadPrefs();
  }

  String _summary(FxProfile pr) {
    final parts = <String>[];
    if (pr.eq != null) {
      final id = pr.eq!['preset'] as String?;
      final name = id == null ? null : eq.byId(id)?.name;
      parts.add('EQ ${name ?? 'kustom'}');
    } else {
      parts.add('EQ ${eq.byId(pr.eqPresetId ?? 'normal')?.name ?? 'Normal'}');
    }
    if (pr.bassOn) parts.add('Bass boost');
    if (pr.virtOn) parts.add('Surround');
    if (pr.reverbOn) parts.add(reverbNames[pr.reverb]);
    final d = pr.dyn;
    if (d != null) {
      if (d['compOn'] == true) parts.add('Kompresor');
      if (d['limOn'] == true) parts.add('Limiter');
      if (d['clarOn'] == true) parts.add('Clarity');
    }
    return parts.join(' · ');
  }

  void _apply(FxProfile pr) async {
    await fx.applyProfile(pr);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Profil "${pr.name}" dipakai')));
  }

  Future<void> _saveDialog(AppPalette p) async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.groupAlt,
        title: Text('Simpan profil',
            style: appearance.text(
                size: 18, weight: FontWeight.w700, color: p.text)),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: 24,
          style: appearance.text(size: 16, color: p.text),
          decoration: InputDecoration(
            hintText: 'Nama profil (mis. Headphone)',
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
    if (name != null && name.isNotEmpty) fx.saveProfile(name);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([appearance, fx, eq]),
      builder: (context, _) {
        final p = appearance.palette(context);
        final mq = MediaQuery.of(context);
        return Scaffold(
          backgroundColor: p.bg,
          body: ListView(
            padding: EdgeInsets.fromLTRB(
                16, mq.padding.top + 8, 16, mq.padding.bottom + 32),
            children: [
              const SettingTopBar('Profil efek suara'),
              SettingGroup(title: 'Simpan', children: [
                SettingRow(
                  icon: Icons.bookmark_add_outlined,
                  title: 'Simpan pengaturan sekarang',
                  desc:
                      'Equalizer, bass boost, surround, dan reverb disimpan jadi satu profil',
                  trailing: Icon(Icons.chevron_right_rounded, color: p.muted),
                  onTap: () => _saveDialog(p),
                ),
              ]),
              SettingGroup(title: 'Bawaan', children: [
                for (final pr in fxBuiltIn)
                  SettingRow(
                    icon: Icons.tune_rounded,
                    title: pr.name,
                    desc: _summary(pr),
                    onTap: () => _apply(pr),
                  ),
              ]),
              SettingGroup(title: 'Profil kamu', children: [
                if (fx.profiles.isEmpty)
                  const SettingRow(
                    icon: Icons.headphones_rounded,
                    title: 'Belum ada profil. Atur efek lalu simpan di atas',
                  )
                else
                  for (final pr in fx.profiles)
                    SettingRow(
                      icon: Icons.headphones_rounded,
                      title: pr.name,
                      desc: _summary(pr),
                      trailing: IconButton(
                        onPressed: () => fx.deleteProfile(pr.id),
                        icon: Icon(Icons.delete_outline_rounded, color: p.muted),
                      ),
                      onTap: () => _apply(pr),
                    ),
              ]),
            ],
          ),
        );
      },
    );
  }
}
