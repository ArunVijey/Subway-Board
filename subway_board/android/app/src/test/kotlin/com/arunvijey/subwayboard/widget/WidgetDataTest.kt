// Reading the snapshot the app pushes to the home-screen widget. The sample is
// real: WidgetBridge.snapshot of the demo data (test/resources).
package com.arunvijey.subwayboard.widget

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WidgetDataTest {
    private fun sample(): String = javaClass.classLoader!!.getResource("snapshot_sample.json")!!.readText()

    @After
    fun resetAccent() {
        YELLOW = 0xFFF7C400.toInt()
        YELLOW_HI = 0xFFFFDC3D.toInt()
        YELLOW_INK = 0xFF7D6200.toInt()
    }

    @Test
    fun readsTheAppsSnapshot() {
        val s = Snapshot.parse(sample())
        assertEquals("system", s.theme)
        assertEquals(1, s.weekStart)
        assertFalse(s.rollingWeek)
        assertEquals(1794853800000L, s.from)
        assertEquals(1799346600000L, s.to)

        assertEquals(listOf("A", "B", "C", "D", "E", "F"), s.lines.map { it.id })
        assertEquals(0xFF1D6CF2.toInt(), s.line("A").color)
        assertEquals("Work", s.line("A").name)
        assertTrue("yellow line takes dark text", s.line("D").darkText)
        assertFalse("blue line takes light text", s.line("A").darkText)

        assertEquals(6, s.events.size)
        val e = s.events.first { it.id == "demo-e1" }
        assertEquals("AS5011 · Compressible Flow", e.title)
        assertEquals("Aero Dept, Room 102", e.loc)
        assertEquals(1796126700000L, e.start)
        assertFalse(e.allDay)
        assertNull(e.task)

        assertEquals(7, s.tasks.size)
        val bill = s.tasks.first { it.id == "demo-t2" }
        assertEquals("₹1,240", bill.amt)
        assertEquals(1380, bill.time)
        assertEquals("2026-12-01", bill.due)
        assertFalse(bill.done)
        assertNull("no time given", s.tasks.first { it.id == "demo-t3" }.time)
        assertTrue(s.tasks.first { it.id == "demo-t3" }.star)
        assertTrue(s.tasks.first { it.id == "demo-t5" }.repeating)
        val done = s.tasks.first { it.id == "demo-t8" }
        assertTrue(done.done)
        assertEquals("2026-12-01", done.doneDay)

        assertEquals(19, s.txns.size)
        val lunch = s.txns.first { it.id == "demo-x1" }
        assertEquals("🍜", lunch.emoji)
        assertEquals("₹180", lunch.amt)
        assertFalse(lunch.plus)
        assertEquals("₹8,785" to "+₹37,000", s.days["2026-12-01"])
        assertEquals("₹1,610" to null, s.days["2026-11-17"])
    }

    @Test
    fun takesTheAccentFromTheSnapshot() {
        Snapshot.parse(sample().replace("\"accent\":\"#f7c400\"", "\"accent\":\"#38bdf8\""))
        assertEquals(0xFF38BDF8.toInt(), YELLOW)
        assertEquals(0xFFFFDC3D.toInt(), YELLOW_HI)
        // An older snapshot without one goes back to the yellow.
        Snapshot.parse("""{"from":0,"to":1,"lines":[],"events":[]}""")
        assertEquals(0xFFF7C400.toInt(), YELLOW)
    }

    @Test
    fun takesTheAccentInkFromTheSnapshot() {
        Snapshot.parse("""{"from":0,"to":1,"lines":[],"events":[],"accent":"#38bdf8","accentInk":"#0c5a7d"}""")
        assertEquals(0xFF0C5A7D.toInt(), YELLOW_INK)
        Snapshot.parse("""{"from":0,"to":1,"lines":[],"events":[]}""")
        assertEquals("older snapshots: the yellow's ink", 0xFF7D6200.toInt(), YELLOW_INK)
    }

    @Test
    fun allDepartedOnceTodaysLastHasGone() {
        fun ev(id: String, start: Long, end: Long, allDay: Boolean = false) = WEvent(id, "", "", start, end, allDay, "A", false)
        val (d0, d1) = 1000L to 2000L
        val day = listOf(ev("a", 1100, 1200), ev("b", 1300, 1400), ev("tomorrow", 2100, 2200))
        assertEquals("one still to go", 0, allDeparted(day, d0, d1, now = 1350))
        assertEquals("both gone", 2, allDeparted(day, d0, d1, now = 1401))
        assertEquals("nothing was on", 0, allDeparted(emptyList(), d0, d1, now = 1500))
        assertEquals("an all-day one keeps the board", 0, allDeparted(day + ev("hol", 1000, 2000, allDay = true), d0, d1, now = 1500))
    }

    @Test
    fun takesTheDarkWashFromTheSnapshot() {
        assertEquals(.24, Snapshot.parse("""{"from":0,"to":1,"lines":[],"events":[],"darkWash":0.24}""").darkWash, 1e-9)
        // Off, older snapshots and nonsense: pure black.
        assertEquals(0.0, Snapshot.parse("""{"from":0,"to":1,"lines":[],"events":[],"darkWash":0}""").darkWash, 0.0)
        assertEquals(0.0, Snapshot.parse("""{"from":0,"to":1,"lines":[],"events":[]}""").darkWash, 0.0)
        // Accent strength → Backgrounds can take it past 30 %; nonsense stops at all of it.
        assertEquals(.6, Snapshot.parse("""{"from":0,"to":1,"lines":[],"events":[],"darkWash":0.6}""").darkWash, 1e-9)
        assertEquals(1.0, Snapshot.parse("""{"from":0,"to":1,"lines":[],"events":[],"darkWash":9}""").darkWash, 0.0)
    }

    @Test
    fun takesTheLightWashFromTheSnapshot() {
        // Accent strength → Backgrounds: the app sends the peak it works out.
        assertEquals(.23, Snapshot.parse("""{"from":0,"to":1,"lines":[],"events":[],"lightWash":0.23}""").lightWash, 1e-9)
        assertEquals(0.0, Snapshot.parse("""{"from":0,"to":1,"lines":[],"events":[],"lightWash":0}""").lightWash, 0.0)
        // Older snapshots (and the real sample) keep today's .46.
        assertEquals(.46, Snapshot.parse("""{"from":0,"to":1,"lines":[],"events":[]}""").lightWash, 0.0)
        assertEquals(.46, Snapshot.parse(sample()).lightWash, 0.0)
        assertEquals(1.0, Snapshot.parse("""{"from":0,"to":1,"lines":[],"events":[],"lightWash":9}""").lightWash, 0.0)
        assertEquals(0.0, Snapshot.parse("""{"from":0,"to":1,"lines":[],"events":[],"lightWash":-1}""").lightWash, 0.0)
    }

    @Test
    fun oddValuesFallBack() {
        val s = Snapshot.parse(
            """{"from":0,"to":86400000,"weekStart":3,
               "lines":[{"id":"A","color":"blue"},{"id":"B","color":"#12"}],
               "events":[{"id":"e","start":1,"end":2}]}""",
        )
        assertEquals("system", s.theme)
        assertEquals("unknown week start: Monday", 1, s.weekStart)
        assertEquals(GRAY, s.line("A").color)
        assertEquals(GRAY, s.line("B").color)
        assertEquals("A", s.line("A").label)
        assertEquals("unknown line: the first", "A", s.line("Z").id)
        assertTrue(s.tasks.isEmpty())
        assertTrue(s.txns.isEmpty())
        assertTrue(s.days.isEmpty())
        assertTrue(s.covers(0, 86400000))
        assertFalse(s.covers(0, 86400001))
    }

    @Test
    fun coloursMatchAndroidsReading() {
        assertEquals(0xFF1D6CF2.toInt(), hexColor("#1d6cf2"))
        assertEquals(0x801D6CF2.toInt(), hexColor("#801d6cf2"))
        assertNull(hexColor("1d6cf2"))
        assertNull(hexColor("#1d6cf"))
        assertNull(hexColor("#zzzzzz"))
        assertEquals(0x1D, red(0xFF1D6CF2.toInt()))
        assertEquals(0x6C, green(0xFF1D6CF2.toInt()))
        assertEquals(0xF2, blue(0xFF1D6CF2.toInt()))
        assertEquals(0xFF1D6CF2.toInt(), rgb(0x1D, 0x6C, 0xF2))
        // Halfway from white to black.
        assertEquals(rgb(127, 127, 127), blend(WHITE, BLACK, .5))
    }

    @Test
    fun eventsOverlapLikeTheApp() {
        val e = WEvent("e", "", "", start = 100, end = 200, allDay = false, cat = "A", repeating = false)
        assertTrue(e.overlaps(150, 300))
        assertTrue(e.overlaps(0, 101))
        assertFalse("ends as the day starts", e.overlaps(200, 300))
        assertFalse(e.overlaps(0, 100))
        // A zero-length event at the start of the day still shows.
        assertTrue(WEvent("z", "", "", 300, 300, false, "A", false).overlaps(300, 400))
    }
}
