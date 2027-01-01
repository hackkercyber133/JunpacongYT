import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pilihan untuk pengaturan bertipe daftar. Nilai tersimpan berupa indeks.
const settingChoices = <String, List<String>>{
  'd_viewStyle': ['Kaca', 'Solid', 'Material'],
  'd_iconStyle': ['Bulat', 'Persegi tumpul', 'Garis'],
  'd_appIcon': ['Bawaan', 'Polos', 'Gelap'],
  'd_playerBg': ['Ikuti tema', 'Warna sampul', 'Buram', 'Hitam'],
  'd_playerBtn': ['Bawaan', 'Warna aksen', 'Putih'],
  'd_sliderStyle': ['Bawaan', 'Tipis', 'Tebal'],
  'd_lyricAlign': ['Kiri', 'Tengah', 'Kanan'],
  'd_startTab': ['Beranda', 'Cari', 'Pustaka', 'Kamu'],
  'd_libChip': ['Pustaka', 'Disukai', 'Terakhir'],
  'd_grid': ['Kecil', 'Sedang', 'Besar'],
  'd_scale': ['Native (100%)', '90%', '110%', '125%'],
  'i_style': ['Klasik', 'Kaca', 'Warna sampul', 'Terang'],
  'i_tap': ['Diperluas', 'Buka aplikasi', 'Jeda / putar'],
  'a_quality': ['Rendah', 'Sedang', 'Tinggi'],
  'a_loudness': ['Lembut (-14 dB)', 'Standar (-11 dB)', 'Agresif (-7 dB)'],
};

/// Pengaturan aplikasi di luar tampilan tema: tampilan lanjutan, pemutar,
/// audio, antrean. Kunci berawalan `d_` = tampilan, `a_` = audio/pemutar.
class AppSettings extends ChangeNotifier {
  static const _prefix = 'st_';

  static const _def = <String, Object>{
    // --- Tampilan: tema ---
    'd_viewStyle': 0,
    'd_iconStyle': 0,
    'd_shrinkNav': true,
    'd_iosAnim': true,
    'd_streak': true,
    'd_highRefresh': true,
    'd_landscape': false,
    'd_dynIcon': true,
    'd_appIcon': 0,
    'd_floatCapsule': false,
    // --- Tampilan: pemutar ---
    'd_newPlayer': true,
    'd_playerBg': 0,
    'd_hideThumb': false,
    'd_cropCover': true,
    'd_playerBtn': 0,
    'd_sliderStyle': 0,
    'd_swipeChange': true,
    'd_miniSens': 80,
    // --- Tampilan: lirik ---
    'd_expLyrics': true,
    'd_lyricAlign': 0,
    'd_blurLines': true,
    'd_followAgent': true,
    'd_tapLyric': true,
    'd_autoScrollLyric': true,
    'd_hideStatusFs': false,
    'd_lockLyric': false,
    'd_lyricCassette': true,
    'd_lyricsOn': false,
    'd_lyricMode': 0, // 0 = Lirik 1 (biasa), 1 = Lirik 2 (gaya kode)
    // --- Tampilan: lainnya ---
    'd_startTab': 0,
    'd_libChip': 0,
    'd_swipeQueue': false,
    'd_swipeRemove': false,
    'd_forceBottomNav': false,
    'd_hideNavLabel': false,
    'd_grid': 0,
    'd_scale': 0,
    // --- Tampilan: ukuran beranda (persen) ---
    'd_hTitle': 80,
    'd_hCard': 80,
    'd_hList': 85,
    // --- Dynamic Island (kunci berawalan i_) ---
    'i_on': false,
    'i_style': 0,
    'i_radius': 100,
    'i_opacity': 100,
    'i_hold': 4,
    'i_tap': 0,
    'i_haptic': true,
    'i_x': 0,
    'i_top': 6,
    'i_scale': 100,
    'i_capW': 125,
    'i_capH': 32,
    'i_cardW': 340,
    'i_artist': true,
    'i_progress': true,
    'i_lyric': true,
    'i_buttons': true,
    'i_eqLive': true,
    'i_paused': true,
    // --- Tampilan: playlist otomatis ---
    'd_plLiked': true,
    'd_plDownloaded': true,
    'd_plTop': true,
    'd_plSaved': true,
    'd_plUploaded': true,
    // --- Audio: pemutaran ---
    'a_quality': 2,
    'a_dataSaver': false,
    'a_crossfade': false,
    'a_history': 30,
    'a_skipSilence': false,
    'a_skipSilenceInstant': false,
    'a_normalize': true,
    'a_loudness': 2,
    'a_offload': false,
    'a_varispeed': false,
    'a_hwProcessing': true,
    'a_progressiveSkip': false,
    // --- Audio: timer tidur ---
    'a_autoSleep': false,
    'a_sleepRepeat': false,
    'a_stopAtSongEnd': false,
    'a_sleepFade': false,
    // --- Audio: antrean ---
    'a_persistQueue': true,
    'a_autoLoadMore': true,
    'a_autoRadio': true,
    'a_autoNoRepeat': true,
    'a_noLoadOnRepeatAll': false,
    'a_autoDownloadLike': false,
    'a_similar': true,
    'a_persistShuffle': true,
    'a_rememberModes': true,
    'a_shuffleFirst': false,
    'a_noDupQueue': false,
    'a_skipOnError': false,
    'a_lastShuffle': false,
    'a_lastRepeat': 0,
    'a_batteryAsked': false,
    // --- Audio: lainnya ---
    'a_stopOnClose': false,
    'a_pauseOnMute': false,
    'a_resumeBt': false,
    'a_playInGames': true,
    'a_keepScreenOn': false,
    'a_volBoost': 100,
    'a_animCover': false,
    'a_spotifyCover': true,
    'a_videoMode': true,
    'a_autoVideo': true,
  };

