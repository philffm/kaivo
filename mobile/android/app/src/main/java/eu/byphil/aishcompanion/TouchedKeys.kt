package eu.byphil.aishcompanion

import org.json.JSONArray
import java.io.File

/** Keys of records this phone has edited although it did not make them: the sync engine uploads only what it is told is the phone's to send. */
class TouchedKeys(private val file: File) {
    fun all(): Set<String> = runCatching { val a = JSONArray(file.readText()); (0 until a.length()).map { a.getString(it) }.toSet() }.getOrDefault(emptySet())

    fun add(key: String) {
        val now = all()
        if (key in now) return
        file.parentFile?.mkdirs(); file.writeText(JSONArray((now + key).toList()).toString())
    }
}
