import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Titik acuan preset bawaan (Hz). Preset diinterpolasi ke jumlah pita
/// yang dimiliki perangkat (biasanya 5, kadang 6 sampai 10).
const List<double> _refHz = [60, 230, 910, 3600, 14000];

class EqPreset {
  final String id;
  final String name;
  final List<double> hz;
  final List<double> db;
  final bool custom;

  const EqPreset(this.id, this.name, this.db,
      {this.hz = _refHz, this.custom = false});

  /// Gain (dB) preset ini pada frekuensi [f] (interpolasi skala log).
  double at(double f) {
    if (hz.isEmpty || db.isEmpty) return 0;
    if (f <= hz.first) return db.first;
    if (f >= hz.last) return db.last;
    for (var i = 0; i < hz.length - 1 && i < db.length - 1; i++) {
      if (f <= hz[i + 1]) {
        final a = math.log(hz[i]);
        final b = math.log(hz[i + 1]);
        final t = (math.log(f) - a) / (b - a);
        return db[i] + (db[i + 1] - db[i]) * t;
      }
    }
    return db.last;
  }

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'hz': hz, 'db': db};

  static EqPreset? fromJson(Object? o) {
    if (o is! Map) return null;
    final id = o['id'];
    final name = o['name'];
    final hz = o['hz'];
    final db = o['db'];
    if (id is! String || name is! String || hz is! List || db is! List) {
      return null;
    }
    if (hz.isEmpty || hz.length != db.length) return null;
    return EqPreset(
      id,
      name,
      [for (final v in db) (v as num).toDouble()],
      hz: [for (final v in hz) (v as num).toDouble()],
      custom: true,
    );
  }
}

/// Preset bawaan. Nilai dalam dB pada 60 / 230 / 910 / 3600 / 14000 Hz.
const List<EqPreset> eqBuiltIn = [
  EqPreset('normal', 'Normal', [0.0, 0.0, 0.0, 0.0, 0.0]),
  EqPreset('pop', 'Pop', [-1.0, 2.0, 4.0, 2.0, -1.0]),
  EqPreset('rock', 'Rock', [5.0, 3.0, -1.0, 3.0, 5.0]),
  EqPreset('jazz', 'Jazz', [4.0, 2.0, -2.0, 2.0, 5.0]),
  EqPreset('classic', 'Klasik', [5.0, 3.0, -2.0, 3.0, 4.0]),
  EqPreset('dance', 'Dance', [6.0, 4.0, 0.0, 3.0, 2.0]),
  EqPreset('hiphop', 'Hip-hop', [5.0, 4.0, 0.0, 1.0, 3.0]),
  EqPreset('electronic', 'Elektronik', [5.0, 3.0, 0.0, 3.0, 4.0]),
  EqPreset('acoustic', 'Akustik', [4.0, 3.0, 1.0, 2.0, 3.0]),
  EqPreset('vocal', 'Vokal', [-2.0, 0.0, 4.0, 3.0, 0.0]),
  EqPreset('lounge', 'Lounge', [-3.0, 0.0, 2.0, 1.0, 0.0]),
  EqPreset('podcast', 'Podcast', [-4.0, 0.0, 4.0, 3.0, -1.0]),
  EqPreset('bass', 'Bass booster', [7.0, 5.0, 1.0, 0.0, 0.0]),
  EqPreset('treble', 'Treble booster', [0.0, 0.0, 1.0, 5.0, 7.0]),
  EqPreset('loudness', 'Loudness', [6.0, 3.0, -1.0, 3.0, 6.0]),
];

/// Equalizer 5+ pita, penguat bass, dan penguat volume.
///
/// Efek dipasang lewat engine native (FxEngine.kt) ke sesi audio pemutar,
/// BUKAN lewat AudioPipeline just_audio. Kalau efek gagal dibuat di sebuah
/// HP, lagu tetap diputar (equalizer saja yang tidak aktif).
/// Parameter pita baru tersedia setelah sesi audio pemutar diketahui, jadi
/// [attach] dipanggil dari audio handler tiap sesi audio berubah.
class EqualizerService extends ChangeNotifier {
  EqualizerService._();
  static final EqualizerService instance = EqualizerService._();

