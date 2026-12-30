import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Izin "Tanpa batasan baterai" (pengecualian Doze / optimalisasi baterai).
/// Berlaku di semua versi Android: di bawah Android 6 otomatis dianggap
/// bebas, dari Android 6 ke atas lewat dialog sistem dengan cadangan
/// halaman pengaturan baterai dan info aplikasi.
class BatteryService with WidgetsBindingObserver {
  BatteryService._();
  static final instance = BatteryService._();

  static const _ch = MethodChannel('com.mady.junpacong/battery');

  /// null = belum diketahui. true = tanpa batasan.
  final unrestricted = ValueNotifier<bool?>(null);
  String manufacturer = '';

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    await refresh();
    try {
      manufacturer = await _ch.invokeMethod<String>('manufacturer') ?? '';
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Pulang dari layar pengaturan sistem: cek ulang statusnya.
    if (state == AppLifecycleState.resumed) refresh();
  }

  Future<bool> refresh() async {
    try {
      final v = await _ch.invokeMethod<bool>('isUnrestricted') ?? false;
      unrestricted.value = v;
      return v;
    } catch (_) {
      // bukan Android / channel tidak ada: jangan ganggu pengguna
      unrestricted.value = true;
      return true;
    }
  }

  Future<void> request() async {
    try {
      await _ch.invokeMethod<bool>('request');
    } catch (_) {}
    await refresh();
  }

  Future<void> openBatterySettings() async {
    try {
      await _ch.invokeMethod<bool>('openBatterySettings');
    } catch (_) {}
  }

  Future<void> openAppSettings() async {
    try {
      await _ch.invokeMethod<bool>('openAppSettings');
    } catch (_) {}
  }

  Future<void> openAutostart() async {
    try {
      await _ch.invokeMethod<bool>('openAutostart');
    } catch (_) {}
  }
}
