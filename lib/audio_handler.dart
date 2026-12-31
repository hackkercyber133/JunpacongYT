import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'app_settings.dart';
import 'appearance.dart';
import 'crumb.dart';
import 'eight_d.dart';
import 'equalizer_service.dart';
import 'extras_store.dart';
import 'lyrics_service.dart';
import 'yt_music_api.dart';
import 'sound_fx_service.dart';
import 'song.dart';
import 'store.dart';
import 'yt_service.dart';
import 'ytm_search.dart';

late WorkfloowHandler audioHandler;

Future<void> initAudio() async {
  audioHandler = await AudioService.init<WorkfloowHandler>(
    builder: () => WorkfloowHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.mady.junpacong.channel',
      androidNotificationChannelName: 'Workfloow',
      // Jangan lepas foreground service saat pause / pindah lagu. Kalau
      // dilepas lalu dinyalakan lagi (terutama dari background atau lewat
      // tombol notifikasi), Android 12+ bisa langsung mematikan app.
      // (androidNotificationOngoing wajib false kalau ini false.)
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: false,
      androidNotificationIcon: 'drawable/ic_stat_music',
      artDownscaleWidth: 512,
      artDownscaleHeight: 512,
    ),
  );
}

/// Nama dan keterangan gaya suara (urutan = indeks [WorkfloowHandler.soundStyle]).
const List<String> kSoundStyleNames = [
  'Normal',
  'Sped up',
  'Slowed + reverb',
  'Nightcore',
  'Lo-fi',
  '8D',
  'Konser',
];

const List<String> kSoundStyleSubs = [
  'Lagu apa adanya',
  'Lebih cepat dan tinggi, seperti versi sped up',
  'Lebih pelan dan rendah, dengan gema lembut',
  'Jauh lebih cepat dan tinggi, 1.4x',
  'Hangat dan santai, sedikit lebih pelan, dengan gema tipis',
  'Suara berputar di sekeliling kepala. Paling enak pakai headset. Kalau HP menolak putaran, diganti surround + gema aula',
  'Gema ruangan besar seperti aula konser',
];

class WorkfloowHandler extends BaseAudioHandler with SeekHandler {
  final _player = AudioPlayer();
  final _rnd = math.Random();
  Song? currentSong;
  bool _loading = false;
  bool _wantPlay = false;
  int _token = 0;

  // NB: nama `queue` sudah dipakai BaseAudioHandler, jadi pakai `_songs`.
  final List<Song> _songs = [];
  int _index = -1;

  /// Naik tiap lagu gagal diputar, UI mendengarkan ini untuk tampilkan pesan.
  final failTick = ValueNotifier<int>(0);
  String? lastError;
  final shuffle = ValueNotifier<bool>(false);

  /// 0 = mati, 1 = ulang semua, 2 = ulang satu lagu
  final repeat = ValueNotifier<int>(0);

  /// Timer tidur: jeda otomatis saat waktunya habis.
  final sleepUntil = ValueNotifier<DateTime?>(null);
  Timer? _sleep;

  Timer? _fadeStart;
  Timer? _fade;
  double _fadeBase = 1.0;

  void _cancelFade({bool restore = true}) {
    _fadeStart?.cancel();
    _fadeStart = null;
    if (_fade != null) {
      _fade!.cancel();
      _fade = null;
      if (restore) _player.setVolume(_fadeBase);
    }
  }

  /// Volume turun bertahap selama 8 detik terakhir sebelum timer habis.
  void _startFade() {
    _fadeBase = _player.volume;
    var step = 0;
    const steps = 20;
    _fade = Timer.periodic(const Duration(milliseconds: 400), (t) {
      step++;
      _player.setVolume((_fadeBase * (1 - step / steps)).clamp(0.0, 1.0).toDouble());
      if (step >= steps) t.cancel();
    });
  }

  void setSleep(Duration? d) {
    _sleep?.cancel();
    _sleep = null;
    _cancelFade();
    if (d == null) {
      sleepUntil.value = null;
      return;
    }
    sleepUntil.value = DateTime.now().add(d);
    const fadeLen = Duration(seconds: 8);
    if (settings.b('a_sleepFade') && d > fadeLen) {
      _fadeStart = Timer(d - fadeLen, _startFade);
    }
    _sleep = Timer(d, () {
      _player.pause();
      _cancelFade();
      sleepUntil.value = null;
      _sleep = null;
    });
  }

