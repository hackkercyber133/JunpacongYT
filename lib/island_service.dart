import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'app_settings.dart';
import 'appearance.dart';
import 'audio_handler.dart';
import 'battery_service.dart';
import 'lyrics_service.dart';
import 'store.dart';

/// Dynamic Island: kapsul melayang di atas layar (di atas aplikasi lain)
/// saat Junpacong ditinggalkan selama musik diputar. Tampilannya digambar
/// native (android/.../IslandOverlay.kt); service ini hanya mengirim
/// pengaturan + keadaan lagu, dan meneruskan tombol yang ditekan.
class IslandService with WidgetsBindingObserver {
  IslandService._();
  static final instance = IslandService._();
  static const _ch = MethodChannel('com.mady.junpacong/island');

  bool _inited = false;
  bool _bg = false;
  bool _shown = false;
  bool _playing = false;
  bool _demo = false;
  String _curId = '';
  String _lastCfg = '';
  int _lastTick = 0;
  String _lyric = '';
  Lyrics? _lyrics;
  Timer? _hideTimer;
  Timer? _demoTimer;

  /// Dipanggil sekali setelah audioHandler siap.
  void init() {
    if (_inited) return;
    _inited = true;
    WidgetsBinding.instance.addObserver(this);
    _ch.setMethodCallHandler(_onCall);
    audioHandler.mediaItem.listen((_) => _onSong());
    audioHandler.playbackState.listen((s) {
      if (s.playing == _playing) return;
      _playing = s.playing;
      _pushState();
      _eval();
    });
    audioHandler.positionStream.listen(_onPos);
    Store.liked.addListener(_pushState);
    settings.addListener(_onSettings);
    appearance.addListener(_onSettings);
  }

