import 'package:flutter/material.dart';
import 'app_settings.dart';
import 'appearance.dart';
import 'appearance_screen.dart';
import 'battery_service.dart';
import 'display_sections.dart';
import 'sound_effects_screen.dart';
import 'equalizer_service.dart';

/// Layar "Pemutar dan audio": kualitas, efek audio, timer tidur, alarm,
/// antrean, dan pengaturan pemutaran lainnya.
class AudioSettingsScreen extends StatelessWidget {
  const AudioSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([appearance, settings]),
      builder: (context, _) {
        final p = appearance.palette(context);
        final mq = MediaQuery.of(context);
        return Scaffold(
          backgroundColor: p.bg,
          body: ListView(
            padding: EdgeInsets.fromLTRB(
                16, mq.padding.top + 8, 16, mq.padding.bottom + 32),
            children: [
              const SettingTopBar('Pemutar dan audio'),
              SettingGroup(title: 'Pemutaran', children: [
                choiceRow(context, Icons.graphic_eq_rounded, 'a_quality',
                    'Kualitas audio',
                    stacked: true),
                swRow(Icons.data_saver_on_rounded, 'a_dataSaver', 'Mode hemat data',
                    desc:
                        'Memutar dengan kualitas audio rendah, tanpa sampul bergerak, dan tanpa unduhan sampul di latar. Lagu yang kamu unduh tetap memakai kualitas pilihanmu.'),
                swRow(Icons.compare_arrows_rounded, 'a_crossfade', 'Crossfade'),
                sliderRow(context, Icons.history_rounded, 'a_history',
                    'Durasi riwayat',
                    min: 1, max: 100, step: 1),
                swRow(Icons.fast_forward_rounded, 'a_skipSilence',
                    'Lewati keheningan'),
                swRow(Icons.skip_next_rounded, 'a_skipSilenceInstant',
                    'Lewati keheningan seketika',
                    desc:
                        'Langsung melompati bagian hening alih-alih mempercepat pemutaran',
                    enabled: settings.b('a_skipSilence')),
                swRow(Icons.volume_up_rounded, 'a_normalize', 'Normalisasi audio'),
                choiceRow(context, Icons.volume_up_rounded, 'a_loudness',
                    'Tingkat kelantangan',
                    stacked: true),
                swRow(Icons.graphic_eq_rounded, 'a_offload', 'Aktifkan audio offload',
                    desc:
                        'Menggunakan jalur audio offload perangkat keras untuk pemutaran. Menonaktifkan ini dapat meningkatkan penggunaan baterai, tetapi dapat membantu jika mengalami masalah pemutaran atau pemrosesan audio'),
                swRow(Icons.graphic_eq_rounded, 'a_varispeed', 'Aktifkan varispeed',
                    desc:
                        'Kaitkan nada dengan kecepatan pemutaran, menghasilkan efek percepatan dan perlambatan ala kaset'),
                swRow(Icons.speed_rounded, 'a_hwProcessing',
                    'Gunakan pemrosesan audio perangkat keras',
                    desc:
                        'Gunakan AudioTrack Android untuk mengubah kecepatan/nada, bukan pemrosesan perangkat lunak. Lebih andal untuk nilai nada yang ekstrem'),
                swRow(Icons.arrow_forward_rounded, 'a_progressiveSkip',
                    'Lompatan progresif',
                    desc: 'Saat aktif, setiap geseran posisi menambah 5 detik'),
              ]),
              SettingGroup(title: 'Efek audio', children: [
                SettingRow(
                  icon: Icons.equalizer_rounded,
                  title: 'Efek suara',
                  desc: EqualizerService.instance.enabled
                      ? 'Equalizer aktif. Bass boost, surround, reverb, dan profil'
                      : 'Equalizer, bass boost, surround, reverb, dan profil efek suara',
                  trailing: Icon(Icons.chevron_right_rounded, color: p.muted),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const SoundEffectsScreen())),
                ),
              ]),
              SettingGroup(title: 'Timer tidur', children: [
                swRow(Icons.schedule_rounded, 'a_autoSleep',
                    'Aktifkan timer tidur otomatis'),
                swRow(Icons.event_repeat_rounded, 'a_sleepRepeat', 'Ulangi'),
                swRow(Icons.more_time_rounded, 'a_stopAtSongEnd',
                    'Berhenti di akhir lagu saat ini'),
                swRow(Icons.hourglass_bottom_rounded, 'a_sleepFade', 'Memudar'),
              ]),
              SettingGroup(title: 'Alarm', children: _alarmRows(context, p)),
              SettingGroup(title: 'Antrean', children: [
                swRow(Icons.format_list_bulleted_rounded, 'a_persistQueue',
                    'Antrean persisten'),
                swRow(Icons.playlist_add_rounded, 'a_autoLoadMore',
                    'Muat lagu lain otomatis'),
                swRow(Icons.radio_rounded, 'a_autoRadio', 'Antrean radio otomatis',
                    desc:
                        'Otomatis buat antrean radio saat memutar lagu dari pencarian atau beranda'),
                apRow(Icons.skip_next_rounded, 'Putar otomatis', appearance.autoNext,
                    (v) => appearance.autoNext = v),
                swRow(Icons.repeat_rounded, 'a_autoNoRepeat',
                    'Putar otomatis tanpa lagu berulang'),
                swRow(Icons.repeat_rounded, 'a_noLoadOnRepeatAll',
                    'Nonaktifkan muat otomatis saat ulangi semua'),
                swRow(Icons.download_rounded, 'a_autoDownloadLike',
                    'Unduh otomatis saat disukai'),
                swRow(Icons.layers_rounded, 'a_similar', 'Aktifkan konten serupa'),
                swRow(Icons.shuffle_rounded, 'a_persistShuffle', 'Acak persisten',
                    desc:
                        'Pertahankan acak yang sedang aktif saat memulai lagu atau playlist baru'),
                swRow(Icons.shuffle_rounded, 'a_rememberModes',
                    'Ingat status acak dan ulang'),
                swRow(Icons.shuffle_rounded, 'a_shuffleFirst',
                    'Acak playlist atau album terlebih dahulu',
                    desc:
                        'Saat mengacak, putar semua lagu dari playlist atau album saat ini sebelum beralih ke konten serupa'),
                swRow(Icons.format_list_bulleted_rounded, 'a_noDupQueue',
                    'Cegah lagu yang sama di antrean',
                    desc:
                        'Saat menambahkan lagu yang sudah ada di antrean, lagu tersebut akan dipindahkan dari posisi sebelumnya daripada ditambahkan lagi'),
                swRow(Icons.skip_next_rounded, 'a_skipOnError',
                    'Lewati otomatis jika terjadi kesalahan'),
              ]),
              SettingGroup(title: 'Lainnya', children: [
                swRow(Icons.stop_circle_outlined, 'a_stopOnClose',
                    'Hentikan musik saat aplikasi ditutup'),
                swRow(Icons.volume_off_rounded, 'a_pauseOnMute',
                    'Jeda musik saat media dibisukan'),
                swRow(Icons.bluetooth_rounded, 'a_resumeBt',
                    'Lanjutkan saat Bluetooth tersambung'),
                apRow(Icons.chat_outlined, 'Lirik kecil di pemutar',
                    appearance.lyricSnippet, (v) => appearance.lyricSnippet = v),
                swRow(Icons.play_arrow_rounded, 'a_playInGames',
                    'Tetap putar saat bermain game'),
                swRow(Icons.stay_current_portrait_rounded, 'a_keepScreenOn',
                    'Jaga layar tetap menyala saat pemutar dibuka'),
                swRow(Icons.animation_rounded, 'a_animCover', 'Sampul animasi',
                    desc:
                        'Video pendek tanpa suara diputar berulang di atas sampul pada pemutar penuh jika tersedia. Data dan baterai tambahan akan terpakai.'),
                swRow(Icons.animation_rounded, 'a_spotifyCover',
                    'Sampul animasi dari Spotify',
                    desc: 'Hubungkan Spotify di tab Kamu', enabled: false),
                swRow(Icons.slow_motion_video_rounded, 'a_videoMode', 'Mode video'),
                swRow(Icons.slow_motion_video_rounded, 'a_autoVideo',
                    'Putar video otomatis dari hasil Video'),
              ]),
            ],
          ),
        );
      },
    );
  }

  // ---- alarm ----

  List<Widget> _alarmRows(BuildContext context, AppPalette p) {
    final rows = <Widget>[
      SettingRow(
        icon: Icons.add_circle_outline_rounded,
        title: 'Tambah alarm',
        desc: 'Memutar lagu Disukai pada jam yang dipilih, setiap hari',
        trailing: Icon(Icons.chevron_right_rounded, color: p.muted),
        onTap: () => _addAlarm(context),
      ),
    ];
    final list = settings.alarms;
    if (list.isEmpty) {
      rows.add(const SettingRow(
        icon: Icons.nightlight_round,
        title: 'Belum ada alarm. Tambahkan satu untuk mulai menjadwalkan playlist',
      ));
    } else {
      for (var i = 0; i < list.length; i++) {
        final parts = list[i].split(',');
        final time = parts.first;
        final on = parts.length > 1 && parts[1] == '1';
        rows.add(SettingRow(
          icon: Icons.alarm_rounded,
          title: time,
          desc: 'Setiap hari',
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            PillSwitch(
              value: on,
              onChanged: (v) {
                final next = List<String>.from(settings.alarms);
                next[i] = '$time,${v ? 1 : 0}';
                settings.setAlarms(next);
              },
            ),
            IconButton(
              onPressed: () {
                final next = List<String>.from(settings.alarms)..removeAt(i);
                settings.setAlarms(next);
              },
              icon: Icon(Icons.delete_outline_rounded, color: p.muted),
            ),
          ]),
        ));
      }
    }
    rows.add(ValueListenableBuilder<bool?>(
      valueListenable: BatteryService.instance.unrestricted,
      builder: (context, ok, _) => SettingRow(
        icon: ok == true
            ? Icons.battery_charging_full_rounded
            : Icons.warning_amber_rounded,
        title: 'Optimalisasi baterai',
        desc: ok == true
            ? 'Tanpa batasan: alarm dan musik tetap berjalan di latar belakang'
            : 'Dibatasi sistem. Ketuk untuk mengizinkan tanpa batasan baterai agar alarm dan musik tidak dimatikan',
        trailing: ok == true
            ? Icon(Icons.check_circle_rounded, color: appearance.accent)
            : Icon(Icons.chevron_right_rounded, color: p.muted),
        onTap: () => requestBatteryPermission(context, p),
      ),
    ));
    rows.add(SettingRow(
      icon: Icons.rocket_launch_outlined,
      title: 'Mulai otomatis dan latar belakang',
      desc:
          'Beberapa HP (Xiaomi, Oppo, Vivo, Huawei, Samsung, dll) punya izin tambahan di manajer aplikasi bawaan',
      trailing: Icon(Icons.chevron_right_rounded, color: p.muted),
      onTap: () => BatteryService.instance.openAutostart(),
    ));
    return rows;
  }

  Future<void> _addAlarm(BuildContext context) async {
    final t = await showTimePicker(
        context: context, initialTime: const TimeOfDay(hour: 7, minute: 0));
    if (t == null) return;
    final hm =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final next = List<String>.from(settings.alarms)..add('$hm,1');
    next.sort();
    settings.setAlarms(next);
  }
}

