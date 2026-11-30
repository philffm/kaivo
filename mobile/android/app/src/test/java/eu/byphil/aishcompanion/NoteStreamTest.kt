package eu.byphil.aishcompanion

import eu.byphil.aishcompanion.sync.MemoryRecordStore
import eu.byphil.aishcompanion.sync.Note
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test

class NoteStreamTest {
    private val records = MemoryRecordStore()
    private val page = "https://example.org/read/a"
    private fun record(key: String, values: JSONObject) = records.put(key, JSONObject().put("values", values))
    private fun highlight(id: String, text: String, type: String = "user", dismissed: Boolean = false) = record("hl:$id",
        JSONObject().put("id", id).put("url", page).put("text", text).put("type", type).put("timestamp", "2026-11-02T10:00:00Z").put("dismissed", dismissed))
    private fun turn(id: String, noted: Boolean) = JSONObject().put("id", id).put("q", "$id?").put("a", "answer").put("ts", "2026-11-03T10:00:00Z").put("noted", noted)
    private fun mark(text: String, ai: Boolean = false) = PhoneMark(page, "A page", text, ai, 0)
    private fun List<NoteEntry>.shown(f: NoteFilter) = filter { f.holds(it) }.map { it.text }.toSet()

    @Test fun everyKindHasItsOwnView() {
        record("article:a", JSONObject().put("url", page).put("title", "A page").put("conversation", JSONArray().put(turn("saved", true)).put(turn("only asked", false))))
        highlight("h1", "marked in the browser"); highlight("h2", "picked by the AI", "ghost"); highlight("h3", "sent away", "ghost", dismissed = true)
        record("note:c1", JSONObject().put("id", "c1").put("kind", "comment").put("highlightId", "h1").put("text", "my words").put("tag:todo", "todo"))
        val all = NoteStream.build(records, listOf(Note("n1", "a note", emptyList(), "2026-11-04T10:00:00Z", url = page)), emptyList())
        assertEquals(setOf("a note"), all.shown(NoteFilter.NOTES))
        assertEquals(setOf("saved?"), all.shown(NoteFilter.QUESTIONS))
        assertEquals(setOf("marked in the browser"), all.shown(NoteFilter.MINE))
        assertEquals(setOf("picked by the AI"), all.shown(NoteFilter.AI))
        assertEquals(4, all.shown(NoteFilter.ALL).size)
        assertEquals("newest first", "a note", all.first().text)
        val mine = all.single { it.kind == NoteEntry.Kind.MINE }
        assertEquals("my words", mine.comment); assertEquals(listOf("todo"), mine.tags); assertEquals("A page", mine.title)
        assertEquals("A page", all.first().title)
        assertEquals("no book, no view for books", NoteFilter.entries - NoteFilter.BOOKS, NoteFilter.offered(all))
    }

    @Test fun aHighlightFromABookNamesTheBook() {
        record("hl:kb_1", JSONObject().put("id", "kb_1").put("url", "https://books.invalid/f1").put("text", "from the book").put("type", "user")
            .put("book", JSONObject().put("id", "f1").put("title", "The Trial")))
        assertEquals("The Trial", NoteStream.build(records, emptyList(), emptyList()).single().title)
        highlight("h1", "marked on a page")
        val all = NoteStream.build(records, listOf(Note("n1", "about the book", emptyList(), "2026-11-04T10:00:00Z", url = "https://books.invalid/f1", title = "The Trial")), emptyList())
        assertEquals(setOf("from the book", "about the book"), all.shown(NoteFilter.BOOKS))
        assertEquals("passages of books are not under Mine", setOf("marked on a page"), all.shown(NoteFilter.MINE))
        assertEquals("a note about a book is a note of yours", setOf("about the book"), all.shown(NoteFilter.NOTES))
        assertEquals(NoteFilter.entries.toList(), NoteFilter.offered(all))
    }

