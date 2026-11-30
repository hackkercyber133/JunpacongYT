package com.mady.junpacong

import android.animation.ValueAnimator
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Outline
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewOutlineProvider
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.view.animation.LinearInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import java.net.HttpURLConnection
import java.net.URL
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/// Pengaturan tampilan Dynamic Island (dikirim dari Dart, semua ukuran dalam dp).
class IslandCfg(private val m: Map<*, *>?) {
    private fun n(k: String, d: Int): Int = (m?.get(k) as? Number)?.toInt() ?: d
    private fun b(k: String, d: Boolean): Boolean = (m?.get(k) as? Boolean) ?: d

    val style = n("style", 0)
    val radius = n("radius", 100)
    val opacity = n("opacity", 100)
    val hold = n("hold", 4)
    val tap = n("tap", 0)
    val haptic = b("haptic", true)
    val x = n("x", 0)
    val top = n("top", 6)
    val scale = n("scale", 100)
    val capW = n("capW", 125)
    val capH = n("capH", 32)
    val cardW = n("cardW", 340)
    val artist = b("artist", true)
    val progress = b("progress", true)
    val lyric = b("lyric", true)
    val buttons = b("buttons", true)
    val live = b("live", true)
    val accent = n("accent", 0xFFA3CFE2.toInt())
}

/// Keadaan lagu yang sedang diputar.
class IslandState(m: Map<*, *>?) {
    val id = (m?.get("id") as? String) ?: ""
    val title = (m?.get("title") as? String) ?: ""
    val artist = (m?.get("artist") as? String) ?: ""
    val cover = (m?.get("cover") as? String) ?: ""
    val playing = (m?.get("playing") as? Boolean) ?: false
    val liked = (m?.get("liked") as? Boolean) ?: false
    val posMs = (m?.get("pos") as? Number)?.toLong() ?: 0L
    val durMs = (m?.get("dur") as? Number)?.toLong() ?: 0L
    val lyric = (m?.get("lyric") as? String) ?: ""
}

/// Pintu masuk dari MainActivity. Semua dipanggil di thread utama.
object IslandOverlay {
    private var ui: IslandUi? = null

    /// Sesi audio pemutar (diisi MainActivity saat efek suara dipasang);
    /// dipakai equalizer asli. 0 = belum ada.
    @Volatile
    var session: Int = 0

    /// Mengirim aksi (play/pause, next, dst.) kembali ke Dart.
    var sender: ((String, Map<String, Any?>) -> Unit)? = null

    fun canDraw(c: Context): Boolean =
        Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(c)

    fun requestPermission(c: Context): Boolean {
        if (Build.VERSION.SDK_INT < 23) return true
        return try {
            val i = Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Uri.parse("package:${c.packageName}")
            )
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            c.startActivity(i)
            true
        } catch (e: Exception) {
            false
        }
    }

    /// Tampilkan island. [demo] = pratinjau dari layar pengaturan:
    /// langsung melebar lalu menciut sendiri.
    fun show(c: Context, cfg: Map<*, *>?, st: Map<*, *>?, demo: Boolean): Boolean {
        val app = c.applicationContext
        if (!canDraw(app)) return false
        return try {
            var u = ui
            if (u == null) {
                u = IslandUi(app) { name, args -> sender?.invoke(name, args) }
                ui = u
            }
            u.cfg = IslandCfg(cfg)
            u.setState(IslandState(st), demo)
            u.attach()
            if (demo) u.demo()
            true
        } catch (e: Exception) {
            false
        }
    }

    /// Posisi kapsul tepat di lubang kamera, dihitung dari data layar asli
    /// (Android 10+). Mengembalikan null kalau tidak ada lubang / tidak bisa.
    fun fitCamera(c: Context, scalePct: Int): Map<String, Any>? {
        if (Build.VERSION.SDK_INT < 29) return null
        return try {
            val dm = c.getSystemService(Context.DISPLAY_SERVICE) as android.hardware.display.DisplayManager
            val d = dm.getDisplay(android.view.Display.DEFAULT_DISPLAY) ?: return null
            val cut = d.cutout ?: return null
            val mt = android.util.DisplayMetrics()
            @Suppress("DEPRECATION")
            d.getRealMetrics(mt)
            val rect = cut.boundingRects
                .filter { it.top <= mt.heightPixels * 0.15 }
                .minByOrNull { it.top } ?: return null
            val dens = mt.density
            val sid = c.resources.getIdentifier("status_bar_height", "dimen", "android")
            val sb = if (sid > 0) c.resources.getDimensionPixelSize(sid) else (24 * dens).toInt()
            val s = max(scalePct, 50) / 100f
            val hDp = (rect.height() / dens + 8f).coerceIn(24f, 48f)
            val capH = Math.round(hDp / s).coerceIn(20, 48)
            val x = Math.round((rect.exactCenterX() - mt.widthPixels / 2f) / dens)
            val top = Math.round((rect.exactCenterY() - hDp * dens / 2f - sb) / dens)
            mapOf<String, Any>("x" to x, "top" to top, "capH" to capH)
        } catch (e: Exception) {
            null
        }
    }

    fun config(cfg: Map<*, *>?) {
        ui?.applyConfig(IslandCfg(cfg))
    }

    fun state(st: Map<*, *>?) {
        ui?.setState(IslandState(st), false)
    }

    fun tick(pos: Long, dur: Long, lyric: String) {
        ui?.tick(pos, dur, lyric)
    }

    fun hide() {
        ui?.detach()
    }
}

