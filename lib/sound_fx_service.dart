import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'equalizer_service.dart';

const List<String> reverbNames = [
  'Ruang kecil',
  'Ruang sedang',
  'Ruang besar',
  'Aula sedang',
  'Aula besar',
  'Plate',
];

/// Satu profil efek suara: kombinasi equalizer + bass boost + surround + reverb.
class FxProfile {
  final String id;
  final String name;
  final bool builtin;

  /// Profil bawaan: pakai preset equalizer ini. Profil buatan sendiri: pakai [eq].
  final String? eqPresetId;
  final Map<String, dynamic>? eq;
  final double eqBoost;
  final bool bassOn;
  final double bass;
  final bool virtOn;
  final double virt;
  final bool reverbOn;
  final int reverb;

  /// Kompresor / limiter / clarity (kunci: compOn, compThr, ...). null = semua mati.
  final Map<String, dynamic>? dyn;

  const FxProfile({
    required this.id,
    required this.name,
    this.builtin = false,
    this.eqPresetId,
    this.eq,
    this.eqBoost = 0,
    this.bassOn = false,
    this.bass = 50,
    this.virtOn = false,
    this.virt = 50,
    this.reverbOn = false,
    this.reverb = 1,
    this.dyn,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'eq': eq,
        'bassOn': bassOn,
        'bass': bass,
        'virtOn': virtOn,
        'virt': virt,
        'reverbOn': reverbOn,
        'reverb': reverb,
        'dyn': dyn,
      };

  static FxProfile? fromJson(Object? o) {
    if (o is! Map) return null;
    final id = o['id'];
    final name = o['name'];
    if (id is! String || name is! String) return null;
    final eq = o['eq'];
    final dyn = o['dyn'];
    return FxProfile(
      id: id,
      name: name,
      eq: eq is Map ? Map<String, dynamic>.from(eq) : null,
      dyn: dyn is Map ? Map<String, dynamic>.from(dyn) : null,
      eqPresetId: 'normal',
      bassOn: o['bassOn'] == true,
      bass: ((o['bass'] as num?) ?? 50).toDouble(),
      virtOn: o['virtOn'] == true,
      virt: ((o['virt'] as num?) ?? 50).toDouble(),
      reverbOn: o['reverbOn'] == true,
      reverb: ((o['reverb'] as num?) ?? 1).toInt().clamp(0, 5).toInt(),
    );
  }
}

const List<FxProfile> fxBuiltIn = [
  FxProfile(id: 'p_std', name: 'Standar', builtin: true, eqPresetId: 'normal'),
  FxProfile(
      id: 'p_head',
      name: 'Headphone luas',
      builtin: true,
      eqPresetId: 'normal',
      virtOn: true,
      virt: 60),
  FxProfile(
      id: 'p_cinema',
      name: 'Bioskop',
      builtin: true,
      eqPresetId: 'loudness',
      bassOn: true,
      bass: 40,
      virtOn: true,
      virt: 70,
      reverbOn: true,
      reverb: 3,
      dyn: {'compOn': true, 'compThr': -26.0, 'compRatio': 3.0, 'compGain': 4.0, 'limOn': true, 'limThr': -2.0}),
  FxProfile(
      id: 'p_concert',
      name: 'Konser',
      builtin: true,
      eqPresetId: 'rock',
      virtOn: true,
      virt: 50,
      reverbOn: true,
      reverb: 4),
  FxProfile(
      id: 'p_bass',
      name: 'Bass berat',
      builtin: true,
      eqPresetId: 'bass',
      eqBoost: 3,
      bassOn: true,
      bass: 70,
      dyn: {'limOn': true, 'limThr': -2.0}),
  FxProfile(
      id: 'p_edm',
      name: 'Klub / EDM',
      builtin: true,
      eqPresetId: 'dance',
      bassOn: true,
      bass: 50,
      virtOn: true,
      virt: 40),
  FxProfile(
      id: 'p_vocal',
      name: 'Vokal jernih',
      builtin: true,
      eqPresetId: 'vocal',
      dyn: {'clarOn': true, 'clar': 45.0}),
];

/// Efek bawaan mesin audio Android: Bass Boost, Virtualizer (surround) dan
/// Preset Reverb. Dipasang ke sesi audio pemutar lewat kode native.
/// Dukungannya tergantung HP, jadi [support] dicek dulu.
class SoundFxService extends ChangeNotifier {
  SoundFxService._();
  static final SoundFxService instance = SoundFxService._();

