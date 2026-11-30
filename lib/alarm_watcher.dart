import 'dart:async';
import 'app_settings.dart';
import 'appearance.dart';
import 'audio_handler.dart';
import 'store.dart';

/// Pemeriksa alarm pemutaran. Berjalan selama proses aplikasi hidup
/// (termasuk saat musik diputar di latar belakang); belum membangunkan
/// aplikasi yang sudah ditutup sepenuhnya.
String? _lastFired;
Timer? _watcher;

void startAlarmWatcher() {
  _watcher?.cancel();
  _watcher = Timer.periodic(const Duration(seconds: 20), (_) => _tick());
}

void _tick() {
  try {
    final hm = fmtTimeOfDay(DateTime.now());
    if (_lastFired != null && _lastFired != hm) _lastFired = null;
    if (_lastFired == hm) return;
    for (final a in settings.alarms) {
      final parts = a.split(',');
      if (parts.length == 2 && parts[0] == hm && parts[1] == '1') {
        _lastFired = hm;
        final liked = Store.liked.value;
        if (liked.isEmpty) return;
        audioHandler.playSong(liked.first, context: liked);
        return;
      }
    }
  } catch (_) {
    // audioHandler belum siap atau data alarm rusak: abaikan
  }
}
