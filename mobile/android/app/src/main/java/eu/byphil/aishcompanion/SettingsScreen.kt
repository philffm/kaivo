package eu.byphil.aishcompanion

import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.Link
import androidx.compose.material.icons.outlined.Sync
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.RssFeed
import androidx.compose.material.icons.outlined.Accessibility
import androidx.compose.material.icons.outlined.Storage
import androidx.compose.material.icons.outlined.SettingsBackupRestore
import androidx.compose.material.icons.outlined.Alarm
import androidx.compose.foundation.Image
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.VerticalDivider
import androidx.compose.ui.graphics.Color
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

/** The settings of the app. The link to the browser is the library: joined and synced under Library sync. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(model: AppModel, onScan: ((String?) -> Unit) -> Unit, startPanel: String = "", onClose: () -> Unit = {}) {
    val scope = rememberCoroutineScope()
    val snackbar = remember { SnackbarHostState() }
    var error by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(model.message) { model.message?.let { snackbar.showSnackbar(it); model.consumeMessage() } }

    var panel by rememberSaveable(startPanel) { mutableStateOf<String?>(startPanel.ifEmpty { null }) }
    var query by rememberSaveable { mutableStateOf("") }
    val wide = isWide()
    BackHandler(enabled = !wide && panel != null) { panel = null }
    BackHandler(enabled = wide || panel == null) { onClose() }
    // On a wide screen (the Fold unfolded, tablets) the list stays on the left and a panel is always open on the right.
    val cur = if (wide) (panel ?: "account") else panel

    val rows = listOf(
        SettingsRow("account", "ACCOUNT", Icons.Outlined.Person, "Account & Plan", if (model.accountEmail.isNotBlank()) model.accountEmail else "Sign in with an email code", "login log in sign in email code otp plan license pro account"),
        SettingsRow("sync", "ACCOUNT", Icons.Outlined.Sync, "Library sync", if (model.library.isConnected()) "Joined · " + model.library.config()?.label().orEmpty() else "Join the library of your browser", "library sync nextcloud webdav s3 notes encrypted passphrase browser articles"),
        SettingsRow("ai", "SUMMARIZING", Icons.Outlined.AutoAwesome, "On-device AI", "Model · summary language · highlights · read aloud", "model gemma download language ghost highlight key passages read aloud tts speak summary"),
        SettingsRow("feeds", "FEEDS", Icons.Outlined.RssFeed, "Feed preferences", if (model.groupSimilar) "Grouping similar items" else "Not grouping", "group similar stories stacks refresh"),
        SettingsRow("access", "APP", Icons.Outlined.Accessibility, "Accessibility", if (model.leftHanded) "Left-handed layout" else "Right-handed layout", "left handed right hand thumb reach text size font large accessibility"),
        SettingsRow("storage", "APP", Icons.Outlined.Storage, "Storage", "Archive, models and cache", "storage space disk archive clear delete models cache free"),
        SettingsRow("backup", "APP", Icons.Outlined.SettingsBackupRestore, "Backup & restore", "Export or import your settings", "backup restore export import settings new phone move transfer file"),
        SettingsRow("alarm", "APP", Icons.Outlined.Alarm, "Morning alarm", "Wake up to your briefing", "alarm morning briefing wake clock extra fun fact cloud pro license"),
    )
    val title = if (wide) "Settings" else rows.firstOrNull { it.id == cur }?.title ?: "Settings"

    val homeList: @Composable () -> Unit = {
                            OutlinedTextField(
                                query, { query = it }, Modifier.fillMaxWidth(), singleLine = true, placeholder = { Text("Search settings…") },
                                leadingIcon = { Icon(Icons.Filled.Search, null) }, shape = MaterialTheme.shapes.extraLarge,
                                trailingIcon = { if (query.isNotEmpty()) IconButton(onClick = { query = "" }) { Icon(Icons.Filled.Close, contentDescription = "Clear") } },
                            )
                            val q = query.trim().lowercase()
                            val shown = if (q.isEmpty()) rows else rows.filter { (it.title + " " + it.sub + " " + it.keywords).lowercase().let { t -> q.split(" ").all { w -> w in t } } }
                            if (q.isNotEmpty() && shown.isEmpty()) Text("Nothing matches that.", color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(8.dp))
                            var last = ""
                            for (r in shown) {
                                if (q.isEmpty() && r.group != last) { SettingsCaption(r.group); last = r.group }
                                NavRow(r, selected = wide && r.id == cur) { panel = r.id }
                            }
                        
    }
    val panelContent: @Composable () -> Unit = {
        when (cur) {
            null -> {}
                        "account" -> AccountCard(model)
                        "sync" -> LibrarySyncCard(model, onScan)
                        "ai" -> { ModelCard(model); SummaryCard(model) }
                        "feeds" -> FeedsCard(model)
                        "storage" -> StorageCard(model)
                        "access" -> AccessibilityCard(model)
                        "alarm" -> AlarmCard(model)
                        "backup" -> BackupCard(model)
                            }
        error?.let { Text(it, color = MaterialTheme.colorScheme.error, textAlign = TextAlign.Center) }
    }

    val scroll = androidx.compose.material3.TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    val bigTitle = !wide && panel == null   // the home list: a medium title that collapses while scrolling
    Scaffold(
        modifier = if (bigTitle) Modifier.nestedScroll(scroll.nestedScrollConnection) else Modifier,
        containerColor = if (bigTitle) groupGround() else MaterialTheme.colorScheme.background,
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        snackbarHost = { SnackbarHost(snackbar) },
        topBar = {
            if (bigTitle) FoldingBar(true, scroll, title = { Text(title, fontWeight = androidx.compose.ui.text.font.FontWeight.Bold) },
                navigationIcon = { IconButton(onClick = onClose) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back") } })
            else TopAppBar(
                title = { Text(title) },
                navigationIcon = { IconButton(onClick = { if (!wide && panel != null) panel = null else onClose() }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back") } },
            )
        },
    ) { padding ->
        if (wide) {
            Row(Modifier.padding(padding).fillMaxSize()) {
                Column(Modifier.width(if (windowWidthDp() >= 840) 400.dp else 340.dp).fillMaxHeight().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) { homeList() }
                VerticalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                Box(Modifier.weight(1f).fillMaxHeight(), contentAlignment = Alignment.TopCenter) {
                    Column(Modifier.fillMaxSize().imePadding().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        Column(Modifier.widthLimit(), verticalArrangement = Arrangement.spacedBy(14.dp)) { panelContent() }
                    }
                }
            }
        } else Box(Modifier.padding(padding).fillMaxSize(), contentAlignment = Alignment.TopCenter) {
            Column(
                Modifier.fillMaxSize().imePadding().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 12.dp),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Column(Modifier.widthLimit(), verticalArrangement = Arrangement.spacedBy(14.dp)) { if (cur == null) homeList() else panelContent() }
            }
        }
    }
}

private class SettingsRow(val id: String, val group: String, val icon: androidx.compose.ui.graphics.vector.ImageVector, val title: String, val sub: String, val keywords: String)

/** One row of the settings home, as in the extension: emoji, title with a live subtitle, chevron. */
@Composable
private fun NavRow(r: SettingsRow, selected: Boolean = false, onClick: () -> Unit) {
    // white on the grey ground, as the rows of the other screens are
    AishCard(Modifier.fillMaxWidth(), container = groupRow()) {
        Row(Modifier.background(if (selected) MaterialTheme.colorScheme.secondaryContainer else Color.Transparent).clickable(onClick = onClick).padding(14.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            LeadingIcon(r.icon)
            Column(Modifier.weight(1f)) {
                Text(r.title, style = MaterialTheme.typography.titleMedium)
                Text(r.sub, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2)
            }
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

private fun Modifier.widthLimit(): Modifier = this.fillMaxWidth().widthIn(max = 560.dp)

@Composable
private fun Header() {
    Column(Modifier.fillMaxWidth().padding(top = 8.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(Modifier.size(96.dp).clip(CircleShape)) {
            Image(painterResource(R.drawable.ic_launcher_background), contentDescription = null, modifier = Modifier.fillMaxSize())
            Image(painterResource(R.drawable.ic_launcher_foreground), contentDescription = null, modifier = Modifier.fillMaxSize())
        }
        Text("Kaivou", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.SemiBold)
        Text("Your feeds, your reading list and your links, in step with Kaivou in the browser.", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
    }
}

@Composable
private fun Steps(title: String, steps: List<String>) {
    SettingsCard {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(title, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
            steps.forEachIndexed { i, text ->
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.Top) {
                    Surface(color = MaterialTheme.colorScheme.primary, shape = CircleShape, modifier = Modifier.size(24.dp)) {
                        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Text("${i + 1}", color = MaterialTheme.colorScheme.onPrimary, style = MaterialTheme.typography.labelMedium) }
                    }
                    Text(text, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
                }
            }
        }
    }
}

@Composable
private fun SectionTitle(text: String) = SettingsCaption(text)
