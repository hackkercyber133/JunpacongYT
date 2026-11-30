import 'package:shared_preferences/shared_preferences.dart';

/// Jejak tahap terakhir yang dijalankan app. Kalau app tertutup mendadak
/// (crash native yang tidak bisa ditangkap Dart), pada peluncuran berikutnya
/// tahap terakhir itu ditampilkan supaya penyebabnya bisa dilacak.
class Crumb {
  static String last = '';

  /// Tahap terakhir dari sesi sebelumnya kalau sesi itu berhenti mendadak.
  static String? previousCrash;

  static SharedPreferences? _p;

  static Future<void> init() async {
    try {
      final p = await SharedPreferences.getInstance();
      _p = p;
      final wasRunning = p.getBool('crumb_running') ?? false;
      final stage = p.getString('crumb_last') ?? '';
      if (wasRunning && stage.isNotEmpty) previousCrash = stage;
      await p.setBool('crumb_running', true);
      await p.setString('crumb_last', '');
    } catch (_) {}
  }

  static void mark(String stage) {
    last = stage;
    try {
      _p?.setString('crumb_last', stage);
    } catch (_) {}
  }

  /// Dipanggil saat app ke latar belakang / kembali ke depan.
  static void foreground(bool fg) {
    try {
      _p?.setBool('crumb_running', fg);
    } catch (_) {}
  }

  static void consumePrevious() => previousCrash = null;
}
