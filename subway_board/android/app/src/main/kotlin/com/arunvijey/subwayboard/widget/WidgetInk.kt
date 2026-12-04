// Text for the home-screen widget, drawn with the app's own fonts. Launchers
// ignore custom font resources in widgets, so text is rendered to bitmaps:
// plain text as an alpha mask the ImageView tints (small), text with emoji in
// full color.
package com.arunvijey.subwayboard.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Build
import android.text.TextPaint
import android.text.TextUtils
import android.util.LruCache
import android.widget.RemoteViews
import kotlin.math.ceil
import kotlin.math.max

/** A text style: the app's cond()/inter() helpers. [ls] is letter-spacing in em. */
class Style(val face: Typeface, val sp: Float, val ls: Float = 0f, val tnum: Boolean = false)

object Ink {
    private val faces = HashMap<String, Typeface>()

    /**
     * Drawn text, ticks and pills, kept between redraws. The widget redraws
     * every minute while something is live, but nearly all of it (titles,
     * times, headings) is the same as last time; this skips drawing it again.
     * Bitmaps here are never changed after they're made.
     */
    private val drawn = object : LruCache<String, Bitmap>(3 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.allocationByteCount
    }

    private inline fun cached(key: String, make: () -> Bitmap): Bitmap =
        drawn.get(key) ?: make().also { drawn.put(key, it) }

    /** What a [Style] draws like, for cache keys (fonts are cached, so identity is enough). */
    private fun styleKey(c: Context, st: Style): String {
        val m = c.resources
        return "${System.identityHashCode(st.face)}/${st.sp}/${st.ls}/${st.tnum}/${m.displayMetrics.density}/${m.configuration.fontScale}"
    }

    /** Barlow Condensed at 700 or 800 (the only weights bundled), from the app's assets. */
    fun cond(c: Context, weight: Int): Typeface = face(c, "cond$weight") {
        load(c, if (weight <= 700) "BarlowCondensed-Bold.ttf" else "BarlowCondensed-ExtraBold.ttf", null)
    }

    /** Inter (variable font) at [weight]. */
    fun inter(c: Context, weight: Int): Typeface = face(c, "inter$weight") { load(c, "Inter.ttf", weight) }

    private fun face(c: Context, key: String, make: () -> Typeface) = synchronized(faces) { faces.getOrPut(key, make) }

    private fun load(c: Context, file: String, weight: Int?): Typeface {
        val path = "flutter_assets/assets/fonts/$file"
        return try {
            if (weight != null && Build.VERSION.SDK_INT >= 26) {
                Typeface.Builder(c.assets, path).setFontVariationSettings("'wght' $weight").build()
            } else {
                Typeface.createFromAsset(c.assets, path)
            }
        } catch (e: Exception) {
            Typeface.create("sans-serif-condensed", Typeface.BOLD)
        }
    }

    fun dp(c: Context, v: Float) = v * c.resources.displayMetrics.density

