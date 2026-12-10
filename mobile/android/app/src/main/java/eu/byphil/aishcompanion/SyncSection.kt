package eu.byphil.aishcompanion

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.PriorityHigh
import androidx.compose.material.icons.outlined.Sync
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Button
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusEvent
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import eu.byphil.aishcompanion.sync.FileRecordStore
import eu.byphil.aishcompanion.sync.KeyValue
import eu.byphil.aishcompanion.sync.LibraryCode
import eu.byphil.aishcompanion.sync.LibrarySync
import eu.byphil.aishcompanion.sync.StoreError
import eu.byphil.aishcompanion.sync.SyncCrypto
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.concurrent.TimeUnit

/** The library place of this phone, backed by app-private storage (nothing in it is ever included in a settings export). */
fun editedKeysFile(context: Context) = File(context.applicationContext.filesDir, "sync/edited.json")

fun libraryOf(context: Context): LibrarySync {
    val app = context.applicationContext
    val prefs = app.getSharedPreferences("aish-sync", Context.MODE_PRIVATE)
    val kv = object : KeyValue {
        override fun get(key: String) = prefs.getString(key, null)
        override fun put(key: String, value: String?) { prefs.edit().apply { if (value == null) remove(key) else putString(key, value) }.apply() }
    }
    val records = FileRecordStore(File(app.filesDir, "sync"))
    val uploaded = File(app.filesDir, "sync/uploaded.json")
    val session = CloudSession(app)
    return LibrarySync(kv, records, storeFactory = { c -> val bearer = lazy { session.fresh() }; LibrarySync.defaultStore(c) { bearer.value } }, joinFeeds = { place, list -> FeedStore(File(app.filesDir, "feeds")).takeLibrary(place, list, System.currentTimeMillis()) }, afterPull = { clock ->
        val up = PhoneUploader(records, { System.currentTimeMillis() }, uploaded)
        val queue = LinkQueue(File(app.filesDir, "sync/links.json")); val waiting = queue.all()
        up.run(StorePhoneArticles(ArticleStore(app)), clock, waiting)
        queue.remove(waiting.map { it.url })
        // and the highlights made or removed in books here
        up.ownKeys() + BookMarks(records, bookMarksFile(app)).touched() + TouchedKeys(editedKeysFile(app)).all()
    })
}

/** One at a time: a run in the background and a screen may both ask. */
val materializing = Any()

/** Makes reading-list articles of the synced records (the background run has no screen to refresh: the list reads them when it hears of it). */
fun materializeLibrary(context: Context): Int = synchronized(materializing) {
    val app = context.applicationContext
    val r = ArticleMaterializer(libraryOf(app).records, ArticleStoreSink(ArticleStore(app)), File(app.filesDir, "sync/materialized.json"), own = { PhoneUploader(libraryOf(app).records, { System.currentTimeMillis() }, File(app.filesDir, "sync/uploaded.json")).ownKeys() }).run()
    r.saved + r.removed
}

private const val WORK = "aish-library-sync"

/** Sync every few hours while there is a network, as long as a library is joined. */
fun scheduleLibrarySync(context: Context, on: Boolean) {
    val wm = WorkManager.getInstance(context.applicationContext)
    if (!on) { wm.cancelUniqueWork(WORK); return }
    val req = PeriodicWorkRequestBuilder<LibrarySyncWorker>(6, TimeUnit.HOURS).setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()).build()
    wm.enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, req)
}

/** One run soon (after a note was written): the work waits for a network and is skipped when no library is joined. */
fun syncLibrarySoon(context: Context) {
    val req = androidx.work.OneTimeWorkRequestBuilder<LibrarySyncWorker>().setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()).build()
    WorkManager.getInstance(context.applicationContext).enqueueUniqueWork("aish-library-sync-soon", androidx.work.ExistingWorkPolicy.REPLACE, req)
}

