package eu.byphil.aishcompanion

import eu.byphil.aishcompanion.sync.Note
import eu.byphil.aishcompanion.sync.RecordStore
import eu.byphil.aishcompanion.sync.SyncFields
import org.json.JSONObject
import java.time.Instant

/** One line of "Notes": a note, a passage you or the AI marked (with your comment), or a question saved to the notes. */
data class NoteEntry(
    val kind: Kind, val id: String, val text: String, val created: String, val tags: List<String> = emptyList(),
    /** The page it belongs to; empty for a note on its own. */
    val url: String = "", val title: String = "",
    /** What you wrote on a highlight. */
    val comment: String = "",
    /** The answer to a question: paragraphs, "- " points and **bold**. */
    val answer: String = "",
    /** The note itself, which can be edited here. */
    val note: Note? = null,
    /** From a book on an e-reader: a marked passage of it, or a note about it. [title] is the book's. */
    val book: Boolean = false,
    /** The book's authors, and the chapter a passage of it is in. */
    val author: String = "", val chapter: String = "",
    /** [comment] is still the words typed on the e-reader. */
    val fromReader: Boolean = false,
) {
    enum class Kind { NOTE, MINE, AI, QUESTION }
}

/** What entries belong to, for "By source": a book, an article, a page without a name, or nothing. */
data class NoteSource(val id: String, val kind: Kind, val items: List<NoteEntry>) {
    enum class Kind { BOOK, ARTICLE, PAGE, NONE }

    val newest get() = items.maxOf { it.created }
    private val address get() = items.firstOrNull { it.url.isNotEmpty() }?.url.orEmpty()
    private val host get() = address.substringAfter("://", "").substringBefore('/').substringBefore('?').substringBefore('#').removePrefix("www.")
    /** Empty where there is no source. */
    val title get() = if (kind == Kind.NONE) "" else items.firstOrNull { it.title.isNotBlank() }?.title ?: address.substringAfter("://").removePrefix("www.").trimEnd('/')
    /** A book's authors, an article's site. */
    val detail get() = when (kind) { Kind.BOOK -> items.firstOrNull { it.author.isNotBlank() }?.author.orEmpty(); Kind.ARTICLE -> host; else -> "" }
}

/** The views of "Notes", as in the browser. */
enum class NoteFilter(val title: String, val kind: NoteEntry.Kind?) {
    ALL("All", null), MINE("Mine", NoteEntry.Kind.MINE), AI("AI", NoteEntry.Kind.AI), NOTES("Notes", NoteEntry.Kind.NOTE), QUESTIONS("Questions", NoteEntry.Kind.QUESTION),
    BOOKS("Books", null);

    fun holds(e: NoteEntry) = when (this) {
        ALL -> true
        BOOKS -> e.book
        MINE -> e.kind == kind && !e.book   // passages of books have a view of their own
        else -> e.kind == kind
    }

    companion object {
        /** "Books" only where there are any. */
        fun offered(all: List<NoteEntry>) = if (all.any { it.book }) entries.toList() else entries - BOOKS
    }
}

/** A passage marked in an article of this phone: by you, or by the model that summarized it here. */
data class PhoneMark(val url: String, val title: String, val text: String, val ai: Boolean, val at: Long)

/** What "Notes" lists, newest first (the browser's notesView.js: buildStream). It only reads: nothing here writes a record. */
object NoteStream {
    /** The made-up address of a book (pageKey.js: BOOK_HOST). */
    fun isBookPage(url: String) = url.startsWith("https://books.invalid/")
    fun entryOf(n: Note, title: String = n.title) =
        NoteEntry(NoteEntry.Kind.NOTE, n.id, n.text, n.created, n.tags, n.url, title, note = n, book = isBookPage(n.url))

    private fun page(url: String) = ArticleIdentity.key(url).ifEmpty { url.substringBefore('#').trimEnd('/') }
    private fun words(s: String) = s.split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")
    private fun time(v: Any?): String = when (v) { is Number -> Instant.ofEpochMilli(v.toLong()).toString(); is String -> v; else -> "" }
    private fun tagsOf(o: JSONObject) = o.optJSONArray("tags")?.let { a -> (0 until a.length()).map { a.getString(it) }.sortedBy { it.lowercase() } }.orEmpty()
    private fun live(records: RecordStore, prefix: String) = records.keys(prefix).mapNotNull { k ->
        records.get(k)?.takeIf { !it.optBoolean("deleted", false) }?.let { k to it }
    }