    fun paint(c: Context, st: Style) = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
        typeface = st.face
        textSize = st.sp * c.resources.displayMetrics.density * c.resources.configuration.fontScale
        letterSpacing = st.ls
        if (st.tnum) fontFeatureSettings = "tnum"
    }

    fun width(c: Context, text: String, st: Style) = ceil(paint(c, st).measureText(text)).toInt() + 2

    /**
     * Puts [text] into ImageView [id] in [color], ellipsized to [maxPx] (0 = no
     * limit). [seam] cuts the departure-board seam through the middle of the
     * digits, letting the row color show through. [strike] crosses it out (done).
     */
    fun text(rv: RemoteViews, id: Int, c: Context, text: String, st: Style, color: Int, maxPx: Int = 0, seam: Boolean = false, strike: Boolean = false) {
        val p = paint(c, st)
        val shown = if (maxPx > 0) TextUtils.ellipsize(text, p, maxPx.toFloat(), TextUtils.TruncateAt.END).toString() else text
        val emoji = shown.any { Character.isSurrogate(it) || it.code in 0x2190..0x2BFF }
        // Plain text is an alpha mask tinted below, so its color isn't part of the key.
        val key = "t|${styleKey(c, st)}|$seam|$strike|${if (emoji) color else 0}|$shown"
        rv.setImageViewBitmap(id, cached(key) { drawText(c, p, shown, emoji, color, seam, strike) })
        // Rows are recycled, so always reset the tint; transparent leaves color bitmaps untouched.
        rv.setInt(id, "setColorFilter", if (emoji) Color.TRANSPARENT else color)
    }

    private fun drawText(c: Context, p: TextPaint, shown: String, emoji: Boolean, color: Int, seam: Boolean, strike: Boolean): Bitmap {
        val fm = p.fontMetrics
        val w = max(1, ceil(p.measureText(shown)).toInt() + 2)
        val h = max(1, ceil(fm.descent - fm.ascent).toInt())
        val b = Bitmap.createBitmap(w, h, if (emoji) Bitmap.Config.ARGB_8888 else Bitmap.Config.ALPHA_8)
        val cv = Canvas(b)
        p.color = if (emoji) color else Color.BLACK
        cv.drawText(shown, 1f, -fm.ascent, p)
        if (strike) {
            val x = android.graphics.Rect().also { p.getTextBounds("x", 0, 1, it) }
            val y = -fm.ascent + x.exactCenterY()
            cv.drawRect(0f, y - dp(c, 1f), w.toFloat(), y + dp(c, 1f), Paint().apply { this.color = if (emoji) color else Color.BLACK })
        }
        if (seam) {
            val digit = android.graphics.Rect().also { p.getTextBounds("0", 0, 1, it) }
            val y = -fm.ascent + digit.exactCenterY()
            val t = dp(c, 1f)
            cv.drawRect(0f, y - t, w.toFloat(), y + t, Paint().apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.CLEAR) })
        }
        return b
    }

    /**
     * The app's TaskCheck: a ring in the line color, filled with a tick when
     * done. [size] is the circle in dp; the bitmap has [pad] dp around it so the
     * tap target is bigger than the circle.
     */
    fun check(c: Context, done: Boolean, color: Int, size: Float = 24f, pad: Float = 9f): Bitmap =
        cached("c|$done|$color|$size|$pad|${c.resources.displayMetrics.density}") { drawCheck(c, done, color, size, pad) }

    private fun drawCheck(c: Context, done: Boolean, color: Int, size: Float, pad: Float): Bitmap {
        val px = ceil(dp(c, size + pad * 2)).toInt()
        val b = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
        val cv = Canvas(b)
        val r = dp(c, size) / 2
        val cx = px / 2f
        val stroke = dp(c, if (size > 22) 2.4f else 2f)
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
        if (done) {
            cv.drawCircle(cx, cx, r, p)
            val on = if (0.299 * Color.red(color) + 0.587 * Color.green(color) + 0.114 * Color.blue(color) > 140) BLACK else WHITE
            val k = dp(c, size) / 24f
            val path = android.graphics.Path().apply {
                moveTo(cx - 5.4f * k, cx + .4f * k)
                lineTo(cx - 1.6f * k, cx + 4.2f * k)
                lineTo(cx + 5.6f * k, cx - 3.6f * k)
            }
            cv.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                this.color = on
                style = Paint.Style.STROKE
                strokeWidth = dp(c, 2.6f) * size / 24f
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
            })
        } else {
            p.style = Paint.Style.STROKE
            p.strokeWidth = stroke
            cv.drawCircle(cx, cx, r - stroke / 2, p)
        }
        return b
    }

    /**
     * ALL DEPARTED as the app shows it once the flip has landed: a split-flap
     * tile per letter (26 x 40 dp), the accent letters, the split across each
     * tile, and [sub] under it. Scaled down to [maxW] px when the widget is narrow.
     */
    fun departed(c: Context, sub: String, letter: Style, small: Style, pal: Pal, maxW: Int): Bitmap =
        cached("ad|${styleKey(c, letter)}|${styleKey(c, small)}|${pal.light}|${pal.accentInk}|${pal.rowNext}|$maxW|$sub") {
            drawDeparted(c, sub, letter, small, pal, maxW)
        }

    private fun drawDeparted(c: Context, sub: String, letter: Style, small: Style, pal: Pal, maxW: Int): Bitmap {
        val word = "ALL DEPARTED"
        val tw = dp(c, 26f); val th = dp(c, 40f); val pad = dp(c, 1.5f); val gap = dp(c, 12f)
        val boardW = word.sumOf { (if (it == ' ') gap else tw + pad * 2).toDouble() }.toFloat()
        val sp = paint(c, small).apply { color = pal.sub }
        val subW = sp.measureText(sub)
        val fm = sp.fontMetrics
        val subGap = dp(c, 14f)
        val w0 = max(boardW, subW)
        val h0 = th + subGap + (fm.descent - fm.ascent)
        val k = if (maxW in 1 until ceil(w0).toInt()) maxW / w0 else 1f
        val b = Bitmap.createBitmap(max(1, ceil(w0 * k).toInt()), max(1, ceil(h0 * k).toInt()), Bitmap.Config.ARGB_8888)
        val cv = Canvas(b)
        cv.scale(k, k)
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = pal.rowNext }
        val edge = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = pal.panelRule; style = Paint.Style.STROKE; strokeWidth = dp(c, 1f) }
        val split = Paint().apply { color = blend(pal.board, pal.rowNext, .85) }
        val lp = paint(c, letter).apply { color = pal.accentInk; textAlign = Paint.Align.CENTER }
        val lfm = lp.fontMetrics
        var x = (w0 - boardW) / 2
        val r = dp(c, 5f)
        for (ch in word) {
            if (ch == ' ') { x += gap; continue }
            val box = RectF(x + pad, 0f, x + pad + tw, th)
            cv.drawRoundRect(box, r, r, fill)
            val half = edge.strokeWidth / 2
            cv.drawRoundRect(RectF(box.left + half, box.top + half, box.right - half, box.bottom - half), r, r, edge)
            cv.drawText(ch.toString(), box.centerX(), th / 2 - (lfm.ascent + lfm.descent) / 2, lp)
            val st = dp(c, 1.2f)
            cv.drawRect(box.left + half, th / 2 - st / 2, box.right - half, th / 2 + st / 2, split)
            x += tw + pad * 2
        }
        cv.drawText(sub, (w0 - subW) / 2, th + subGap - fm.ascent, sp)
        return b
    }

    /** A rounded pill with centered text (TODAY button, LIVE tag). */
    fun pill(c: Context, text: String, st: Style, bg: Int, fg: Int, padH: Float, height: Float, radius: Float): Bitmap =
        cached("p|${styleKey(c, st)}|$bg|$fg|$padH|$height|$radius|$text") { drawPill(c, text, st, bg, fg, padH, height, radius) }

    private fun drawPill(c: Context, text: String, st: Style, bg: Int, fg: Int, padH: Float, height: Float, radius: Float): Bitmap {
        val p = paint(c, st).apply { color = fg }
        val tw = p.measureText(text)
        val w = ceil(tw + dp(c, padH) * 2).toInt()
        val h = ceil(dp(c, height)).toInt()
        val b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val cv = Canvas(b)
        cv.drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), dp(c, radius), dp(c, radius), Paint(Paint.ANTI_ALIAS_FLAG).apply { color = bg })
        val fm = p.fontMetrics
        cv.drawText(text, (w - tw) / 2, h / 2f - (fm.ascent + fm.descent) / 2, p)
        return b
    }

    /**
     * The LIVE tag and its pulse halo, as two bitmaps of the same size: the
     * tag sits inside a margin the halo blooms into. The widget cross-fades
     * the halo over the tag, standing in for the app's pulsing ring.
     */
    fun liveTag(c: Context, st: Style, bg: Int, fg: Int, ring: Int, padH: Float, height: Float, radius: Float): Pair<Bitmap, Bitmap> {
        val k = "l|${styleKey(c, st)}|$bg|$fg|$ring|$padH|$height|$radius"
        val base0 = drawn.get("$k|base")
        val halo0 = drawn.get("$k|halo")
        if (base0 != null && halo0 != null) return base0 to halo0
        return drawLiveTag(c, st, bg, fg, ring, padH, height, radius).also {
            drawn.put("$k|base", it.first)
            drawn.put("$k|halo", it.second)
        }
    }

    private fun drawLiveTag(c: Context, st: Style, bg: Int, fg: Int, ring: Int, padH: Float, height: Float, radius: Float): Pair<Bitmap, Bitmap> {
        val tag = drawPill(c, "LIVE", st, bg, fg, padH, height, radius)
        val m = dp(c, 5f)
        val w = ceil(tag.width + m * 2).toInt()
        val h = ceil(tag.height + m * 2).toInt()
        val base = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        Canvas(base).drawBitmap(tag, m, m, null)
        val halo = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val cv = Canvas(halo)
        val r = dp(c, radius)
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        p.color = ring
        p.alpha = 70
        cv.drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), r + m, r + m, p)
        p.alpha = 140
        val m2 = m / 2
        cv.drawRoundRect(RectF(m2, m2, w - m2, h - m2), r + m2, r + m2, p)
        // Hollow where the tag is, so the tag underneath stays crisp.
        cv.drawRoundRect(RectF(m, m, w - m, h - m), r, r, Paint(Paint.ANTI_ALIAS_FLAG).apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.CLEAR) })
        return base to halo
    }

    /**
     * The header wash (page_head.dart RenderHeadWash): the accent fading into
     * the page, 1 px wide, for an ImageView to stretch over the header. Light
     * mode mixes in [peak] .46 of the accent at the top into the paper; dark
     * mode a capped peak into black, falling off faster. The header shows the
     * part of the app's gradient that the app's own header covers (its top
     * 78%), so it ends just as faintly tinted.
     */
    fun headWash(accent: Int, bg: Int, peak: Double, light: Boolean): Bitmap = cached("wash|$accent|$bg|$peak|$light") {
        val stops = floatArrayOf(0f, .45f, .8f, 1f)
        val fall = if (light) doubleArrayOf(1.0, .24 / .46, .08 / .46, 0.0) else doubleArrayOf(1.0, .47, .13, 0.0)
        val amounts = DoubleArray(4) { peak * fall[it] }
        val h = 96
        val b = Bitmap.createBitmap(1, h, Bitmap.Config.ARGB_8888)
        for (y in 0 until h) {
            val t = y / (h - 1f) * .78f
            val k = (1 until stops.size).first { t <= stops[it] }
            val f = (t - stops[k - 1]) / (stops[k] - stops[k - 1])
            b.setPixel(0, y, blend(accent, bg, amounts[k - 1] + (amounts[k] - amounts[k - 1]) * f))
        }
        b
    }

    /**
     * The board's DAY | WEEK segmented control (motion.dart Segmented): dark
     * track and white thumb in dark mode; in light mode, the field-coloured
     * track and a black thumb.
     */
    fun segmented(c: Context, labels: List<String>, selected: Int, segW: Float, height: Float, light: Boolean = false): Bitmap =
        cached("s|${labels.joinToString(",")}|$selected|$segW|$height|$light|${c.resources.displayMetrics.density}|${c.resources.configuration.fontScale}") {
            drawSegmented(c, labels, selected, segW, height, light)
        }

    private fun drawSegmented(c: Context, labels: List<String>, selected: Int, segW: Float, height: Float, light: Boolean): Bitmap {
        val st = Style(cond(c, 800), 13f, .08f)
        val pad = dp(c, 3f)
        val sw = dp(c, segW)
        val w = ceil(sw * labels.size + pad * 2).toInt()
        val h = ceil(dp(c, height)).toInt()
        val b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val cv = Canvas(b)
        val fill = Paint(Paint.ANTI_ALIAS_FLAG)
        fill.color = if (light) 0xFFE9E4D8.toInt() else 0xFF1C1C20.toInt()
        cv.drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), h / 2f, h / 2f, fill)
        val th = h - pad * 2
        val thumb = if (light) 0xFF111111.toInt() else WHITE
        fill.color = thumb
        cv.drawRoundRect(RectF(pad + sw * selected, pad, pad + sw * (selected + 1), pad + th), th / 2, th / 2, fill)
        val on = if (light) WHITE else BLACK
        val off = if (light) 0xFF57534E.toInt() else 0xFFA1A1AA.toInt()
        labels.forEachIndexed { i, label ->
            val p = paint(c, st).apply { color = if (i == selected) on else off }
            val fm = p.fontMetrics
            cv.drawText(label, pad + sw * i + (sw - p.measureText(label)) / 2, h / 2f - (fm.ascent + fm.descent) / 2, p)
        }
        return b
    }
}
