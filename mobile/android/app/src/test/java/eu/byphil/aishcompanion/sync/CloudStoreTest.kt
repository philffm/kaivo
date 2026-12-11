package eu.byphil.aishcompanion.sync

import eu.byphil.aishcompanion.SessionRules
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okio.Buffer
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Base64

/** byPhil's cloud routes as byphilapi answers them (src/routes/cloud.js). */
private class FakeCloud(var bundles: Boolean = true) : Dispatcher() {
    val files = LinkedHashMap<String, Pair<ByteArray, String>>()
    val log = ArrayList<String>()
    private var n = 0
    private fun json(o: JSONObject, code: Int = 200) = MockResponse().setResponseCode(code).addHeader("Content-Type", "application/json").setBody(o.toString())
    private fun no(code: Int, name: String) = json(JSONObject().put("success", false).put("code", name), code)
    private fun bytes(b: ByteArray, etag: String? = null) = MockResponse().setBody(Buffer().write(b)).apply { if (etag != null) addHeader("ETag", "\"$etag\"") }
    override fun dispatch(req: RecordedRequest): MockResponse {
        val url = req.requestUrl!!
        val path = url.encodedPath
        val name = url.queryParameter("path").orEmpty()
        log.add("${req.method} $path $name")
        if (req.getHeader("Authorization") != "Bearer session") return no(401, "unauthorized")
        if (path == "/v1/cloud") return json(JSONObject().put("success", true).put("available", true).put("pass", true).put("files", files.size))
        if (path == "/v1/cloud/list") {
            val dir = url.queryParameter("prefix").orEmpty() + "/"
            val list = JSONArray()
            for ((k, v) in files) if (k.startsWith(dir) && !k.removePrefix(dir).contains('/')) list.put(JSONObject().put("path", k).put("etag", v.second).put("size", v.first.size).put("modified", 1000L + list.length()))
            return json(JSONObject().put("success", true).put("files", list))
        }
        if (path == "/v1/cloud/files") {
            if (!bundles) return no(404, "not_found")
            val asked = JSONObject(req.body.readUtf8()).getJSONArray("paths")
            val list = JSONArray(); val body = Buffer()
            for (i in 0 until asked.length()) {
                val f = files[asked.getString(i)]
                if (f == null) list.put(JSONObject().put("path", asked.getString(i)).put("status", "gone"))
                else { list.put(JSONObject().put("path", asked.getString(i)).put("status", "ok").put("etag", f.second).put("size", f.first.size)); body.write(f.first) }
            }
            val head = list.toString().toByteArray()
            return MockResponse().setBody(Buffer().writeInt(head.size).write(head).apply { writeAll(body) })
        }
        val current = files[name]
        return when (req.method) {
            "GET" -> current?.let { bytes(it.first, it.second) } ?: no(404, "not_found")
            "DELETE" -> json(JSONObject().put("success", true).put("removed", files.remove(name) != null))
            "PUT" -> {
                if (req.getHeader("If-None-Match") == "*" && current != null) return no(412, "conflict")
                req.getHeader("If-Match")?.let { if (current == null || it != "\"${current.second}\"") return no(412, "conflict") }
                val etag = "e${++n}"; files[name] = req.body.readByteArray() to etag
                json(JSONObject().put("success", true).put("etag", etag))
            }
            else -> no(405, "no")
        }
    }
}

class CloudStoreTest {
    private val cloud = FakeCloud()
    private val server = MockWebServer().apply { dispatcher = cloud; start() }
    private fun store(token: String? = "session") = CloudStore("kaivo-sync", { token }, SyncHttp(allowInsecureLan = true), server.url("/").toString())
    @After fun stop() = server.shutdown()

    @Test fun writesReadsListsAndRemovesInsideItsFolder() {
        val s = store()
        assertTrue(s.ping())
        val etag = s.put("r/a", byteArrayOf(1, 2, 3), ifNoneMatch = "*")
        assertEquals(setOf("kaivo-sync/r/a"), cloud.files.keys)
        assertArrayEquals(byteArrayOf(1, 2, 3), s.get("r/a")!!.bytes); assertEquals(etag, s.get("r/a")!!.etag)
        assertNull(s.get("r/none"))
        assertEquals(412, assertThrows(StoreError::class.java) { s.put("r/a", byteArrayOf(9), ifNoneMatch = "*") }.status)
        assertEquals(listOf("r/a"), s.list("r").map { it.path })
        assertTrue(s.remove("r/a"))
    }