  List<Song> get queueSongs => List.unmodifiable(_songs);

  /// Posisi lagu yang sedang aktif di antrean (-1 jika belum ada).
  int get queueIndex => _index;

  /// Naik tiap isi / urutan antrean berubah, UI antrean mendengarkan ini.
  final queueTick = ValueNotifier<int>(0);

  /// Pindahkan lagu di antrean (semantik ReorderableListView).
  void moveInQueue(int from, int to) {
    if (from < 0 || from >= _songs.length) return;
    var t = to;
    if (t > from) t -= 1;
    t = t.clamp(0, _songs.length - 1).toInt();
    if (t == from) return;
    final s = _songs.removeAt(from);
    _songs.insert(t, s);
    if (_index == from) {
      _index = t;
    } else if (from < _index && t >= _index) {
      _index--;
    } else if (from > _index && t <= _index) {
      _index++;
    }
    queueTick.value++;
  }

  /// Hapus lagu dari antrean (lagu yang sedang diputar tidak bisa dihapus).
  void removeFromQueue(int i) {
    if (i < 0 || i >= _songs.length || i == _index) return;
    _songs.removeAt(i);
    if (i < _index) _index--;
    queueTick.value++;
  }

  /// Putar lagu pada posisi [i] di antrean saat ini.
  Future<void> playAt(int i) async {
    if (i < 0 || i >= _songs.length) return;
    _index = i;
    queueTick.value++;
    await playSong(_songs[i]);
  }

  Stream<double> get volumeStream => _player.volumeStream;
  double get volume => _player.volume;
  Future<void> setVolume(double v) =>
      _player.setVolume(v.clamp(0.0, 1.0).toDouble());

  bool? _lastSkipSilence;

  void _applyAudioPrefs() {
    final v = settings.b('a_skipSilence');
    if (v == _lastSkipSilence) return;
    _lastSkipSilence = v;
    _player.setSkipSilenceEnabled(v).catchError((Object _) {});
  }

