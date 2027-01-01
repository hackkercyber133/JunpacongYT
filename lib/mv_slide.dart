import 'dart:async';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'appearance.dart';
import 'audio_handler.dart';
import 'mv_offline.dart';
import 'mv_proxy.dart';
import 'video_service.dart';

/// Slide 2 layar pemutar: MV lagu yang sedang diputar. Video dibuat diam
/// (suara tetap dari pemutar audio) lalu dijaga sejajar dengan posisi audio.
class MvSlide extends StatefulWidget {
  final String songId;

  /// true kalau halaman video sedang terlihat (video baru dimuat saat itu).
  final bool active;
  const MvSlide({super.key, required this.songId, required this.active});

  @override
  State<MvSlide> createState() => _MvSlideState();
}

class _MvSlideState extends State<MvSlide> {
  VideoPlayerController? _vc;
  bool _loading = false;
  String? _error;
  int _gen = 0;
  Timer? _timer;
  StreamSubscription<bool>? _playSub;
  DateTime _lastSeek = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _playSub = audioHandler.playingStream.listen((_) => _apply());
    _timer = Timer.periodic(const Duration(milliseconds: 600), (_) => _tick());
    _prepare();
    if (widget.active) _load();
  }

  /// Hanya menyiapkan alamat video; videonya belum diunduh.
  void _prepare() {
    if (widget.songId.isNotEmpty) VideoService.fast(widget.songId);
  }

  @override
  void didUpdateWidget(covariant MvSlide old) {
    super.didUpdateWidget(old);
    if (widget.songId != old.songId) {
      _disposeVideo();
      _prepare();
      if (widget.active) _load();
    } else if (widget.active && !old.active) {
      if (_vc == null && !_loading) {
        _load();
      } else {
        _apply(seek: true);
      }
    } else if (!widget.active && old.active) {
      _vc?.pause();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _playSub?.cancel();
    _gen++;
    final v = _vc;
    _vc = null;
    v?.dispose();
    super.dispose();
  }

  void _disposeVideo() {
    _gen++;
    final v = _vc;
    _vc = null;
    _error = null;
    _loading = false;
    v?.dispose();
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final id = widget.songId;
    if (id.isEmpty) return;
    final gen = ++_gen;
    setState(() {
      _loading = true;
      _error = null;
    });
    // MV yang sudah diunduh diputar dari penyimpanan, tanpa internet.
    final saved = await MvOffline.get(id);
    if (!mounted || gen != _gen) return;
    if (saved != null) {
      final local = VideoPlayerController.file(saved,
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
      try {
        await local.initialize();
        await local.setVolume(0);
        if (!mounted || gen != _gen) {
          await local.dispose();
          return;
        }
        _vc = local;
        setState(() => _loading = false);
        _apply(seek: true);
        return;
      } catch (_) {
        await local.dispose();
        if (!mounted || gen != _gen) return;
      }
    }
    // Cadangan disiapkan bersamaan dengan jalur cepat, jadi tidak antre.
    final backup = Future.wait([
      for (var i = 0; i < VideoService.clientCount; i++)
        VideoService.forClient(id, i),
    ]);
    await VideoService.loadQuality();
    VideoPlayerController? vc;
    if (VideoService.quality > 360) {
      // HD dicoba satu per satu, dari kualitas tertinggi.
      for (final c in await VideoService.hd(id)) {
        vc = await _race([c], gen);
        if (vc != null) break;
      }
    }
    vc ??= await _race(await VideoService.fast(id), gen);
    if (vc == null && mounted && gen == _gen) {
      final all = [for (final list in await backup) ...list];
      for (var i = 0; vc == null && i < all.length; i += 3) {
        if (!mounted || gen != _gen) return;
        vc = await _race(all.skip(i).take(3).toList(), gen);
      }
    }
    if (!mounted || gen != _gen) {
      await vc?.dispose();
      return;
    }
    if (vc == null) {
      setState(() {
        _loading = false;
        _error = 'MV tidak tersedia untuk lagu ini.';
      });
      return;
    }
    await vc.setVolume(0);
    if (!mounted || gen != _gen) {
      await vc.dispose();
      return;
    }
    _vc = vc;
    setState(() => _loading = false);
    _apply(seek: true);
  }

  /// Buka beberapa sumber sekaligus; pakai yang pertama siap.
  Future<VideoPlayerController?> _race(List<MvCandidate> cands, int gen) {
    final done = Completer<VideoPlayerController?>();
    var left = cands.length;
    if (left == 0 || !mounted || gen != _gen) return Future.value(null);
    for (final c in cands) {
      () async {
        VideoPlayerController? player;
        try {
          final vc = player = VideoPlayerController.networkUrl(
            await MvProxy.wrap(c.url, c.headers),
            httpHeaders: c.headers,
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
          );
          await vc.initialize().timeout(const Duration(seconds: 8));
          if (!done.isCompleted) {
            done.complete(vc);
          } else {
            await vc.dispose();
          }
        } catch (_) {
          try {
            await player?.dispose();
          } catch (_) {}
        } finally {
          left--;
          if (left == 0 && !done.isCompleted) done.complete(null);
        }
      }();
    }
    return done.future;
  }

  void _apply({bool seek = false}) {
    final vc = _vc;
    if (vc == null || !mounted) return;
    if (!widget.active) {
      vc.pause();
      return;
    }
    if (seek) {
      vc.seekTo(audioHandler.pos);
      _lastSeek = DateTime.now();
    }
    final speed = audioHandler.tempo.value;
    if (vc.value.playbackSpeed != speed) vc.setPlaybackSpeed(speed);
    if (audioHandler.playing) {
      if (!vc.value.isPlaying) vc.play();
    } else {
      if (vc.value.isPlaying) vc.pause();
    }
  }

  void _tick() {
    final vc = _vc;
    if (vc == null || !mounted || !widget.active) return;
    _apply();
    if (!audioHandler.playing || vc.value.isBuffering) return;
    final diff =
        (audioHandler.pos - vc.value.position).inMilliseconds.abs();
    final since = DateTime.now().difference(_lastSeek).inMilliseconds;
    if (diff > 500 && since > 1500) {
      _lastSeek = DateTime.now();
      vc.seekTo(audioHandler.pos);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vc = _vc;
    Widget child;
    if (vc != null && vc.value.isInitialized) {
      final ar = vc.value.aspectRatio <= 0 ? 16 / 9 : vc.value.aspectRatio;
      child = Center(
        child: AspectRatio(aspectRatio: ar, child: VideoPlayer(vc)),
      );
    } else if (_loading) {
      child = const Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
        ),
      );
    } else if (_error != null) {
      child = Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!,
              textAlign: TextAlign.center,
              style: appearance.text(size: 14, color: Colors.white70)),
          const SizedBox(height: 10),
          TextButton(
            onPressed: _load,
            child: Text('Coba lagi',
                style: appearance.text(
                    size: 14,
                    weight: FontWeight.w700,
                    color: Colors.white)),
          ),
        ]),
      );
    } else {
      child = const SizedBox.shrink();
    }
    return Center(
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: ColoredBox(
          color: Colors.black,
          child: Stack(fit: StackFit.expand, children: [
            child,
            Positioned(top: 0, right: 0, child: _qualityButton()),
          ]),
        ),
      ),
    );
  }

  Widget _qualityButton() => PopupMenuButton<int>(
        tooltip: 'Kualitas video',
        onSelected: (q) async {
          await VideoService.setQuality(q);
          if (!mounted) return;
          _disposeVideo();
          _load();
        },
        itemBuilder: (_) => [
          for (final q in const [360, 480, 720, 1080])
            CheckedPopupMenuItem<int>(
              value: q,
              checked: q == VideoService.quality,
              child: Text(q >= 720 ? '${q}p HD' : '${q}p'),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
              _vc != null && _vc!.value.isInitialized
                  ? '${_vc!.value.size.height.round()}p ⚙'
                  : '⚙',
              style: const TextStyle(color: Colors.white, fontSize: 13)),
        ),
      );
}