    @Test fun bySource() {
        fun entry(id: String, day: String, kind: NoteEntry.Kind = NoteEntry.Kind.MINE, url: String = "", title: String = "", book: Boolean = false) =
            NoteEntry(kind, id, id, "2026-11-${day}T10:00:00Z", url = url, title = title, book = book)
        val trial = "https://books.invalid/f1"
        val sources = NoteStream.sources(listOf(
            entry("late", "08", url = trial, title = "The Trial", book = true), entry("early", "02", url = trial, title = "The Trial", book = true),
            entry("about", "05", NoteEntry.Kind.NOTE, trial, "The Trial", true), entry("other", "03", url = "https://books.invalid/f2", title = "The Trial", book = true),
            entry("saved", "20", NoteEntry.Kind.AI, page, "A page"), entry("on it", "21", NoteEntry.Kind.NOTE, "$page#part"),
            entry("loose", "01", url = "https://www.loose.example/read"), entry("free", "25", NoteEntry.Kind.NOTE),
        ))
        assertEquals("newest first, no source last; two books may share a title",
            listOf(NoteSource.Kind.ARTICLE, NoteSource.Kind.BOOK, NoteSource.Kind.BOOK, NoteSource.Kind.PAGE, NoteSource.Kind.NONE), sources.map { it.kind })
        assertEquals(listOf("on it", "saved"), sources[0].items.map { it.id }); assertEquals("A page", sources[0].title); assertEquals("example.org", sources[0].detail)
        assertEquals("the note about it, then the book front to back", listOf("about", "early", "late"), sources[1].items.map { it.id })
        assertEquals("loose.example/read", sources[3].title); assertEquals("", sources[4].title)
    }

    @Test fun aCommentTypedOnTheReaderSaysSo() {
        fun marked(id: String, words: String) {
            record("hl:$id", JSONObject().put("id", id).put("url", "https://books.invalid/f1").put("text", id).put("type", "user").put("chapter", "One")
                .put("book", JSONObject().put("id", "f1").put("title", "The Trial").put("authors", "Franz Kafka")))
            record("note:c_$id", JSONObject().put("id", "c_$id").put("kind", "comment").put("highlightId", id).put("text", words).put("readerText", "typed there"))
        }
        marked("kb_1", "typed there"); marked("kb_2", "changed since")
        val all = NoteStream.build(records, emptyList(), emptyList()).associateBy { it.id }
        assertEquals(true, all.getValue("kb_1").fromReader); assertEquals(false, all.getValue("kb_2").fromReader)
        assertEquals("One", all.getValue("kb_1").chapter); assertEquals("Franz Kafka", all.getValue("kb_1").author)
    }

    @Test fun aMarkOfThisPhoneIsListedOnce() {
        val uploaded = PhoneUploader.markKey(page, "went up")
        record(uploaded, JSONObject().put("id", uploaded.removePrefix("hl:")).put("url", page).put("text", "went up").put("type", "user"))
        highlight("h1", "marked on both")
        val all = NoteStream.build(records, emptyList(), listOf(mark("went up"), mark("marked on both"), mark("only here"), mark("picked here", ai = true)), setOf(uploaded))
        assertEquals(listOf("marked on both", "only here", "went up"), all.filter { it.kind == NoteEntry.Kind.MINE }.map { it.text }.sorted())
        assertEquals(setOf("picked here"), all.shown(NoteFilter.AI))
    }

    @Test fun aRemovedMarkStaysRemoved() {
        val removedElsewhere = PhoneUploader.markKey(page, "removed in the browser")
        records.put(removedElsewhere, JSONObject().put("deleted", true))
        val removedHere = PhoneUploader.markKey(page, "removed on the phone")
        record(removedHere, JSONObject().put("url", page).put("text", "removed on the phone").put("type", "user"))
        val all = NoteStream.build(records, emptyList(), listOf(mark("removed in the browser")), setOf(removedElsewhere, removedHere))
        assertEquals(emptyList<NoteEntry>(), all)
    }
}