private class EqView(c: Context) : View(c) {
    var color: Int = Color.WHITE
    var active: Boolean = true

    /// true = ikuti suara asli (butuh izin mikrofon); gagal -> animasi biasa.
    var live: Boolean = false
    var session: Int = 0

    private val p = Paint(Paint.ANTI_ALIAS_FLAG)
    private val an = ValueAnimator.ofFloat(0f, 1f)
    private var viz: android.media.audiofx.Visualizer? = null
    private val level = FloatArray(4)

    init {
        an.duration = 1000
        an.repeatCount = ValueAnimator.INFINITE
        an.interpolator = LinearInterpolator()
        an.addUpdateListener { invalidate() }
    }

    private fun refresh() {
        if (isAttachedToWindow && isShown) {
            if (!an.isStarted) an.start()
            startViz()
        } else {
            an.cancel()
            stopViz()
        }
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        refresh()
    }

    override fun onDetachedFromWindow() {
        an.cancel()
        stopViz()
        super.onDetachedFromWindow()
    }

    override fun onVisibilityChanged(changedView: View, visibility: Int) {
        super.onVisibilityChanged(changedView, visibility)
        refresh()
    }

    private fun startViz() {
        if (!live || session == 0 || viz != null) return
        try {
            val v = android.media.audiofx.Visualizer(session)
            v.setEnabled(false)
            v.setCaptureSize(android.media.audiofx.Visualizer.getCaptureSizeRange()[0])
            v.setDataCaptureListener(
                object : android.media.audiofx.Visualizer.OnDataCaptureListener {
                    override fun onWaveFormDataCapture(
                        vis: android.media.audiofx.Visualizer?, wf: ByteArray?, rate: Int
                    ) {
                    }

                    override fun onFftDataCapture(
                        vis: android.media.audiofx.Visualizer?, fft: ByteArray?, rate: Int
                    ) {
                        if (fft != null) consume(fft)
                    }
                },
                android.media.audiofx.Visualizer.getMaxCaptureRate() / 2, false, true
            )
            v.setEnabled(true)
            viz = v
        } catch (e: Exception) {
            // izin mikrofon belum ada / sesi tidak valid: pakai animasi biasa
            viz = null
        }
    }

    private fun stopViz() {
        val v = viz ?: return
        viz = null
        try {
            v.setEnabled(false)
            v.release()
        } catch (e: Exception) {
        }
        for (i in level.indices) level[i] = 0f
    }