    @Test fun severalFilesComeInOneRequestAndAnOlderServerSaysSo() {
        val s = store()
        s.put("r/a", byteArrayOf(1, 0, 10)); s.put("r/b", ByteArray(500) { it.toByte() })
        val got = s.getMany(listOf("r/a", "r/none", "r/b"))!!
        assertArrayEquals(byteArrayOf(1, 0, 10), got["r/a"]!!.bytes); assertEquals(500, got["r/b"]!!.bytes.size)
        assertTrue(got.containsKey("r/none")); assertNull(got["r/none"])
        cloud.bundles = false
        assertNull(s.getMany(listOf("r/a")))
    }

    @Test fun withoutASessionNothingIsAsked() {
        val e = assertThrows(StoreError::class.java) { store(null).ping() }
        assertEquals(StoreError.Kind.AUTH, e.kind); assertTrue(cloud.log.isEmpty())
        assertEquals(401, assertThrows(StoreError::class.java) { store("old").list("r") }.status)
    }

    @Test fun readsTheAnswerTheServersOwnRouteMakes() {
        val vector = JSONObject(javaClass.getResource("/cloud-bundle-vector.json")!!.readText())
        val got = CloudStore.unpack(Base64.getDecoder().decode(vector.getString("answer")))
        val files = vector.getJSONArray("files")
        for (i in 0 until files.length()) {
            val f = files.getJSONObject(i); val path = f.getString("path")
            when (f.getString("status")) {
                "ok" -> { assertArrayEquals(path, Base64.getDecoder().decode(f.getString("bytes")), got[path]!!.bytes); assertEquals(f.getString("etag"), got[path]!!.etag) }
                "gone" -> { assertTrue(got.containsKey(path)); assertNull(got[path]) }
                else -> assertTrue("left out", !got.containsKey(path))
            }
        }
        val whole = Base64.getDecoder().decode(vector.getString("answer"))
        for (cut in listOf(2, whole.size - 1)) assertThrows(StoreError::class.java) { CloudStore.unpack(whole.copyOf(cut)) }
    }

    /** A library made in the cloud on a computer is joined and fetched, many records to a request. */
    @Test fun aLibraryInTheCloudIsFetchedInBundles() {
        val computer = store()
        val words = SyncWordlist.WORDS.take(6).joinToString(" ")
        val (meta, opened) = SyncCrypto.createMeta(SyncPassphrase.canonical(words), 1000)
        computer.put("meta.json", meta.toString().toByteArray(), "application/json")
        val written = MemoryRecordStore(); val clock = SyncClock(device = "d_computer"); var now = 1_700_000_000_000L
        for (i in 0 until 90) {
            val note = JSONObject().put("id", "n$i").put("kind", "note").put("text", "Note $i").put("created", now)
            written.put("note:n$i", SyncFields.stampRecord(null, SyncFields.noteFields(note), clock, ++now).record)
        }
        SyncEngine(computer, opened.keys, meta, written, clock, "p1", now = { now }).run()
        cloud.log.clear()
        val phone = MemoryRecordStore()
        val kv = object : KeyValue { val m = HashMap<String, String>(); override fun get(key: String) = m[key]; override fun put(key: String, value: String?) { if (value == null) m.remove(key) else m[key] = value } }
        val library = LibrarySync(kv, phone, storeFactory = { store() }, now = { now })
        library.connect(LibraryCode.parse("aish-library://v1?k=cloud&r=kaivo-sync")!!.config, words)
        val done = library.syncNow()
        assertEquals(emptyList<String>(), done.errors); assertEquals(90, done.pulled); assertEquals(90, phone.keys("note:").size)
        assertEquals("three requests for ninety files", 3, cloud.log.count { it.startsWith("POST /v1/cloud/files") })
        assertTrue(cloud.log.none { it.startsWith("GET /v1/cloud/file r") || it.startsWith("GET /v1/cloud/file kaivo-sync/r/") })
        assertEquals("byPhil Cloud", library.config()!!.label())
    }

