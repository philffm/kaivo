package eu.byphil.aishcompanion.sync

import eu.byphil.aishcompanion.FeedEntry
import eu.byphil.aishcompanion.FeedSync
import org.json.JSONObject
import java.security.SecureRandom
import java.util.Base64

/** Small key/value storage (SharedPreferences on the phone, a map in tests). */
interface KeyValue { fun get(key: String): String?; fun put(key: String, value: String?) }

/**
 * The phone's one library place: joins the encrypted place the browser made (WebDAV/Nextcloud or S3), keeps its key on this device and syncs
 * the records into [records]. The phone never creates a library: that is done in the browser, where the articles are. It writes back its own
 * notes and what it saved (see SyncEngine), and its changes to the feed list ([syncFeeds]).
 *
 * What is kept here: the server settings and its login, the key derived from the passphrase (so syncing can run in the background), and, only
 * when the passphrase is the suggested kind (random words), the words, so they can be shown again. An own passphrase is never kept.
 */
class LibrarySync(
    private val kv: KeyValue, val records: RecordStore,
    private val storeFactory: (Config) -> SyncStore = { defaultStore(it) },
    private val now: () -> Long = { System.currentTimeMillis() },
    /** Runs after a complete pull: turns what was saved on this phone into records and returns the keys it made (the engine then uploads them). */
    private val afterPull: (SyncClock) -> Set<String> = { emptySet() },
    /** Joins the library's feed list (the place's id, its entries) with the phone's own; returns what the library should hold, or null. */
    private val joinFeeds: (String, List<FeedEntry>) -> List<FeedEntry>? = { _, _ -> null },
) {
    /** Where the library lives. kind: "webdav" (Nextcloud, ownCloud, most NAS) or "s3". */
    data class Config(
        val kind: String, val url: String = "", val username: String = "", val password: String = "", val root: String = ROOT,
        val region: String = "us-east-1", val bucket: String = "", val accessKeyId: String = "", val secretKey: String = "",
    ) {
        fun toJson(): String = JSONObject().put("kind", kind).put("url", url).put("username", username).put("password", password).put("root", root)
            .put("region", region).put("bucket", bucket).put("accessKeyId", accessKeyId).put("secretKey", secretKey).toString()
        /** What the screen may show: never the login. */
        fun label(): String = if (kind == "cloud") "byPhil Cloud" else if (kind == "s3") "S3 · $bucket" else runCatching { java.net.URI(url).host }.getOrNull().orEmpty().ifEmpty { url }
        companion object {
            fun parse(json: String) = JSONObject(json).let {
                Config(it.optString("kind", "webdav"), it.optString("url"), it.optString("username"), it.optString("password"), it.optString("root", OLD_ROOT),
                    it.optString("region", "us-east-1"), it.optString("bucket"), it.optString("accessKeyId"), it.optString("secretKey"))
            }
        }
    }

    class Summary(val pulled: Int, val pushed: Int, val applied: Int, val needsConfirm: Int, val more: Boolean, val errors: List<String>)

    companion object {
        /** The folder of a library made now, and of one made before the rename: still looked in when the folder was left as it is. */
        const val ROOT = "kaivo-sync"; const val OLD_ROOT = "aish-sync"
        private const val CFG = "cfg"; private const val MASTER = "master"; private const val WORDS = "words"; private const val LAST = "last"
        const val FEED_LIST = "feeds.bin"
        private val RUNS = Any()
        private const val ERR = "err"; private const val PLACE = "place"; private const val CLOCK = "clock"; private const val DEVICE = "device"
        /** [session]: the account's session, which only byPhil Cloud uses. */
        fun defaultStore(c: Config, session: () -> String? = { null }): SyncStore = when (c.kind) {
            "cloud" -> CloudStore(c.root, session, SyncHttp())
            "s3" -> S3Store(c.url, c.region, c.bucket, c.accessKeyId, c.secretKey, c.root, SyncHttp())
            else -> WebdavStore(c.url, c.root, c.username, c.password, SyncHttp())
        }
    }

    fun config(): Config? = kv.get(CFG)?.let { runCatching { Config.parse(it) }.getOrNull() }
    fun isConnected() = config() != null && kv.get(MASTER) != null
    fun lastSyncAt(): Long = kv.get(LAST)?.toLongOrNull() ?: 0
    fun lastError(): String? = kv.get(ERR)
    /** The suggested words this phone kept, or null (an own passphrase is never kept). */
    fun passphrase(): String? = kv.get(WORDS)

    private fun readMeta(store: SyncStore): JSONObject? = store.get("meta.json")?.let { runCatching { JSONObject(String(it.bytes, Charsets.UTF_8)) }.getOrNull() }

    /** Joins the library in that place with its passphrase. Throws StoreError (address, login) or SyncCrypto.WrongKey. */
    fun connect(wanted: Config, passphrase: String) {
        // a second device must join the library that is there, also when it lies in the folder of before the rename
        var config = wanted
        if (config.root == ROOT && readMeta(storeFactory(config)) == null) {
            val old = config.copy(root = OLD_ROOT)
            if (readMeta(storeFactory(old)) != null) config = old
        }
        val store = storeFactory(config)
        store.ping()
        val meta = readMeta(store) ?: throw IllegalStateException("There is no Kaivou library in that folder yet. Set up sync in the browser first, then join it here.")
        val opened = SyncCrypto.openMeta(meta, SyncPassphrase.canonical(passphrase))
        kv.put(CFG, config.toJson()); kv.put(MASTER, Base64.getEncoder().encodeToString(opened.master))
        kv.put(WORDS, if (SyncPassphrase.isSuggestedWords(passphrase)) SyncPassphrase.canonical(passphrase) else null)
        kv.put(PLACE, "p_" + ByteArray(6).also { SecureRandom().nextBytes(it) }.joinToString("") { "%02x".format(it) })
        kv.put(LAST, null); kv.put(ERR, null); kv.put(CLOCK, null)
    }

    /**
     * Runs until nothing is left, the time is up or a run gets nowhere. Each run is a short one of [part] milliseconds, and [afterPart] hears
     * of it, so that what arrived can be shown while the rest is on its way.
     */
    fun syncAll(until: Long, part: Long = 45_000, shouldStop: () -> Boolean = { false }, onProgress: (String, Int, Int) -> Unit = { _, _, _ -> }, afterPart: (Summary) -> Unit = {}): Summary {
        var pulled = 0; var pushed = 0; var applied = 0
        while (true) {
            val s = syncNow(budgetMs = part, shouldStop = shouldStop, onProgress = onProgress)
            pulled += s.pulled; pushed += s.pushed; applied += s.applied
            afterPart(s)
            if (!s.more || shouldStop() || now() >= until || (s.pulled == 0 && s.pushed == 0)) return Summary(pulled, pushed, applied, s.needsConfirm, s.more, s.errors)
        }
    }

    /** The place and its keys, for what lies beside the records (books); null when no library is connected. Asks the server. */
    fun open(): Pair<SyncStore, SyncCrypto.Keys>? {
        val config = config() ?: return null
        val master = kv.get(MASTER)?.let { Base64.getDecoder().decode(it) } ?: return null
        val store = storeFactory(config)
        val meta = readMeta(store) ?: throw IllegalStateException("The library has no meta.json on the server any more. It was removed or set up again.")
        return store to SyncCrypto.openWithMaster(meta, master)
    }

    /** One run with the key kept on this device. [confirmDeletes]: apply a flood of deletions the engine held back. Runs wait for each other. */
    fun syncNow(confirmDeletes: Boolean = false, budgetMs: Long = 150_000, shouldStop: () -> Boolean = { false }, onProgress: (String, Int, Int) -> Unit = { _, _, _ -> }): Summary = synchronized(RUNS) {
        val config = config() ?: throw IllegalStateException("No library is connected.")
        val master = kv.get(MASTER)?.let { Base64.getDecoder().decode(it) } ?: throw IllegalStateException("The key for this library is not on this device. Remove it and join again.")
        val placeId = kv.get(PLACE) ?: "p_phone"
        val clock = clock()
        try {
            val store = storeFactory(config)
            val meta = readMeta(store) ?: throw IllegalStateException("The library has no meta.json on the server any more. It was removed or set up again.")
            val keys = SyncCrypto.openWithMaster(meta, master)
            val r = SyncEngine(store, keys, meta, records, clock, placeId, now = now).run(budgetMs = budgetMs, confirmDeletes = confirmDeletes, onProgress = onProgress, shouldStop = shouldStop)
            // only after a complete, clean pull does this phone know what the library already holds; then what it saved itself goes up
            if (r.errors.isEmpty() && !r.more) {
                val mine = afterPull(clock)
                if (mine.isNotEmpty()) {
                    val second = SyncEngine(store, keys, meta, records, clock, placeId, now = now, extraKeys = mine).run(budgetMs = budgetMs, onProgress = onProgress, shouldStop = shouldStop)
                    r.pushed += second.pushed; r.pulled += second.pulled; r.applied += second.applied; r.errors.addAll(second.errors); r.more = r.more || second.more
                }
            }
            // the feed list lies beside the records; where it cannot be read or written, the rest stands
            runCatching { syncFeeds(store, keys, placeId) }
            // disconnected while it ran: nothing about the place is noted any more
            if (!isConnected() || (kv.get(PLACE) ?: "p_phone") != placeId) return@synchronized Summary(r.pulled, r.pushed, r.applied, r.needsConfirm, false, r.errors.toList())
            kv.put(CLOCK, clock.t.toString())
            if (r.errors.isEmpty() && !r.more) { kv.put(LAST, now().toString()); kv.put(ERR, null) } else kv.put(ERR, r.errors.firstOrNull() ?: "Not finished yet, it continues next time.")
            Summary(r.pulled, r.pushed, r.applied, r.needsConfirm, r.more, r.errors.toList())
        } catch (e: Exception) { kv.put(ERR, e.message ?: e.javaClass.simpleName); throw e }
    }

    /** The entries of a feed list document ("feeds/1"); null for one of a newer kind. */
    private fun entries(keys: SyncCrypto.Keys, bytes: ByteArray): List<FeedEntry>? {
        val doc = JSONObject(SyncCrypto.decrypt(keys, bytes))
        if (doc.optString("aish") != "feeds/1") return null
        return FeedSync.cleanEntries(FeedSync.parseEntries(doc.getJSONArray("entries")))
    }

    /** The library's feed list (feeds.bin); null where there is none, or one of a newer kind. */
    fun feedList(store: SyncStore, keys: SyncCrypto.Keys): List<FeedEntry>? = store.get(FEED_LIST)?.let { entries(keys, it.bytes) }

    /**
     * Joins the library's feed list with the phone's and writes the result where it differs. A document of a newer kind is left as
     * it is. Where another device wrote meanwhile, it is read and joined once more.
     */
    fun syncFeeds(store: SyncStore, keys: SyncCrypto.Keys, placeId: String) {
        repeat(4) { attempt ->
            val file = store.get(FEED_LIST)
            val remote = if (file == null) emptyList() else entries(keys, file.bytes) ?: return
            val joined = joinFeeds(placeId, remote) ?: return
            if (joined.isEmpty() || FeedSync.same(joined, remote)) return
            val doc = "{\"aish\":\"feeds/1\",\"entries\":[${joined.joinToString(",") { FeedSync.canon(it) }}]}"
            try {
                store.put(FEED_LIST, SyncCrypto.encrypt(keys, doc), ifMatch = file?.etag, ifNoneMatch = if (file == null) "*" else null)
                return
            } catch (e: StoreError) { if (e.status != 412 || attempt == 3) throw e }
        }
    }

    /** This phone's clock and id, kept between runs (notes written offline are stamped with it, so they merge cleanly later). */
    fun clock(): SyncClock = SyncClock(kv.get(CLOCK)?.toLongOrNull() ?: 0, kv.get(DEVICE) ?: SyncClock.newDeviceId().also { kv.put(DEVICE, it) })
    fun saveClock(c: SyncClock) { kv.put(CLOCK, c.t.toString()) }

    /** Forgets the connection, the key and the words. Records already received stay (they are the phone's copy of the library). */
    fun disconnect() { for (k in listOf(CFG, MASTER, WORDS, LAST, ERR, PLACE, CLOCK)) kv.put(k, null) }
}
