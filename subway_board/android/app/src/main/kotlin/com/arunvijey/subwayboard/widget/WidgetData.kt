// Data the home-screen widget draws from: the snapshot the app pushes (events,
// tasks, money logged), the widget's own state (selected day, DAY/WEEK), and
// the board's colors.
package com.arunvijey.subwayboard.widget

import android.app.UiModeManager
import android.content.Context
import android.content.res.Configuration
import android.content.res.Resources
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Date
import java.util.Locale

/** The app's accent (Subway yellow unless one is picked in Settings), and its glow. */
var YELLOW = 0xFFF7C400.toInt()
var YELLOW_HI = 0xFFFFDC3D.toInt()

/** The accent as text on the cream (light) board, 4.6 : 1 or better. */
var YELLOW_INK = 0xFF7D6200.toInt()
const val BLACK = 0xFF000000.toInt()
const val WHITE = 0xFFFFFFFF.toInt()
const val GRAY = 0xFF888888.toInt()

// Colour channels and parsing in plain Kotlin (the same results as
// android.graphics.Color), so this file runs in JVM unit tests.
fun red(c: Int) = (c shr 16) and 0xFF
fun green(c: Int) = (c shr 8) and 0xFF
fun blue(c: Int) = c and 0xFF
fun rgb(r: Int, g: Int, b: Int) = (0xFF shl 24) or (r shl 16) or (g shl 8) or b

/** "#rrggbb" (opaque) or "#aarrggbb", as Color.parseColor reads them; null for anything else. */
fun hexColor(hex: String): Int? {
    if (!hex.startsWith('#')) return null
    val v = hex.substring(1).toLongOrNull(16) ?: return null
    return when (hex.length) {
        7 -> (v or 0xFF000000L).toInt()
        9 -> v.toInt()
        else -> null
    }
}

/** The app's brightness test (BT.601 luma) for black-on-colour. */
fun luma(c: Int) = 0.299 * red(c) + 0.587 * green(c) + 0.114 * blue(c)

/** A line (category): badge text, name and color. */
class WLine(val id: String, val label: String, val color: Int, val name: String = "") {
    /** Same threshold as the app's darkTextOn. */
    val darkText = luma(color) > 165
}

/** One event, or one occurrence of a repeating event (the app expands repeats). */
class WEvent(
    val id: String,
    val title: String,
    val loc: String,
    val start: Long,
    val end: Long,
    val allDay: Boolean,
    val cat: String,
    val repeating: Boolean,
    /** Made with this task (quick add's "Also"): the row carries its tick. */
    val task: String? = null,
    /** The task counts as done on this occurrence's day. */
    val done: Boolean = false,
    /** A repeating task: its past days can't be un-ticked. */
    val taskRepeats: Boolean = false,
    /** Bill amount, formatted ("₹3,700"). */
    val amt: String? = null,
) {
    /** Same overlap rule as the app's occurrences(). */
    fun overlaps(d0: Long, d1: Long) = start < d1 && (end > d0 || start >= d0)
}

/** A task: open ones due in the window (or overdue), and ones ticked off in it. */
class WTask(
    val id: String,
    val title: String,
    val cat: String,
    /** YYYY-MM-DD */
    val due: String,
    /** Minutes after midnight, or null for any time. */
    val time: Int?,
    val star: Boolean,
    /** The day it was ticked off; null while open. */
    val doneDay: String?,
    val repeating: Boolean,
    /** A done copy of a repeating task: un-ticking it would make a duplicate. */
    val noUndo: Boolean,
    val amt: String?,
    val created: Long,
) {
    val done get() = doneDay != null
}

/** Money logged: a spend, refund or income (moves between accounts are left out). */
class WTxn(val id: String, val title: String, val emoji: String, val cat: String, val at: Long, val amt: String, val plus: Boolean)