  final Map<String, Object> _v = {};

  /// Alarm pemutaran: "HH:mm,1" (1 = aktif, 0 = mati).
  List<String> alarms = [];

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      for (final e in _def.entries) {
        final raw = p.get('$_prefix${e.key}');
        if (raw != null && raw.runtimeType == e.value.runtimeType) {
          _v[e.key] = raw;
        }
      }
      alarms = p.getStringList('${_prefix}alarms') ?? [];
    } catch (_) {
      // data rusak: pakai bawaan
    }
    notifyListeners();
  }

  bool b(String k) => (_v[k] ?? _def[k]) as bool;

  int i(String k) {
    final v = (_v[k] ?? _def[k]) as int;
    final opts = settingChoices[k];
    if (opts != null && (v < 0 || v >= opts.length)) return 0;
    return v;
  }

  String label(String k) => settingChoices[k]![i(k)];

  void set(String k, Object v) {
    _v[k] = v;
    notifyListeners();
    _save(k, v);
  }

  Future<void> _save(String k, Object v) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (v is bool) {
        await p.setBool('$_prefix$k', v);
      } else if (v is int) {
        await p.setInt('$_prefix$k', v);
      }
    } catch (_) {}
  }

  /// Kembalikan semua kunci berawalan [prefix] ke bawaan.
  void resetPrefix(String prefix) {
    for (final k in _def.keys.where((k) => k.startsWith(prefix))) {
      _v.remove(k);
    }
    notifyListeners();
    _clearSaved(prefix);
  }

  Future<void> _clearSaved(String prefix) async {
    try {
      final p = await SharedPreferences.getInstance();
      for (final k in _def.keys.where((k) => k.startsWith(prefix))) {
        await p.remove('$_prefix$k');
      }
    } catch (_) {}
  }

  void setAlarms(List<String> list) {
    alarms = list;
    notifyListeners();
    SharedPreferences.getInstance()
        .then((p) => p.setStringList('${_prefix}alarms', list))
        .catchError((Object _) => false);
  }
}

final settings = AppSettings();
