package eu.byphil.aishcompanion.sync

import org.json.JSONArray
import org.json.JSONObject

/**
 * byPhil Cloud: the encrypted place byPhil keeps for accounts with the Support Pass, over byPhil's API with the account's session: the
 * Kotlin side of the extension's syncCloud.js. The session is a login to the account: it goes to [base] only, never into a message.
 */
class CloudStore(root: String, private val token: () -> String?, private val http: SyncHttp, base: String = API) : SyncStore {
    companion object {
        const val API = "https://api.byphil.eu"
        const val SIGN_IN = "Sign in again under Settings → Account to use byPhil Cloud."

        private fun failure(status: Int) = StoreError(status, when (status) {
            401 -> SIGN_IN
            402 -> "byPhil Cloud needs the Support Pass. What is stored stays readable for a while."
            404, 503 -> "byPhil Cloud is not available yet."
            429 -> "Too many requests to byPhil Cloud. Please wait a bit."
            507 -> "Your cloud storage is full."
            else -> "byPhil Cloud answered $status."
        }, if (status == 402 || status == 403) StoreError.Kind.PERMANENT else StoreError.kindOf(status))

        /**
         * The answer of POST /v1/cloud/files: 4 bytes (length of the list, big-endian), the list as JSON, then the bytes of every
         * 'ok' file in its order. → by the server's path: the file, or null when it is not there; one that was left out is not in it.
         */
        fun unpack(all: ByteArray): Map<String, Fetched?> {
            fun broken(): Nothing = throw StoreError(0, "byPhil Cloud sent an answer that cannot be read.", StoreError.Kind.RETRY)
            if (all.size < 4) broken()
            var length = 0L
            for (i in 0 until 4) length = (length shl 8) or (all[i].toLong() and 255)
            if (length > all.size - 4) broken()
            val list = try { JSONArray(String(all, 4, length.toInt(), Charsets.UTF_8)) } catch (_: Exception) { broken() }
            val out = LinkedHashMap<String, Fetched?>()
            var at = 4 + length.toInt()
            for (i in 0 until list.length()) {
                val f = list.optJSONObject(i) ?: broken()
                when (f.optString("status")) {
                    "gone" -> out[f.optString("path")] = null
                    "ok" -> {
                        val size = f.optInt("size", -1)
                        if (size < 0 || size > all.size - at) broken()
                        out[f.optString("path")] = Fetched(all.copyOfRange(at, at + size), stripEtag(f.optString("etag")))
                        at += size
                    }
                }
            }
            return out
        }
    }

    private val base = base.trimEnd('/')
    private val rootSegs = segs(root.ifBlank { LibrarySync.ROOT })
    private fun full(path: String) = (rootSegs + segs(path)).joinToString("/")
    private fun fileUrl(path: String) = "$base/v1/cloud/file?path=" + enc(full(path))

    private fun call(method: String, url: String, headers: Map<String, String> = emptyMap(), body: ByteArray? = null, contentType: String? = null): SyncResp {
        val session = token()?.takeIf { it.isNotBlank() } ?: throw failure(401)
        return http.call(method, url, headers + ("Authorization" to "Bearer $session"), body, contentType)
    }
    private fun ok(r: SyncResp) = if (r.ok) r else throw failure(r.status)
    private fun json(r: SyncResp) = try { JSONObject(ok(r).text()) } catch (e: StoreError) { throw e } catch (_: Exception) { throw failure(r.status) }

    override fun ping(): Boolean {
        val s = json(call("GET", "$base/v1/cloud"))
        if (!s.optBoolean("available")) throw failure(503)
        if (!s.optBoolean("pass") && s.optInt("files") == 0) throw failure(402)
        return true
    }

    override fun put(path: String, body: ByteArray, contentType: String, ifMatch: String?, ifNoneMatch: String?): String {
        val headers = HashMap<String, String>()
        if (!ifMatch.isNullOrEmpty()) headers["If-Match"] = "\"$ifMatch\""
        if (!ifNoneMatch.isNullOrEmpty()) headers["If-None-Match"] = ifNoneMatch
        return stripEtag(json(call("PUT", fileUrl(path), headers, body, contentType)).optString("etag"))
    }

    override fun get(path: String): Fetched? {
        val r = call("GET", fileUrl(path))
        // only "no such file" means that; a server without the cloud answers 404 differently
        if (r.status == 404 && runCatching { JSONObject(r.text()).optString("code") }.getOrNull() == "not_found") return null
        ok(r)
        return Fetched(r.bytes, stripEtag(r.headers["etag"]))
    }

    override val bundles get() = true

    override fun getMany(paths: List<String>): Map<String, Fetched?>? {
        val asked = paths.associateBy { full(it) }
        val body = JSONObject().put("paths", JSONArray(asked.keys.toList())).toString().toByteArray()
        val r = call("POST", "$base/v1/cloud/files", body = body, contentType = "application/json")
        if (r.status == 404) return null   // a server that cannot do this yet
        val out = LinkedHashMap<String, Fetched?>()
        for ((name, file) in unpack(ok(r).bytes)) asked[name]?.let { out[it] = file }
        return out
    }

    override fun remove(path: String): Boolean = json(call("DELETE", fileUrl(path))).optBoolean("removed")

    override fun list(prefix: String): List<StoredFile> {
        val files = json(call("GET", "$base/v1/cloud/list?prefix=" + enc(full(prefix)))).optJSONArray("files") ?: JSONArray()
        val skip = if (rootSegs.isEmpty()) 0 else rootSegs.joinToString("/").length + 1
        return (0 until files.length()).mapNotNull { files.optJSONObject(it) }.map {
            StoredFile(it.optString("path").drop(skip), stripEtag(it.optString("etag")), it.optLong("size"), it.optLong("modified"))
        }
    }
}
