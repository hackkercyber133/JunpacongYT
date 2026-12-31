import 'dart:ui' as ui;
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'appearance.dart';
import 'audio_handler.dart';
import 'song.dart';
import 'widgets.dart';

/// Buka daftar antrean sebagai lembar dari bawah.
void showQueueSheet(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x99000000),
    builder: (_) => const QueueScreen(),
  );
}

String _fmtTotal(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '${d.inMinutes}:$s';
}

class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.8,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, controller) => AnimatedBuilder(
        animation: appearance,
        builder: (context, _) {
          final p = appearance.palette(context);
          return ClipRRect(
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(28)),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: p.surface.withAlpha(238),
                  border: Border(top: BorderSide(color: p.line)),
                ),
                child: _QueueBody(controller: controller, p: p),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _QueueBody extends StatelessWidget {
  final ScrollController controller;
  final AppPalette p;
  const _QueueBody({required this.controller, required this.p});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: audioHandler.queueTick,
      builder: (context, _, __) {
        return StreamBuilder<MediaItem?>(
          stream: audioHandler.mediaItem,
          initialData: audioHandler.mediaItem.value,
          builder: (context, snap) {
            final list = audioHandler.queueSongs;
            final curId = snap.data?.id ?? audioHandler.currentSong?.id;
            final idx = _activeIndex(list, curId);
            var total = Duration.zero;
            for (final s in list) {
              total += s.duration;
            }
            final info = total > Duration.zero
                ? '${list.length} lagu • ${_fmtTotal(total)}'
                : '${list.length} lagu';

            return Column(children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: p.text.withAlpha(60),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 10),
                child: Row(children: [
                  Text('Antrean',
                      style: appearance.text(
                          size: 24, weight: FontWeight.w700, color: p.text)),
                  const Spacer(),
                  Text(info,
                      style: appearance.text(size: 13, color: p.muted)),
                ]),
              ),
              Expanded(
                child: list.isEmpty
                    ? Center(
                        child: Text('Antrean kosong',
                            style:
                                appearance.text(size: 15, color: p.muted)))
                    : ReorderableListView.builder(
                        scrollController: controller,
                        buildDefaultDragHandles: false,
                        padding: const EdgeInsets.only(bottom: 8),
                        itemCount: list.length,
                        onReorder: audioHandler.moveInQueue,
                        proxyDecorator: (child, i, anim) => Material(
                          color: Colors.transparent,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: p.active,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: const [
                                BoxShadow(
                                    color: Color(0x66000000),
                                    blurRadius: 18,
                                    offset: Offset(0, 6)),
                              ],
                            ),
                            child: child,
                          ),
                        ),
                        itemBuilder: (context, i) => _QueueRow(
                          key: ValueKey('q_${list[i].id}_$i'),
                          song: list[i],
                          index: i,
                          active: i == idx,
                          p: p,
                        ),
                      ),
              ),
              _bottomBar(context),
            ]);
          },
        );
      },
    );
  }

  int _activeIndex(List<Song> list, String? curId) {
    final i = audioHandler.queueIndex;
    if (i >= 0 && i < list.length && list[i].id == curId) return i;
    return curId == null ? -1 : list.indexWhere((s) => s.id == curId);
  }

  Widget _bottomBar(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(28, 6, 28, bottom + 8),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: p.line))),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        ValueListenableBuilder<bool>(
          valueListenable: audioHandler.shuffle,
          builder: (_, on, __) => IconButton(
            onPressed: audioHandler.toggleShuffle,
            icon: Icon(Icons.shuffle_rounded,
                color: on ? appearance.accent : p.muted, size: 24),
          ),
        ),
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: Icon(Icons.keyboard_arrow_down_rounded, color: p.text, size: 32),
        ),
        ValueListenableBuilder<int>(
          valueListenable: audioHandler.repeat,
          builder: (_, mode, __) => IconButton(
            onPressed: audioHandler.cycleRepeat,
            icon: Icon(
                mode == 2 ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                color: mode > 0 ? appearance.accent : p.muted,
                size: 24),
          ),
        ),
      ]),
    );
  }
}

class _QueueRow extends StatelessWidget {
  final Song song;
  final int index;
  final bool active;
  final AppPalette p;
  const _QueueRow({
    super.key,
    required this.song,
    required this.index,
    required this.active,
    required this.p,
  });

  @override
  Widget build(BuildContext context) {
    final accent = appearance.accent;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: active ? p.active : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => audioHandler.playAt(index),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 2, 8),
            child: Row(children: [
              SizedBox(
                width: 30,
                child: active
                    ? StreamBuilder<bool>(
                        stream: audioHandler.playingStream,
                        initialData: audioHandler.playbackState.value.playing,
                        builder: (_, s) => Icon(
                          (s.data ?? false)
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: accent,
                          size: 24,
                        ),
                      )
                    : Text((index + 1).toString().padLeft(2, '0'),
                        style: appearance.text(
                            size: 13,
                            weight: FontWeight.w600,
                            color: p.muted)),
              ),
              const SizedBox(width: 6),
              Cover(song.thumbnail, size: 46, radius: 10),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: appearance.text(
                            size: 15,
                            weight: FontWeight.w700,
                            color: active ? accent : p.text)),
                    const SizedBox(height: 2),
                    Text(song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: appearance.text(size: 13, color: p.muted)),
                  ],
                ),
              ),
              if (song.duration > Duration.zero) ...[
                const SizedBox(width: 8),
                Text(fmtClock(song.duration),
                    style: appearance.text(size: 12.5, color: p.muted)),
              ],
              PopupMenuButton<String>(
                color: p.groupAlt,
                padding: EdgeInsets.zero,
                icon: Icon(Icons.more_vert_rounded, color: p.muted, size: 22),
                onSelected: (v) {
                  if (v == 'play') audioHandler.playAt(index);
                  if (v == 'remove') audioHandler.removeFromQueue(index);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                      value: 'play',
                      child: Text('Putar sekarang',
                          style: appearance.text(size: 14, color: p.text))),
                  PopupMenuItem(
                      value: 'remove',
                      enabled: !active,
                      child: Text('Hapus dari antrean',
                          style: appearance.text(size: 14, color: p.text))),
                ],
              ),
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(2, 8, 10, 8),
                  child:
                      Icon(Icons.drag_handle_rounded, color: p.muted, size: 24),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
