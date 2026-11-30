import 'package:flutter/material.dart';
import 'app_settings.dart';
import 'appearance.dart';
import 'appearance_screen.dart';
import 'island_screen.dart';

// ---------------------------------------------------------------------------
// Pembantu baris pengaturan (dipakai layar Tampilan dan Pemutar dan audio)
// ---------------------------------------------------------------------------

/// Baris dengan saklar yang terhubung ke [settings].
Widget swRow(
  IconData icon,
  String key,
  String title, {
  String? desc,
  bool enabled = true,
}) {
  final row = SettingRow(
    icon: icon,
    title: title,
    desc: desc,
    trailing: PillSwitch(
      value: settings.b(key),
      onChanged: (v) => settings.set(key, v),
    ),
    onTap: () => settings.set(key, !settings.b(key)),
  );
  return enabled ? row : Opacity(opacity: 0.45, child: IgnorePointer(child: row));
}

/// Baris dengan saklar yang terhubung ke [appearance] (nilai lama).
Widget apRow(
  IconData icon,
  String title,
  bool value,
  void Function(bool) onChanged, {
  String? desc,
}) {
  return SettingRow(
    icon: icon,
    title: title,
    desc: desc,
    trailing: PillSwitch(
      value: value,
      onChanged: (v) => appearance.update(() => onChanged(v)),
    ),
    onTap: () => appearance.update(() => onChanged(!value)),
  );
}

/// Baris pilihan: nilai di kanan, atau (stacked) di bawah judul + panah.
Widget choiceRow(
  BuildContext context,
  IconData icon,
  String key,
  String title, {
  bool stacked = false,
}) {
  final p = appearance.palette(context);
  final cur = settings.label(key);
  return SettingRow(
    icon: icon,
    title: title,
    desc: stacked ? cur : null,
    trailing: stacked
        ? Icon(Icons.chevron_right_rounded, color: p.muted)
        : Text(cur, style: appearance.text(size: 13.5, color: p.muted)),
    onTap: () => pickChoice(context, title, key),
  );
}

Future<void> pickChoice(BuildContext context, String title, String key) async {
  final p = appearance.palette(context);
  final opts = settingChoices[key]!;
  final cur = settings.i(key);
  final r = await showDialog<int>(
    context: context,
    builder: (ctx) => SimpleDialog(
      backgroundColor: p.groupAlt,
      title: Text(title,
          style: appearance.text(
              size: 18, weight: FontWeight.w700, color: p.text)),
      children: [
        for (var i = 0; i < opts.length; i++)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, i),
            child: Row(children: [
              Expanded(
                child: Text(opts[i],
                    style: appearance.text(
                        size: 15.5,
                        weight: i == cur ? FontWeight.w700 : FontWeight.w500,
                        color: i == cur ? appearance.accent : p.text)),
              ),
              if (i == cur)
                Icon(Icons.check_rounded, color: appearance.accent, size: 22),
            ]),
          ),
      ],
    ),
  );
  if (r != null) settings.set(key, r);
}

/// Baris slider bilangan bulat yang terhubung ke [settings].
Widget sliderRow(
  BuildContext context,
  IconData icon,
  String key,
  String title, {
  required int min,
  required int max,
  int step = 1,
  String Function(int)? fmt,
}) {
  final p = appearance.palette(context);
  final v = settings.i(key).clamp(min, max).toInt();
  return Padding(
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
    child: Column(children: [
      Row(children: [
        Icon(icon, color: p.text, size: 24),
        const SizedBox(width: 16),
        Expanded(
          child: Text(title,
              style: appearance.text(
                  size: 16, weight: FontWeight.w600, color: p.text)),
        ),
        Text(fmt == null ? '$v' : fmt(v),
            style: appearance.text(size: 13.5, color: p.muted)),
      ]),
      SliderTheme(
        data: SliderTheme.of(context).copyWith(
          activeTrackColor: appearance.accent,
          inactiveTrackColor: p.text.withAlpha(40),
          thumbColor: appearance.accent,
          overlayColor: appearance.accent.withAlpha(30),
        ),
        child: Slider(
          value: v.toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: (max - min) ~/ step,
          onChanged: (d) => settings.set(key, d.round()),
        ),
      ),
    ]),
  );
}

// ---------------------------------------------------------------------------
// Isi layar Tampilan
// ---------------------------------------------------------------------------