  WorkfloowHandler() {
    // Pulihkan acak / ulang terakhir kalau diminta.
    if (settings.b('a_rememberModes')) {
      shuffle.value = settings.b('a_lastShuffle');
      repeat.value = settings.i('a_lastRepeat').clamp(0, 2).toInt();
    }
    shuffle.addListener(() {
      if (settings.b('a_rememberModes')) {
        settings.set('a_lastShuffle', shuffle.value);
      }
    });
    repeat.addListener(() {
      if (settings.b('a_rememberModes')) {
        settings.set('a_lastRepeat', repeat.value);
      }
    });
    _applyAudioPrefs();
    settings.addListener(_applyAudioPrefs);
    // Equalizer, bass boost, surround, reverb, dan 8D dipasang ke sesi audio
    // pemutar lewat engine native. Urutannya penting: FxEngine.attach dulu
    // (mengikat sesi), baru equalizer membaca pitanya. Kegagalan efek apa
    // pun tidak boleh mengganggu pemutaran lagu.
    _player.androidAudioSessionIdStream.listen((id) {
      if (id == null) return;
      unawaited(() async {
        try {
          await SoundFxService.instance.attach(id);
        } catch (_) {}
        try {
          await EqualizerService.instance.attach();
        } catch (_) {}
      }());
    });
    shuffle.addListener(_broadcast);
    Store.liked.addListener(_broadcast);
    // Error dari player (mis. sumber ditolak saat ganti lagu) tidak boleh
    // lolos tak tertangani; cukup catat lalu perbarui status.
    _player.playbackEventStream.listen(
      (_) => _broadcast(),
      onError: (Object e, StackTrace s) {
        if (!_loading && _player.processingState == ProcessingState.idle) {
          lastError = e.toString();
        }
        _broadcast();
      },
    );
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) _onComplete();
    });
    _player.durationStream.listen((d) {
      final cur = mediaItem.value;
      if (d != null && cur != null && cur.duration != d) {
        mediaItem.add(cur.copyWith(duration: d));
      }
    });
  }

  void _broadcast() {
    try {
      final ps = _player.processingState;
      // Jangan pernah melaporkan "idle" selagi ada lagu: itu membuat
      // audio_service mematikan service-nya lalu menyalakannya lagi pada
      // lagu berikutnya (jalur yang rawan membuat app tertutup sendiri).
      // Idle sungguhan hanya lewat stop().
      final proc = _loading
          ? AudioProcessingState.loading
          : (_stopped
              ? AudioProcessingState.idle
              : const {
                  ProcessingState.idle: AudioProcessingState.ready,
                  ProcessingState.loading: AudioProcessingState.loading,
                  ProcessingState.buffering: AudioProcessingState.buffering,
                  ProcessingState.ready: AudioProcessingState.ready,
                  ProcessingState.completed: AudioProcessingState.completed,
                }[ps] ??
                  AudioProcessingState.ready);
      final playing = _player.playing || (_loading && _wantPlay);
      playbackState.add(PlaybackState(
        controls: [
          const MediaControl(
              androidIcon: 'drawable/ic_prev',
              label: 'Sebelumnya',
              action: MediaAction.skipToPrevious),
          playing
              ? const MediaControl(
                  androidIcon: 'drawable/ic_pause',
                  label: 'Jeda',
                  action: MediaAction.pause)
              : const MediaControl(
                  androidIcon: 'drawable/ic_play',
                  label: 'Putar',
                  action: MediaAction.play),
          const MediaControl(
              androidIcon: 'drawable/ic_next',
              label: 'Berikutnya',
              action: MediaAction.skipToNext),
          MediaControl.custom(
              androidIcon: shuffle.value
                  ? 'drawable/ic_shuffle_on'
                  : 'drawable/ic_shuffle',
              label: 'Acak',
              name: 'shuffle'),
          MediaControl.custom(
              androidIcon: (currentSong != null &&
                      Store.isLiked(currentSong!.id))
                  ? 'drawable/ic_heart_on'
                  : 'drawable/ic_heart',
              label: 'Suka',
              name: 'like'),
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: proc,
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
      ));
    } catch (e) {
      Crumb.mark('broadcast gagal: $e');
    }
  }

  bool _stopped = false;

  Future<void> playSong(Song song, {List<Song>? context}) async {
    final token = ++_token;
    Crumb.mark('playSong ${song.id}: mulai');
    // Lagu baru: versi 8D lagu sebelumnya tidak berlaku lagi. Penyiapan 8D yang
    // masih jalan dibatalkan; kalau gaya 8D masih dipilih, 8D lagu baru
    // disiapkan setelah lagunya mulai berbunyi (di bawah).
    _eightTok++;
    _on8dFile = false;
    if (_eightBusy) unawaited(EightD.cancel());
    _eightBusy = false;
    if (soundStyle.value != 5) eightDStatus.value = null;
    try {
      _stopped = false;
      _wantPlay = true;
      currentSong = song;
      if (context != null) {
        // Antrean baru dari album / playlist / dll: radio lama tidak berlaku.
        _radioGen++;
        _radioOn = false;
        _songs
          ..clear()
          ..addAll(context);
        _index = _songs.indexWhere((s) => s.id == song.id);
        if (_index < 0) {
          _songs
            ..clear()
            ..add(song);
          _index = 0;
        }
        queueTick.value++;
      } else {
        // Antrean radio hampir habis: ambil lanjutannya.
        unawaited(_extendRadio());
      }
      _loading = true;

      // Kabar lagu baru ke sistem (notifikasi / layar kunci) dulu, baru
      // status "memuat", supaya notifikasi selalu punya MediaItem.
      Crumb.mark('playSong ${song.id}: mediaItem');
      mediaItem.add(MediaItem(
        id: song.id,
        title: song.title,
        artist: song.artist,
        artUri: Uri.tryParse(song.thumbnail),
        duration: song.duration > Duration.zero ? song.duration : null,
      ));
      _broadcast();

      Crumb.mark('playSong ${song.id}: pause');
      try {
        await _player.pause();
      } catch (_) {}
      if (token != _token) return;

      // Lagu yang sudah diunduh diputar dari file lokal (tanpa internet).
      final localPath = await Extras.localPath(song.id);
      if (token != _token) return;
      final AudioSource source;
      if (localPath != null) {
        source = AudioSource.uri(Uri.file(localPath));
      } else {
        Crumb.mark('playSong ${song.id}: resolve');
        final src = await YtService().resolve(song.id);
        if (token != _token) return; // user sudah pindah lagu lain
        if (src == null) {
          lastError = YtService().lastError;
          _fail();
          return;
        }
        source = src;
      }
      Crumb.mark('playSong ${song.id}: setAudioSource');
      await _player
          .setAudioSource(source)
          .timeout(const Duration(seconds: 40));
      if (token != _token) return;
      _loading = false;
      _skipStreak = 0;
      _broadcast();
      Store.addRecent(song);
      Crumb.mark('playSong ${song.id}: play');
      unawaited(_player.play().catchError((Object _) {}));
      unawaited(_reapplyAfterStart(token));
      if (soundStyle.value == 5) unawaited(_start8d(song, token));
      Crumb.mark('playSong ${song.id}: selesai');
    } catch (e) {
      // Apa pun yang gagal (jaringan, player, dll) tidak boleh lolos
      // sebagai error tak tertangani; cukup tampilkan pesan gagal.
      if (token == _token) {
        lastError = YtService().lastError ?? e.toString();
        _fail();
      }
    }
  }

  /// Setelah lagu mulai berbunyi, pasang ulang tempo/nada dan efek native.
  /// Di sebagian HP (Qualcomm/HyperOS seperti Poco F5, ROM custom) efek yang
  /// dibuat sebelum AudioTrack aktif diabaikan sistem; memasangnya lagi saat
  /// audio sudah berjalan membuatnya benar-benar terikat. Gagal di sini tidak
  /// pernah mengganggu pemutaran.
  Future<void> _reapplyAfterStart(int token) async {
    try {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (token != _token || _stopped) return;
      if (tempo.value != 1.0 || pitch.value != 1.0) {
        try {
          await _player.setSpeed(tempo.value);
        } catch (_) {}
        try {
          await _player.setPitch(pitch.value);
        } catch (_) {}
      }
      if (SoundFxService.instance.anyFxOn) {
        await SoundFxService.instance.rebuild();
      }
    } catch (_) {}
  }

  void _fail() {
    _loading = false;
    _wantPlay = false;
    Crumb.mark('playSong gagal: ${lastError ?? ''}');
    _broadcast();
    failTick.value++;
    // Lewati otomatis ke lagu berikutnya (maks 3 kali beruntun).
    if (settings.b('a_skipOnError') &&
        _skipStreak < 3 &&
        _index >= 0 &&
        _index < _songs.length - 1) {
      _skipStreak++;
      final failed = currentSong;
      Future.delayed(const Duration(milliseconds: 700), () {
        if (currentSong == failed && !_loading) skipToNext();
      });
    }
  }

  int _skipStreak = 0;

  int? _nextIndex({bool auto = false}) {
    if (_songs.isEmpty) return null;
    if (auto && repeat.value == 2) return _index;
    if (shuffle.value && _songs.length > 1) {
      int i;
      do {
        i = _rnd.nextInt(_songs.length);
      } while (i == _index);
      return i;
    }
    if (_index < _songs.length - 1) return _index + 1;
    if (repeat.value == 1) return 0;
    return null;
  }

  void _onComplete() {
    // "Berhenti di akhir lagu saat ini": berlaku sekali.
    if (settings.b('a_stopAtSongEnd')) {
      settings.set('a_stopAtSongEnd', false);
      return;
    }
    // Pengaturan "putar otomatis": kalau mati, berhenti di akhir lagu
    // (kecuali mode ulang satu lagu).
    if (!appearance.autoNext && repeat.value != 2) return;
    final i = _nextIndex(auto: true);
    if (i == null) return;
    _index = i;
    playSong(_songs[i]);
  }

  void toggleShuffle() => shuffle.value = !shuffle.value;
  void cycleRepeat() => repeat.value = (repeat.value + 1) % 3;

  @override
  Future<dynamic> customAction(String name,
      [Map<String, dynamic>? extras]) async {
    try {
      if (name == 'shuffle') {
        toggleShuffle();
      } else if (name == 'like') {
        final s = currentSong;
        if (s != null) await Store.toggleLike(s);
      }
    } catch (_) {}
  }

  @override
  Future<void> skipToNext() async {
    final i = _nextIndex();
    if (i == null) return;
    _index = i;
    await playSong(_songs[i]);
  }

  @override
  Future<void> skipToPrevious() async {
    if (pos.inSeconds > 3 || _index <= 0) {
      await seek(Duration.zero);
      return;
    }
    _index--;
    await playSong(_songs[_index]);
  }

  @override
  Future<void> play() async {
    try {
      _wantPlay = true;
      // Player kosong (mis. lagu sebelumnya gagal): muat ulang lagu ini.
      if (_player.processingState == ProcessingState.idle &&
          currentSong != null &&
          !_loading) {
        await playSong(currentSong!);
        return;
      }
      await _player.play();
    } catch (_) {}
  }
  @override
  Future<void> pause() async {
    try {
      _wantPlay = false;
      await _player.pause();
    } catch (_) {}
  }
  @override
  Future<void> seek(Duration position) async {
    try {
      await _player.seek(position);
    } catch (_) {}
  }
  @override
  Future<void> stop() async {
    _stopped = true;
    _wantPlay = false;
    await _player.stop();
    return super.stop();
  }

  @override
  Future<void> onTaskRemoved() async {
    if (settings.b('a_stopOnClose')) await stop();
  }

  // ── Tempo, nada, gaya suara ─────────────────────────────

  /// Indeks mengikuti [kSoundStyleNames]: 0 Normal, 1 Sped up,
  /// 2 Slowed + reverb, 3 Nightcore, 4 Lo-fi, 5 8D, 6 Konser.
  final soundStyle = ValueNotifier<int>(0);
  final tempo = ValueNotifier<double>(1.0);
  final pitch = ValueNotifier<double>(1.0);

  Future<void> setTempoPitch({double? t, double? p}) async {
    if (t != null) tempo.value = t.clamp(0.5, 2.0).toDouble();
    if (p != null) pitch.value = p.clamp(0.5, 2.0).toDouble();
    // Dipisah supaya kegagalan satu tidak membatalkan yang lain.
    try {
      await _player.setSpeed(tempo.value);
    } catch (_) {}
    try {
      await _player.setPitch(pitch.value);
    } catch (_) {}
  }

  /// Pesan status 8D untuk UI ("Menyiapkan 8D…" / alasan gagal). null = tidak ada.
  final eightDStatus = ValueNotifier<String?>(null);
  int _eightTok = 0;

  /// true kalau pemutar sedang memakai berkas WAV 8D (bukan sumber asli).
  bool _on8dFile = false;

  /// true selama 8D sedang disiapkan di latar (supaya tidak dobel dan bisa
  /// dicoba ulang kalau gagal).
  bool _eightBusy = false;

  // Atur reverb / surround / bass milik gaya ini. null = mati.
  void _fxMix({int? reverb, double? virt, double? bass}) {
    final fx = SoundFxService.instance;
    if (bass == null) {
      fx.setBassOn(false);
    } else {
      fx.setBassStrength(bass);
      fx.setBassOn(true);
    }
    if (virt == null) {
      fx.setVirtOn(false);
    } else {
      fx.setVirtStrength(virt);
      fx.setVirtOn(true);
    }
    if (reverb == null) {
      fx.setReverbOn(false);
    } else {
      fx.setReverbPreset(reverb);
    }
  }

  /// Sumber audio asli sebuah lagu (berkas unduhan atau stream YouTube).
  Future<AudioSource?> _originalSource(Song s) async {
    final local = await Extras.localPath(s.id);
    if (local != null) return AudioSource.uri(Uri.file(local));
    return YtService().resolve(s.id);
  }

  /// Ganti sumber pemutar tanpa pindah posisi lagu dan tanpa berhenti kalau
  /// sedang diputar.
  Future<void> _swapTo(AudioSource s) async {
    final pos = _player.position;
    final was = _player.playing;
    await _player
        .setAudioSource(s, initialPosition: pos)
        .timeout(const Duration(seconds: 20));
    if (was) unawaited(_player.play().catchError((Object _) {}));
  }

  /// Siapkan 8D untuk lagu ini di latar. Lagu tetap terdengar normal selagi
  /// diproses (beberapa detik), lalu berpindah ke versi 8D di posisi yang sama.
  Future<void> _start8d(Song song, int token) async {
    final tok = ++_eightTok;
    bool stale() =>
        tok != _eightTok || token != _token || soundStyle.value != 5;
    _eightBusy = true;
    eightDStatus.value =
        'Menyiapkan 8D… lagu tetap jalan, berubah otomatis sebentar lagi';
    try {
      final path = await EightD.render(song, stale: stale);
      if (stale()) return;
      if (path == null) {
        // Cadangan: efek bawaan HP (surround + gema aula, dan putaran kalau ada).
        eightDStatus.value =
            '8D gagal disiapkan (${EightD.lastError ?? 'tidak diketahui'}). Memakai surround + gema sebagai gantinya. Pilih 8D lagi untuk mencoba ulang.';
        final fx = SoundFxService.instance;
        fx.setPan8d(fx.canPan8d);
        _fxMix(reverb: 3, virt: 100);
        return;
      }
      await _swapTo(AudioSource.uri(Uri.file(path)));
      if (stale()) return;
      _on8dFile = true;
      eightDStatus.value = '8D aktif';
    } catch (e) {
      if (!stale()) {
        eightDStatus.value =
            '8D gagal dipasang ($e). Pilih 8D lagi untuk mencoba ulang.';
      }
    } finally {
      if (tok == _eightTok) _eightBusy = false;
    }
  }

  /// Keluar dari 8D: kembali ke sumber asli di posisi yang sama.
  Future<void> _restoreOriginal() async {
    final s = currentSong;
    if (s == null) return;
    final tok = _token;
    try {
      final src = await _originalSource(s);
      if (src == null || tok != _token || soundStyle.value == 5) return;
      await _swapTo(src);
      _on8dFile = false;
    } catch (_) {}
  }

  /// Gaya suara memakai tempo/nada pemutar dan efek bawaan Android
  /// (reverb, bass, virtualizer). 8D dihitung di dalam aplikasi (eight_d.dart),
  /// jadi tidak bergantung pada efek bawaan HP; efek bawaan hanya cadangan
  /// kalau penyiapan 8D gagal.
  Future<void> setSoundStyle(int i) async {
    final fx = SoundFxService.instance;
    final prev = soundStyle.value;
    if (i < 0 || i >= kSoundStyleNames.length) i = 0;
    soundStyle.value = i;

    // Keluar dari 8D: batalkan penyiapan, kembalikan sumber asli.
    if (prev == 5 && i != 5) {
      _eightTok++;
      _eightBusy = false;
      unawaited(EightD.cancel());
      eightDStatus.value = null;
      if (_on8dFile) unawaited(_restoreOriginal());
    }

    fx.setPan8d(false);
    void mix({int? reverb, double? virt, double? bass}) =>
        _fxMix(reverb: reverb, virt: virt, bass: bass);
    switch (i) {
      case 1: // Sped up
        await setTempoPitch(t: 1.25, p: 1.25);
        mix();
      case 2: // Slowed + reverb
        await setTempoPitch(t: 0.85, p: 0.85);
        mix(reverb: 3);
      case 3: // Nightcore
        await setTempoPitch(t: 1.4, p: 1.4);
        mix();
      case 4: // Lo-fi
        await setTempoPitch(t: 0.95, p: 0.95);
        mix(reverb: 0, bass: 55);
      case 5: // 8D (dihitung di app; efek bawaan HP dimatikan)
        await setTempoPitch(t: 1.0, p: 1.0);
        mix();
        final cur = currentSong;
        // Memilih 8D lagi setelah gagal = coba ulang. Kalau lagu masih
        // dimuat, 8D disiapkan otomatis begitu lagunya mulai berbunyi.
        if (cur != null && !_loading && !_on8dFile && !_eightBusy) {
          fx.setPan8d(false);
          unawaited(_start8d(cur, _token));
        }
      case 6: // Konser
        await setTempoPitch(t: 1.0, p: 1.0);
        mix(reverb: 4, virt: 40);
      default: // Normal
        await setTempoPitch(t: 1.0, p: 1.0);
        // Efek buatan pengguna sendiri tidak disentuh kalau tadi belum
        // memakai gaya suara.
        if (prev != 0) mix();
    }
  }

  // ── Radio ───────────────────────────────────────────────

  bool _radioOn = false;
  bool _radioBusy = false;
  int _radioGen = 0;
  String? _radioSeed;
  String? _radioToken;

  /// Putar lagu dari hasil pencarian: antreannya diisi radio YouTube Music
  /// dari lagu itu, bukan hasil pencarian lain.
  Future<void> playWithRadio(Song s) async {
    unawaited(playSong(s, context: [s]));
    await startRadio(s, keepQueued: true);
  }

  /// Ganti antrean setelah lagu ini dengan lagu serupa. Lagu yang sedang
  /// diputar tidak diganggu. Mengembalikan jumlah lagu yang ditambahkan.
  /// [keepQueued] = lagu yang sudah ditambahkan pengguna tetap di depan.
  Future<int> startRadio(Song s, {bool keepQueued = false}) async {
    final gen = ++_radioGen;
    final playing = currentSong?.id;
    var (list, token) = await YtmSearch.radio(s.id);
    if (list.isEmpty && YtMusicApi.enabled) list = await YtMusicApi.next(s.id);
    if (list.isEmpty) {
      final (artist, title) = LyricsService.guess(s);
      final q = artist.isNotEmpty ? '$artist mix' : '$title mix';
      list = await YtService().feed(q, max: 25);
    }
    // Pengguna sudah pindah ke lagu / antrean lain selagi menunggu.
    if (gen != _radioGen || currentSong?.id != playing) return 0;

    final queued = keepQueued
        ? _songs.where((e) => e.id != s.id).toList()
        : <Song>[];
    final seen = {s.id, for (final e in queued) e.id};
    final next = list.where((e) => seen.add(e.id)).toList();
    if (next.isEmpty) return 0;
    _songs
      ..clear()
      ..add(s)
      ..addAll(queued)
      ..addAll(next);
    _index = 0;
    _radioOn = true;
    _radioSeed = s.id;
    _radioToken = token;
    queueTick.value++;
    return next.length;
  }

  /// Sambung antrean radio kalau sisa lagunya tinggal sedikit.
  Future<void> _extendRadio() async {
    if (!_radioOn || _radioBusy || _songs.isEmpty) return;
    if (_songs.length - 1 - _index > 5) return;
    _radioBusy = true;
    final gen = _radioGen;
    try {
      final have = {for (final e in _songs) e.id};
      var (list, token) =
          await YtmSearch.radio(_radioSeed!, token: _radioToken);
      var fresh = list.where((e) => have.add(e.id)).toList();
      if (fresh.isEmpty && gen == _radioGen) {
        // Halaman radio habis: mulai radio baru dari lagu terakhir.
        final seed = _songs.last.id;
        (list, token) = await YtmSearch.radio(seed);
        fresh = list.where((e) => have.add(e.id)).toList();
        if (gen == _radioGen) _radioSeed = seed;
      }
      if (gen != _radioGen) return;
      _radioToken = token;
      if (fresh.isNotEmpty) {
        _songs.addAll(fresh);
        queueTick.value++;
      }
    } catch (_) {
    } finally {
      _radioBusy = false;
    }
  }

  /// Tambah lagu ke akhir antrean.
  void addToQueue(Song s) {
    if (_songs.isEmpty) {
      unawaited(playSong(s, context: [s]));
      return;
    }
    _songs.add(s);
    queueTick.value++;
  }

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<bool> get playingStream => _player.playingStream;
  bool get playing => _player.playing;
  int? get audioSessionId => _player.androidAudioSessionId;
  Duration get pos => _player.position;
  Duration? get dur => _player.duration;
}
