package eu.byphil.aishcompanion.sync

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TagFieldsTest {
    private val clock = SyncClock(0, "d_test")
    private val record = SyncFields.stampRecord(null, JSONObject().put("title", "T").put("tag:old", "Old").put("tag:stays", "Stays").put("tag:🌐 en", "🌐 en"), clock, 1000).record

    @Test fun topicsAreAddedAndTakenAwayEachWithItsStamp() {
        val edit = TagFields.edit(record, listOf("Stays", "New one", "new ONE"), clock, 2000)
        assertTrue(edit.changed)
        val v = edit.record.getJSONObject("values"); val f = edit.record.getJSONObject("f")
        assertEquals("New one", v.getString("tag:new one"))
        assertFalse(v.has("tag:old"))
        assertTrue("the removal is stamped", f.getJSONObject("tag:old").getLong("t") >= 2000)
        assertEquals("🌐 en", v.getString("tag:🌐 en"))
        assertEquals("T", v.getString("title"))
        assertEquals(record.getJSONObject("f").getJSONObject("tag:stays").getLong("t"), f.getJSONObject("tag:stays").getLong("t"))
    }

    @Test fun theSameTopicsChangeNothing() = assertFalse(TagFields.edit(record, listOf("Old", "Stays"), clock, 3000).changed)
}