/** Joins the encrypted library the browser made, in Kaivou Cloud, a Nextcloud/WebDAV folder or an S3 bucket, and shows how its sync stands. */
@Composable
fun LibrarySyncCard(model: AppModel, onScan: ((String?) -> Unit) -> Unit = {}) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = rememberCoroutineScope()
    val lib = model.library
    val run by LibraryRun.state.collectAsState()
    var tick by remember { mutableStateOf(0) }   // re-reads the state kept by the library after every action
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var failed by remember { mutableStateOf(false) }
    var shown by remember { mutableStateOf<String?>(null) }
    var kind by remember { mutableStateOf("webdav") }
    var url by remember { mutableStateOf("") }; var user by remember { mutableStateOf("") }; var pass by remember { mutableStateOf("") }
    var root by remember { mutableStateOf(LibrarySync.ROOT) }
    var region by remember { mutableStateOf("us-east-1") }; var bucket by remember { mutableStateOf("") }
    var keyId by remember { mutableStateOf("") }; var secret by remember { mutableStateOf("") }
    var passphrase by remember { mutableStateOf("") }
    val session = remember { CloudSession(context) }
    @Suppress("UNUSED_EXPRESSION") tick
    val connected = lib.isConnected()

    fun friendly(e: Throwable): String = when (e) {
        is SyncCrypto.WrongKey -> "Wrong passphrase. Check the words: capitals, spaces and dashes do not matter, but every word must be right."
        is StoreError -> e.message ?: "The server could not be reached."
        else -> e.message ?: e.javaClass.simpleName
    }
    // joining is short (the key and one file); what follows runs in the background and shows its own progress
    fun join(cfg: LibrarySync.Config, phrase: String) {
        busy = true; message = null; failed = false
        scope.launch {
            try {
                withContext(Dispatchers.IO) { lib.connect(cfg, phrase) }
                passphrase = ""; scheduleLibrarySync(context, true); LibraryRun.start(context)
            } catch (e: Exception) { message = friendly(e); failed = true }
            busy = false; tick++
        }
    }
    fun readCode(text: String?) {
        val p = LibraryCode.parse(text)
        if (p == null) { message = "That is not a library code from the browser."; failed = true; return }
        val c = p.config
        kind = c.kind; url = c.url; user = c.username; pass = c.password; root = c.root; region = c.region; bucket = c.bucket; keyId = c.accessKeyId; secret = c.secretKey
        failed = false
        if (p.words != null) passphrase = p.words
        if (c.kind == "cloud" && !session.signedIn) message = "Code read. Sign in under Settings → Account with the account you use on your computer, then scan the code again."
        else if (p.words != null) join(c, p.words) else message = "Code read. Type your passphrase to finish."
    }

    if (!connected) {
        SyncHeader("Your library from the computer", "Articles, highlights and notes from your encrypted place: Kaivou Cloud, Nextcloud, WebDAV or S3.")
        Button(onClick = { onScan { readCode(it) } }, Modifier.fillMaxWidth().height(54.dp), enabled = !busy) { Text(if (busy) "Connecting…" else "Scan code", style = MaterialTheme.typography.titleMedium) }
        Text("On your computer: Settings → Backup & sync → your place → Show code for the phone. Or fill in the details below.", Modifier.fillMaxWidth(), textAlign = TextAlign.Center, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        SettingsGroup {
            @OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilterChip(selected = kind == "cloud", onClick = { kind = "cloud"; root = LibrarySync.ROOT }, label = { Text("Kaivou Cloud") }, shape = PillShape)
                FilterChip(selected = kind == "webdav", onClick = { kind = "webdav" }, label = { Text("Nextcloud / WebDAV") }, shape = PillShape)
                FilterChip(selected = kind == "s3", onClick = { kind = "s3" }, label = { Text("S3") }, shape = PillShape)
            }
            if (kind == "cloud") {
                Text(if (session.signedIn) "The library you keep in Kaivou Cloud. It needs the Support Pass." else "Sign in under Settings → Account with the account you use on your computer, then come back here.",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            } else if (kind == "webdav") {
                OutlinedTextField(url, { url = it }, Modifier.fillMaxWidth().keepVisible(), label = { Text("WebDAV address") }, placeholder = { Text("https://cloud.example.com/remote.php/dav/files/you/") }, singleLine = true)
                OutlinedTextField(user, { user = it }, Modifier.fillMaxWidth().keepVisible(), label = { Text("Username") }, singleLine = true)
                OutlinedTextField(pass, { pass = it }, Modifier.fillMaxWidth().keepVisible(), label = { Text("App password") }, singleLine = true, visualTransformation = PasswordVisualTransformation())
                Text("In Nextcloud: Settings → Security → create an app password. Never use your main password.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            } else {
                OutlinedTextField(url, { url = it }, Modifier.fillMaxWidth().keepVisible(), label = { Text("Endpoint address") }, placeholder = { Text("https://s3.eu-central-1.amazonaws.com") }, singleLine = true)
                OutlinedTextField(region, { region = it }, Modifier.fillMaxWidth().keepVisible(), label = { Text("Region") }, singleLine = true)
                OutlinedTextField(bucket, { bucket = it }, Modifier.fillMaxWidth().keepVisible(), label = { Text("Bucket") }, singleLine = true)
                OutlinedTextField(keyId, { keyId = it }, Modifier.fillMaxWidth().keepVisible(), label = { Text("Access key ID") }, singleLine = true)
                OutlinedTextField(secret, { secret = it }, Modifier.fillMaxWidth().keepVisible(), label = { Text("Secret access key") }, singleLine = true, visualTransformation = PasswordVisualTransformation())
            }
            if (kind != "cloud") OutlinedTextField(root, { root = it }, Modifier.fillMaxWidth().keepVisible(), label = { Text("Folder on the server") }, singleLine = true)
            OutlinedTextField(passphrase, { passphrase = it }, Modifier.fillMaxWidth().keepVisible(), label = { Text("Passphrase") }, singleLine = true, visualTransformation = PasswordVisualTransformation())
            val ready = !busy && passphrase.isNotBlank() && if (kind == "cloud") session.signedIn else url.isNotBlank() && (if (kind == "s3") bucket.isNotBlank() && keyId.isNotBlank() && secret.isNotBlank() else user.isNotBlank() && pass.isNotBlank())
            Button(onClick = {
                val cfg = LibrarySync.Config(kind, url.trim(), user.trim(), pass, root.trim().ifEmpty { LibrarySync.ROOT }, region.trim().ifEmpty { "us-east-1" }, bucket.trim(), keyId.trim(), secret)
                join(cfg, passphrase)
            }, Modifier.fillMaxWidth(), enabled = ready) { Text(if (busy) "Connecting…" else "Connect") }
        }
    } else {
        // thousands of files: counted away from the screen, and again when something arrived
        val counts by produceState(0 to 0, run.revision, tick) { value = withContext(Dispatchers.IO) { lib.records.keys("article:").size to lib.records.keys("note:").size } }
        val last = lib.lastSyncAt()
        val problem = if (run.running) null else if (run.failed) run.message else lib.lastError()
        val finished = !run.running && problem == null && last > 0
        SyncRing(run, problem != null, finished)
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(
                if (run.running) when (run.phase) { "uploading" -> "Sending to your library"; "pulling" -> "Fetching your library"; else -> "Looking at your library" }
                else if (problem != null) "Last sync did not finish" else if (finished) "All up to date" else "Not synced yet",
                style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center,
            )
            Text(
                if (run.running) "You can keep using the phone. This goes on in the background."
                else problem ?: if (last > 0) "Last synced ${relativeTime(last)}." else "Press “Sync now” to start.",
                style = MaterialTheme.typography.bodyMedium, color = if (problem != null) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center,
            )
        }
        SettingsGroup {
            SyncFact("Library", lib.config()?.label().orEmpty())
            SyncFact("Articles", "%,d".format(counts.first))
            SyncFact("Notes", "%,d".format(counts.second))
        }
        Button(onClick = { LibraryRun.start(context) }, Modifier.fillMaxWidth().height(54.dp), enabled = !run.running) { Text(if (run.running) "Syncing…" else "Sync now", style = MaterialTheme.typography.titleMedium) }
        if (lib.passphrase() != null) OutlinedButton(onClick = { shown = if (shown == null) lib.passphrase() else null }, Modifier.fillMaxWidth()) { Text(if (shown == null) "Show passphrase" else "Hide passphrase") }
        shown?.let { Text(it, style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth()) }
        TextButton(onClick = { scheduleLibrarySync(context, false); LibraryRun.stop(context); lib.disconnect(); shown = null; message = "Disconnected. What was received stays on this phone."; failed = false; tick++ }, Modifier.fillMaxWidth()) {
            Text("Disconnect this phone", color = MaterialTheme.colorScheme.error)
        }
    }
    message?.let { InfoCard(if (failed) "Could not finish" else "Library sync", it, isError = failed) }
}

