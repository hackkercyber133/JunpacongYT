import 'dart:io';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';

/// Rekam layar pemutar: bar HP disembunyikan selama merekam.
class ScreenRec {
  static const _ch = MethodChannel('com.mady.junpacong/rec');
  static bool on = false;

  static Future<bool> start() async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    try {
      on = await _ch.invokeMethod<bool>('start') ?? false;
    } catch (_) {
      on = false;
    }
    if (!on) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    return on;
  }

  /// Berhenti dan simpan ke galeri. Mengembalikan pesan untuk pengguna.
  static Future<String> stop() async {
    on = false;
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    try {
      final path = await _ch.invokeMethod<String>('stop');
      if (path == null) return 'Rekaman gagal disimpan.';
      await Gal.putVideo(path);
      await File(path).delete();
      return 'Rekaman tersimpan di galeri.';
    } catch (_) {
      return 'Rekaman gagal disimpan.';
    }
  }
}