/** What the app last pushed: events overlapping [from, to), tasks, money, lines, theme setting. */
class Snapshot(
    val theme: String,
    val weekStart: Int = 1,
    /** Week view shows the 7 days from the selected one, not the calendar week. */
    val rollingWeek: Boolean = false,
    val timeFormat: String = "system",
    val from: Long,
    val to: Long,
    val lines: List<WLine>,
    val events: List<WEvent>,
    val tasks: List<WTask> = emptyList(),
    val txns: List<WTxn> = emptyList(),
    /** Per day (YYYY-MM-DD): spent, and income ("+₹5,000"), formatted. */
    val days: Map<String, Pair<String?, String?>> = emptyMap(),
    /**
     * Dark mode's header wash: how much accent at the top (the app works it
     * out and caps it per accent). 0: pure black, as before 2.14.1 and with
     * "Colour in dark mode" off.
     */
    val darkWash: Double = 0.0,
    /**
     * Light mode's header wash: how much accent at the top (.46 at the usual
     * Accent strength → Backgrounds; the app works it out). Older snapshots
     * keep .46.
     */
    val lightWash: Double = LIGHT_WASH,
) {
    private val byId = lines.associateBy { it.id }
    fun line(id: String) = byId[id] ?: lines.firstOrNull() ?: WLine("A", "A", GRAY)
    fun covers(d0: Long, d1: Long) = d0 >= from && d1 <= to

    companion object {
        /** Light mode's usual header wash peak (the app's Pal.headWashPeak). */
        const val LIGHT_WASH = .46

        fun parse(raw: String): Snapshot {
            val o = JSONObject(raw)
            val ls = o.getJSONArray("lines")
            val es = o.getJSONArray("events")
            val ts = o.optJSONArray("tasks")
            val xs = o.optJSONArray("txns")
            val ds = o.optJSONObject("days")
            // The accent comes with the data; older snapshots keep the yellow.
            YELLOW = o.optString("accent").takeIf { it.length == 7 }?.let(::parseColor) ?: 0xFFF7C400.toInt()
            YELLOW_HI = o.optString("accentHi").takeIf { it.length == 7 }?.let(::parseColor) ?: 0xFFFFDC3D.toInt()
            YELLOW_INK = o.optString("accentInk").takeIf { it.length == 7 }?.let(::parseColor) ?: 0xFF7D6200.toInt()
            return Snapshot(
                theme = o.optString("theme", "system"),
                darkWash = o.optDouble("darkWash", 0.0).takeIf { it.isFinite() }?.coerceIn(0.0, 1.0) ?: 0.0,
                lightWash = o.optDouble("lightWash", LIGHT_WASH).takeIf { it.isFinite() }?.coerceIn(0.0, 1.0) ?: LIGHT_WASH,
                weekStart = o.optInt("weekStart", 1).let { if (it == 1 || it == 6 || it == 7) it else 1 },
                rollingWeek = o.optBoolean("rollingWeek", false),
                timeFormat = o.optString("timeFormat", "system"),
                from = o.getLong("from"),
                to = o.getLong("to"),
                lines = (0 until ls.length()).map {
                    val l = ls.getJSONObject(it)
                    WLine(l.getString("id"), l.optString("label", l.getString("id")), parseColor(l.optString("color")), l.optString("name"))
                },
                events = (0 until es.length()).map {
                    val e = es.getJSONObject(it)
                    WEvent(
                        e.getString("id"), e.optString("title"), e.optString("loc"), e.getLong("start"), e.getLong("end"),
                        e.optBoolean("allDay"), e.optString("cat"), e.optBoolean("rep"),
                        task = e.optString("task").ifEmpty { null },
                        done = e.optBoolean("done"),
                        taskRepeats = e.optBoolean("trep"),
                        amt = e.optString("amt").ifEmpty { null },
                    )
                },
                tasks = if (ts == null) emptyList() else (0 until ts.length()).map {
                    val t = ts.getJSONObject(it)
                    WTask(
                        t.getString("id"), t.optString("title"), t.optString("cat"), t.optString("due"),
                        if (t.has("time")) t.optInt("time") else null,
                        t.optBoolean("star"), t.optString("doneDay").ifEmpty { null }, t.optBoolean("rep"), t.optBoolean("noUndo"),
                        t.optString("amt").ifEmpty { null }, t.optLong("created"),
                    )
                },
                txns = if (xs == null) emptyList() else (0 until xs.length()).map {
                    val x = xs.getJSONObject(it)
                    WTxn(x.getString("id"), x.optString("title"), x.optString("emoji", "•"), x.optString("cat"), x.getLong("at"), x.optString("amt"), x.optBoolean("plus"))
                },
                days = if (ds == null) emptyMap() else ds.keys().asSequence().associateWith { k ->
                    val d = ds.getJSONObject(k)
                    d.optString("spent").ifEmpty { null } to d.optString("in").ifEmpty { null }
                },
            )
        }

        private fun parseColor(hex: String) = hexColor(hex) ?: GRAY
    }
}

