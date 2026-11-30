package com.mady.junpacong

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.util.Log
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicInteger

/// 8D yang dihitung di dalam aplikasi, TIDAK bergantung pada efek audio bawaan
/// HP (DynamicsProcessing, Virtualizer, dll yang sering tidak ada atau diabaikan
/// di sebagian merek / ROM). Hanya memakai API dasar Android yang sama di semua
/// HP: MediaExtractor + MediaCodec (decode) lalu menulis berkas WAV 16-bit.
///
/// Proses per sampel:
///  - suara digeser kiri-kanan berputar (constant-power pan);
///  - telinga yang jauh dari sumber mendapat jeda kecil (ITD, maks ~0,65 ms)
///    dan suara lebih tumpul (peredam kepala), seperti pendengaran asli;
///  - sedikit lebar stereo asli dipertahankan, ditambah gema ruangan lembut.
object EightD {
    private const val TAG = "EightD"
    private const val MAX_US = 12L * 60L * 1_000_000L

    // Tiap render baru / pembatalan menaikkan angka ini; render lama yang
    // melihat angkanya berubah berhenti sendiri.
    private val gen = AtomicInteger(0)

    fun cancel() {
        gen.incrementAndGet()
    }

    /// Render [src] (berkas audio apa pun yang didukung HP: m4a, webm/opus, mp3)
    /// menjadi WAV 8D di [out]. [done] dipanggil dari thread latar dengan
    /// (berhasil, pesan). Pesan "ok" kalau berhasil.
    fun render(src: String, out: String, periodSec: Double, done: (Boolean, String) -> Unit) {
        val my = gen.incrementAndGet()
        val t = Thread {
            val msg: String = try {
                process(src, out, periodSec, my)
            } catch (e: Throwable) {
                Log.w(TAG, "render gagal: $e")
                "error:${e.javaClass.simpleName}: ${e.message}"
            }
            val ok = msg == "ok"
            if (!ok) {
                try { File(out).delete() } catch (_: Exception) {}
            }
            try {
                done(ok, msg)
            } catch (_: Exception) {
            }
        }
        t.name = "eightd-render"
        t.priority = Thread.NORM_PRIORITY - 1
        t.start()
    }

