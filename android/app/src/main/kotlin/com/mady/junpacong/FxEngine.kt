package com.mady.junpacong

import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.audiofx.AudioEffect
import android.media.audiofx.BassBoost
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.media.audiofx.PresetReverb
import android.media.audiofx.Virtualizer
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.util.Log

/// Efek suara bawaan Android (BassBoost, Virtualizer, PresetReverb, DynamicsProcessing).
///
/// Dipegang di level proses (object), BUKAN di Activity, supaya efek tidak
/// hilang waktu Activity dimatikan sementara musik tetap berjalan.
///
/// Prinsip:
///  - efek dibuat hanya saat dipakai, dilepas saat dimatikan (tidak ada
///    tumpukan efek menganggur di sesi audio);
///  - tiap efek dibungkus try/catch sendiri, satu gagal tidak menjatuhkan lainnya;
///  - hasil `setEnabled` dicek dan dilaporkan ke Dart (status per efek).
object FxEngine {
    private const val TAG = "FxEngine"

    private var appCtx: Context? = null
    private var session = 0

    private var bass: BassBoost? = null
    private var virt: Virtualizer? = null
    private var reverb: PresetReverb? = null
    private var dyn: DynamicsProcessing? = null
    private var eq: Equalizer? = null
    private var loud: LoudnessEnhancer? = null

    // Auto-pan 8D (kiri-kanan berputar), digerakkan lewat gain input per kanal
    // milik DynamicsProcessing. Berjalan di thread sendiri (bukan thread utama)
    // supaya 20 panggilan binder per detik tidak membuat UI tersendat dan
    // tidak ikut tertahan kalau layar sedang berat.
    private val panThread = HandlerThread("fx-pan").apply { start() }
    private val ui = Handler(panThread.looper)
    private var panRun: Runnable? = null
    private var panPhase = 0.0

    @Synchronized
    fun attach(ctx: Context, newSession: Int): Map<String, Boolean> {
        appCtx = ctx.applicationContext
        if (newSession != session) {
            // Sesi berganti: efek lama terikat ke sesi lama, buang.
            releaseAll()
            session = newSession
        }
        IslandOverlay.session = newSession
        Log.i(TAG, "attach session=$newSession route=${route()}")
        return support()
    }

    /// Dukungan perangkat, dicek lewat daftar efek yang terpasang di sistem
    /// (tanpa membuat efek, jadi tidak mengganggu audio).
    private fun support(): Map<String, Boolean> {
        val types = try {
            AudioEffect.queryEffects()?.map { it.type } ?: emptyList()
        } catch (e: Exception) {
            emptyList()
        }
        fun has(t: java.util.UUID): Boolean = types.isEmpty() || types.contains(t)
        return mapOf(
            "bass" to has(AudioEffect.EFFECT_TYPE_BASS_BOOST),
            "virt" to has(AudioEffect.EFFECT_TYPE_VIRTUALIZER),
            "reverb" to has(AudioEffect.EFFECT_TYPE_PRESET_REVERB),
            "dyn" to (Build.VERSION.SDK_INT >= 28)
        )
    }

    /// Daftar efek audio yang benar-benar dipasang pabrikan di HP ini
    /// ("nama (pembuat)"), untuk diagnostik. Kalau HP tidak punya efek tertentu
    /// (umum di ROM custom / chipset tertentu), daftar ini yang menjelaskannya.
    fun effectList(): List<String> {
        return try {
            val d = AudioEffect.queryEffects()
            if (d == null) emptyList() else d.map { "${it.name} (${it.implementor})" }
        } catch (e: Exception) {
            emptyList()
        }
    }