  static const _ch = MethodChannel('com.mady.junpacong/fx');
  static const _key = 'fx_v1';

  bool bassOn = false;
  double bassStrength = 50;
  bool virtOn = false;
  double virtStrength = 50;
  bool reverbOn = false;
  int reverbPreset = 1;
  List<FxProfile> profiles = [];

  // Dinamika (Android 9+)
  bool compOn = false;
  double compThr = -24;
  double compRatio = 3;
  double compGain = 3;
  bool limOn = false;
  double limThr = -3;
  bool clarOn = false;
  double clar = 50;

  /// 8D asli: suara berputar kiri-kanan (auto-pan, Android 9+). Tidak
  /// disimpan; dinyalakan oleh gaya suara 8D di audio handler.
  bool pan8d = false;

  /// null = belum diketahui (belum ada lagu diputar).
  Map<String, bool>? support;
  int? _session;

  /// Status nyata tiap efek dari native setelah diterapkan:
  /// off / on / gagal(...) / error:... Kunci: bass, virt, reverb, dyn, route.
  Map<String, String> report = {};

  /// Efek audio yang dipasang pabrikan di HP ini (dari native), untuk
  /// diagnostik. Menjelaskan kenapa sebuah efek tidak ada di HP tertentu.
  List<String> effectNames = [];

  /// true setelah native menolak 8D putar (HP tanpa DynamicsProcessing, dll).
  /// Dipakai UI untuk memberi tahu bahwa 8D jatuh ke surround + reverb.
  bool panUnsupported = false;

  /// Ringkasan untuk layar diagnostik / dikirim ke pengembang.
  String get diagText {
    String f(String k, String label) => '$label: ${report[k] ?? '-'}';
    return [
      'sesi: ${_session ?? '-'}',
      'output: ${report['route'] ?? '-'}',
      f('bass', 'bass'),
      f('virt', 'surround'),
      f('reverb', 'reverb'),
      f('dyn', 'kompresor/limiter/clarity'),
      f('pan', '8D putar'),
      'efek di HP ini (${effectNames.length}): '
          '${effectNames.isEmpty ? '-' : effectNames.join(', ')}',
    ].join('\n');
  }

  /// true kalau efek ini diminta aktif tapi native melaporkan gagal, tidak
  /// terkendali, atau dimatikan balik oleh sistem.
  bool failed(String key) {
    final r = report[key];
    return r != null &&
        (r.startsWith('gagal') ||
            r.startsWith('error') ||
            r.startsWith('tanpa') ||
            r.startsWith('mati') ||
            r.startsWith('dyn-'));
  }

  /// true kalau ada efek (equalizer atau efek di sini) yang sedang dinyalakan.
  bool get anyFxOn =>
      bassOn ||
      virtOn ||
      reverbOn ||
      compOn ||
      limOn ||
      clarOn ||
      pan8d ||
      EqualizerService.instance.enabled;

  /// Teks masalah untuk kartu efek (null = tidak ada masalah).
  String? problemText(String key) {
    if (!failed(key)) return null;
    final r = report[key] ?? '';
    if (r.startsWith('tanpa') || r.startsWith('mati')) {
      return 'HP ini menahan efek ini (dikuasai atau dimatikan oleh efek sistem, mis. Dolby/Mi Sound). Coba matikan efek suara bawaan HP.';
    }
    return 'Efek ini gagal diaktifkan di HP ini ($r). Matikan saja.';
  }

  List<FxProfile> get allProfiles => [...fxBuiltIn, ...profiles];

  Map<String, dynamic> dynMap() => {
        'compOn': compOn,
        'compThr': compThr,
        'compRatio': compRatio,
        'compGain': compGain,
        'limOn': limOn,
        'limThr': limThr,
        'clarOn': clarOn,
        'clar': clar,
      };

  double _d(Object? v, double def, double lo, double hi) =>
      (v is num ? v.toDouble() : def).clamp(lo, hi).toDouble();

