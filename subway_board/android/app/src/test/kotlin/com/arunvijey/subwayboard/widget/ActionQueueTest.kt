// The widget's queue of ticks and quick adds, waiting for the app to apply them.
package com.arunvijey.subwayboard.widget

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ActionQueueTest {
    @Test
    fun enqueueStampsAnIdAndTime() {
        val q = ActionQueue.enqueue(null, """{"type":"add","title":"Milk"}""", aid = "a1", at = 42)
        val items = ActionQueue.peek(q).map(::JSONObject)
        assertEquals(1, items.size)
        assertEquals("a1", items[0].getString("aid"))
        assertEquals(42L, items[0].getLong("at"))
        assertEquals("Milk", items[0].getString("title"))
    }

    @Test
    fun enqueueKeepsAnIdAndTimeItAlreadyHas() {
        val q = ActionQueue.enqueue("[]", """{"type":"add","aid":"mine","at":7}""", aid = "new", at = 99)
        val o = JSONObject(ActionQueue.peek(q).single())
        assertEquals("mine", o.getString("aid"))
        assertEquals(7L, o.getLong("at"))
    }

    @Test
    fun keepsOrderAndAckRemovesOnlyThoseApplied() {
        var q = "[]"
        q = ActionQueue.enqueue(q, ActionQueue.tick("t1", "2026-12-01", true), "a1", 1)
        q = ActionQueue.enqueue(q, ActionQueue.tick("t2", "2026-12-01", true), "a2", 2)
        q = ActionQueue.enqueue(q, """{"type":"add","title":"Milk"}""", "a3", 3)
        assertEquals(listOf("a1", "a2", "a3"), ActionQueue.peek(q).map { JSONObject(it).getString("aid") })
        q = ActionQueue.ack(q, listOf("a1", "a3", "gone"))
        assertEquals(listOf("a2"), ActionQueue.peek(q).map { JSONObject(it).getString("aid") })
        q = ActionQueue.ack(q, listOf("a2"))
        assertTrue(ActionQueue.peek(q).isEmpty())
    }

    @Test
    fun pendingTicksLaterOnesWin() {
        var q = "[]"
        q = ActionQueue.enqueue(q, ActionQueue.tick("t1", "2026-12-01", true), "a1", 1)
        q = ActionQueue.enqueue(q, ActionQueue.tick("t2", "2026-12-01", true), "a2", 2)
        q = ActionQueue.enqueue(q, ActionQueue.tick("t1", "2026-12-01", false), "a3", 3)
        q = ActionQueue.enqueue(q, ActionQueue.tick("t1", "2026-12-02", true), "a4", 4)
        q = ActionQueue.enqueue(q, """{"type":"add","task":"t9"}""", "a5", 5)
        assertEquals(
            mapOf("t1|2026-12-01" to false, "t2|2026-12-01" to true, "t1|2026-12-02" to true),
            ActionQueue.pendingTicks(q),
        )
    }

    @Test
    fun aStoredQueueThatCantBeReadIsEmpty() {
        assertTrue(ActionQueue.peek("not json").isEmpty())
        assertTrue(ActionQueue.pendingTicks("{}").isEmpty())
        // And adding to it starts a fresh queue instead of failing.
        assertEquals(1, ActionQueue.peek(ActionQueue.enqueue("not json", "{}", "a", 1)).size)
    }
}