/** Widget state in SharedPreferences. The app writes the snapshot; the widget's buttons write the rest. */
object WidgetStore {
    private const val PREFS = "subwayboard_widget"
    private const val BACK_DAYS = 7L
    private const val AHEAD_DAYS = 28L

    private var cacheRaw: String? = null
    private var cache: Snapshot? = null

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** Stores the app's snapshot; false when it's identical to the last one. */
    fun saveSnapshot(c: Context, raw: String): Boolean {
        if (prefs(c).getString("snapshot", null) == raw) return false
        // apply(): readers see it at once; the disk write happens off the main thread.
        prefs(c).edit().putString("snapshot", raw).apply()
        return true
    }

    @Synchronized
    fun snapshot(c: Context): Snapshot? {
        val raw = prefs(c).getString("snapshot", null) ?: return null
        if (raw != cacheRaw) {
            cache = try {
                Snapshot.parse(raw)
            } catch (e: Exception) {
                null
            }
            cacheRaw = raw
        }
        return cache
    }

    fun week(c: Context) = prefs(c).getString("view", "day") == "week"

    /** Today's finished departures shown (the arrow by DEPARTURES). Folds again on another day. */
    fun showEnded(c: Context) = prefs(c).getBoolean("ended", false)

    fun toggleEnded(c: Context) = prefs(c).edit().putBoolean("ended", !showEnded(c)).commit()

    fun toggleView(c: Context) = prefs(c).edit().putString("view", if (week(c)) "day" else "week").commit()

    /** The day shown. Follows today (across midnight) until the user steps away from it. */
    fun sel(c: Context): LocalDate {
        val today = Time.today()
        val p = prefs(c)
        if (p.getBoolean("follow", true)) return today
        val d = try {
            LocalDate.parse(p.getString("sel", null) ?: return today)
        } catch (_: Exception) {
            return today
        }
        return clamp(d, today)
    }

    fun move(c: Context, days: Long) {
        val today = Time.today()
        val d = clamp(sel(c).plusDays(days), today)
        prefs(c).edit().putString("sel", d.toString()).putBoolean("follow", d == today).putBoolean("ended", false).commit()
    }

    fun goToday(c: Context) = prefs(c).edit().putBoolean("follow", true).putBoolean("ended", false).commit()

    // The app pushes about five weeks around today, so the widget stays inside that.
    private fun clamp(d: LocalDate, today: LocalDate): LocalDate {
        val lo = today.minusDays(BACK_DAYS)
        val hi = today.plusDays(AHEAD_DAYS)
        return if (d.isBefore(lo)) lo else if (d.isAfter(hi)) hi else d
    }
}

/** The app's board palette (theme.dart). */
class Pal private constructor(val light: Boolean) {
    /** The page behind the header wash (light) or the black header (dark). */
    val bg = if (light) 0xFFFAF8F4.toInt() else BLACK

    /** Header ink: the title and the button icons. */
    val headInk = if (light) 0xFF111111.toInt() else WHITE
    val board = if (light) 0xFFF6F3EC.toInt() else 0xFF0B0B0D.toInt()
    val rowNext = if (light) 0xFFEBE3CF.toInt() else 0xFF18181C.toInt()
    val rule = if (light) 0xFFE2DDD1.toInt() else 0xFF232328.toInt()

    /** Edges of the split-flap tiles (the app's panelRule). */
    val panelRule = if (light) 0xFFDFD9CC.toInt() else 0xFF26262B.toInt()

