package eu.byphil.aishcompanion

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AskTest {
    private val page = "Deep sleep moves what was learned during the day into long term memory."

    @Test fun theAnswerAndOnlyTheQuotesThatAreInThePage() {
        val t = Ask.parse("Why?", "Because of sleep.\n\nSOURCES: \"what was learned during the day\" | \"a sentence that was never written\"", page)!!
        assertEquals("Because of sleep.", t.a)
        assertEquals(listOf("what was learned during the day"), t.sources)
        assertEquals("Because", Ask.visible("Because\nSOURCES: \"half"))
        assertEquals(null, Ask.parse("Why?", "SOURCES: \"x\"", page))
    }

    @Test fun whatTheRecordHoldsAndWhatIsStillOpen() {
        val v = JSONObject().put("conversation", JSONArray().put(JSONObject().put("q", "Why?").put("a", "So.")))
            .put("prepared", JSONArray().put(JSONObject().put("q", "why? ")).put(JSONObject().put("q", "How?").put("a", "Thus.")))
        assertEquals(listOf("How?"), Ask.open(Ask.ideas(v), Ask.asked(v)).map { it.q })
        assertEquals(1, Ask.together(Ask.asked(v), listOf(Turn("why?", "Again."))).size)
        assertEquals(Ask.asked(v), Ask.read(Ask.write(Ask.asked(v))))
    }

    @Test fun thePromptCarriesTheBeginningOfALongPage() {
        assertTrue(Ask.prompt("T", "a".repeat(Ask.PAGE) + "END", "S", emptyList(), "Q?").let { "END" !in it && it.endsWith("QUESTION: Q?") })
    }
}