    /**
     * The same entries by their source: the one with the newest entry first, what has none last. A book reads front to back
     * (the notes about it, then its passages, oldest first), everything else newest first (the browser: groupBySource).
     */
    fun sources(all: List<NoteEntry>): List<NoteSource> {
        val newer = compareByDescending<NoteEntry> { it.created }.thenBy { it.id }
        val inBook = Comparator<NoteEntry> { a, b ->
            val first = a.kind == NoteEntry.Kind.NOTE; val second = b.kind == NoteEntry.Kind.NOTE
            if (first != second) { if (first) -1 else 1 } else if (first) newer.compare(a, b) else compareBy<NoteEntry> { it.created }.thenBy { it.id }.compare(a, b)
        }
        return all.groupBy { if (it.book) "book:" + it.url.ifEmpty { it.title } else if (it.url.isNotEmpty()) "page:" + page(it.url) else "none" }
            .map { (id, held) ->
                val kind = when { held.first().book -> NoteSource.Kind.BOOK; id == "none" -> NoteSource.Kind.NONE
                    held.any { it.title.isNotBlank() } -> NoteSource.Kind.ARTICLE; else -> NoteSource.Kind.PAGE }
                NoteSource(id, kind, held.sortedWith(if (kind == NoteSource.Kind.BOOK) inBook else newer))
            }
            .sortedWith(compareBy<NoteSource> { it.kind == NoteSource.Kind.NONE }.thenByDescending { it.newest }.thenBy { it.id })
    }

    /** [madeHere]: the highlight records this phone uploaded. One of them whose mark is gone from the phone is on its way out. */
    fun build(records: RecordStore, notes: List<Note>, marks: List<PhoneMark>, madeHere: Set<String> = emptySet()): List<NoteEntry> {
        val out = ArrayList<NoteEntry>()
        val titles = HashMap<String, String>()
        for ((_, rec) in live(records, "article:")) {
            val v = rec.optJSONObject("values") ?: continue
            val url = v.optString("url"); val title = v.optString("title")
            if (url.isNotEmpty() && title.isNotBlank()) titles[page(url)] = title
            val turns = v.optJSONArray("conversation") ?: continue
            for (i in 0 until turns.length()) {
                val t = turns.optJSONObject(i) ?: continue
                if (!t.optBoolean("noted", false) || t.optString("id").isEmpty() || t.optString("q").isBlank()) continue
                out.add(NoteEntry(NoteEntry.Kind.QUESTION, t.optString("id"), t.optString("q"), time(t.opt("ts")), url = url, title = title, answer = t.optString("a")))
            }
        }
        for (m in marks) if (m.title.isNotBlank()) titles.getOrPut(page(m.url)) { m.title }
        fun titleOf(url: String) = if (url.isEmpty()) "" else titles[page(url)].orEmpty()

        val comments = HashMap<String, JSONObject>()
        for ((_, rec) in live(records, "note:")) SyncFields.noteOf(rec)?.takeIf { it.optString("kind") == "comment" }?.let { comments[it.optString("highlightId")] = it }

        val here = marks.filter { !it.ai }.mapTo(HashSet()) { PhoneUploader.markKey(it.url, it.text) }
        val seen = HashSet<String>()   // page and words of what is listed already
        for ((key, rec) in live(records, "hl:")) {
            val v = rec.optJSONObject("values") ?: continue
            val id = v.optString("id").ifEmpty { key.removePrefix("hl:") }; val text = v.optString("text"); val url = v.optString("url")
            if (text.isBlank() || v.optBoolean("dismissed", false) || (key in madeHere && key !in here)) continue
            val c = comments[id]
            val from = v.optJSONObject("book")
            val book = from?.optString("title")?.ifBlank { null }   // from a book on an e-reader: the record names it
            val typed = c?.optString("readerText")?.trim().orEmpty()   // what was typed on the e-reader, where it still says the same
            seen.add(page(url) + "\n" + words(text))
            out.add(NoteEntry(if (v.optString("type") == "ghost") NoteEntry.Kind.AI else NoteEntry.Kind.MINE, id, text, time(v.opt("timestamp")),
                tags = c?.let { tagsOf(it) }.orEmpty(), url = url, title = book ?: titleOf(url), comment = c?.optString("text").orEmpty(), book = book != null,
                author = if (book != null) from.optString("authors") else "", chapter = v.opt("chapter") as? String ?: "",
                fromReader = typed.isNotEmpty() && typed == c?.optString("text")?.trim()))
        }
        for (m in marks) {
            val key = PhoneUploader.markKey(m.url, m.text)
            // a record of the same mark decides, also when it says that the mark was removed elsewhere
            if (!m.ai && records.get(key) != null) continue
            if (!seen.add(page(m.url) + "\n" + words(m.text))) continue
            out.add(NoteEntry(if (m.ai) NoteEntry.Kind.AI else NoteEntry.Kind.MINE, (if (m.ai) "ai:" else "") + key, m.text, time(m.at), url = m.url, title = titleOf(m.url)))
        }
        for (n in notes) out.add(entryOf(n, n.title.ifBlank { titleOf(n.url) }))
        return out.sortedWith(compareByDescending<NoteEntry> { it.created }.thenBy { it.id })
    }
}
