package eu.byphil.aishcompanion

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.MenuBook
import androidx.compose.material.icons.automirrored.outlined.Notes
import androidx.compose.material.icons.outlined.RssFeed
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.WbSunny
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Sync
import androidx.compose.material.icons.automirrored.outlined.Article
import kotlinx.coroutines.launch
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.foundation.layout.Spacer
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning

/**
 * Kaivou on the phone: Today, Feeds, Library and Notes, as on the iPhone.
 * Join the library of the browser once (Settings → Library sync) to read what you saved there and to send links back. The layout follows the window width, so it also fits foldables: the Fold's inner screen shows
 * a side rail and list + detail side by side. The activity handles size changes itself (see the manifest), so folding and
 * unfolding keeps the open article and the scroll position.
 */
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()   // content is drawn under the system bars; the screens pad themselves
        CrashLog.install(this)
        val crash = CrashLog.read(this)
        val pending = Guard.pending(this)
        if (crash != null || pending.isNotEmpty()) {
            // The last run crashed or died in the middle of a step: show why instead of risking the same crash again.
            val report = (crash ?: "") + (if (pending.isEmpty()) "" else "\nThe app closed while: " + pending.joinToString(", ") { Guard.describe(it) })
            setContent {
                AishTheme {
                    CrashScreen(
                        report.trim(),
                        onSafeStart = {
                            Store(this).let { it.alarm = it.alarm.copy(enabled = false, useAi = false) }
                            runCatching { AlarmScheduler.reschedule(this) }
                            CrashLog.clear(this); Guard.clear(this); recreate()
                        },
                        onOpenAnyway = { CrashLog.clear(this); Guard.clear(this); recreate() },
                    )
                }
            }
            return
        }
        Guard.begin(this, "start")   // cleared once the first screen has been drawn
        val model = AppModel(this)
        appModel = model
        intent?.getStringExtra(EXTRA_OPEN_ARTICLE)?.let { model.openArticle = it }
        if (savedInstanceState == null) intent?.action?.takeIf { it in Shortcuts.ALL }?.let { model.asked = it }
        // Only on a fresh start: after a system restart the saved state already holds the page that was open.
        if (savedInstanceState == null) intent?.getStringExtra(EXTRA_OPEN_URL)?.takeIf { it.isNotEmpty() }?.let { model.pendingRecommendation = recommendationIn(intent); model.pendingShare = it to (intent?.getBooleanExtra(EXTRA_SUMMARIZE, false) == true) }
        androidx.work.WorkManager.getInstance(this).cancelUniqueWork("receive-articles")   // the inbox through the byPhil database is gone: the library carries the articles
        FeedWorker.schedule(this)
        runCatching { AlarmScheduler.reschedule(this) }   // keeps the alarm right after updates, restarts and clock changes
        setContent {
            AishTheme(highContrast = model.highContrast, reduceMotion = model.reduceMotion, themeMode = model.themeMode, dynamicColor = model.dynamicColor) {
                // what a library sync brings in the background shows at once, on whatever screen is open
                val arrived by androidx.compose.runtime.remember { LibraryRun.state.map { it.revision }.distinctUntilChanged() }.collectAsState(0)
                androidx.compose.runtime.LaunchedEffect(arrived) { if (arrived > 0) model.libraryChanged() }
                androidx.compose.runtime.SideEffect {
                    // Status and navigation bar icons follow the app's own light/dark choice, not only the system's.
                    val t = android.graphics.Color.TRANSPARENT
                    when (model.themeMode) {
                        "dark" -> enableEdgeToEdge(androidx.activity.SystemBarStyle.dark(t), androidx.activity.SystemBarStyle.dark(t))
                        "light" -> enableEdgeToEdge(androidx.activity.SystemBarStyle.light(t, t), androidx.activity.SystemBarStyle.light(t, t))
                        else -> enableEdgeToEdge()
                    }
                }
                Surface(Modifier.fillMaxSize()) {
                    ProvideHinge(this) {
                        App(model, onScan = { onResult -> scan(onResult) }, onReady = { Guard.end(this, "start") },
                            startUrl = "", startSummarize = false)
                    }
                }
            }
        }
    }

    companion object {
        /** From the share sheet: open this page in the app, and with [EXTRA_SUMMARIZE] start the on-device summary once it has loaded. */
        const val EXTRA_OPEN_URL = "eu.byphil.aishcompanion.OPEN_URL"
        const val EXTRA_SUMMARIZE = "eu.byphil.aishcompanion.SUMMARIZE"
        /** From a reminder notification: open this reading-list article. */
        const val EXTRA_OPEN_ARTICLE = "eu.byphil.aishcompanion.OPEN_ARTICLE"
        /** With [EXTRA_OPEN_URL]: what someone who sent that page added, as JSON. */
        const val EXTRA_RECOMMENDATION = "eu.byphil.aishcompanion.RECOMMENDATION"

        /** Checked again here: any app can start this activity. */
        private fun recommendationIn(intent: Intent?): Recommendation? =
            intent?.getStringExtra(EXTRA_RECOMMENDATION)?.takeIf { it.length <= Recommendation.MAX_BYTES }?.let { runCatching { Recommendation.from(org.json.JSONObject(it)) }.getOrNull() }
    }

    private var appModel: AppModel? = null

    /** Ctrl (or the Meta key a Mac keyboard has in DeX) with a letter: the app's shortcuts, wherever the focus is. */
    override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean {
        val model = appModel
        if (model != null && event.action == android.view.KeyEvent.ACTION_DOWN && event.repeatCount == 0 && (event.isCtrlPressed || event.isMetaPressed) && !event.isAltPressed) {
            Keys.KEYS[event.keyCode]?.let { model.keyAsk = it; return true }
        }
        return super.dispatchKeyEvent(event)
    }

    /** The list Meta+/ (or holding the search key) shows: what the keyboard can do here. */
    override fun onProvideKeyboardShortcuts(data: MutableList<android.view.KeyboardShortcutGroup>, menu: android.view.Menu?, deviceId: Int) {
        val ctrl = android.view.KeyEvent.META_CTRL_ON
        val items = Keys.SHORTCUTS.map { (label, key) -> android.view.KeyboardShortcutInfo(label, key, ctrl) }
        data.add(android.view.KeyboardShortcutGroup("Kaivou", items))
    }

    private object Keys {
        val KEYS = mapOf(
            android.view.KeyEvent.KEYCODE_K to "palette", android.view.KeyEvent.KEYCODE_F to "palette",
            android.view.KeyEvent.KEYCODE_N to "note", android.view.KeyEvent.KEYCODE_R to "sync",
            android.view.KeyEvent.KEYCODE_COMMA to "settings",
            android.view.KeyEvent.KEYCODE_1 to "tab:0", android.view.KeyEvent.KEYCODE_2 to "tab:1",
            android.view.KeyEvent.KEYCODE_3 to "tab:2", android.view.KeyEvent.KEYCODE_4 to "tab:3",
        )
        val SHORTCUTS = listOf(
            "Go to anything" to android.view.KeyEvent.KEYCODE_K, "New note" to android.view.KeyEvent.KEYCODE_N,
            "Sync now" to android.view.KeyEvent.KEYCODE_R, "Settings" to android.view.KeyEvent.KEYCODE_COMMA,
            "Today" to android.view.KeyEvent.KEYCODE_1, "Feeds" to android.view.KeyEvent.KEYCODE_2,
            "Library" to android.view.KeyEvent.KEYCODE_3, "Notes" to android.view.KeyEvent.KEYCODE_4,
        )
    }

    /** Back in the app: the background worker may have stored new items, so show what is on the phone. */
    override fun onResume() {
        super.onResume()
        appModel?.let { runCatching { it.reload() } }
    }

    /** Leaving the app: what was read and marked goes to the home screen. */
    override fun onStop() {
        super.onStop()
        SmallWidget.refresh(this)
    }

    /** A reminder tapped while the app is already open (singleTop). */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.getStringExtra(EXTRA_OPEN_ARTICLE)?.let { appModel?.openArticle = it }
        intent.action?.takeIf { it in Shortcuts.ALL }?.let { appModel?.asked = it }
        // A link shared while the app is open: it replaces the page that is showing instead of being lost.
        intent.getStringExtra(EXTRA_OPEN_URL)?.takeIf { it.isNotEmpty() }?.let {
            recommendationIn(intent)?.let { r -> appModel?.pendingRecommendation = r }
            appModel?.pendingShare = it to intent.getBooleanExtra(EXTRA_SUMMARIZE, false)
        }
    }

    private fun scan(onResult: (String?) -> Unit) {
        val options = GmsBarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE).build()
        GmsBarcodeScanning.getClient(this, options).startScan()
            .addOnSuccessListener { onResult(it.rawValue) }
            .addOnFailureListener { onResult(null) }
    }
}

