import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'innertube.dart';
import 'song.dart';

/// Satu kandidat sumber video untuk MV.
class MvCandidate {
  final Uri url;
  final String label;
  final Map<String, String> headers;
  const MvCandidate(this.url, this.label, [this.headers = const {}]);
}

/// Mengambil URL video (tanpa suara, kalau ada) untuk lagu. Suaranya tetap
/// dari pemutar audio utama, jadi equalizer dan efek suara tidak terpengaruh.
class VideoService {
  static final _yt = YoutubeExplode();
  static final _cache = <String, List<MvCandidate>>{};

  static final _fast = <String, (Future<List<MvCandidate>>, DateTime)>{};

  /// Jalur cepat (sama dengan yang dipakai audio). Aman dipanggil lebih awal
  /// untuk menyiapkan URL; hasilnya disimpan 30 menit.
  static Future<List<MvCandidate>> fast(String id) {
    final hit = _fast[id];
    if (hit != null &&
        DateTime.now().difference(hit.$2) < const Duration(minutes: 30)) {
      return hit.$1;
    }
    final job = InnerTube.videos(id).then((list) {
      final out = [for (final (url, h, l) in list) MvCandidate(url, l, h)];
      if (out.isEmpty) _fast.remove(id);
      return out;
    }).catchError((Object _) {
      _fast.remove(id);
      return <MvCandidate>[];
    });
    _fast[id] = (job, DateTime.now());
    return job;
  }

  /// Tinggi video pilihan pengguna: 360, 480, 720, atau 1080.
  static int quality = 360;

  static Future<void> loadQuality() async =>
      quality = (await SharedPreferences.getInstance()).getInt('mv_q') ?? 360;

  static Future<void> setQuality(int q) async {
    quality = q;
    (await SharedPreferences.getInstance()).setInt('mv_q', q);
  }

  /// Video sampai [quality]; 60 fps didahulukan kalau videonya menyediakan.
  static Future<List<MvCandidate>> hd(String id) async {
    for (var i = 0; i < clientCount; i++) {
      try {
        final c = _clients(i);
        final m = await (c == null
                ? _yt.videos.streamsClient.getManifest(id)
                : _yt.videos.streamsClient.getManifest(id, ytClients: c))
            .timeout(const Duration(seconds: 8));
        final list = m.videoOnly
            .where((e) =>
                e.container == StreamContainer.mp4 &&
                e.videoCodec.contains('avc') &&
                e.videoResolution.height <= quality)
            .toList()
          ..sort((a, b) {
            final h =
                b.videoResolution.height.compareTo(a.videoResolution.height);
            return h != 0
                ? h
                : b.framerate.framesPerSecond
                    .compareTo(a.framerate.framesPerSecond);
          });
        if (list.isNotEmpty) {
          return [
            for (final e in list.take(3))
              MvCandidate(e.url, '${e.videoResolution.height}p')
          ];
        }
      } catch (_) {
        // coba client berikutnya
      }
    }
    return [];
  }

  /// Jumlah jalur client yang dicoba berurutan.
  static const clientCount = 4;

  static List<YoutubeApiClient>? _clients(int i) {
    switch (i) {
      case 0:
        return [YoutubeApiClient.ios];
      case 1:
        return [YoutubeApiClient.android];
      case 2:
        return [YoutubeApiClient.safari];
      default:
        return null;
    }
  }

  /// Kandidat dari client ke-[i]. Kosong kalau client itu gagal.
  static Future<List<MvCandidate>> forClient(String id, int i) async {
    final key = '$id#$i';
    final hit = _cache[key];
    if (hit != null) return hit;
    final out = <MvCandidate>[];
    try {
      final c = _clients(i);
      final m = await (c == null
              ? _yt.videos.streamsClient.getManifest(id)
              : _yt.videos.streamsClient.getManifest(id, ytClients: c))
          .timeout(const Duration(seconds: 8));

      // Video saja (mp4), maksimal 720p.
      final vo = m.videoOnly
          .where((e) =>
              e.container == StreamContainer.mp4 &&
              e.videoResolution.height <= 720)
          .toList()
        // Dekat 360p dulu supaya cepat mulai.
        ..sort((a, b) => (a.videoResolution.height - 360)
            .abs()
            .compareTo((b.videoResolution.height - 360).abs()));
      for (final e in vo.take(2)) {
        out.add(MvCandidate(e.url, 'video ${e.videoResolution.height}p'));
      }

      // Cadangan: format gabungan (suaranya dimatikan di pemutar video).
      final mux = m.muxed
          .where((e) => e.container == StreamContainer.mp4)
          .toList()
        ..sort((a, b) =>
            b.videoResolution.height.compareTo(a.videoResolution.height));
      for (final e in mux.take(1)) {
        out.add(MvCandidate(e.url, 'gabungan ${e.videoResolution.height}p'));
      }
    } catch (_) {
      // client ini gagal; lanjut ke berikutnya
    }
    if (out.isNotEmpty) _cache[key] = out;
    return out;
  }

  /// Album dari deskripsi video "Provided to YouTube by ..." (video audio
  /// resmi dari YouTube Music). null kalau tidak ketemu.
  static Future<String?> album(String id) async {
    try {
      final v = await _yt.videos.get(id);
      final d = v.description;
      if (!d.contains('Provided to YouTube by')) return null;
      final paras = d
          .split(RegExp(r'\n\s*\n'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      // paras[0] = Provided to..., paras[1] = "Judul · Artis",
      // paras[2] = nama album.
      if (paras.length >= 3) {
        final a = paras[2];
        if (!a.startsWith('℗') && !a.startsWith('Released on') && a.length < 120) {
          return a.split('\n').first.trim();
        }
      }
    } catch (_) {}
    return null;
  }

  /// Data lagu dari id video (dipakai untuk bergabung lewat kode).
  static Future<Song?> songFromId(String id) async {
    try {
      final v = await _yt.videos.get(id);
      return Song(
        id: id,
        title: v.title,
        artist: v.author,
        thumbnail: 'https://img.youtube.com/vi/$id/mqdefault.jpg',
        duration: v.duration ?? Duration.zero,
      );
    } catch (_) {
      return null;
    }
  }
}
