package eu.byphil.aishcompanion

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import eu.byphil.aishcompanion.sync.Book
import eu.byphil.aishcompanion.sync.BookCloud
import org.json.JSONObject
import java.io.File

private fun booksDir(context: Context) = File(context.applicationContext.filesDir, "books")
fun bookMarksFile(context: Context) = File(booksDir(context), "marks.json")

/**
 * The library's books on this phone: their cards as last seen, which stand without the network too, and the EPUBs that were taken down. A
 * book is downloaded when it is first opened and stays until it is removed here. The calls that reach the server block: not on the main thread.
 */
class Shelf(context: Context) {
    private val app = context.applicationContext
    private val dir = booksDir(app)
    private val cards = File(dir, "shelf.json")
    var books by mutableStateOf(emptyList<Book>())
        private set
    /** The books whose file is on this phone. */
    var here by mutableStateOf(emptySet<String>())
        private set

    init { books = Book.shelf(known()); look() }

    private fun known() = runCatching { JSONObject(cards.readText()) }.getOrDefault(JSONObject())
    fun file(id: String): File? = if (BookCloud.ID.matches(id)) File(dir, "$id.epub") else null
    private fun kept() = (dir.listFiles { f -> f.extension == "epub" } ?: emptyArray()).map { it.nameWithoutExtension }.toSet()
    private fun look() { here = kept() }

    /** Asks the library. Without the network the shelf stands as it was. */
    fun refresh() {
        val library = libraryOf(app)
        if (!library.isConnected()) { dir.deleteRecursively(); books = emptyList(); look(); return }
        runCatching {
            val (store, keys) = library.open() ?: return
            val now = BookCloud(store, keys).cards(known())
            dir.mkdirs(); cards.writeText(now.toString())
            books = Book.shelf(now)
            // what has left the library leaves the phone
            val there = books.map { it.id }.toSet()
            for (id in kept()) if (id !in there) remove(id)
        }
        look()
    }

    /** Makes sure the book's file is on this phone. False: it could not be loaded. */
    fun keep(id: String): Boolean {
        val file = file(id) ?: return false
        if (file.exists()) return true
        return synchronized(LOADING) {
            if (file.exists()) return@synchronized true
            runCatching {
                val (store, keys) = libraryOf(app).open() ?: return@runCatching false
                val bytes = BookCloud(store, keys).fetch(id) ?: return@runCatching false
                dir.mkdirs(); val part = File(dir, "$id.part"); part.writeBytes(bytes); part.renameTo(file)
            }.getOrDefault(false).also { look() }
        }
    }

    fun remove(id: String) { file(id)?.delete(); look() }

    private companion object { val LOADING = Any() }
}