    /** A library larger than one short run: it goes on by itself, and the count never starts again. */
    @Test fun aSyncInSeveralPartsGoesOnToTheEndAndKeepsCounting() {
        val computer = store(); val words = SyncWordlist.WORDS.take(6).joinToString(" ")
        val (meta, opened) = SyncCrypto.createMeta(SyncPassphrase.canonical(words), 1000)
        computer.put("meta.json", meta.toString().toByteArray(), "application/json")
        val written = MemoryRecordStore(); val clock = SyncClock(device = "d_computer"); var now = 1_700_000_000_000L
        for (i in 0 until 90) written.put("note:n$i", SyncFields.stampRecord(null, SyncFields.noteFields(JSONObject().put("id", "n$i").put("kind", "note").put("text", "x").put("created", now)), clock, ++now).record)
        SyncEngine(computer, opened.keys, meta, written, clock, "p1", now = { now }).run()
        var time = now; val phone = MemoryRecordStore()
        val kv = object : KeyValue { val m = HashMap<String, String>(); override fun get(key: String) = m[key]; override fun put(key: String, value: String?) { if (value == null) m.remove(key) else m[key] = value } }
        val library = LibrarySync(kv, phone, storeFactory = { store() }, now = { time })
        library.connect(LibraryCode.parse("aish-library://v1?k=cloud&r=kaivo-sync")!!.config, words)
        val counts = ArrayList<Pair<Int, Int>>(); var parts = 0
        // the time of a part is up after one bundle
        val done = library.syncAll(until = time + 3_600_000, part = 5, onProgress = { phase, n, total -> if (phase == "pulling") { counts.add(n to total); if (n % 40 == 0) time += 10 } }, afterPart = { parts++ })
        assertEquals(false, done.more); assertEquals(90, done.pulled); assertEquals(90, phone.keys("note:").size)
        assertTrue("more than one part: $parts", parts >= 3)
        assertEquals("the same total all the way", setOf(90), counts.map { it.second }.toSet())
        assertEquals("never backwards", counts.map { it.first }, counts.map { it.first }.sorted())
        assertEquals(90, counts.last().first)
        assertTrue("finished", library.lastSyncAt() > 0); assertNull(library.lastError())
        // asked to stop, it stops and says there is more
        for (i in 90 until 200) written.put("note:n$i", SyncFields.stampRecord(null, SyncFields.noteFields(JSONObject().put("id", "n$i").put("kind", "note").put("text", "x").put("created", time)), clock, ++time).record)
        SyncEngine(computer, opened.keys, meta, written, clock, "p1", now = { time }).run()
        val stopped = library.syncAll(until = time + 3_600_000, shouldStop = { true })
        assertTrue(stopped.more); assertEquals(0, stopped.pulled)
    }

    @Test fun anOlderServerIsFetchedFileByFile() {
        val computer = store(); val words = SyncWordlist.WORDS.take(6).joinToString(" ")
        val (meta, opened) = SyncCrypto.createMeta(SyncPassphrase.canonical(words), 1000)
        computer.put("meta.json", meta.toString().toByteArray(), "application/json")
        val written = MemoryRecordStore(); val clock = SyncClock(device = "d_computer"); var now = 1_700_000_000_000L
        for (i in 0 until 5) written.put("note:n$i", SyncFields.stampRecord(null, SyncFields.noteFields(JSONObject().put("id", "n$i").put("kind", "note").put("text", "x").put("created", now)), clock, ++now).record)
        SyncEngine(computer, opened.keys, meta, written, clock, "p1", now = { now }).run()
        cloud.bundles = false
        val phone = MemoryRecordStore()
        val done = SyncEngine(store(), opened.keys, meta, phone, SyncClock(device = "d_phone"), "p2", now = { now }).run()
        assertEquals(emptyList<String>(), done.errors); assertEquals(5, done.pulled)
    }

    @Test fun aSessionIsRenewedNearItsEndAndNotAllTheTime() {
        fun token(ends: Long) = "h." + Base64.getUrlEncoder().withoutPadding().encodeToString("{\"exp\":$ends}".toByteArray()) + ".s"
        val now = 2_000_000_000L
        assertEquals(now + 5, SessionRules.expiresAt(token(now + 5)))
        assertNull(SessionRules.expiresAt("nonsense")); assertNull(SessionRules.expiresAt(null))
        assertTrue(SessionRules.renewDue(token(now + 86_400), 0, now))
        assertTrue(!SessionRules.renewDue(token(now + 40L * 86_400), 0, now))
        assertTrue("once a day at most", !SessionRules.renewDue(token(now + 86_400), now - 60, now))
        assertTrue(!SessionRules.renewDue("nonsense", 0, now))
    }
}
