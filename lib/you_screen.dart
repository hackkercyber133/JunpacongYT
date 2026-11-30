import 'package:flutter/material.dart';
import 'app_settings.dart';
import 'appearance_screen.dart';
import 'audio_settings_screen.dart';
import 'library_screen.dart';
import 'theme.dart';

class YouScreen extends StatelessWidget {
  final VoidCallback onAbout;
  const YouScreen({super.key, required this.onAbout});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => _body(context, top),
    );
  }

  Widget _body(BuildContext context, double top) {
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.fromLTRB(20, top + 36, 20, 200),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 22),
            child: Text('Kamu',
                style: TextStyle(
                    fontSize: 44,
                    fontWeight: FontWeight.w700,
                    color: C.text,
                    letterSpacing: -0.8)),
          ),
          _group([
            _Item(Icons.palette_rounded, 'Tampilan', () {
              Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const AppearanceSettingsScreen(),
              ));
            }),
            _Item(Icons.graphic_eq_rounded, 'Pemutar dan audio', () {
              Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const AudioSettingsScreen(),
              ));
            }),
            _Item(Icons.history_rounded, 'Riwayat', () {
              Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => SongListPage(
                  title: 'Riwayat',
                  source: recentSource,
                  empty: 'Belum ada riwayat putar.',
                ),
              ));
            }),
            if (settings.b('d_plLiked'))
            _Item(Icons.favorite_rounded, 'Disukai', () {
              Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => SongListPage(
                  title: 'Disukai',
                  source: likedSource,
                  empty:
                      'Belum ada lagu yang disukai.\nKetuk ikon hati di pemutar.',
                ),
              ));
            }),
          ]),
          const SizedBox(height: 22),
          _group([
            _Item(Icons.info_rounded, 'Tentang', onAbout),
          ]),
        ],
      ),
    );
  }

  Widget _group(List<_Item> items) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: ColoredBox(
        color: C.card,
        child: Column(children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Divider(),
              ),
            InkWell(
              onTap: items[i].onTap,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
                child: Row(children: [
                  Icon(items[i].icon, color: C.text, size: 30),
                  const SizedBox(width: 22),
                  Expanded(
                    child: Text(items[i].title,
                        style: const TextStyle(fontSize: 21, color: C.text)),
                  ),
                  const Icon(Icons.chevron_right_rounded,
                      color: C.muted, size: 28),
                ]),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

class _Item {
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  const _Item(this.icon, this.title, this.onTap);
}