    /// Jenis output audio yang sedang aktif, untuk log/diagnostik.
    fun route(): String {
        val c = appCtx ?: return "?"
        return try {
            val am = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val names = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS).mapNotNull {
                when (it.type) {
                    AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> "bt-a2dp"
                    AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "bt-sco"
                    AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                    AudioDeviceInfo.TYPE_WIRED_HEADSET -> "kabel"
                    AudioDeviceInfo.TYPE_USB_HEADSET,
                    AudioDeviceInfo.TYPE_USB_DEVICE -> "usb"
                    AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speaker"
                    else -> if (Build.VERSION.SDK_INT >= 31 &&
                        (it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                            it.type == AudioDeviceInfo.TYPE_BLE_SPEAKER)
                    ) "bt-le" else null
                }
            }.distinct()
            if (names.isEmpty()) "?" else names.joinToString("+")
        } catch (e: Exception) {
            "?"
        }
    }

    @Synchronized
    fun releaseAll() {
        stopPan()
        try { eq?.release() } catch (_: Exception) {}
        try { loud?.release() } catch (_: Exception) {}
        eq = null; loud = null
        try { bass?.release() } catch (_: Exception) {}
        try { virt?.release() } catch (_: Exception) {}
        try { reverb?.release() } catch (_: Exception) {}
        try { dyn?.release() } catch (_: Exception) {}
        bass = null; virt = null; reverb = null; dyn = null
    }

    // ---- Equalizer + penguat volume (native, tidak lewat just_audio) ----
    //
    // Sengaja dibuat di sini dan bukan lewat AudioPipeline just_audio: kalau
    // efek gagal dibuat di sebuah HP, just_audio melempar NullPointerException
    // saat setAudioSource dan lagu tidak bisa diputar sama sekali. Di sini
    // kegagalan hanya berarti equalizer tidak aktif; lagu tetap jalan.

    /// Info pita equalizer perangkat: rentang dB dan frekuensi tengah (Hz).
    @Synchronized
    fun eqInfo(): Map<String, Any?> {
        if (session == 0) return mapOf("ok" to false, "error" to "nosession")
        return try {
            val e = eq ?: Equalizer(0, session).also { eq = it }
            val n = e.numberOfBands.toInt()
            val r = e.bandLevelRange
            val hz = ArrayList<Double>()
            for (i in 0 until n) hz.add(e.getCenterFreq(i.toShort()) / 1000.0)
            mapOf(
                "ok" to true,
                "min" to r[0] / 100.0,
                "max" to r[1] / 100.0,
                "hz" to hz
            )
        } catch (ex: Exception) {
            try { eq?.release() } catch (_: Exception) {}
            eq = null
            mapOf("ok" to false, "error" to "${ex.javaClass.simpleName}: ${ex.message}")
        }
    }

    /// Terapkan gain tiap pita (dB), status aktif, dan penguat volume (dB).
    @Synchronized
    fun eqApply(m: Map<*, *>): Map<String, String> {
        val out = linkedMapOf("eq" to "off", "loud" to "off")
        if (session == 0) {
            out["eq"] = "nosession"; out["loud"] = "nosession"
            return out
        }
        val on = bool(m, "enabled")

        try {
            if (on) {
                val e = eq ?: Equalizer(0, session).also { eq = it }
                val gains = m["gains"] as? List<*> ?: emptyList<Any>()
                val n = e.numberOfBands.toInt()
                val r = e.bandLevelRange
                for (i in 0 until minOf(n, gains.size)) {
                    val db = (gains[i] as? Number)?.toDouble() ?: 0.0
                    val mb = (db * 100).toInt().coerceIn(r[0].toInt(), r[1].toInt())
                    e.setBandLevel(i.toShort(), mb.toShort())
                }
                out["eq"] = statusOf(e, e.setEnabled(true))
            } else {
                eq?.let { try { it.setEnabled(false) } catch (_: Exception) {} }
            }
        } catch (ex: Exception) {
            out["eq"] = "error:${ex.javaClass.simpleName}"
            try { eq?.release() } catch (_: Exception) {}
            eq = null
        }

        try {
            val boost = num(m, "boost")
            if (on && boost > 0.0) {
                val l = loud ?: LoudnessEnhancer(session).also { loud = it }
                l.setTargetGain((boost * 100).toInt().coerceIn(0, 2000))
                out["loud"] = statusOf(l, l.setEnabled(true))
            } else {
                loud?.let { try { it.setEnabled(false) } catch (_: Exception) {}; it.release() }
                loud = null
            }
        } catch (ex: Exception) {
            out["loud"] = "error:${ex.javaClass.simpleName}"
            try { loud?.release() } catch (_: Exception) {}
            loud = null
        }
        Log.i(TAG, "eqApply session=$session -> $out")
        return out
    }

    private fun bool(m: Map<*, *>, k: String): Boolean = m[k] == true
    private fun num(m: Map<*, *>, k: String, def: Double = 0.0): Double =
        (m[k] as? Number)?.toDouble() ?: def

    /// Status nyata sebuah efek. `setEnabled` yang mengembalikan SUCCESS belum
    /// berarti efeknya bekerja: di sebagian HP (Xiaomi/HyperOS, ROM custom)
    /// efek dikuasai efek sistem (Dolby, dll) atau dimatikan lagi oleh sistem.
    private fun statusOf(e: AudioEffect, code: Int): String {
        if (code != AudioEffect.SUCCESS) return "gagal(kode $code)"
        return try {
            when {
                !e.hasControl() -> "tanpa-kendali"
                !e.getEnabled() -> "mati-oleh-sistem"
                else -> "on"
            }
        } catch (_: Exception) {
            "on"
        }
    }

    /// Terapkan semua pengaturan sekaligus. Mengembalikan status per efek:
    /// "off", "on", "gagal(...)", "error:...", "nosession".
    @Synchronized
    fun apply(m: Map<*, *>): Map<String, String> {
        val out = linkedMapOf(
            "bass" to "off", "virt" to "off", "reverb" to "off", "dyn" to "off",
            "pan" to "off", "route" to route()
        )
        if (session == 0) {
            out["bass"] = "nosession"; out["virt"] = "nosession"
            out["reverb"] = "nosession"; out["dyn"] = "nosession"
            if (bool(m, "pan8d")) out["pan"] = "nosession"
            return out
        }

        // ---- Bass boost ----
        try {
            if (bool(m, "bassOn")) {
                val e = bass ?: BassBoost(0, session).also { bass = it }
                e.setStrength(num(m, "bass").toInt().coerceIn(0, 1000).toShort())
                out["bass"] = statusOf(e, e.setEnabled(true))
            } else {
                bass?.let { try { it.setEnabled(false) } catch (_: Exception) {}; it.release() }
                bass = null
            }
        } catch (e: Exception) {
            out["bass"] = "error:${e.javaClass.simpleName}"
            try { bass?.release() } catch (_: Exception) {}
            bass = null
        }

        // ---- Virtualizer (surround) ----
        try {
            if (bool(m, "virtOn")) {
                val e = virt ?: Virtualizer(0, session).also { virt = it }
                e.setStrength(num(m, "virt").toInt().coerceIn(0, 1000).toShort())
                out["virt"] = statusOf(e, e.setEnabled(true))
            } else {
                virt?.let { try { it.setEnabled(false) } catch (_: Exception) {}; it.release() }
                virt = null
            }
        } catch (e: Exception) {
            out["virt"] = "error:${e.javaClass.simpleName}"
            try { virt?.release() } catch (_: Exception) {}
            virt = null
        }

        // ---- Reverb (aula, ruang, plate) ----
        try {
            if (bool(m, "reverbOn")) {
                val e = reverb ?: PresetReverb(0, session).also { reverb = it }
                e.setPreset(num(m, "reverb").toInt().coerceIn(0, 6).toShort())
                out["reverb"] = statusOf(e, e.setEnabled(true))
            } else {
                reverb?.let { try { it.setEnabled(false) } catch (_: Exception) {}; it.release() }
                reverb = null
            }
        } catch (e: Exception) {
            out["reverb"] = "error:${e.javaClass.simpleName}"
            try { reverb?.release() } catch (_: Exception) {}
            reverb = null
        }

        // ---- Kompresor / limiter / clarity ----
        if (Build.VERSION.SDK_INT >= 28) {
            out["dyn"] = applyDyn(m, out)
        } else {
            out["dyn"] = "tidak didukung"
            if (bool(m, "pan8d")) out["pan"] = "tidak didukung"
        }

        Log.i(TAG, "apply session=$session -> $out")
        return out
    }

    @android.annotation.TargetApi(28)
    private fun applyDyn(m: Map<*, *>, out: MutableMap<String, String>): String {
        val compOn = bool(m, "compOn")
        val limOn = bool(m, "limOn")
        val clarOn = bool(m, "clarOn")
        val panOn = bool(m, "pan8d")
        if (!compOn && !limOn && !clarOn && !panOn) {
            stopPan()
            dyn?.let { try { it.setEnabled(false) } catch (_: Exception) {}; it.release() }
            dyn = null
            return "off"
        }
        return try {
            val dp = dyn ?: createDyn().also { dyn = it }

            val thr = num(m, "compThr", -24.0).toFloat()
            val ratio = num(m, "compRatio", 3.0).toFloat()
            val gain = num(m, "compGain", 0.0).toFloat()
            val cut = floatArrayOf(400f, 4000f, 20000f)
            for (i in 0 until 3) {
                dp.setMbcBandAllChannelsTo(
                    i,
                    DynamicsProcessing.MbcBand(
                        compOn, cut[i], 20f, 200f, ratio, thr, 6f, -90f, 1f, 0f,
                        if (compOn) gain else 0f
                    )
                )
            }
            dp.setLimiterAllChannelsTo(
                DynamicsProcessing.Limiter(
                    true, limOn, 0, 1f, 60f, 10f, num(m, "limThr", -3.0).toFloat(), 0f
                )
            )
            val k = num(m, "clar", 0.0).toFloat() / 100f
            val freq = floatArrayOf(3000f, 6000f, 10000f, 16000f)
            val w = floatArrayOf(2f, 4f, 6f, 5f)
            for (i in 0 until 4) {
                dp.setPostEqBandAllChannelsTo(
                    i, DynamicsProcessing.EqBand(clarOn, freq[i], if (clarOn) k * w[i] else 0f)
                )
            }
            // Aktifkan SETELAH semua band diatur (bukan sebelum).
            val st = statusOf(dp, dp.setEnabled(true))
            if (panOn) {
                // Pan hanya sah kalau DynamicsProcessing benar-benar aktif.
                out["pan"] = if (st == "on") startPan(num(m, "panSec", 8.0)) else "dyn-$st"
            } else {
                stopPan()
            }
            st
        } catch (e: Exception) {
            // Biasanya: HP tidak punya efek DynamicsProcessing (umum di sebagian
            // chipset / ROM custom). Efek lain tetap jalan; Dart memakai
            // surround + reverb sebagai pengganti 8D.
            stopPan()
            try { dyn?.release() } catch (_: Exception) {}
            dyn = null
            val msg = "error:${e.javaClass.simpleName}"
            if (panOn) out["pan"] = msg
            Log.w(TAG, "DynamicsProcessing gagal: $e")
            msg
        }
    }

    /// Mulai auto-pan 8D: suara bergeser kiri-kanan secara halus. Satu putaran
    /// penuh (kiri ke kanan ke kiri) memakan [periodSec] detik.
    @android.annotation.TargetApi(28)
    private fun startPan(periodSec: Double): String {
        val period = (periodSec.coerceIn(2.0, 30.0)) * 1000.0
        if (panRun != null) {
            panPeriodMs = period
            return "on"
        }
        // Uji dulu: kalau HP menolak gain per kanal, jangan pura-pura jalan.
        try {
            val dp = dyn ?: return "gagal(tanpa efek)"
            dp.setInputGainbyChannel(0, 0f)
            dp.setInputGainbyChannel(1, 0f)
        } catch (e: Exception) {
            Log.w(TAG, "pan ditolak: $e")
            return "error:${e.javaClass.simpleName}"
        }
        panPeriodMs = period
        val stepMs = 50L
        val r = object : Runnable {
            override fun run() {
                val dp = dyn
                if (dp == null || panRun !== this) return
                try {
                    panPhase += 2.0 * Math.PI * stepMs / panPeriodMs
                    if (panPhase > 2.0 * Math.PI) panPhase -= 2.0 * Math.PI
                    val a = (Math.sin(panPhase) + 1.0) * Math.PI / 4.0 // 0..90 derajat
                    val gl = 20.0 * Math.log10(Math.max(Math.cos(a), 0.05)) + 2.0
                    val gr = 20.0 * Math.log10(Math.max(Math.sin(a), 0.05)) + 2.0
                    dp.setInputGainbyChannel(0, gl.toFloat())
                    dp.setInputGainbyChannel(1, gr.toFloat())
                } catch (_: Exception) {
                }
                ui.postDelayed(this, stepMs)
            }
        }
        panRun = r
        ui.post(r)
        return "on"
    }

    private var panPeriodMs = 8000.0

    private fun stopPan() {
        val r = panRun ?: return
        panRun = null
        ui.removeCallbacks(r)
        if (Build.VERSION.SDK_INT >= 28) {
            try {
                dyn?.setInputGainbyChannel(0, 0f)
                dyn?.setInputGainbyChannel(1, 0f)
            } catch (_: Exception) {
            }
        }
    }

    @android.annotation.TargetApi(28)
    private fun createDyn(): DynamicsProcessing {
        val cfg = DynamicsProcessing.Config.Builder(
            DynamicsProcessing.VARIANT_FAVOR_TIME_RESOLUTION, 2,
            false, 0,
            true, 3,
            true, 4,
            true
        ).build()
        return DynamicsProcessing(0, session, cfg)
    }
}