    /** The accent as text: its dark ink on the cream board, itself on black. */
    val accentInk get() = if (light) YELLOW_INK else YELLOW
    val text = if (light) 0xFF111111.toInt() else WHITE
    val sub = if (light) 0xFF57534E.toInt() else 0xFFA1A1AA.toInt()
    val nextNum = if (light) 0xFF111111.toInt() else YELLOW
    val btn = if (light) 0xFFE2DDD1.toInt() else 0xFF26262B.toInt()
    val green = if (light) 0xFF15803D.toInt() else 0xFF22C55E.toInt()
    val red = 0xFFEF4444.toInt()

    /** The app's inkFor: a line color that still reads on this board (yellow darkens on light). */
    fun ink(color: Int) = if (light && luma(color) > 165) blend(color, BLACK, .62) else color
    val track = if (light) 0xFFE2DDD1.toInt() else 0xFF1C1C20.toInt()

    companion object {
        /** [theme] is the app's Appearance setting: system | dark | light. */
        fun of(c: Context, theme: String): Pal = Pal(theme == "light" || (theme == "system" && !isNight(c)))

        /**
         * Whether the phone is in dark mode right now. The phone's own setting
         * first: the app's process keeps the configuration it started with
         * (the app handles theme changes itself), so that could be stale.
         * Automatic and scheduled dark mode: what the system shows now.
         */
        fun isNight(c: Context): Boolean = when (c.getSystemService(UiModeManager::class.java)?.nightMode) {
            UiModeManager.MODE_NIGHT_YES -> true
            UiModeManager.MODE_NIGHT_NO -> false
            else -> (Resources.getSystem().configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        }
    }
}

/**
 * The app's end of the day: how many departures today had, when every one of
 * them has gone and nothing else is left on today's board (no all-day ones).
 * 0 = not the end of the day yet, or nothing was on.
 */
fun allDeparted(events: List<WEvent>, d0: Long, d1: Long, now: Long): Int {
    val today = events.filter { it.overlaps(d0, d1) }
    if (today.any { it.allDay }) return 0
    if (today.any { it.end >= now }) return 0
    return today.size
}

/** [a] over [b] at [t] (0..1), opaque. Stands in for alpha, which RemoteViews can't animate or reliably set. */
fun blend(a: Int, b: Int, t: Double): Int {
    fun ch(x: Int, y: Int) = (x * t + y * (1 - t)).toInt().coerceIn(0, 255)
    return rgb(ch(red(a), red(b)), ch(green(a), green(b)), ch(blue(a), blue(b)))
}

object Time {
    const val DAY = 86_400_000L
    private val hm = DateTimeFormatter.ofPattern("HH:mm")
    private val h12 = DateTimeFormatter.ofPattern("h:mm a", Locale.ENGLISH)
    private val md = DateTimeFormatter.ofPattern("MMM d", Locale.ENGLISH)

    val zone: ZoneId get() = ZoneId.systemDefault()
    fun today(): LocalDate = LocalDate.now(zone)
    fun ms(d: LocalDate) = d.atStartOfDay(zone).toInstant().toEpochMilli()
    fun date(ms: Long): LocalDate = Instant.ofEpochMilli(ms).atZone(zone).toLocalDate()
    fun weekStart(d: LocalDate, startDay: Int): LocalDate = d.minusDays(((d.dayOfWeek.value - startDay + 7) % 7).toLong())

    /** First day the week view shows for the week containing [d], as the app's setting says. */
    fun weekViewStart(d: LocalDate, s: Snapshot?): LocalDate = if (s?.rollingWeek == true) d else weekStart(d, s?.weekStart ?: 1)

    /** HH:MM, 24-hour (the board's SCHED / UNTIL numbers). */
    fun hm(ms: Long): String = Instant.ofEpochMilli(ms).atZone(zone).format(hm)

    /** "Oct 20" */
    fun monthDay(ms: Long): String = Instant.ofEpochMilli(ms).atZone(zone).format(md)

    /** Time of day in the app's 12/24-hour preference (or phone default for "system"), like fmtT. */
    fun clock(c: Context, ms: Long, timeFormat: String = "system"): String = when (timeFormat) {
        "24h" -> Instant.ofEpochMilli(ms).atZone(zone).format(hm)
        "12h" -> Instant.ofEpochMilli(ms).atZone(zone).format(h12)
        else -> android.text.format.DateFormat.getTimeFormat(c).format(Date(ms))
    }
}