    private fun process(src: String, out: String, periodSec: Double, my: Int): String {
        val ex = MediaExtractor()
        var codec: MediaCodec? = null
        var stream: BufferedOutputStream? = null
        try {
            ex.setDataSource(src)
            var track = -1
            var fmt: MediaFormat? = null
            for (i in 0 until ex.trackCount) {
                val f = ex.getTrackFormat(i)
                val m = f.getString(MediaFormat.KEY_MIME) ?: continue
                if (m.startsWith("audio/")) {
                    track = i
                    fmt = f
                    break
                }
            }
            if (track < 0 || fmt == null) return "tidak ada trek audio"
            val mime = fmt.getString(MediaFormat.KEY_MIME) ?: return "mime kosong"
            if (fmt.containsKey(MediaFormat.KEY_DURATION) &&
                fmt.getLong(MediaFormat.KEY_DURATION) > MAX_US
            ) return "lagu terlalu panjang untuk 8D"

            ex.selectTrack(track)
            val c = MediaCodec.createDecoderByType(mime)
            codec = c
            c.configure(fmt, null, null, 0)
            c.start()

            var sr = if (fmt.containsKey(MediaFormat.KEY_SAMPLE_RATE))
                fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE) else 44100
            var ch = if (fmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT))
                fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT) else 2
            var floatPcm = false

            val os = BufferedOutputStream(FileOutputStream(out), 1 shl 16)
            stream = os
            os.write(ByteArray(44)) // tempat header, diisi di akhir

            var dsp: Dsp? = null
            var dataBytes = 0L
            val info = MediaCodec.BufferInfo()
            var inDone = false
            var outDone = false
            var idle = 0

            while (!outDone) {
                if (gen.get() != my) return "batal"

                if (!inDone) {
                    val i = c.dequeueInputBuffer(10_000)
                    if (i >= 0) {
                        val buf = c.getInputBuffer(i)
                        val n = if (buf == null) -1 else ex.readSampleData(buf, 0)
                        if (n < 0) {
                            c.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inDone = true
                        } else {
                            c.queueInputBuffer(i, 0, n, ex.sampleTime, 0)
                            ex.advance()
                        }
                    }
                }

                val o = c.dequeueOutputBuffer(info, 10_000)
                if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val of = c.outputFormat
                    if (of.containsKey(MediaFormat.KEY_SAMPLE_RATE)) sr = of.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    if (of.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) ch = of.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    // "pcm-encoding": 2 = 16-bit (bawaan), 4 = float.
                    floatPcm = of.containsKey("pcm-encoding") && of.getInteger("pcm-encoding") == 4
                    idle = 0
                } else if (o >= 0) {
                    idle = 0
                    if (info.size > 0) {
                        val ob = c.getOutputBuffer(o)
                        if (ob != null) {
                            ob.position(info.offset)
                            ob.limit(info.offset + info.size)
                            ob.order(ByteOrder.LITTLE_ENDIAN)
                            val d = dsp ?: Dsp(sr, periodSec).also { dsp = it }
                            dataBytes += feed(ob, info.size, ch, floatPcm, d, os)
                        }
                    }
                    c.releaseOutputBuffer(o, false)
                    if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) outDone = true
                } else if (inDone) {
                    // Input habis tapi decoder tidak mengeluarkan apa pun lagi.
                    idle++
                    if (idle > 300) return "decoder macet"
                }
            }

            os.flush()
            os.close()
            stream = null
            val d = dsp ?: return "tidak ada data audio"
            val hdr = header(d.sr, dataBytes)
            RandomAccessFile(out, "rw").use { f ->
                f.seek(0)
                f.write(hdr)
            }
            return "ok"
        } finally {
            try { codec?.stop() } catch (_: Exception) {}
            try { codec?.release() } catch (_: Exception) {}
            try { ex.release() } catch (_: Exception) {}
            try { stream?.close() } catch (_: Exception) {}
        }
    }

    /// Proses satu blok PCM keluaran decoder lalu tulis sebagai stereo 16-bit.
    /// Mengembalikan jumlah byte yang ditulis.
    private fun feed(
        ob: ByteBuffer, size: Int, ch: Int, floatPcm: Boolean, d: Dsp,
        os: BufferedOutputStream
    ): Int {
        val chs = if (ch < 1) 1 else ch
        val bytesPer = if (floatPcm) 4 else 2
        val frames = size / (bytesPer * chs)
        if (frames <= 0) return 0
        val arr = ByteArray(frames * 4)
        val sb = if (floatPcm) null else ob.asShortBuffer()
        val fb = if (floatPcm) ob.asFloatBuffer() else null
        var k = 0
        for (i in 0 until frames) {
            val l: Float
            val r: Float
            if (fb != null) {
                l = fb.get(i * chs)
                r = if (chs > 1) fb.get(i * chs + 1) else l
            } else {
                l = sb!!.get(i * chs) / 32768f
                r = if (chs > 1) sb.get(i * chs + 1) / 32768f else l
            }
            d.process(l, r)
            val ql = (d.outL * 32767f).toInt().coerceIn(-32768, 32767)
            val qr = (d.outR * 32767f).toInt().coerceIn(-32768, 32767)
            arr[k] = ql.toByte()
            arr[k + 1] = (ql shr 8).toByte()
            arr[k + 2] = qr.toByte()
            arr[k + 3] = (qr shr 8).toByte()
            k += 4
        }
        os.write(arr, 0, k)
        return k
    }

    private fun header(sr: Int, dataBytes: Long): ByteArray {
        val b = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        b.put("RIFF".toByteArray())
        b.putInt((36L + dataBytes).toInt())
        b.put("WAVE".toByteArray())
        b.put("fmt ".toByteArray())
        b.putInt(16)
        b.putShort(1.toShort())          // PCM
        b.putShort(2.toShort())          // stereo
        b.putInt(sr)
        b.putInt(sr * 4)                 // byte rate
        b.putShort(4.toShort())          // block align
        b.putShort(16.toShort())         // bit depth
        b.put("data".toByteArray())
        b.putInt(dataBytes.toInt())
        return b.array()
    }

    /// Pengolah 8D, satu instance per lagu.
    private class Dsp(val sr: Int, periodSec: Double) {
        var outL = 0f
        var outR = 0f

        private val w = 2.0 * Math.PI / (periodSec.coerceIn(2.0, 30.0) * sr)
        private var phase = 0.0

        // Jeda antartelinga (ITD) maksimum ~0,65 ms.
        private val maxItd = sr * 0.00065
        private val dlen = maxItd.toInt() + 4
        private val dbuf = FloatArray(dlen)
        private var wi = 0

        private var lpL = 0f
        private var lpR = 0f
        private var aL = 1f
        private var aR = 1f
        private var gl = 0.85f
        private var gr = 0.85f
        private var dL = 0f
        private var dR = 0f
        private var tick = 0

        private val rev = Reverb(sr)

        private fun alpha(far: Double): Float {
            val fc = Math.min(18000.0 - 14500.0 * far, 0.45 * sr)
            return (1.0 - Math.exp(-2.0 * Math.PI * fc / sr)).toFloat()
        }

        private fun tap(delay: Float): Float {
            val di = delay.toInt()
            val fr = delay - di
            val a = dbuf[(wi - di + dlen) % dlen]
            val b = dbuf[(wi - di - 1 + dlen) % dlen]
            return a + (b - a) * fr
        }

        private fun soft(x: Float): Float {
            val a = Math.abs(x)
            if (a <= 0.8f) return x
            val y = 0.8f + 0.2f * Math.tanh(((a - 0.8f) / 0.2f).toDouble()).toFloat()
            return if (x < 0f) -y else y
        }

        fun process(l: Float, r: Float) {
            val s = 0.5f * (l + r)
            val side = 0.5f * (l - r)

            if (tick == 0) {
                // Parameter gerak diperbarui tiap 16 sampel (cukup halus).
                val p = Math.sin(phase)
                val pos = (p + 1.0) * Math.PI / 4.0
                gl = (Math.cos(pos) * 1.2).toFloat()
                gr = (Math.sin(pos) * 1.2).toFloat()
                dL = (Math.max(0.0, p) * maxItd).toFloat()
                dR = (Math.max(0.0, -p) * maxItd).toFloat()
                aL = alpha(Math.max(0.0, p))
                aR = alpha(Math.max(0.0, -p))
            }
            tick = (tick + 1) and 15
            phase += w
            if (phase > 2.0 * Math.PI) phase -= 2.0 * Math.PI

            dbuf[wi] = s
            val sl = tap(dL)
            val sr2 = tap(dR)
            wi = (wi + 1) % dlen

            lpL += aL * (sl - lpL)
            lpR += aR * (sr2 - lpR)

            rev.process(s)
            val ol = lpL * gl + 0.4f * side + rev.l * 0.35f
            val orr = lpR * gr - 0.4f * side + rev.r * 0.35f
            outL = soft(ol)
            outR = soft(orr)
        }
    }

    /// Gema ruangan sederhana (Schroeder/Freeverb): 4 comb + 2 allpass per sisi.
    private class Reverb(sr: Int) {
        var l = 0f
        var r = 0f

        private class Comb(len: Int) {
            private val buf = FloatArray(len)
            private var idx = 0
            private var store = 0f
            fun run(x: Float): Float {
                val o = buf[idx]
                store = o * 0.6f + store * 0.4f // peredam nada tinggi
                buf[idx] = x + store * 0.84f
                idx++
                if (idx >= buf.size) idx = 0
                return o
            }
        }

        private class AllPass(len: Int) {
            private val buf = FloatArray(len)
            private var idx = 0
            fun run(x: Float): Float {
                val b = buf[idx]
                val o = -x + b
                buf[idx] = x + b * 0.5f
                idx++
                if (idx >= buf.size) idx = 0
                return o
            }
        }

        private fun n(base: Int, sr: Int): Int = Math.max(8, (base * sr / 44100.0).toInt())

        private val cl = arrayOf(
            Comb(n(1116, sr)), Comb(n(1188, sr)), Comb(n(1277, sr)), Comb(n(1356, sr))
        )
        private val cr = arrayOf(
            Comb(n(1139, sr)), Comb(n(1211, sr)), Comb(n(1300, sr)), Comb(n(1379, sr))
        )
        private val al = arrayOf(AllPass(n(556, sr)), AllPass(n(441, sr)))
        private val ar = arrayOf(AllPass(n(579, sr)), AllPass(n(464, sr)))

        fun process(x: Float) {
            val inp = x * 0.04f
            var sl = 0f
            var sr2 = 0f
            for (c in cl) sl += c.run(inp)
            for (c in cr) sr2 += c.run(inp)
            for (a in al) sl = a.run(sl)
            for (a in ar) sr2 = a.run(sr2)
            l = sl
            r = sr2
        }
    }
}