  // ---- izin ----
  static Future<bool> canDraw() async {
    try {
      return await _ch.invokeMethod<bool>('canDraw') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Izin mikrofon dipakai Android hanya agar equalizer bisa membaca
  /// suara pemutar sendiri (Visualizer); tidak ada yang direkam.
  static Future<bool> micGranted() async {
    try {
      return await _ch.invokeMethod<bool>('micGranted') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> requestMic() async {
    try {
      await _ch.invokeMethod<bool>('requestMic');
    } catch (_) {}
  }

  /// Posisi kapsul di lubang kamera dari data layar asli (Android 10+).
  /// null = tidak terdeteksi / tidak didukung.
  static Future<Map<String, int>?> fitCamera() async {
    try {
      final r = await _ch.invokeMethod<Map<dynamic, dynamic>>(
          'fitCamera', {'scale': settings.i('i_scale')});
      if (r == null) return null;
      return {
        'x': (r['x'] as num).toInt(),
        'top': (r['top'] as num).toInt(),
        'capH': (r['capH'] as num).toInt(),
      };
    } catch (_) {
      return null;
    }
  }

  /// Info aplikasi: tempat izin tambahan HP tertentu (Xiaomi, Oppo, Vivo).
  static Future<void> openAppInfo() => BatteryService.instance.openAppSettings();

  static Future<void> requestPermission() async {
    try {
      await _ch.invokeMethod<bool>('requestPermission');
    } catch (_) {}
  }

  // ---- data ke native ----
  static Map<String, Object> cfgMap() => {
        'style': settings.i('i_style'),
        'radius': settings.i('i_radius'),
        'opacity': settings.i('i_opacity'),
        'hold': settings.i('i_hold'),
        'tap': settings.i('i_tap'),
        'haptic': settings.b('i_haptic'),
        'x': settings.i('i_x'),
        'top': settings.i('i_top'),
        'scale': settings.i('i_scale'),
        'capW': settings.i('i_capW'),
        'capH': settings.i('i_capH'),
        'cardW': settings.i('i_cardW'),
        'artist': settings.b('i_artist'),
        'progress': settings.b('i_progress'),
        'lyric': settings.b('i_lyric'),
        'buttons': settings.b('i_buttons'),
        'live': settings.b('i_eqLive'),
        'accent': appearance.accent.value,
      };

  Map<String, Object> _stateMap({bool demo = false}) {
    final item = audioHandler.mediaItem.value;
    final song = audioHandler.currentSong;
    if (demo && item == null) {
      return {
        'id': 'demo',
        'title': 'Judul lagu',
        'artist': 'Artis',
        'cover': '',
        'playing': true,
        'liked': false,
        'pos': 42000,
        'dur': 180000,
        'lyric': 'Contoh baris lirik yang sedang dinyanyikan',
      };
    }
    return {
      'id': item?.id ?? '',
      'title': item?.title ?? '',
      'artist': item?.artist ?? '',
      'cover': item?.artUri?.toString() ?? '',
      'playing': demo ? true : _playing,
      'liked': song != null && Store.isLiked(song.id),
      'pos': audioHandler.pos.inMilliseconds,
      'dur': (audioHandler.dur ?? item?.duration ?? Duration.zero)
          .inMilliseconds,
      'lyric': _lyric,
    };
  }

  Future<T?> _call<T>(String m, [Object? a]) async {
    try {
      return await _ch.invokeMethod<T>(m, a);
    } catch (_) {
      return null;
    }
  }

  // ---- aksi dari native ----
  Future<dynamic> _onCall(MethodCall c) async {
    if (c.method != 'action') return null;
    final a = (c.arguments as Map?) ?? const {};
    switch (a['name']) {
      case 'playpause':
        if (audioHandler.playbackState.value.playing) {
          await audioHandler.pause();
        } else {
          await audioHandler.play();
        }
        break;
      case 'next':
        await audioHandler.skipToNext();
        break;
      case 'prev':
        await audioHandler.skipToPrevious();
        break;
      case 'like':
        final song = audioHandler.currentSong;
        if (song != null) await Store.toggleLike(song);
        break;
      case 'moved':
        final x = (a['x'] as num?)?.toInt() ?? 0;
        final top = (a['top'] as num?)?.toInt() ?? 6;
        settings.set('i_x', x.clamp(-200, 200).toInt());
        settings.set('i_top', top.clamp(-30, 140).toInt());
        break;
    }
    return null;
  }

  // ---- pemicu ----
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _bg = false;
      _eval();
    } else if (s == AppLifecycleState.paused ||
        s == AppLifecycleState.hidden ||
        s == AppLifecycleState.detached) {
      _bg = true;
      _eval();
    }
  }

  void _onSong() {
    final item = audioHandler.mediaItem.value;
    final song = audioHandler.currentSong;
    if (item == null || song == null) {
      _curId = '';
      _eval();
      return;
    }
    if (item.id != _curId) {
      _curId = item.id;
      _lyric = '';
      _lyrics = null;
      final id = song.id;
      LyricsService.forSong(song).then((l) {
        if (_curId == id) _lyrics = l;
      }).catchError((Object _) {});
    }
    _pushState();
    _eval();
  }

  void _onPos(Duration pos) {
    if (!_shown) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastTick < 900) return;
    _lastTick = now;
    final l = _lyrics;
    if (l != null && l.isSynced) {
      final i = l.lineAt(pos);
      _lyric = i >= 0 ? l.lineText(i) : '';
    }
    _call<bool>('tick', {
      'pos': pos.inMilliseconds,
      'dur': (audioHandler.dur ?? Duration.zero).inMilliseconds,
      'lyric': _lyric,
    });
  }

  void _pushState() {
    if (!_shown) return;
    _call<bool>('state', {'state': _stateMap(demo: _demo)});
  }

  void _onSettings() {
    if (_shown) {
      final m = cfgMap().toString();
      if (m != _lastCfg) {
        _lastCfg = m;
        _call<bool>('config', {'cfg': cfgMap()});
      }
    }
    _eval();
  }

  bool get _want =>
      settings.b('i_on') &&
      _bg &&
      (_playing || settings.b('i_paused')) &&
      audioHandler.mediaItem.value != null;

  void _eval() {
    if (_want) {
      _hideTimer?.cancel();
      _hideTimer = null;
      if (!_shown) _show();
      return;
    }
    if (!_shown || _demo) return;
    if (!_bg || !settings.b('i_on')) {
      _hide();
    } else {
      // jeda sesaat (mis. ganti lagu): jangan langsung hilang.
      _hideTimer ??= Timer(const Duration(milliseconds: 1500), () {
        _hideTimer = null;
        if (!_want && !_demo) _hide();
      });
    }
  }

  Future<void> _show() async {
    _shown = true;
    _lastCfg = cfgMap().toString();
    final ok = await _call<bool>('show', {
          'cfg': cfgMap(),
          'state': _stateMap(),
          'demo': false,
        }) ??
        false;
    if (!ok) _shown = false;
  }

  void _hide() {
    _shown = false;
    _call<bool>('hide');
  }

  /// Pratinjau dari layar pengaturan: tampil sebentar walau aplikasi
  /// sedang dibuka. Mengembalikan false kalau izin belum diberikan.
  Future<bool> preview() async {
    _lastCfg = cfgMap().toString();
    final ok = await _call<bool>('show', {
          'cfg': cfgMap(),
          'state': _stateMap(demo: true),
          'demo': true,
        }) ??
        false;
    if (!ok) return false;
    _shown = true;
    _demo = true;
    _demoTimer?.cancel();
    _demoTimer = Timer(Duration(seconds: settings.i('i_hold') + 6), () {
      _demo = false;
      if (!_want) _hide();
    });
    return true;
  }

  /// Tutup pratinjau lebih awal (mis. saat keluar dari layar pengaturan).
  void endPreview() {
    if (!_demo) return;
    _demoTimer?.cancel();
    _demo = false;
    if (!_want) _hide();
  }
}
