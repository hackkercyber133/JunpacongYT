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
  runApp(const JunpacongApp());
}

class JunpacongApp extends StatelessWidget {
  const JunpacongApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([appearance, settings]),
      builder: (context, _) => MaterialApp(
        title: 'Junpacong',
        debugShowCheckedModeBanner: false,
        theme: appearance.themeData(),
        builder: (context, child) {
          const scales = [1.0, 0.9, 1.1, 1.25];
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(
                textScaler: TextScaler.linear(scales[settings.i('d_scale')])),
            child: child ?? const SizedBox.shrink(),
          );
        },
        home: const SplashGate(),
      ),
    );
  }
}
