package eu.byphil.aishcompanion

import eu.byphil.aishcompanion.sync.RecordStore
import eu.byphil.aishcompanion.sync.SyncClock
import eu.byphil.aishcompanion.sync.SyncFields
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * The highlights of a book, as the library keeps them: "hl:<id>" records whose page is books.invalid/<fingerprint>. The reading view
 * (the extension's bookReader.js) reads them and sends the operations of its highlight store. Every record changed here is remembered in
 * [file], because the sync engine uploads only what it is told is the phone's to send. Pure, unit-tested.
 */
class BookMarks(private val records: RecordStore, private val file: File) {
    private val keys = TouchedKeys(file)
    /** The record keys this phone has written or marked as deleted. */
    fun touched(): Set<String> = keys.all()
    private fun touch(key: String) = keys.add(key)

    /** The highlights of one book, without the dismissed ones. */
    fun of(bookId: String): JSONArray {
        val page = page(bookId); val out = JSONArray()
        for (k in records.keys("hl:")) {
            val v = live(k) ?: continue
            if (v.optString("url").substringBefore('#') == page && !v.optBoolean("dismissed", false)) out.put(v)
        }
        return out
    }

    private fun live(key: String): JSONObject? = records.get(key)?.takeIf { !it.optBoolean("deleted", false) }?.optJSONObject("values")

    /** Applies add / patch / remove / removeText / dismiss, only to this book's highlights. → the ids that are gone. */
    fun apply(bookId: String, ops: JSONArray, clock: SyncClock, now: Long): List<String> {
        val page = page(bookId); val gone = ArrayList<String>()
        for (i in 0 until ops.length()) {
            val op = ops.optJSONObject(i) ?: continue
            when (op.optString("op")) {
                "add" -> {
                    val hl = op.optJSONObject("hl") ?: continue
                    val id = hl.optString("id")
                    if (!ID.matches(id) || hl.optString("url") != page || hl.optString("text").isBlank() || records.get("hl:$id") != null) continue
                    records.put("hl:$id", SyncFields.stampRecord(null, hl, clock, now).record); touch("hl:$id")
                }
                "patch", "dismiss", "remove", "removeText" -> for (key in matching(page, op)) {
                    val rec = records.get(key) ?: continue
                    val stamped = when (op.optString("op")) {
                        "patch" -> SyncFields.edit(rec, op.optJSONObject("patch") ?: JSONObject(), clock, now)
                        "dismiss" -> SyncFields.edit(rec, JSONObject().put("dismissed", true), clock, now)
                        else -> SyncFields.tombstone(rec, clock, now)
                    }
                    if (!stamped.changed) continue
                    records.put(key, stamped.record); touch(key)
                    if (op.optString("op") == "remove" || op.optString("op") == "removeText") gone.add(key.removePrefix("hl:"))
                }
            }
        }
        return gone
    }

    /** By id, else by text and type (the extension's highlight store). */
    private fun matching(page: String, op: JSONObject): List<String> {
        val id = op.optString("id")
        return records.keys("hl:").filter { k ->
            val v = live(k) ?: return@filter false
            if (v.optString("url").substringBefore('#') != page) return@filter false
            if (id.isNotEmpty() && op.optString("op") != "removeText") v.optString("id") == id
            else v.optString("text") == op.optString("text") && v.optString("type") == op.optString("type")
        }
    }

    companion object {
        private val ID = Regex("^[A-Za-z0-9_.-]{1,120}$")
        fun page(bookId: String) = "https://books.invalid/$bookId"
    }
}
