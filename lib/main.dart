import 'dart:async';
import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'alarm_watcher.dart';
import 'app_settings.dart';
import 'appearance.dart';
import 'battery_service.dart';
import 'crumb.dart';
import 'splash_gate.dart';

Future<void> main() async {
  // Error Dart yang lolos (jaringan putus, sumber audio ditolak, dll)
  // hanya dicatat; jangan sampai menjatuhkan aplikasi.
  FlutterError.onError = (details) {
    debugPrint('FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Uncaught: $error');
    return true;
  };
  await runZonedGuarded(_boot, (e, s) => debugPrint('Zone: $e'));
}

Future<void> _boot() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Crumb.init();
  await appearance.load();
  await settings.load();
  startAlarmWatcher();
  await BatteryService.instance.init();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const WorkfloowApp());
}

/// 1.0 = ukuran lama. Makin kecil angkanya, makin kecil tampilannya.
const uiScale = 0.87;

class WorkfloowApp extends StatelessWidget {
  const WorkfloowApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([appearance, settings]),
      builder: (context, _) => MaterialApp(
        title: 'Workfloow',
        debugShowCheckedModeBanner: false,
        theme: appearance.themeData(),
        builder: (context, child) {
          const scales = [1.0, 0.9, 1.1, 1.25];
          final mq = MediaQuery.of(context);
          // Seluruh tampilan diperkecil seragam supaya ukurannya pas. Layar
          // "dibesarkan" secara logis lalu digambar mengecil ke ukuran asli.
          const k = uiScale;
          return FittedBox(
            child: SizedBox(
              width: mq.size.width / k,
              height: mq.size.height / k,
              child: MediaQuery(
                data: mq.copyWith(
                  size: mq.size / k,
                  devicePixelRatio: mq.devicePixelRatio * k,
                  padding: mq.padding / k,
                  viewPadding: mq.viewPadding / k,
                  viewInsets: mq.viewInsets / k,
                  textScaler: TextScaler.linear(scales[settings.i('d_scale')]),
                ),
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          );
        },
        home: const SplashGate(),
      ),
    );
  }
}
