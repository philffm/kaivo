package eu.byphil.aishcompanion.sync

import org.json.JSONArray
import org.json.JSONObject

/**
 * The books of a library (plugin/formats/book-v1.md): `b/<name>.card` (encrypted JSON about a book) and `b/<name>.epub` (the EPUB,
 * encrypted as it is). They are no sync records, the engine does not see them. The phone only reads them.
 */
class BookCloud(private val store: SyncStore, private val keys: SyncCrypto.Keys) {
    /** [known]: path → { etag, card } as answered before; a card whose etag is unchanged is not fetched again. → the same for what is there now. */
    fun cards(known: JSONObject = JSONObject()): JSONObject {
        val kept = JSONObject()
        for (f in store.list(DIR).filter { it.path.endsWith(".card") }) {
            val before = known.optJSONObject(f.path)
            if (f.etag.isNotEmpty() && before?.optString("etag") == f.etag) { kept.put(f.path, before); continue }
            // one unreadable card hides one book, not the shelf; a card that could not be fetched stays as it was
            val got = try { store.get(f.path) } catch (_: Exception) { if (before != null) kept.put(f.path, before); null } ?: continue
            val card = runCatching { JSONObject(SyncCrypto.decrypt(keys, got.bytes)) }.getOrNull() ?: continue
            if (isCard(card)) kept.put(f.path, JSONObject().put("etag", f.etag).put("card", card))
        }
        return kept
    }

    /** The EPUB's bytes; null when it is gone from the library. */
    fun fetch(id: String): ByteArray? = store.get("$DIR/${SyncCrypto.nameOf(keys, "book", id)}.epub")?.let { SyncCrypto.decryptBytes(keys, it.bytes) }

    companion object {
        const val DIR = "b"
        private const val VERSION = "book/1"
        /** A fingerprint becomes a file name and part of an address: nothing else is taken. */
        val ID = Regex("^[0-9a-f]{32}$")
        fun isCard(c: JSONObject) = c.optString("aish") == VERSION && ID.matches(c.optString("id")) && c.opt("title") is String
    }
}

/** A book as its card tells it. */
class Book(val card: JSONObject) {
    val id: String = card.getString("id")
    val title: String = card.getString("title")
    val authors: List<String> = card.optJSONArray("authors").strings()
    val byline: String get() = authors.joinToString(", ")
    val language: String = card.optString("language")
    val size: Long = card.optLong("size")
    /** A small picture as a data address; empty where the book has none. */
    val cover: String = card.optString("cover")
    val briefing: JSONObject? = card.optJSONObject("briefing")
    val topics: List<String> get() = briefing?.optJSONArray("tags").strings().filter { !it.startsWith("🌐") }

    companion object {
        /** The books of what [BookCloud.cards] answered, newest first. */
        fun shelf(known: JSONObject): List<Book> = known.keys().asSequence().mapNotNull { known.optJSONObject(it)?.optJSONObject("card") }
            .filter { BookCloud.isCard(it) }.map { Book(it) }.sortedByDescending { it.card.optLong("added") }.toList()
        private fun JSONArray?.strings(): List<String> = if (this == null) emptyList() else (0 until length()).map { optString(it) }.filter { it.isNotBlank() }
    }
}