int _batteryTries = 0;

/// Minta izin tanpa batasan baterai. Ketukan pertama membuka dialog sistem.
/// Kalau setelah kembali statusnya masih dibatasi (sebagian HP menolak
/// dialog langsung), ketukan berikutnya menampilkan panduan manual.
Future<void> requestBatteryPermission(BuildContext context, AppPalette p) async {
  final svc = BatteryService.instance;
  if (await svc.refresh()) return;
  if (!context.mounted) return;
  if (_batteryTries == 0) {
    _batteryTries++;
    await svc.request();
    return;
  }
  final manual = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: p.groupAlt,
      title: Text('Belum diizinkan',
          style: appearance.text(
              size: 18, weight: FontWeight.w700, color: p.text)),
      content: Text(
          'Buka pengaturan aplikasi, pilih Baterai, lalu pilih "Tanpa batasan" (di beberapa HP namanya "Tidak dibatasi" atau "Izinkan aktivitas latar belakang").',
          style: appearance.text(size: 14, color: p.muted, height: 1.4)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text('Nanti', style: appearance.text(size: 14, color: p.muted)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text('Buka pengaturan',
              style: appearance.text(
                  size: 14,
                  weight: FontWeight.w700,
                  color: appearance.accent)),
        ),
      ],
    ),
  );
  if (manual == true) await svc.openAppSettings();
}
