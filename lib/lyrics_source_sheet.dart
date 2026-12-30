import 'package:flutter/material.dart';
import 'appearance.dart';
import 'lyrics_pane.dart' show showLyricSync;
import 'lyrics_service.dart';
import 'song.dart';

const _bg = Color(0xFF202325);
const _sub = Color(0xFFB8BDC0);

/// Lembar "Sumber lirik": daftar sumber beserta status tiap sumber untuk
/// lagu ini (sinkron per kata / per baris / tidak sinkron / tidak ditemukan).
/// Memilih sumber disimpan per lagu dan langsung memuat ulang lirik.
void showLyricSources(BuildContext context, Song song) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: _bg,
    showDragHandle: true,
    constraints:
        BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => _SourceSheet(song: song, host: context),
  );
}

class _SourceSheet extends StatefulWidget {
  final Song song;
  final BuildContext host;
  const _SourceSheet({required this.song, required this.host});

  @override
  State<_SourceSheet> createState() => _SourceSheetState();
}

class _SourceSheetState extends State<_SourceSheet> {
  String _cur = 'auto';
  late final Map<String, Future<Lyrics?>> _fut = {
    for (final id in lyricsSourceIds)
      if (id != 'auto') id: LyricsService.fetchOne(widget.song, id),
  };

  @override
  void initState() {
    super.initState();
    LyricsService.choiceFor(widget.song.id).then((v) {
      if (mounted) setState(() => _cur = v);
    });
  }

  static String _status(AsyncSnapshot<Lyrics?> sn) {
    if (sn.connectionState != ConnectionState.done) return 'Mencari…';
    final l = sn.data;
    if (l == null || l.isEmpty) return 'Tidak ditemukan';
    if (l.isWordSynced) return 'Sinkron per kata';
    if (l.isSynced) return 'Sinkron per baris';
    return 'Tidak sinkron';
  }

  void _pick(String id) {
    LyricsService.choose(widget.song.id, id);
    Navigator.pop(context);
  }

  Widget _row(
      {required String id,
      required String title,
      required String sub,
      required bool enabled}) {
    final sel = _cur == id;
    final a = enabled ? 255 : 110;
    return InkWell(
      onTap: enabled ? () => _pick(id) : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
        child: Row(children: [
          SizedBox(
            width: 36,
            child: sel
                ? Icon(Icons.check_rounded, color: Colors.white.withAlpha(a), size: 28)
                : Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: 10,
                      height: 10,
                      margin: const EdgeInsets.only(left: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(enabled ? 70 : 35),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: appearance.text(
                        size: 22,
                        weight: sel ? FontWeight.w700 : FontWeight.w400,
                        color: Colors.white.withAlpha(a))),
                const SizedBox(height: 2),
                Text(sub,
                    style: appearance.text(
                        size: 16,
                        color: _sub.withAlpha(enabled ? 255 : 150))),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    return SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Sumber lirik',
                    style: appearance.text(
                        size: 30, weight: FontWeight.w700, color: Colors.white)),
                const SizedBox(height: 4),
                Text(
                    '${song.title} · ${LyricsService.guess(song).$1}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: appearance.text(size: 18, color: _sub)),
              ],
            ),
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            children: [
              _row(
                  id: 'auto',
                  title: 'Otomatis',
                  sub: 'Memilih yang paling cocok',
                  enabled: true),
              for (final id in lyricsSourceIds)
                if (id != 'auto')
                  FutureBuilder<Lyrics?>(
                    future: _fut[id],
                    builder: (_, sn) {
                      final done = sn.connectionState == ConnectionState.done;
                      final l = sn.data;
                      final ok = done && l != null && !l.isEmpty;
                      return _row(
                        id: id,
                        title: lyricsSourceName(id),
                        sub: _status(sn),
                        enabled: ok,
                      );
                    },
                  ),
              const Divider(height: 24, color: Colors.white12),
              InkWell(
                onTap: () {
                  Navigator.pop(context);
                  if (widget.host.mounted) showLyricSync(widget.host);
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 10, 24, 14),
                  child: Row(children: [
                    const SizedBox(
                        width: 36,
                        child: Icon(Icons.timer_outlined,
                            color: Colors.white, size: 26)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Atur waktu lirik',
                              style: appearance.text(
                                  size: 22, color: Colors.white)),
                          const SizedBox(height: 2),
                          Text('Tunda atau percepat lirik untuk lagu ini',
                              style: appearance.text(size: 16, color: _sub)),
                        ],
                      ),
                    ),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ]),
    );
  }
}