/** The picture at the top of the screen before a library is joined. */
@Composable
private fun SyncHeader(title: String, text: String) {
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(Modifier.size(68.dp).background(MaterialTheme.colorScheme.primary, RoundedCornerShape(18.dp)), contentAlignment = Alignment.Center) {
            Icon(Icons.Outlined.Sync, contentDescription = null, tint = MaterialTheme.colorScheme.onPrimary, modifier = Modifier.size(34.dp))
        }
        Text(title, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
        Text(text, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
    }
}

/** How far a run is: a large ring with the count in it; a tick or a warning when none is going. */
@Composable
private fun SyncRing(run: LibraryRun.State, trouble: Boolean, finished: Boolean) {
    val counting = run.running && run.total > 0
    val color = if (trouble) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary
    Box(Modifier.fillMaxWidth().padding(vertical = 8.dp), contentAlignment = Alignment.Center) {
        val ring = Modifier.size(176.dp)
        if (run.running && !counting) CircularProgressIndicator(ring, color = color, strokeWidth = 12.dp, trackColor = MaterialTheme.colorScheme.surfaceVariant)
        else {
            val to = if (counting) run.done.toFloat() / run.total else if (finished) 1f else 0f
            CircularProgressIndicator(progress = { to.coerceIn(0f, 1f) }, modifier = ring, color = color, strokeWidth = 12.dp, trackColor = MaterialTheme.colorScheme.surfaceVariant)
        }
        if (counting) Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text("%,d".format(run.done), style = MaterialTheme.typography.headlineLarge, fontWeight = FontWeight.Bold)
            Text("of %,d".format(run.total), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        } else if (!run.running) Icon(if (trouble) Icons.Outlined.PriorityHigh else if (finished) Icons.Outlined.Check else Icons.Outlined.Sync, contentDescription = null, tint = color, modifier = Modifier.size(56.dp))
    }
}

@Composable
private fun SyncFact(name: String, value: String) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(name, style = MaterialTheme.typography.bodyLarge)
        Text(value, style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** When this field gets focus, scroll it into view once the keyboard is up (it would otherwise sit under it, low on the screen). */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun Modifier.keepVisible(): Modifier {
    val requester = remember { androidx.compose.foundation.relocation.BringIntoViewRequester() }
    val scope = rememberCoroutineScope()
    return this.bringIntoViewRequester(requester).onFocusEvent { if (it.isFocused) scope.launch { kotlinx.coroutines.delay(350); requester.bringIntoView() } }
}