    /// FFT: [Re0, Re(n/2), Re1, Im1, Re2, Im2, ...] -> 4 pita (bass..treble).
    private fun consume(fft: ByteArray) {
        val bins = fft.size / 2
        val edges = intArrayOf(1, 3, 9, 25, bins)
        for (b in 0 until 4) {
            var sum = 0f
            var cnt = 0
            val hi = min(edges[b + 1], bins)
            for (k in edges[b] until hi) {
                val re = fft[2 * k].toFloat()
                val im = fft[2 * k + 1].toFloat()
                sum += kotlin.math.sqrt(re * re + im * im)
                cnt++
            }
            val raw = if (cnt > 0) sum / cnt else 0f
            val target = min(1f, kotlin.math.sqrt(raw / 70f))
            level[b] = max(target, level[b] * 0.82f)
        }
        postInvalidateOnAnimation()
    }

    override fun onDraw(cv: Canvas) {
        val n = 4
        val gap = width * 0.14f
        val bw = (width - gap * (n - 1)) / n
        val t = SystemClock.uptimeMillis() / 1000.0
        p.color = color
        val real = viz != null
        for (i in 0 until n) {
            val f = when {
                !active -> 0.18f
                real -> 0.18f + 0.82f * level[i]
                else -> 0.28f + 0.72f * abs(sin(t * (3.2 + i * 1.3) + i * 1.7)).toFloat()
            }
            val h = height * f
            val l = i * (bw + gap)
            cv.drawRoundRect(l, (height - h) / 2f, l + bw, (height + h) / 2f, bw / 2f, bw / 2f, p)
        }
    }
}

private class ProgView(c: Context) : View(c) {
    var track: Int = 0x33FFFFFF
    var fill: Int = Color.WHITE
    var frac: Float = 0f
        set(v) {
            field = v.coerceIn(0f, 1f)
            invalidate()
        }
    private val p = Paint(Paint.ANTI_ALIAS_FLAG)
    private val r = RectF()

    override fun onDraw(cv: Canvas) {
        val h = height.toFloat()
        p.color = track
        r.set(0f, 0f, width.toFloat(), h)
        cv.drawRoundRect(r, h / 2f, h / 2f, p)
        if (frac > 0f) {
            p.color = fill
            r.set(0f, 0f, max(h, width * frac), h)
            cv.drawRoundRect(r, h / 2f, h / 2f, p)
        }
    }
}