  static const _key = 'eq_v1';
  static const double maxBassDb = 6;

  static const _ch = MethodChannel('com.mady.junpacong/fx');

  bool _ready = false;
  double _minDb = -15;
  double _maxDb = 15;
  bool enabled = false;
  String presetId = 'normal';

  /// 0..100
  double bass = 0;

  /// Penguat volume dalam dB (0..10)
  double boost = 0;
  List<EqPreset> customs = [];
  String? error;

  List<double> _gains = [];
  List<double> _hz = [];

  bool get ready => _ready;
  int get bandCount => _gains.length;
  List<double> get gains => List.unmodifiable(_gains);
  List<double> get hz => List.unmodifiable(_hz);
  double get minDb => _minDb;
  double get maxDb => _maxDb;
  List<EqPreset> get allPresets => [...eqBuiltIn, ...customs];

  EqPreset? byId(String id) {
    for (final p in allPresets) {
      if (p.id == id) return p;
    }
    return null;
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
        enabled = m['enabled'] == true;
        presetId = (m['preset'] as String?) ?? 'normal';
        _gains = [
          for (final v in (m['gains'] as List? ?? const [])) (v as num).toDouble()
        ];
        _hz = [
          for (final v in (m['hz'] as List? ?? const [])) (v as num).toDouble()
        ];
        if (_gains.length != _hz.length) {
          _gains = [];
          _hz = [];
        }
        bass = ((m['bass'] as num?) ?? 0).toDouble().clamp(0.0, 100.0).toDouble();
        boost = ((m['boost'] as num?) ?? 0).toDouble().clamp(0.0, 10.0).toDouble();
        final list = <EqPreset>[];
        for (final c in (m['customs'] as List? ?? const [])) {
          final e = EqPreset.fromJson(c);
          if (e != null) list.add(e);
        }
        customs = list;
      }
    } catch (_) {
      // data rusak: pakai bawaan
    }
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
            'enabled': enabled,
            'preset': presetId,
            'gains': _gains,
            'hz': _hz,
            'bass': bass,
            'boost': boost,
            'customs': [for (final c in customs) c.toJson()],
          }));
    } catch (_) {}
  }

  // ---- sambung ke pemutar ----

  /// Dipanggil dari audio handler tiap sesi audio pemutar berubah (setelah
  /// FxEngine.attach). Membaca pita milik perangkat lalu menerapkan
  /// pengaturan tersimpan. Gagal di sini tidak pernah mengganggu pemutaran.
  Future<void> attach() async {
    await loadPrefs();
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('eqInfo');
      final hz = <double>[
        for (final v in (r?['hz'] as List? ?? const [])) (v as num).toDouble()
      ];
      if (r == null || r['ok'] != true || hz.isEmpty) {
        _ready = false;
        error = '${r?['error'] ?? 'Equalizer tidak didukung di HP ini'}';
      } else {
        _minDb = ((r['min'] as num?) ?? -15).toDouble();
        _maxDb = ((r['max'] as num?) ?? 15).toDouble();
        _ready = true;
        _fit(hz);
        await _applyAll();
        error = null;
      }
    } catch (e) {
      _ready = false;
      error = '$e';
    }
    notifyListeners();
  }

  /// Sesuaikan gain tersimpan dengan pita milik perangkat.
  void _fit(List<double> centers) {
    if (_gains.length == centers.length) {
      _hz = centers;
    } else if (_gains.isNotEmpty && _hz.length == _gains.length) {
      final src = EqPreset('tmp', 'tmp', _gains, hz: _hz);
      _gains = [for (final f in centers) src.at(f)];
      _hz = centers;
    } else {
      final pr = byId(presetId) ?? eqBuiltIn.first;
      _gains = [for (final f in centers) pr.at(f)];
      _hz = centers;
    }
    _gains = [for (final g in _gains) g.clamp(minDb, maxDb).toDouble()];
  }

  double _bassExtra(double f) {
    if (bass <= 0) return 0;
    final w = f <= 100 ? 1.0 : (f <= 250 ? 0.6 : (f <= 500 ? 0.25 : 0.0));
    return bass / 100 * maxBassDb * w;
  }

  /// Gain yang benar-benar dikirim ke perangkat (gain pita + penguat bass).
  List<double> effective() => [
        for (var i = 0; i < _gains.length; i++)
          (_gains[i] + _bassExtra(_hz[i])).clamp(minDb, maxDb).toDouble()
      ];

  /// Kirim semua pengaturan ke native sekaligus (gain pita, aktif, penguat).
  Future<void> _applyAll() async {
    if (!_ready) return;
    try {
      await _ch.invokeMapMethod<String, dynamic>('eqApply', {
        'enabled': enabled,
        'gains': effective(),
        'boost': boost,
      });
    } catch (e) {
      error = '$e';
    }
  }

  Timer? _applyTimer;

  /// Geser slider memicu banyak perubahan beruntun; gabungkan jadi satu kirim.
  void _applySoon() {
    _applyTimer?.cancel();
    _applyTimer = Timer(const Duration(milliseconds: 60), () {
      unawaited(_applyAll());
    });
  }

  // ---- aksi dari UI ----

  Future<void> setEnabled(bool v) async {
    enabled = v;
    notifyListeners();
    _saveSoon();
    await _applyAll();
  }

  void setBand(int i, double db) {
    if (i < 0 || i >= _gains.length) return;
    _gains[i] = ((db * 10).round() / 10).clamp(minDb, maxDb).toDouble();
    presetId = 'manual';
    _applySoon();
    notifyListeners();
    _saveSoon();
  }

  Future<void> applyPreset(EqPreset pr) async {
    presetId = pr.id;
    _gains = [
      for (final f in _hz) pr.at(f).clamp(minDb, maxDb).toDouble()
    ];
    if (!enabled) enabled = true;
    notifyListeners();
    _saveSoon();
    await _applyAll();
  }

  Future<void> setBass(double v) async {
    bass = v.clamp(0.0, 100.0).toDouble();
    notifyListeners();
    _saveSoon();
    await _applyAll();
  }

  Future<void> setBoost(double v) async {
    boost = ((v * 2).round() / 2).clamp(0.0, 10.0).toDouble();
    notifyListeners();
    _saveSoon();
    await _applyAll();
  }

  /// Salinan seluruh pengaturan equalizer (untuk profil efek suara).
  Map<String, dynamic> snapshot() => {
        'enabled': enabled,
        'preset': presetId,
        'gains': _gains,
        'hz': _hz,
        'bass': bass,
        'boost': boost,
      };

  Future<void> restore(Map<String, dynamic> m) async {
    enabled = m['enabled'] == true;
    presetId = (m['preset'] as String?) ?? 'manual';
    final g = [
      for (final v in (m['gains'] as List? ?? const [])) (v as num).toDouble()
    ];
    final h = [
      for (final v in (m['hz'] as List? ?? const [])) (v as num).toDouble()
    ];
    if (g.isNotEmpty && g.length == h.length) {
      _gains = g;
      _hz = h;
    }
    bass = ((m['bass'] as num?) ?? 0).toDouble().clamp(0.0, 100.0).toDouble();
    boost = ((m['boost'] as num?) ?? 0).toDouble().clamp(0.0, 10.0).toDouble();
    if (_ready && _hz.isNotEmpty) _fit(List<double>.of(_hz));
    notifyListeners();
    _saveSoon();
    await _applyAll();
  }

  Future<void> reset() async {
    presetId = 'normal';
    _gains = List<double>.filled(_gains.length, 0);
    bass = 0;
    boost = 0;
    notifyListeners();
    _saveSoon();
    await _applyAll();
  }

  void saveCustom(String name) {
    if (_gains.isEmpty) return;
    final id = 'c${DateTime.now().millisecondsSinceEpoch}';
    customs = [
      ...customs,
      EqPreset(id, name, List<double>.of(_gains),
          hz: List<double>.of(_hz), custom: true),
    ];
    presetId = id;
    notifyListeners();
    _saveSoon();
  }

  void deleteCustom(String id) {
    customs = [for (final c in customs) if (c.id != id) c];
    if (presetId == id) presetId = 'manual';
    notifyListeners();
    _saveSoon();
  }
}