/** The four tabs of the iPhone; Settings is a screen of its own, behind the gear on Today. */
private enum class Tab(val label: String, val icon: ImageVector) {
    Today("Today", Icons.Outlined.WbSunny),
    Feeds("Feeds", Icons.Outlined.RssFeed),
    Reading("Library", Icons.AutoMirrored.Outlined.MenuBook),
    Notes("Notes", Icons.AutoMirrored.Outlined.Notes),
    Settings("Settings", Icons.Outlined.Settings),
}

@Composable
private fun App(model: AppModel, onScan: ((String?) -> Unit) -> Unit, onReady: () -> Unit, startUrl: String = "", startSummarize: Boolean = false) {
    androidx.compose.runtime.LaunchedEffect(Unit) { onReady() }
    // All of this is saved, so it also survives the system restarting the activity; it is not touched by folding or unfolding.
    var tab by rememberSaveable { mutableIntStateOf(Tab.Today.ordinal) }
    // the tab Settings was opened from: where its Back leads
    var before by rememberSaveable { mutableIntStateOf(Tab.Today.ordinal) }
    var feedSource by rememberSaveable { mutableStateOf("all") }
    var feedSel by rememberSaveable { mutableStateOf("") }
    var articleSel by rememberSaveable { mutableStateOf("") }
    var settingsPanel by rememberSaveable { mutableStateOf("") }
    var webUrl by rememberSaveable { mutableStateOf(startUrl) }
    var autoSummarize by rememberSaveable { mutableStateOf(startSummarize) }
    val openSettings = { panel: String -> if (tab != Tab.Settings.ordinal) before = tab; settingsPanel = panel; tab = Tab.Settings.ordinal }

    // Links shared while a page is open wait in a queue ("S|url" = summarize it, "O|url" = just open it) instead of replacing the page or getting lost.
    var queue by rememberSaveable { mutableStateOf(ArrayList<String>()) }
    val advance = {
        if (queue.isEmpty()) { webUrl = ""; autoSummarize = false }
        else { val n = queue[0]; queue = ArrayList(queue.drop(1)); webUrl = n.substring(2); autoSummarize = n.startsWith("S|") }
    }
    // read ahead, so that Notes is complete the first time it is opened
    androidx.compose.runtime.LaunchedEffect(Unit) { model.readNotes() }
    androidx.compose.runtime.LaunchedEffect(model.pendingShare) {
        model.pendingShare?.let { (u, sum) ->
            if (webUrl.isEmpty()) { webUrl = u; autoSummarize = sum }
            else if (u != webUrl && queue.none { it.substring(2) == u }) queue = ArrayList(queue + ((if (sum) "S|" else "O|") + u))
            model.pendingShare = null
        }
    }
    val shortcutContext = androidx.compose.ui.platform.LocalContext.current
    androidx.compose.runtime.LaunchedEffect(model.asked) {
        when (model.asked) {
            Shortcuts.CONTINUE_READING -> { webUrl = ""; tab = Tab.Reading.ordinal; articleSel = model.store.lastArticle.takeIf { model.articles.has(it) }.orEmpty() }
            Shortcuts.BRIEFING -> { webUrl = ""; tab = Tab.Feeds.ordinal; model.briefingAsked = true }
            Shortcuts.CONTINUE_EPISODE -> { webUrl = ""; tab = Tab.Feeds.ordinal; if (!PodcastPlayer.carryOn(shortcutContext)) model.message = "There is no episode to go on with." }
            else -> return@LaunchedEffect
        }
        model.asked = ""
    }

    // a keyboard (DeX, a Chromebook, a keyboard on a tablet): the shortcuts the activity hands over, and Ctrl+K
    var palette by androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf(false) }
    val keyScope = androidx.compose.runtime.rememberCoroutineScope()
    val syncNow = {
        keyScope.launch {
            if (model.library.isConnected()) model.syncLibrary().takeIf { it.isNotBlank() }?.let { model.message = it }
            model.refreshAll(force = true)
        }
        Unit
    }
    androidx.compose.runtime.LaunchedEffect(model.keyAsk) {
        val k = model.keyAsk
        if (k.isEmpty()) return@LaunchedEffect
        model.keyAsk = ""
        when {
            k == "palette" -> palette = true
            k == "note" -> { webUrl = ""; tab = Tab.Notes.ordinal }
            k == "sync" -> syncNow()
            k == "settings" -> { webUrl = ""; openSettings("") }
            k.startsWith("tab:") -> { webUrl = ""; tab = k.removePrefix("tab:").toInt() }
        }
    }
    if (palette) {
        val go = { t: Tab -> webUrl = ""; tab = t.ordinal }
        val openArticle = { id: String -> webUrl = ""; articleSel = id; tab = Tab.Reading.ordinal }
        val byPage = model.articleList.associate { ArticleIdentity.key(it.url) to it.id } - ""
        val entries = buildList {
            add(PaletteEntry("Actions", "New note", Icons.Outlined.Edit, shortcut = "Ctrl+N", words = "write") { go(Tab.Notes) })
            add(PaletteEntry("Actions", "Sync now", Icons.Outlined.Sync, shortcut = "Ctrl+R", words = "refresh fetch library") { syncNow() })
            add(PaletteEntry("Actions", "Settings", Icons.Outlined.Settings, shortcut = "Ctrl+,", words = "preferences") { webUrl = ""; openSettings("") })
            Tab.entries.filter { it != Tab.Settings }.forEachIndexed { i, t ->
                add(PaletteEntry("Go to", t.label, t.icon, shortcut = "Ctrl+${i + 1}") { go(t) })
            }
            model.articleList.forEach { a ->
                add(PaletteEntry("Articles", a.title.ifBlank { a.url }, Icons.AutoMirrored.Outlined.Article, detail = a.site, words = a.tags.joinToString(" ")) { openArticle(a.id) })
            }
            model.noteStream.orEmpty().forEach { n ->
                add(PaletteEntry("Highlights and notes", n.text, Icons.Outlined.Edit, detail = n.title, words = n.tags.joinToString(" ") + " " + n.comment) {
                    byPage[ArticleIdentity.key(n.url)]?.let { openArticle(it) } ?: go(Tab.Notes)
                })
            }
            model.feeds.forEach { f ->
                add(PaletteEntry("Feeds", f.name, Icons.Outlined.RssFeed, detail = android.net.Uri.parse(f.url).host.orEmpty(), words = f.tags.joinToString(" ")) {
                    feedSource = "feed:" + f.url; feedSel = ""; go(Tab.Feeds)
                })
            }
            listOf("account" to "Account & Plan", "sync" to "Library sync", "ai" to "On-device AI", "feeds" to "Feed preferences",
                "access" to "Accessibility", "storage" to "Storage", "backup" to "Backup & restore", "alarm" to "Morning alarm").forEach { (panel, title) ->
                add(PaletteEntry("Settings", title, Icons.Outlined.Settings, detail = "Settings") { webUrl = ""; openSettings(panel) })
            }
        }
        CommandPalette(entries, onDismiss = { palette = false })
    }

    if (webUrl.isNotEmpty()) {
        // A fresh page state for every link: the summary and the reading of one page never leak into the next.
        androidx.compose.runtime.key(webUrl) {
            WebScreen(webUrl, canSend = model.library.isConnected(), autoSummarize = autoSummarize,
                queued = queue.size, nextLabel = queue.firstOrNull()?.let { android.net.Uri.parse(it.substring(2)).host ?: it.substring(2) }.orEmpty(), onNext = advance,
                onSummarized = { u, page, text, marks -> model.saveSummary(u, page, text, marks) },
                onOpenReading = { id -> model.pendingRecommendation = null; articleSel = id; tab = Tab.Reading.ordinal; webUrl = ""; autoSummarize = false; queue = ArrayList() },
                recommendation = model.pendingRecommendation?.takeIf { it.url == webUrl },
                onSaveRecommended = { page -> model.pendingRecommendation?.let { model.saveRecommended(it, page) }.orEmpty() },
                onClose = { if (model.pendingRecommendation?.url == webUrl) model.pendingRecommendation = null; advance() })
        }
        return
    }

    androidx.compose.runtime.LaunchedEffect(tab) { if (tab != Tab.Settings.ordinal) settingsPanel = "" }
    // A reminder was tapped: show that article in the reading list.
    androidx.compose.runtime.LaunchedEffect(model.openArticle) {
        if (model.openArticle.isNotEmpty()) { webUrl = ""; tab = Tab.Reading.ordinal; articleSel = model.openArticle; model.openArticle = "" }
    }
    val wide = isWide()
    // Full-screen reading only exists on a wide screen, inside the tab it was started in, with an item open.
    androidx.compose.runtime.LaunchedEffect(wide, tab) { model.focusReading = false }
    val feedUnread = model.entries.count { !it.stored.read }
    val readingUnread = model.articleList.count { !model.articles.isRead(it.id) }
    val badge = mapOf(Tab.Feeds to feedUnread, Tab.Reading to readingUnread)
    val bar = Tab.entries.filter { it != Tab.Settings }
    val lit = if (tab == Tab.Settings.ordinal) before else tab

    @Composable
    fun TabIcon(t: Tab) {
        val n = badge[t] ?: 0
        if (n > 0) BadgedBox(badge = { Badge { Text(if (n > 99) "99+" else "$n") } }) { Icon(t.icon, contentDescription = null) }
        else Icon(t.icon, contentDescription = null)
    }

    Scaffold(
        contentWindowInsets = if (wide) WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal + WindowInsetsSides.Bottom) else WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal),
        bottomBar = {
            // Android's own navigation bar; a wide window has the rail instead
            if (!wide) NavigationBar {
                bar.forEach { t -> NavigationBarItem(selected = lit == t.ordinal, onClick = { tab = t.ordinal }, icon = { TabIcon(t) }, label = { Text(t.label) }) }
            }
        },
    ) { padding ->
        Row(Modifier.padding(padding).consumeWindowInsets(padding).fillMaxSize()) {   // consume: the keyboard padding of the screens inside then does not count the bar twice
            if (wide && !model.focusReading) NavigationRail {
                // The items sit in the vertical middle of the rail, not at the top: equal spacers above and below.
                Spacer(Modifier.weight(1f))
                bar.forEach { t -> NavigationRailItem(selected = lit == t.ordinal, onClick = { tab = t.ordinal }, icon = { TabIcon(t) }, label = { Text(t.label) }) }
                Spacer(Modifier.weight(1f))
            }
            androidx.compose.foundation.layout.Column(Modifier.weight(1f).fillMaxSize()) {
                Box(Modifier.weight(1f).fillMaxSize()) {
                    when (Tab.entries[tab]) {
                        Tab.Today -> TodayScreen(
                            model, onSettings = openSettings, onFeeds = { tab = Tab.Feeds.ordinal },
                            onItem = { feedSource = "all"; feedSel = it; tab = Tab.Feeds.ordinal },
                            onListen = { model.briefingAsked = true; tab = Tab.Feeds.ordinal },
                            onArticle = { articleSel = it; tab = Tab.Reading.ordinal },
                        )
                        Tab.Feeds -> FeedsScreen(model, feedSource, { feedSource = it }, feedSel, { feedSel = it }, onOpenWeb = { webUrl = it }, onOpenSettings = openSettings)
                        Tab.Reading -> ReadingScreen(model, articleSel, { articleSel = it }, onOpenWeb = { webUrl = it })
                        Tab.Notes -> NotesScreen(model, onOpenArticle = { id -> articleSel = id; tab = Tab.Reading.ordinal })
                        Tab.Settings -> SettingsScreen(model, onScan, startPanel = settingsPanel, onClose = { tab = before })
                    }
                }
                MiniPlayer()
            }
        }
    }
}
