package eu.byphil.aishcompanion

import eu.byphil.aishcompanion.sync.MemoryRecordStore
import eu.byphil.aishcompanion.sync.SyncClock
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class BookMarksTest {
    @get:Rule val tmp = TemporaryFolder()
    private val records = MemoryRecordStore()
    private val clock = SyncClock(0, "d_test")
    private val book = "a".repeat(32)
    private fun marks() = BookMarks(records, File(tmp.root, "marks.json"))
    private fun hl(id: String, text: String, page: String = BookMarks.page(book), type: String = "user") =
        JSONObject().put("id", id).put("url", page).put("text", text).put("type", type).put("book", JSONObject().put("id", book).put("title", "Wells"))
    private fun add(h: JSONObject) = JSONArray().put(JSONObject().put("op", "add").put("hl", h))

    @Test fun aHighlightMadeHereIsARecordTheSyncIsToldToSend() {
        marks().apply(book, add(hl("hl_1", "water goes stale")), clock, 1000)
        assertEquals("water goes stale", marks().of(book).getJSONObject(0).getString("text"))
        assertEquals("Wells", records.get("hl:hl_1")!!.getJSONObject("values").getJSONObject("book").getString("title"))
        assertEquals(setOf("hl:hl_1"), marks().touched())
    }

    @Test fun onlyThisBooksHighlightsAreTaken() {
        marks().apply(book, add(hl("hl_2", "elsewhere", page = "https://example.com/a")), clock, 1000)
        assertTrue(records.keys("hl:").isEmpty() && marks().touched().isEmpty())
    }

    @Test fun removingLeavesADeletionMarkerAndDismissingKeepsTheRecord() {
        marks().apply(book, add(hl("hl_1", "water goes stale")), clock, 1000)
        marks().apply(book, add(hl("hl_3", "a suggestion", type = "ghost")), clock, 1001)
        val gone = marks().apply(book, JSONArray()
            .put(JSONObject().put("op", "remove").put("id", "hl_1"))
            .put(JSONObject().put("op", "dismiss").put("id", "hl_3")), clock, 2000)
        assertEquals(listOf("hl_1"), gone)
        assertTrue(records.get("hl:hl_1")!!.getBoolean("deleted"))
        assertTrue(records.get("hl:hl_3")!!.getJSONObject("values").getBoolean("dismissed"))
        assertEquals(0, marks().of(book).length())
        assertEquals(setOf("hl:hl_1", "hl:hl_3"), marks().touched())
    }
}
