package eu.byphil.aishcompanion

import org.junit.Assert.assertEquals
import org.junit.Test

class TodayTest {
    @Test fun whatWasStartedTheLastOpenedFirst() {
        val at = mapOf("a" to 0f, "b" to 0.3f, "c" to 1f, "d" to 0.5f)
        assertEquals(listOf("d", "b"), Today.started(listOf("a", "b", "c", "d"), { at.getValue(it) }, "d"))
    }

    @Test fun oneHighlightADay() {
        assertEquals("b", Today.ofTheDay(listOf("a", "b"), 7))
        assertEquals(null, Today.ofTheDay(emptyList<String>(), 7))
    }
}
