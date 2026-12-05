package eu.byphil.aishcompanion.sync

import org.json.JSONObject

/**
 * An article's topics in its library record: one field per topic, "tag:<name in lower case>" → the name (modules/syncStamps.js). The
 * language mark the extension keeps among them ("🌐 …") is no topic and is left alone.
 */
object TagFields {
    private const val MARK = "🌐"

    fun read(values: JSONObject): List<String> {
        val fields = values.keys().asSequence().filter { it.startsWith(SyncFields.TAG) }.sorted().map { values.optString(it) }.toList()
        val list = values.optJSONArray("tags")
        return fields + (if (list == null) emptyList() else (0 until list.length()).map { list.optString(it) })
    }

    /** Makes the record's topics those in [wanted], as an edit on this phone: a topic taken away keeps a stamp, so it goes elsewhere too. */
    fun edit(prev: JSONObject, wanted: List<String>, clock: SyncClock, now: Long): SyncFields.Stamped {
        if (prev.optBoolean("deleted", false)) return SyncFields.Stamped(prev, false)
        val values = prev.optJSONObject("values") ?: return SyncFields.Stamped(prev, false)
        val next = LinkedHashMap<String, String>()
        for (name in wanted.map { it.trim() }) if (name.isNotEmpty() && !name.startsWith(MARK)) next.putIfAbsent(SyncFields.TAG + name.lowercase(), name)
        val gone = values.keys().asSequence().filter { it.startsWith(SyncFields.TAG) && it !in next && !values.optString(it).startsWith(MARK) }.toList()
        val changes = JSONObject(); for ((k, v) in next) changes.put(k, v)
        return SyncFields.edit(prev, changes, clock, now, remove = gone)
    }
}
