package eu.byphil.aishcompanion

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Links shared or sent on this phone for the browser. They wait here (offline too) until the next library sync turns each into a "saved" record
 * of the library (see [PhoneUploader]), which the browser shows as an article saved without AI.
 */
class LinkQueue(private val file: File) {
    data class Link(val url: String, val title: String, val at: Long)

    fun add(url: String, title: String = "", at: Long = System.currentTimeMillis()) = synchronized(LOCK) {
        if (ArticleIdentity.key(url).isEmpty()) return@synchronized
        val all = read()
        if (all.any { ArticleIdentity.key(it.url) == ArticleIdentity.key(url) }) return@synchronized
        write(all + Link(url.trim().take(2048), title.trim().take(300), at))
    }

    fun all(): List<Link> = synchronized(LOCK) { read() }

    /** What a sync has taken over. */
    fun remove(urls: Collection<String>) = synchronized(LOCK) { write(read().filter { it.url !in urls }) }

    private fun read(): List<Link> = runCatching {
        val a = JSONArray(file.readText())
        (0 until a.length()).map { a.getJSONObject(it) }.map { Link(it.getString("url"), it.optString("title"), it.optLong("at")) }
    }.getOrDefault(emptyList())

    private fun write(list: List<Link>) {
        file.parentFile?.mkdirs()
        file.writeText(JSONArray(list.map { JSONObject().put("url", it.url).put("title", it.title).put("at", it.at) }).toString())
    }

    companion object {
        private val LOCK = Any()
        fun of(context: Context) = LinkQueue(File(context.applicationContext.filesDir, "sync/links.json"))

        /** Puts a link on its way to the browser: queued now, uploaded by the next library sync, which is asked for soon. */
        fun send(context: Context, url: String, title: String = "") { of(context).add(url, title); syncLibrarySoon(context) }
    }
}
