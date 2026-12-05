package eu.byphil.aishcompanion.sync

import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.util.Base64

/** A book as the extension puts it into a library (koreader/tests/book-vector.json, copied here; same keys as sync-vector.json). */
class BookCloudTest {
    private fun read(name: String) = JSONObject(javaClass.getResource("/$name")!!.readText())
    private val vec = read("book-vector.json")
    private val keys = read("sync-vector.json").getJSONObject("crypto").let { SyncCrypto.openMeta(it.getJSONObject("meta"), it.getString("passphrase")).keys }
    private fun bytes(name: String) = Base64.getDecoder().decode(vec.getString(name))

    private class Files : SyncStore {
        val files = LinkedHashMap<String, ByteArray>(); var gets = 0
        override fun ping() = true
        override fun put(path: String, body: ByteArray, contentType: String, ifMatch: String?, ifNoneMatch: String?) = "e".also { files[path] = body }
        override fun get(path: String) = files[path]?.let { gets++; Fetched(it, "e") }
        override fun remove(path: String) = files.remove(path) != null
        override fun list(prefix: String) = files.keys.filter { it.startsWith(prefix) }.map { StoredFile(it, "e", files[it]!!.size.toLong()) }
    }

    private val store = Files().apply {
        files["b/" + vec.getString("name")] = bytes("card")
        files["b/" + vec.getString("name").replace(".card", ".epub")] = bytes("epub")
        files["b/broken.card"] = ByteArray(40)
    }

    @Test fun readsTheCardAndTheBookTheExtensionWrote() {
        val cloud = BookCloud(store, keys)
        val known = cloud.cards()
        val book = Book.shelf(known).single()
        assertEquals(vec.getString("id"), book.id)
        assertEquals("Über Brunnen: a \"deep\" book?", book.title)
        assertEquals("Ada Quell", book.byline)
        assertEquals("de", book.language)
        assertArrayEquals(bytes("plain"), cloud.fetch(book.id))
        assertNull(cloud.fetch("0".repeat(32)))
    }

    @Test fun aCardThatHasNotChangedIsNotFetchedAgain() {
        val cloud = BookCloud(store, keys)
        val known = cloud.cards()
        val before = store.gets
        assertEquals(1, Book.shelf(cloud.cards(known)).size)
        assertEquals(1, store.gets - before)   // only the unreadable one is asked again
    }
}