List<Widget> displaySections(BuildContext context, AppPalette p) {
  void openTheme() => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const ThemeColorScreen()));

  final colorName =
      (appearance.presetIndex >= 0 && appearance.presetIndex < accentPresets.length)
          ? accentPresets[appearance.presetIndex].name
          : 'Kustom';

  return [
    SettingGroup(title: 'Tema', children: [
      choiceRow(context, Icons.palette_outlined, 'd_viewStyle', 'Gaya tampilan'),
      choiceRow(context, Icons.grid_view_rounded, 'd_iconStyle', 'Gaya ikon'),
      swRow(Icons.call_to_action_outlined, 'd_shrinkNav',
          'Ciutkan bilah navigasi saat menggulir'),
      swRow(Icons.graphic_eq_rounded, 'd_iosAnim', 'Animasi ala iOS'),
      swRow(Icons.local_fire_department_outlined, 'd_streak', 'Streak di Beranda'),
      swRow(Icons.speed_rounded, 'd_highRefresh', 'Aktifkan refresh rate tinggi'),
      swRow(Icons.fit_screen_outlined, 'd_landscape', 'Skala landscape'),
      SettingRow(
        icon: Icons.palette_outlined,
        title: 'Warna',
        trailing: Text(colorName,
            style: appearance.text(size: 13.5, color: p.muted)),
        onTap: openTheme,
      ),
      swRow(Icons.palette_outlined, 'd_dynIcon', 'Warna ikon dinamis',
          desc:
              'Gunakan tema dinamis untuk ikon aplikasi. Saat dimatikan, ikon menggunakan warna polos.'),
      choiceRow(context, Icons.palette_outlined, 'd_appIcon', 'Gaya ikon aplikasi'),
      SettingRow(
        icon: Icons.palette_outlined,
        title: 'Tema',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(themeModeName(appearance.mode),
              style: appearance.text(size: 13.5, color: p.muted)),
          Icon(Icons.chevron_right_rounded, color: p.muted),
        ]),
        onTap: openTheme,
      ),
      SettingRow(
        icon: Icons.smartphone_rounded,
        title: 'Dynamic Island',
        desc: 'Kapsul musik di atas layar saat aplikasi ditinggalkan',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(settings.b('i_on') ? 'Aktif' : 'Mati',
              style: appearance.text(size: 13.5, color: p.muted)),
          Icon(Icons.chevron_right_rounded, color: p.muted),
        ]),
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const IslandScreen())),
      ),
    ]),
    SettingGroup(title: 'Ukuran beranda', children: [
      sliderRow(context, Icons.title_rounded, 'd_hTitle', 'Ukuran judul baris',
          min: 50, max: 130, step: 5, fmt: (v) => '$v%'),
      sliderRow(context, Icons.view_carousel_outlined, 'd_hCard',
          'Ukuran kartu dan sampul',
          min: 50, max: 130, step: 5, fmt: (v) => '$v%'),
      sliderRow(context, Icons.format_list_bulleted_rounded, 'd_hList',
          'Ukuran daftar lagu',
          min: 50, max: 130, step: 5, fmt: (v) => '$v%'),
      SettingRow(
        icon: Icons.restart_alt_rounded,
        title: 'Kembalikan ukuran bawaan',
        desc: 'Judul 80%, kartu 80%, daftar 85%',
        trailing: Icon(Icons.chevron_right_rounded, color: p.muted),
        onTap: () {
          settings.set('d_hTitle', 80);
          settings.set('d_hCard', 80);
          settings.set('d_hList', 85);
        },
      ),
    ]),
    SettingGroup(title: 'Pemutar mini', children: [
      apRow(Icons.linear_scale_rounded, 'Garis progres', appearance.miniProgress,
          (v) => appearance.miniProgress = v,
          desc: 'Garis tipis di tepi atas kapsul'),
      apRow(Icons.favorite_border_rounded, 'Tombol suka', appearance.miniLike,
          (v) => appearance.miniLike = v,
          desc: 'Tampilkan ikon hati di mini-player'),
    ]),
    SettingGroup(title: 'Pemutar', children: [
      swRow(Icons.palette_outlined, 'd_newPlayer', 'Desain pemutar baru'),
      choiceRow(context, Icons.blur_on_rounded, 'd_playerBg', 'Gaya latar pemutar'),
      swRow(Icons.hide_image_outlined, 'd_hideThumb', 'Sembunyikan thumbnail pemutar',
          desc: 'Ganti gambar album dengan logo aplikasi di pemutar'),
      apRow(Icons.crop_rounded, 'Sampul layar penuh', appearance.coverFull,
          (v) => appearance.coverFull = v,
          desc: 'Cover memenuhi bagian atas layar pemutar'),
      swRow(Icons.crop_rounded, 'd_cropCover', 'Pangkas sampul album',
          desc: 'Paksa rasio aspek persegi dengan memangkas thumbnail video'),
      choiceRow(context, Icons.palette_outlined, 'd_playerBtn', 'Warna tombol pemutar'),
      choiceRow(context, Icons.tune_rounded, 'd_sliderStyle', 'Gaya slider pemutar'),
      swRow(Icons.swipe_rounded, 'd_swipeChange', 'Geser untuk ganti lagu'),
      apRow(Icons.volume_up_outlined, 'Bilah volume', appearance.showVolume,
          (v) => appearance.showVolume = v,
          desc: 'Tampilkan pengatur volume di bawah kontrol'),
      apRow(Icons.bluetooth_audio_rounded, 'Ikon Bluetooth',
          appearance.showBluetooth, (v) => appearance.showBluetooth = v,
          desc: 'Pintasan ke pengaturan perangkat keluaran'),
      sliderRow(context, Icons.tune_rounded, 'd_miniSens',
          'Sensitivitas geser mini-player',
          min: 20, max: 100, step: 10, fmt: (v) => '$v%'),
    ]),
    SettingGroup(title: 'Lirik', children: [
      swRow(Icons.chat_outlined, 'd_expLyrics', 'Lirik eksperimental'),
      choiceRow(context, Icons.chat_outlined, 'd_lyricAlign', 'Posisi teks lirik'),
      swRow(Icons.chat_outlined, 'd_blurLines', 'Buramkan baris lain'),
      swRow(Icons.chat_outlined, 'd_followAgent', 'Ikuti posisi agen',
          desc: 'Sejajarkan lirik berdasarkan peran agen (mis. vokal latar)'),
      swRow(Icons.chat_outlined, 'd_tapLyric', 'Ganti lirik saat diketuk'),
      swRow(Icons.chat_outlined, 'd_autoScrollLyric', 'Gulir lirik otomatis'),
      swRow(Icons.chat_outlined, 'd_hideStatusFs',
          'Sembunyikan bilah status pada layar penuh'),
      swRow(Icons.lock_outline_rounded, 'd_lockLyric', 'Lirik di layar kunci',
          desc: 'Muncul saat layar dinyalakan ketika lagu diputar',
          enabled: false),
      apRow(Icons.lyrics_outlined, 'Cuplikan lirik', appearance.lyricSnippet,
          (v) => appearance.lyricSnippet = v,
          desc:
              'Satu baris lirik di atas bilah progres. Butuh server Junpacong; barisnya diperkirakan dari progres lagu.'),
    ]),
    SettingGroup(title: 'Lainnya', children: [
      choiceRow(context, Icons.web_asset_rounded, 'd_startTab', 'Tab awal'),
      choiceRow(context, Icons.folder_open_rounded, 'd_libChip',
          'Ubah chip pustaka bawaan'),
      swRow(Icons.swipe_rounded, 'd_swipeQueue',
          'Geser ke kiri untuk menambahkan lagu ke antrean, atau ke kanan untuk memutarnya berikutnya'),
      swRow(Icons.swipe_rounded, 'd_swipeRemove',
          'Geser untuk menghapus lagu dari playlist'),
      swRow(Icons.web_asset_rounded, 'd_forceBottomNav', 'Paksa bilah navigasi bawah'),
      swRow(Icons.web_asset_rounded, 'd_hideNavLabel',
          'Sembunyikan label bilah navigasi bawah'),
      choiceRow(context, Icons.grid_view_rounded, 'd_grid', 'Ukuran sel grid'),
      choiceRow(context, Icons.grid_view_rounded, 'd_scale', 'Skala tampilan'),
    ]),
    SettingGroup(title: 'Playlist otomatis', children: [
      apRow(Icons.playlist_play_rounded, 'Putar lagu berikutnya', appearance.autoNext,
          (v) => appearance.autoNext = v,
          desc:
              'Lanjut otomatis ke lagu berikutnya di antrean. Kalau mati, pemutaran berhenti di akhir lagu.'),
      swRow(Icons.favorite_rounded, 'd_plLiked', 'Tampilkan playlist Disukai'),
      swRow(Icons.download_done_rounded, 'd_plDownloaded', 'Tampilkan playlist Diunduh'),
      swRow(Icons.trending_up_rounded, 'd_plTop', 'Tampilkan playlist Teratas'),
      swRow(Icons.cloud_done_rounded, 'd_plSaved', 'Tampilkan playlist Tersimpan'),
      swRow(Icons.cloud_upload_rounded, 'd_plUploaded', 'Tampilkan playlist Diunggah'),
    ]),
    SettingGroup(title: 'Setel ulang', children: [
      SettingRow(
        icon: Icons.restart_alt_rounded,
        title: 'Atur ulang tampilan',
        desc: 'Kembalikan semua pengaturan tampilan ke bawaan',
        trailing: Icon(Icons.chevron_right_rounded, color: p.muted),
        onTap: () => confirmResetDisplay(context, p),
      ),
    ]),
  ];
}

Future<void> confirmResetDisplay(BuildContext context, AppPalette p) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: p.groupAlt,
      title: Text('Atur ulang tampilan?',
          style: appearance.text(
              size: 18, weight: FontWeight.w700, color: p.text)),
      content: Text('Semua pengaturan di layar ini kembali ke bawaan.',
          style: appearance.text(size: 14, color: p.muted)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text('Batal', style: appearance.text(size: 14, color: p.muted)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text('Atur ulang',
              style: appearance.text(
                  size: 14,
                  weight: FontWeight.w700,
                  color: appearance.accent)),
        ),
      ],
    ),
  );
  if (ok == true) {
    appearance.resetAll();
    settings.resetPrefix('d_');
  }
}