private class IslandUi(
    private val ctx: Context,
    private val send: (String, Map<String, Any?>) -> Unit
) {
    var cfg = IslandCfg(null)
    private var st = IslandState(null)
    private var attached = false

    private val wm = ctx.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val main = Handler(Looper.getMainLooper())
    private val dens = ctx.resources.displayMetrics.density
    private val slop = ViewConfiguration.get(ctx).scaledTouchSlop
    private val root = FrameLayout(ctx)
    private val bg = GradientDrawable()
    private var lp: WindowManager.LayoutParams? = null

    private var compact: FrameLayout? = null
    private var expanded: LinearLayout? = null
    private var isExpanded = false
    private var capW = 0
    private var capH = 0
    private var cardW = 0
    private var cardH = 0
    private var anim: ValueAnimator? = null
    private var hiddenUntilNext = false
    private var lastId = ""

    private var coverBmp: Bitmap? = null
    private var coverUrl = ""
    private var coverTone = 0xFF1B2128.toInt()

    private var cCover: ImageView? = null
    private var cEq: EqView? = null
    private var eCover: ImageView? = null
    private var eEq: EqView? = null
    private var eTitle: TextView? = null
    private var eArtist: TextView? = null
    private var eLyric: TextView? = null
    private var ePlay: ImageView? = null
    private var eLike: ImageView? = null
    private var eElapsed: TextView? = null
    private var eRemain: TextView? = null
    private var eProg: ProgView? = null

    private val collapseRun = Runnable { setExpanded(false) }

    // ---- ukuran ----
    private fun sc(): Float = cfg.scale / 100f
    private fun dp(v: Float): Int = (v * dens * sc() + 0.5f).toInt()
    private fun raw(v: Int): Int = (v * dens).toInt()

    private fun statusBarH(): Int {
        val id = ctx.resources.getIdentifier("status_bar_height", "dimen", "android")
        return if (id > 0) ctx.resources.getDimensionPixelSize(id) else raw(24)
    }

    private fun drawable(name: String): Int =
        ctx.resources.getIdentifier(name, "drawable", ctx.packageName)

    // ---- warna menurut gaya ----
    private fun bgColor(): Int = when (cfg.style) {
        1 -> 0xFF1B2128.toInt()
        2 -> coverTone
        3 -> 0xFFF3F5F7.toInt()
        else -> Color.BLACK
    }

    private fun light() = cfg.style == 3
    private fun fg(): Int = if (light()) 0xFF101418.toInt() else 0xFFFFFFFF.toInt()
    private fun sub(): Int = if (light()) 0xFF59626B.toInt() else 0xFFB0B7BF.toInt()
    private fun accent(): Int {
        if (!light()) return cfg.accent
        val r = (Color.red(cfg.accent) * 0.45f).toInt()
        val g = (Color.green(cfg.accent) * 0.45f).toInt()
        val b = (Color.blue(cfg.accent) * 0.45f).toInt()
        return Color.rgb(r, g, b)
    }

    private fun onAccent(): Int {
        val a = accent()
        val l = (0.299 * Color.red(a) + 0.587 * Color.green(a) + 0.114 * Color.blue(a)) / 255.0
        return if (l > 0.55) 0xFF0D1B22.toInt() else Color.WHITE
    }

    private fun applyBg() {
        val op = cfg.opacity.coerceIn(10, 100)
        fun withOp(c: Int): Int {
            val a = Color.alpha(c) * op / 100
            return (c and 0x00FFFFFF) or (a shl 24)
        }
        if (cfg.style == 1) {
            // Kaca: gradasi tipis (atas lebih terang) + tepi bercahaya.
            bg.orientation = GradientDrawable.Orientation.TOP_BOTTOM
            bg.setColors(intArrayOf(withOp(0xE62A333D.toInt()), withOp(0xE6141A20.toInt())))
            bg.setStroke(max(1, raw(1)), withOp(0x55FFFFFF))
        } else {
            bg.setColor(withOp(bgColor()))
            bg.setStroke(0, 0)
        }
    }

    private fun radiusFor(expandedFrac: Float): Float {
        val cap = capH / 2f
        val card = dp(30f).toFloat()
        val base = cap + (card - cap) * expandedFrac
        return base * (cfg.radius.coerceIn(0, 100) / 100f)
    }

    // ---- window ----
    fun attach() {
        if (attached) {
            applyConfig(cfg)
            return
        }
        if (hiddenUntilNext) return
        val type = if (Build.VERSION.SDK_INT >= 26)
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else
            @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE
        val p = WindowManager.LayoutParams(
            10, 10, type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        )
        p.gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
        if (Build.VERSION.SDK_INT >= 28) {
            p.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
        lp = p
        root.background = bg
        root.clipToOutline = true
        root.outlineProvider = ViewOutlineProvider.BACKGROUND
        root.setOnTouchListener { _, ev -> onTouch(ev) }
        isExpanded = false
        build()
        place()
        p.width = capW
        p.height = capH
        root.alpha = 0f
        wm.addView(root, p)
        attached = true
        root.animate().alpha(1f).setDuration(220).start()
    }

    fun detach() {
        main.removeCallbacks(collapseRun)
        anim?.cancel()
        if (!attached) return
        attached = false
        try {
            wm.removeView(root)
        } catch (e: Exception) {
        }
    }

    private fun place() {
        val p = lp ?: return
        p.x = raw(cfg.x)
        p.y = statusBarH() + raw(cfg.top)
    }

    private fun push() {
        val p = lp ?: return
        if (attached) {
            try {
                wm.updateViewLayout(root, p)
            } catch (e: Exception) {
            }
        }
    }

    fun applyConfig(c: IslandCfg) {
        cfg = c
        if (!attached) return
        anim?.cancel()
        val keep = isExpanded
        build()
        isExpanded = keep
        compact?.alpha = if (keep) 0f else 1f
        expanded?.alpha = if (keep) 1f else 0f
        compact?.visibility = if (keep) View.GONE else View.VISIBLE
        expanded?.visibility = if (keep) View.VISIBLE else View.GONE
        val p = lp ?: return
        place()
        p.width = if (keep) cardW else capW
        p.height = if (keep) cardH else capH
        bg.cornerRadius = radiusFor(if (keep) 1f else 0f)
        root.invalidateOutline()
        push()
    }

    // ---- isi ----
    private fun build() {
        root.removeAllViews()
        capW = dp(cfg.capW.toFloat())
        capH = dp(cfg.capH.toFloat())
        cardW = dp(cfg.cardW.toFloat())
        applyBg()
        val fgC = fg()
        val subC = sub()
        val acC = accent()

        // kapsul ringkas
        val cp = FrameLayout(ctx)
        cp.layoutParams = FrameLayout.LayoutParams(capW, capH, Gravity.CENTER)
        val pad = dp(4f)
        val cs = max(capH - pad * 2, 4)
        val cc = roundImage(cs, cs * 0.3f)
        val ccLp = FrameLayout.LayoutParams(cs, cs, Gravity.START or Gravity.CENTER_VERTICAL)
        ccLp.leftMargin = pad
        cp.addView(cc, ccLp)
        val ceq = EqView(ctx)
        ceq.color = acC
        ceq.live = cfg.live
        ceq.session = IslandOverlay.session
        val ceLp = FrameLayout.LayoutParams(
            dp(16f), max((capH * 0.42f).toInt(), 6), Gravity.END or Gravity.CENTER_VERTICAL
        )
        ceLp.rightMargin = dp(12f)
        cp.addView(ceq, ceLp)
        compact = cp
        cCover = cc
        cEq = ceq

        // kartu diperluas
        val ex = LinearLayout(ctx)
        ex.orientation = LinearLayout.VERTICAL
        ex.layoutParams = FrameLayout.LayoutParams(
            cardW, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP or Gravity.CENTER_HORIZONTAL
        )
        val pd = dp(16f)
        ex.setPadding(pd, pd, pd, dp(10f))

        val top = LinearLayout(ctx)
        top.orientation = LinearLayout.HORIZONTAL
        top.gravity = Gravity.CENTER_VERTICAL
        val ec = roundImage(dp(56f), dp(14f).toFloat())
        top.addView(ec, LinearLayout.LayoutParams(dp(56f), dp(56f)))
        val col = LinearLayout(ctx)
        col.orientation = LinearLayout.VERTICAL
        val colLp = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        colLp.leftMargin = dp(12f)
        colLp.rightMargin = dp(8f)
        val tt = text(15f, fgC, true)
        col.addView(tt)
        var ta: TextView? = null
        if (cfg.artist) {
            ta = text(12.5f, subC, false)
            col.addView(ta)
        }
        var tl: TextView? = null
        if (cfg.lyric) {
            tl = text(12f, acC, false)
            val l = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT
            )
            l.topMargin = dp(2f)
            col.addView(tl, l)
        }
        top.addView(col, colLp)
        val eq2 = EqView(ctx)
        eq2.color = acC
        eq2.live = cfg.live
        eq2.session = IslandOverlay.session
        top.addView(eq2, LinearLayout.LayoutParams(dp(20f), dp(18f)))
        ex.addView(top)

        var el: TextView? = null
        var er: TextView? = null
        var pr: ProgView? = null
        if (cfg.progress) {
            val row = LinearLayout(ctx)
            row.orientation = LinearLayout.HORIZONTAL
            row.gravity = Gravity.CENTER_VERTICAL
            el = text(11f, subC, false)
            er = text(11f, subC, false)
            el.gravity = Gravity.START
            er.gravity = Gravity.END
            pr = ProgView(ctx)
            pr.fill = acC
            pr.track = if (light()) 0x26000000 else 0x33FFFFFF
            row.addView(el, LinearLayout.LayoutParams(dp(34f), LinearLayout.LayoutParams.WRAP_CONTENT))
            val pl = LinearLayout.LayoutParams(0, dp(4f), 1f)
            pl.leftMargin = dp(8f)
            pl.rightMargin = dp(8f)
            row.addView(pr, pl)
            row.addView(er, LinearLayout.LayoutParams(dp(38f), LinearLayout.LayoutParams.WRAP_CONTENT))
            val rl = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT
            )
            rl.topMargin = dp(12f)
            ex.addView(row, rl)
        }

        var play: ImageView? = null
        var like: ImageView? = null
        if (cfg.buttons) {
            val row = LinearLayout(ctx)
            row.orientation = LinearLayout.HORIZONTAL
            row.gravity = Gravity.CENTER_VERTICAL
            row.addView(View(ctx), LinearLayout.LayoutParams(0, dp(48f), 1f))
            row.addView(slot(iconBtn("ic_prev", fgC, 11f) { act("prev") }))
            play = ImageView(ctx)
            play.setImageResource(drawable("ic_play"))
            play.setColorFilter(onAccent())
            val pad2 = dp(12f)
            play.setPadding(pad2, pad2, pad2, pad2)
            val circle = GradientDrawable()
            circle.shape = GradientDrawable.OVAL
            circle.setColor(acC)
            play.background = circle
            play.setOnClickListener { act("playpause") }
            val pf = FrameLayout(ctx)
            pf.addView(play, FrameLayout.LayoutParams(dp(48f), dp(48f), Gravity.CENTER))
            row.addView(pf, LinearLayout.LayoutParams(0, dp(52f), 1f))
            row.addView(slot(iconBtn("ic_next", fgC, 11f) { act("next") }))
            like = iconBtn("ic_heart", fgC, 13f) { act("like") }
            row.addView(slot(like))
            val bl = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT
            )
            bl.topMargin = dp(4f)
            ex.addView(row, bl)
        }
        expanded = ex
        eCover = ec
        eEq = eq2
        eTitle = tt
        eArtist = ta
        eLyric = tl
        ePlay = play
        eLike = like
        eElapsed = el
        eRemain = er
        eProg = pr

        root.addView(cp)
        root.addView(ex)
        ex.measure(
            View.MeasureSpec.makeMeasureSpec(cardW, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED)
        )
        cardH = ex.measuredHeight
        cp.visibility = if (isExpanded) View.GONE else View.VISIBLE
        ex.visibility = if (isExpanded) View.VISIBLE else View.GONE
        bg.cornerRadius = radiusFor(if (isExpanded) 1f else 0f)
        bind()
    }

    private fun roundImage(size: Int, radius: Float): ImageView {
        val iv = ImageView(ctx)
        iv.scaleType = ImageView.ScaleType.CENTER_CROP
        iv.setBackgroundColor(0x33808080)
        iv.clipToOutline = true
        iv.outlineProvider = object : ViewOutlineProvider() {
            override fun getOutline(v: View, o: Outline) {
                o.setRoundRect(0, 0, v.width, v.height, radius)
            }
        }
        return iv
    }

    private fun text(size: Float, color: Int, bold: Boolean): TextView {
        val t = TextView(ctx)
        t.setTextSize(TypedValue.COMPLEX_UNIT_PX, size * dens * sc())
        t.setTextColor(color)
        t.maxLines = 1
        t.setLines(1)
        t.ellipsize = TextUtils.TruncateAt.END
        t.includeFontPadding = false
        if (bold) t.setTypeface(t.typeface, android.graphics.Typeface.BOLD)
        return t
    }

    private fun iconBtn(name: String, color: Int, padDp: Float, click: () -> Unit): ImageView {
        val iv = ImageView(ctx)
        iv.setImageResource(drawable(name))
        iv.setColorFilter(color)
        val p = dp(padDp)
        iv.setPadding(p, p, p, p)
        iv.setOnClickListener { click() }
        return iv
    }

    private fun slot(v: View): View {
        val f = FrameLayout(ctx)
        f.addView(v, FrameLayout.LayoutParams(dp(48f), dp(48f), Gravity.CENTER))
        f.layoutParams = LinearLayout.LayoutParams(0, dp(48f), 1f)
        return f
    }

    private fun act(name: String) {
        if (cfg.haptic) root.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        send("action", mapOf("name" to name))
        if (isExpanded) {
            main.removeCallbacks(collapseRun)
            main.postDelayed(collapseRun, max(cfg.hold, 2) * 1000L)
        }
    }

    // ---- data ----
    fun setState(s: IslandState, demo: Boolean) {
        val changed = s.id != lastId && s.id.isNotEmpty()
        st = s
        if (changed) {
            lastId = s.id
            hiddenUntilNext = false
        }
        loadCover(s.cover)
        if (attached) {
            bind()
            if (changed && !demo) {
                setExpanded(true)
                main.removeCallbacks(collapseRun)
                main.postDelayed(collapseRun, max(cfg.hold, 1) * 1000L)
            }
        }
    }

    private fun bind() {
        eTitle?.text = st.title
        eArtist?.text = st.artist
        ePlay?.setImageResource(drawable(if (st.playing) "ic_pause" else "ic_play"))
        eLike?.setImageResource(drawable(if (st.liked) "ic_heart_on" else "ic_heart"))
        eLike?.setColorFilter(if (st.liked) accent() else fg())
        cEq?.active = st.playing
        eEq?.active = st.playing
        val b = coverBmp
        cCover?.setImageBitmap(b)
        eCover?.setImageBitmap(b)
        tick(st.posMs, st.durMs, st.lyric)
    }

    fun tick(pos: Long, dur: Long, lyric: String) {
        eProg?.frac = if (dur > 0) pos.toFloat() / dur else 0f
        eElapsed?.text = fmt(pos)
        eRemain?.text = if (dur > 0) "-" + fmt(max(0L, dur - pos)) else "--:--"
        eLyric?.text = lyric
    }

    private fun fmt(ms: Long): String {
        val s = ms / 1000
        return "%d:%02d".format(s / 60, s % 60)
    }

    private fun loadCover(url: String) {
        if (url == coverUrl) return
        coverUrl = url
        coverBmp = null
        if (url.isEmpty()) return
        Thread {
            val bm = try {
                download(url)
            } catch (e: Exception) {
                null
            }
            main.post {
                if (coverUrl == url && bm != null) {
                    coverBmp = bm
                    coverTone = tone(bm)
                    if (attached) {
                        cCover?.setImageBitmap(bm)
                        eCover?.setImageBitmap(bm)
                        if (cfg.style == 2) {
                            applyBg()
                        }
                    }
                }
            }
        }.start()
    }

    private fun download(u: String): Bitmap? {
        val c = URL(u).openConnection() as HttpURLConnection
        c.connectTimeout = 6000
        c.readTimeout = 6000
        try {
            val bm = BitmapFactory.decodeStream(c.inputStream) ?: return null
            if (bm.width > 360) {
                val h = bm.height * 360 / bm.width
                return Bitmap.createScaledBitmap(bm, 360, max(h, 1), true)
            }
            return bm
        } finally {
            c.disconnect()
        }
    }

    private fun tone(bm: Bitmap): Int {
        val s = Bitmap.createScaledBitmap(bm, 12, 12, true)
        var r = 0.0
        var g = 0.0
        var b = 0.0
        var sum = 0.0
        for (y in 0 until 12) {
            for (x in 0 until 12) {
                val p = s.getPixel(x, y)
                val rr = Color.red(p)
                val gg = Color.green(p)
                val bb = Color.blue(p)
                val mx = max(rr, max(gg, bb))
                val mn = min(rr, min(gg, bb))
                if (mx < 25) continue
                val sat = (mx - mn).toDouble() / mx
                val w = 0.15 + sat * sat * 3
                r += rr * w
                g += gg * w
                b += bb * w
                sum += w
            }
        }
        if (sum == 0.0) return 0xFF1B2128.toInt()
        val hsv = FloatArray(3)
        Color.RGBToHSV((r / sum).toInt(), (g / sum).toInt(), (b / sum).toInt(), hsv)
        hsv[1] = min(hsv[1], 0.6f)
        hsv[2] = 0.24f
        return Color.HSVToColor(hsv)
    }

    // ---- animasi ----
    fun demo() {
        setExpanded(true)
        main.removeCallbacks(collapseRun)
        main.postDelayed(collapseRun, max(cfg.hold, 2) * 1000L + 1500L)
    }

    private fun setExpanded(on: Boolean) {
        if (!attached || isExpanded == on) return
        val p = lp ?: return
        isExpanded = on
        val cp = compact ?: return
        val ex = expanded ?: return
        val fromW = p.width
        val fromH = p.height
        val toW = if (on) cardW else capW
        val toH = if (on) cardH else capH
        anim?.cancel()
        cp.visibility = View.VISIBLE
        ex.visibility = View.VISIBLE
        val a = ValueAnimator.ofFloat(0f, 1f)
        a.duration = 340
        a.interpolator = DecelerateInterpolator(1.6f)
        a.addUpdateListener {
            val t = it.animatedFraction
            p.width = (fromW + (toW - fromW) * t).toInt()
            p.height = (fromH + (toH - fromH) * t).toInt()
            val e = if (on) t else 1f - t
            bg.cornerRadius = radiusFor(e)
            root.invalidateOutline()
            cp.alpha = (1f - e * 2.2f).coerceIn(0f, 1f)
            ex.alpha = ((e - 0.35f) * 2.2f).coerceIn(0f, 1f)
            push()
        }
        a.addListener(object : android.animation.AnimatorListenerAdapter() {
            override fun onAnimationEnd(an: android.animation.Animator) {
                if (isExpanded) cp.visibility = View.GONE else ex.visibility = View.GONE
            }
        })
        anim = a
        a.start()
    }

    private fun dismissUntilNext() {
        hiddenUntilNext = true
        main.removeCallbacks(collapseRun)
        root.animate().alpha(0f).translationY(-capH.toFloat()).setDuration(200).withEndAction {
            root.translationY = 0f
            detach()
        }.start()
    }

    // ---- sentuhan ----
    private var downX = 0f
    private var downY = 0f
    private var startX = 0
    private var startY = 0
    private var moved = false
    private var dragging = false
    private val longRun = Runnable {
        dragging = true
        main.removeCallbacks(collapseRun)
        root.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
    }

    private fun onTouch(ev: MotionEvent): Boolean {
        val p = lp ?: return false
        when (ev.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = ev.rawX
                downY = ev.rawY
                startX = p.x
                startY = p.y
                moved = false
                dragging = false
                main.postDelayed(longRun, 450)
            }
            MotionEvent.ACTION_MOVE -> {
                val dx = ev.rawX - downX
                val dy = ev.rawY - downY
                if (!dragging && (abs(dx) > slop || abs(dy) > slop)) {
                    moved = true
                    main.removeCallbacks(longRun)
                }
                if (dragging) {
                    p.x = startX + dx.toInt()
                    p.y = startY + dy.toInt()
                    push()
                }
            }
            MotionEvent.ACTION_UP -> {
                main.removeCallbacks(longRun)
                val dx = ev.rawX - downX
                val dy = ev.rawY - downY
                if (dragging) {
                    dragging = false
                    send(
                        "action", mapOf(
                            "name" to "moved",
                            "x" to (p.x / dens).toInt(),
                            "top" to ((p.y - statusBarH()) / dens).toInt()
                        )
                    )
                    if (isExpanded) main.postDelayed(collapseRun, max(cfg.hold, 2) * 1000L)
                } else if (moved) {
                    if (dy < -raw(18) && abs(dy) > abs(dx)) dismissUntilNext()
                } else {
                    onTap()
                }
            }
            MotionEvent.ACTION_CANCEL -> {
                main.removeCallbacks(longRun)
                dragging = false
            }
        }
        return true
    }

    private fun onTap() {
        if (cfg.haptic) root.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        if (isExpanded) {
            openApp()
            return
        }
        when (cfg.tap) {
            1 -> openApp()
            2 -> send("action", mapOf("name" to "playpause"))
            else -> {
                setExpanded(true)
                main.removeCallbacks(collapseRun)
                main.postDelayed(collapseRun, max(cfg.hold, 2) * 1000L)
            }
        }
    }

    private fun openApp() {
        try {
            val i = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName) ?: return
            i.addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            )
            ctx.startActivity(i)
        } catch (e: Exception) {
        }
    }
}