  /// Baca nilai dinamika dari peta; kunci yang tidak ada kembali ke bawaan (mati).
  void _readDyn(Object? o) {
    final m = o is Map ? o : const {};
    compOn = m['compOn'] == true;
    compThr = _d(m['compThr'], -24, -40, -6);
    compRatio = _d(m['compRatio'], 3, 1.5, 10);
    compGain = _d(m['compGain'], 3, 0, 12);
    limOn = m['limOn'] == true;
    limThr = _d(m['limThr'], -3, -12, 0);
    clarOn = m['clarOn'] == true;
    clar = _d(m['clar'], 50, 0, 100);
  }

  // ---- muat / simpan ----

  Future<void>? _loading;
  Future<void> loadPrefs() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw != null) {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        bassOn = m['bassOn'] == true;
        bassStrength = ((m['bass'] as num?) ?? 50).toDouble().clamp(0.0, 100.0).toDouble();
        virtOn = m['virtOn'] == true;
        virtStrength = ((m['virt'] as num?) ?? 50).toDouble().clamp(0.0, 100.0).toDouble();
        reverbOn = m['reverbOn'] == true;
        reverbPreset = ((m['reverb'] as num?) ?? 1).toInt().clamp(0, 5).toInt();
        _readDyn(m['dyn']);
        final list = <FxProfile>[];
        for (final c in (m['profiles'] as List? ?? const [])) {
          final e = FxProfile.fromJson(c);
          if (e != null) list.add(e);
        }
        profiles = list;
      }
    } catch (_) {}
    notifyListeners();
  }

  Timer? _saveTimer;
  void _saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), _save);
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
          _key,
          jsonEncode({
            'bassOn': bassOn,
            'bass': bassStrength,
            'virtOn': virtOn,
            'virt': virtStrength,
            'reverbOn': reverbOn,
            'reverb': reverbPreset,
            'dyn': dynMap(),
            'profiles': [for (final c in profiles) c.toJson()],
          }));
    } catch (_) {}
  }

  // ---- sambung ke native ----

  Future<void> attach(int session) async {
    await loadPrefs();
    _session = session;
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>(
          'attach', {'session': session});
      support = {
        for (final e in (r ?? <String, dynamic>{}).entries) e.key: e.value == true
      };
    } catch (_) {
      support = {'bass': false, 'virt': false, 'reverb': false, 'dyn': false};
    }
    try {
      final l = await _ch.invokeListMethod<String>('effects');
      effectNames = l ?? <String>[];
    } catch (_) {}
    notifyListeners();
    await _requestPush(force: true);
  }

  /// Bangun ulang semua efek native lalu terapkan lagi. Dipanggil sesaat
  /// setelah lagu mulai berbunyi: di sebagian HP (Qualcomm/HyperOS, ROM custom)
  /// efek yang dibuat sebelum AudioTrack aktif diabaikan sistem, jadi harus
  /// dibuat ulang ketika audio sudah berjalan.
  Future<void> rebuild() async {
    if (_session == null) return;
    try {
      await _ch.invokeMethod<bool>('release');
    } catch (_) {}
    await _requestPush();
    try {
      await EqualizerService.instance.attach();
    } catch (_) {}
  }

  // Semua pengaturan dikirim sekaligus lewat satu antrean. Perubahan yang
  // datang saat push sebelumnya masih jalan digabung jadi satu putaran lagi,
  // jadi tidak ada panggilan native yang saling tabrak.
  Future<void>? _pushing;
  bool _again = false;

  Future<void> _requestPush({bool force = false}) {
    if (_session == null) return Future.value();
    final running = _pushing;
    if (running != null) {
      _again = true;
      return running;
    }
    final f = _runPush();
    _pushing = f;
    return f;
  }

  Future<void> _runPush() async {
    try {
      do {
        _again = false;
        await _pushOnce();
      } while (_again);
    } finally {
      _pushing = null;
    }
  }

  Future<void> _pushOnce() async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('apply', {
        'bassOn': bassOn,
        'bass': (bassStrength * 10).round(),
        'virtOn': virtOn,
        'virt': (virtStrength * 10).round(),
        'reverbOn': reverbOn,
        'reverb': reverbPreset + 1,
        'pan8d': pan8d,
        'panSec': 8.0,
        ...dynMap(),
      });
      report = {
        for (final e in (r ?? <String, dynamic>{}).entries)
          e.key: '${e.value}'
      };
      if (kDebugMode) debugPrint('FX apply -> $report');
      // 8D putar ditolak HP: berhenti mencoba terus, UI memberi tahu pengguna
      // (8D tetap terdengar lewat surround + reverb).
      if (pan8d && failed('pan')) {
        panUnsupported = true;
        pan8d = false;
      }
      notifyListeners();
    } catch (e) {
      if (kDebugMode) debugPrint('FX apply error: $e');
    }
  }

  void _changed() {
    notifyListeners();
    _saveSoon();
    _requestPush();
  }

  // ---- aksi dari UI ----

  void setBassOn(bool v) {
    bassOn = v;
    _changed();
  }

  void setBassStrength(double v) {
    bassStrength = v.clamp(0.0, 100.0).toDouble();
    _changed();
  }

  void setVirtOn(bool v) {
    virtOn = v;
    _changed();
  }

  void setVirtStrength(double v) {
    virtStrength = v.clamp(0.0, 100.0).toDouble();
    _changed();
  }

  void setReverbOn(bool v) {
    reverbOn = v;
    _changed();
  }

  void setReverbPreset(int i) {
    reverbPreset = i.clamp(0, 5).toInt();
    reverbOn = true;
    _changed();
  }

  void setPan8d(bool v) {
    if (pan8d == v) return;
    pan8d = v;
    notifyListeners();
    _requestPush();
  }

  /// true kalau perangkat bisa memutar suara 8D sungguhan (Android 9+).
  bool get canPan8d => (support?['dyn'] ?? true) && !panUnsupported;

  void setCompOn(bool v) {
    compOn = v;
    _changed();
  }

  void setCompThr(double v) {
    compThr = v.clamp(-40.0, -6.0).toDouble();
    _changed();
  }

  void setCompRatio(double v) {
    compRatio = v.clamp(1.5, 10.0).toDouble();
    _changed();
  }

  void setCompGain(double v) {
    compGain = v.clamp(0.0, 12.0).toDouble();
    _changed();
  }

  void setLimOn(bool v) {
    limOn = v;
    _changed();
  }

  void setLimThr(double v) {
    limThr = v.clamp(-12.0, 0.0).toDouble();
    _changed();
  }

  void setClarOn(bool v) {
    clarOn = v;
    _changed();
  }

  void setClar(double v) {
    clar = v.clamp(0.0, 100.0).toDouble();
    _changed();
  }

  /// Matikan semua efek dan kembalikan equalizer ke datar.
  Future<void> resetAll() async {
    bassOn = false;
    bassStrength = 50;
    virtOn = false;
    virtStrength = 50;
    reverbOn = false;
    reverbPreset = 1;
    _readDyn(null);
    _changed();
    await EqualizerService.instance.reset();
  }

  // ---- profil ----

  Future<void> applyProfile(FxProfile p) async {
    final eq = EqualizerService.instance;
    if (p.eq != null) {
      await eq.restore(p.eq!);
    } else {
      await eq.setBass(0);
      await eq.setBoost(p.eqBoost);
      final pr = eq.byId(p.eqPresetId ?? 'normal') ?? eqBuiltIn.first;
      await eq.applyPreset(pr);
    }
    bassOn = p.bassOn;
    bassStrength = p.bass;
    virtOn = p.virtOn;
    virtStrength = p.virt;
    reverbOn = p.reverbOn;
    reverbPreset = p.reverb;
    _readDyn(p.dyn);
    _changed();
  }

  void saveProfile(String name) {
    final id = 'u${DateTime.now().millisecondsSinceEpoch}';
    profiles = [
      ...profiles,
      FxProfile(
        id: id,
        name: name,
        eq: EqualizerService.instance.snapshot(),
        bassOn: bassOn,
        bass: bassStrength,
        virtOn: virtOn,
        virt: virtStrength,
        reverbOn: reverbOn,
        reverb: reverbPreset,
        dyn: dynMap(),
      ),
    ];
    notifyListeners();
    _saveSoon();
  }

  void deleteProfile(String id) {
    profiles = [for (final p in profiles) if (p.id != id) p];
    notifyListeners();
    _saveSoon();
  }
}
