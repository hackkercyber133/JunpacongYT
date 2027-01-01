package com.mady.junpacong

import android.Manifest
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Android 13+: tanpa izin ini notifikasi pemutar (yang menjaga
        // service audio tetap hidup) tidak boleh tampil.
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mady.junpacong/rec")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> startRec(result)
                    "stop" -> {
                        RecorderService.instance?.finish()
                        stopService(Intent(this, RecorderService::class.java))
                        result.success(RecorderService.lastPath)
                        RecorderService.lastPath = null
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mady.junpacong/fx")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "livefx" -> {
                        com.ryanheise.just_audio.EightDProcessor.mode =
                            call.arguments as? Int ?: 0
                        result.success(true)
                    }
                    "boost" -> {
                        val pct = (call.arguments as? Int ?: 100).coerceIn(100, 200)
                        com.ryanheise.just_audio.EightDProcessor.boost = pct / 100f
                        result.success(true)
                    }
                    "levels" -> result.success(
                        com.ryanheise.just_audio.LevelTap.read(
                            call.argument<Boolean>("playing") ?: false,
                            call.argument<Double>("speed") ?: 1.0
                        )
                    )
                    "keepScreen" -> {
                        val flag = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments as? Boolean == true) window.addFlags(flag)
                        else window.clearFlags(flag)
                        result.success(true)
                    }
                    "attach" -> result.success(
                        FxEngine.attach(applicationContext, call.argument<Int>("session") ?: 0)
                    )
                    "apply" -> result.success(FxEngine.apply(call.arguments as? Map<*, *> ?: emptyMap<String, Any>()))
                    "eqInfo" -> result.success(FxEngine.eqInfo())
                    "eqApply" -> result.success(FxEngine.eqApply(call.arguments as? Map<*, *> ?: emptyMap<String, Any>()))
                    "route" -> result.success(FxEngine.route())
                    "effects" -> result.success(FxEngine.effectList())
                    "render8d" -> {
                        val src = call.argument<String>("src") ?: ""
                        val out = call.argument<String>("out") ?: ""
                        val period = call.argument<Double>("period") ?: 8.0
                        EightD.render(src, out, period) { ok, msg ->
                            runOnUiThread {
                                try {
                                    result.success(mapOf("ok" to ok, "msg" to msg))
                                } catch (_: Exception) {
                                }
                            }
                        }
                    }
                    "cancel8d" -> { EightD.cancel(); result.success(true) }
                    "release" -> { FxEngine.releaseAll(); result.success(true) }
                    "systemEq" -> result.success(openSystemEq(call.argument<Int>("session") ?: 0))
                    "openBluetooth" -> result.success(
                        tryStart(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                    )
                    else -> result.notImplemented()
                }
            }
        val island = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mady.junpacong/island")
        val appCtx = applicationContext
        IslandOverlay.sender = { name, args -> island.invokeMethod(name, args) }
        island.setMethodCallHandler { call, result ->
            @Suppress("UNCHECKED_CAST")
            fun arg(k: String): Map<*, *>? = call.argument<Map<*, *>>(k)
            when (call.method) {
                "canDraw" -> result.success(IslandOverlay.canDraw(appCtx))
                "requestPermission" -> result.success(IslandOverlay.requestPermission(appCtx))
                "show" -> result.success(
                    IslandOverlay.show(appCtx, arg("cfg"), arg("state"), call.argument<Boolean>("demo") ?: false)
                )
                "config" -> { IslandOverlay.config(arg("cfg")); result.success(true) }
                "state" -> { IslandOverlay.state(arg("state")); result.success(true) }
                "tick" -> {
                    IslandOverlay.tick(
                        (call.argument<Number>("pos") ?: 0).toLong(),
                        (call.argument<Number>("dur") ?: 0).toLong(),
                        call.argument<String>("lyric") ?: ""
                    )
                    result.success(true)
                }
                "hide" -> { IslandOverlay.hide(); result.success(true) }
                "fitCamera" -> result.success(
                    IslandOverlay.fitCamera(appCtx, call.argument<Int>("scale") ?: 100)
                )
                "micGranted" -> result.success(
                    Build.VERSION.SDK_INT < 23 ||
                        checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                        PackageManager.PERMISSION_GRANTED
                )
                "requestMic" -> {
                    if (Build.VERSION.SDK_INT >= 23) {
                        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 1002)
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mady.junpacong/battery")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isUnrestricted" -> result.success(isUnrestricted())
                    "request" -> result.success(requestUnrestricted())
                    "openAppSettings" -> result.success(openAppDetails())
                    "openBatterySettings" -> result.success(openBatteryList())
                    "openAutostart" -> result.success(openAutostart())
                    "manufacturer" -> result.success(Build.MANUFACTURER.lowercase())
                    else -> result.notImplemented()
                }
            }
    }

    /// Ekualiser Android bawaan perangkat (kalau ada), terikat ke sesi audio.
    private fun openSystemEq(session: Int): Boolean {
        return try {
            val i = Intent(android.media.audiofx.AudioEffect.ACTION_DISPLAY_AUDIO_EFFECT_CONTROL_PANEL)
            i.putExtra(android.media.audiofx.AudioEffect.EXTRA_PACKAGE_NAME, packageName)
            i.putExtra(android.media.audiofx.AudioEffect.EXTRA_AUDIO_SESSION, session)
            i.putExtra(
                android.media.audiofx.AudioEffect.EXTRA_CONTENT_TYPE,
                android.media.audiofx.AudioEffect.CONTENT_TYPE_MUSIC
            )
            startActivityForResult(i, 1003)
            true
        } catch (e: Exception) {
            false
        }
    }

    // Di bawah Android 6 tidak ada Doze / optimalisasi baterai: dianggap bebas.
    private fun isUnrestricted(): Boolean {
        if (Build.VERSION.SDK_INT < 23) return true
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    private fun tryStart(intent: Intent): Boolean {
        return try {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun openAppDetails(): Boolean =
        tryStart(
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:$packageName"))
        )

    private fun openBatteryList(): Boolean {
        if (Build.VERSION.SDK_INT >= 23 &&
            tryStart(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
        ) return true
        return openAppDetails()
    }

    /// Minta "Tanpa batasan": dialog sistem dulu, lalu daftar optimalisasi
    /// baterai, lalu halaman info aplikasi (urutan cadangan untuk HP yang
    /// memblokir dialog langsung).
    private fun requestUnrestricted(): Boolean {
        if (Build.VERSION.SDK_INT < 23) return true
        if (isUnrestricted()) return true
        val direct = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
            Uri.parse("package:$packageName"))
        if (tryStart(direct)) return true
        return openBatteryList()
    }

    /// Halaman "mulai otomatis" / manajer aplikasi milik pabrikan (Xiaomi,
    /// Oppo, Vivo, Huawei, Samsung, dll). Nama komponen berbeda per versi
    /// ROM, jadi semuanya dicoba dan yang gagal dilewati.
    private fun openAutostart(): Boolean {
        val candidates = listOf(
            "com.miui.securitycenter" to "com.miui.permcenter.autostart.AutoStartManagementActivity",
            "com.coloros.safecenter" to "com.coloros.safecenter.permission.startup.StartupAppListActivity",
            "com.coloros.safecenter" to "com.coloros.safecenter.startupapp.StartupAppListActivity",
            "com.oppo.safe" to "com.oppo.safe.permission.startup.StartupAppListActivity",
            "com.coloros.oppoguardelf" to "com.coloros.powermanager.fuelgaue.PowerUsageModelActivity",
            "com.vivo.permissionmanager" to "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
            "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity",
            "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager",
            "com.huawei.systemmanager" to "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
            "com.huawei.systemmanager" to "com.huawei.systemmanager.optimize.process.ProtectActivity",
            "com.samsung.android.lool" to "com.samsung.android.sm.ui.battery.BatteryActivity",
            "com.samsung.android.sm_cn" to "com.samsung.android.sm.ui.battery.BatteryActivity",
            "com.transsion.phonemaster" to "com.itel.autobootmanager.activity.AutoBootMgrActivity",
            "com.asus.mobilemanager" to "com.asus.mobilemanager.autostart.AutoStartActivity",
            "com.letv.android.letvsafe" to "com.letv.android.letvsafe.AutobootManageActivity",
            "com.hihonor.systemmanager" to "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
            "com.meizu.safe" to "com.meizu.safe.security.SHOW_APPSEC",
        )
        for ((pkg, cls) in candidates) {
            val i = Intent().setComponent(ComponentName(pkg, cls))
            if (tryStart(i)) return true
        }
        return openAppDetails()
    }

    private var recResult: MethodChannel.Result? = null

    private fun startRec(result: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO)
            != PackageManager.PERMISSION_GRANTED) {
            // Izin pertama kali: setelah diizinkan, tekan rekam sekali lagi.
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 1005)
            result.success(false)
            return
        }
        recResult?.success(false)
        recResult = result
        val mgr = getSystemService(android.media.projection.MediaProjectionManager::class.java)
        startActivityForResult(mgr.createScreenCaptureIntent(), 1004)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 1004) return
        val reply = recResult ?: return
        recResult = null
        if (resultCode != RESULT_OK || data == null) {
            reply.success(false)
            return
        }
        RecorderService.onStarted = { reply.success(it) }
        val i = Intent(this, RecorderService::class.java)
            .putExtra("code", resultCode).putExtra("data", data)
        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
    }
}
