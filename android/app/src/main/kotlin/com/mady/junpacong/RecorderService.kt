package com.mady.junpacong

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.*
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.*
import android.util.DisplayMetrics
import android.view.WindowManager
import java.io.File
import kotlin.concurrent.thread

/** Rekam layar + suara aplikasi (suara: Android 10 ke atas). */
class RecorderService : Service() {
    companion object {
        var instance: RecorderService? = null
        var lastPath: String? = null
        var onStarted: ((Boolean) -> Unit)? = null
    }

    @Volatile private var running = false
    private var projection: MediaProjection? = null
    private var display: VirtualDisplay? = null
    private var video: MediaCodec? = null
    private var audio: MediaCodec? = null
    private var mic: AudioRecord? = null
    private var muxer: MediaMuxer? = null
    private val workers = mutableListOf<Thread>()
    private var vTrack = -1
    private var aTrack = -1
    private var muxing = false
    private val lock = Object()

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        instance = this
        val ok = try {
            foreground()
            begin(intent!!)
            true
        } catch (e: Exception) {
            android.util.Log.e("Recorder", "gagal mulai", e)
            false
        }
        onStarted?.invoke(ok)
        onStarted = null
        if (!ok) { finish(); stopSelf() }
        return START_NOT_STICKY
    }

    private fun foreground() {
        val b = if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel("rec", "Rekam layar", NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(this, "rec")
        } else @Suppress("DEPRECATION") Notification.Builder(this)
        val n = b.setContentTitle("Sedang merekam")
            .setContentText("Tekan tombol kembali di pemutar untuk berhenti")
            .setSmallIcon(applicationInfo.icon).build()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(77, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else startForeground(77, n)
    }

    private fun begin(intent: Intent) {
        @Suppress("DEPRECATION")
        val data = intent.getParcelableExtra<Intent>("data")!!
        val mp = getSystemService(MediaProjectionManager::class.java)
            .getMediaProjection(intent.getIntExtra("code", 0), data)!!
        projection = mp
        mp.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() { finish(); stopSelf() }
        }, Handler(Looper.getMainLooper()))

        val m = DisplayMetrics()
        @Suppress("DEPRECATION")
        (getSystemService(WINDOW_SERVICE) as WindowManager).defaultDisplay.getRealMetrics(m)
        var surfaceCodec: MediaCodec? = null
        var w = 0
        var h = 0
        for (target in intArrayOf(1080, 720)) { // HP lemah: turun ke 720
            w = minOf(m.widthPixels, target) / 16 * 16
            h = m.heightPixels * w / m.widthPixels / 16 * 16
            val f = MediaFormat.createVideoFormat("video/avc", w, h).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT,
                    MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_BIT_RATE, if (target == 1080) 12_000_000 else 8_000_000)
                setInteger(MediaFormat.KEY_FRAME_RATE, 60); setFloat("max-fps-to-encoder", 60f)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 100_000L)
            }
            val c = MediaCodec.createEncoderByType("video/avc")
            try {
                c.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                surfaceCodec = c
                break
            } catch (e: Exception) { c.release() }
        }
        val v = surfaceCodec!!
        video = v
        val surface = v.createInputSurface()
        v.start()

        if (Build.VERSION.SDK_INT >= 29) startAudio(mp)

        val file = File(cacheDir, "rekaman_${System.currentTimeMillis()}.mp4")
        lastPath = file.absolutePath
        muxer = MediaMuxer(file.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        running = true
        display = mp.createVirtualDisplay("rekam", w, h, m.densityDpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, surface, null, null)
        workers += thread { while (running) drain(v, true) }
        audio?.let { a -> workers += thread { pumpAudio(a) } }
    }

    @android.annotation.TargetApi(29)
    private fun startAudio(mp: MediaProjection) {
        try {
            val cfg = AudioPlaybackCaptureConfiguration.Builder(mp)
                .addMatchingUid(applicationInfo.uid).build() // hanya suara aplikasi ini
            val rec = AudioRecord.Builder()
                .setAudioPlaybackCaptureConfig(cfg)
                .setAudioFormat(AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(44100)
                    .setChannelMask(AudioFormat.CHANNEL_IN_STEREO).build())
                .setBufferSizeInBytes(65536).build()
            val f = MediaFormat.createAudioFormat("audio/mp4a-latm", 44100, 2).apply {
                setInteger(MediaFormat.KEY_AAC_PROFILE,
                    MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                setInteger(MediaFormat.KEY_BIT_RATE, 192_000)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
            }
            val enc = MediaCodec.createEncoderByType("audio/mp4a-latm")
            enc.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            enc.start()
            rec.startRecording()
            mic = rec
            audio = enc
        } catch (e: Exception) {
            android.util.Log.e("Recorder", "suara tidak bisa direkam", e)
        }
    }

    private fun pumpAudio(enc: MediaCodec) {
        val buf = ByteArray(4096)
        while (running) {
            val n = mic?.read(buf, 0, buf.size) ?: break
            if (n > 0) {
                val i = enc.dequeueInputBuffer(10_000)
                if (i >= 0) {
                    enc.getInputBuffer(i)!!.apply { clear(); put(buf, 0, n) }
                    enc.queueInputBuffer(i, 0, n, System.nanoTime() / 1000, 0)
                }
            }
            drain(enc, false)
        }
    }

    private fun drain(c: MediaCodec, isVideo: Boolean) {
        val info = MediaCodec.BufferInfo()
        val i = c.dequeueOutputBuffer(info, 10_000)
        synchronized(lock) {
            if (i == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                if (isVideo) vTrack = muxer!!.addTrack(c.outputFormat)
                else aTrack = muxer!!.addTrack(c.outputFormat)
                if (vTrack >= 0 && (audio == null || aTrack >= 0)) {
                    muxer!!.start()
                    muxing = true
                    video?.setParameters(Bundle().apply {
                        putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0)
                    })
                }
            } else if (i >= 0) {
                val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                if (muxing && !config && info.size > 0) {
                    muxer!!.writeSampleData(
                        if (isVideo) vTrack else aTrack, c.getOutputBuffer(i)!!, info)
                }
                c.releaseOutputBuffer(i, false)
            }
        }
    }

    /** Aman dipanggil berkali-kali. */
    fun finish() {
        if (!running && projection == null) return
        running = false
        workers.forEach { it.join(1000) }
        workers.clear()
        try { if (muxing) muxer?.stop() else lastPath = null } catch (e: Exception) { lastPath = null }
        muxing = false
        vTrack = -1
        aTrack = -1
        listOf<() -> Unit>(
            { muxer?.release() }, { display?.release() }, { mic?.release() },
            { video?.release() }, { audio?.release() },
        ).forEach { try { it() } catch (_: Exception) {} }
        val p = projection
        projection = null
        p?.stop()
        @Suppress("DEPRECATION") stopForeground(true)
    }

    override fun onDestroy() {
        finish()
        instance = null
        super.onDestroy()
    }
}
