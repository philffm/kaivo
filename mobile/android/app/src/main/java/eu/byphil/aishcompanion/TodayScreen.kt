package eu.byphil.aishcompanion

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.outlined.Alarm
import androidx.compose.material.icons.outlined.RssFeed
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.LocalDate

/** The first screen, as on the iPhone: the briefing from the feeds, what was started, and a highlight worth remembering. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TodayScreen(
    model: AppModel, onSettings: (String) -> Unit, onFeeds: () -> Unit, onItem: (String) -> Unit, onListen: () -> Unit, onArticle: (String) -> Unit,
) {
    val scope = rememberCoroutineScope()
    val snackbar = remember { SnackbarHostState() }
    LaunchedEffect(Unit) { model.reload() }
    val briefing = model.entries.take(3)
    val started = remember(model.articleList, model.readTick) { Today.started(model.articleList.map { it.id }, model.articles::progress, model.store.lastArticle) }
        .mapNotNull { id -> model.articleList.firstOrNull { it.id == id } }
    // own marks, made here or brought along by the library; every article is read for it, so not on the screen's thread
    val remembered by produceState<Pair<ArticleMeta, String>?>(null, model.articleList, model.readTick) {
        value = withContext(Dispatchers.IO) {
            Today.ofTheDay(Today.marked(model.articles), LocalDate.now().toEpochDay())
        }
    }
    val folding = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    val wide = isWide()

    val fresh: LazyListScope.() -> Unit = {
        if (model.feeds.isEmpty()) item(key = "nofeeds") {
            AishCard(Modifier.fillMaxWidth(), onClick = onFeeds, container = groupRow()) {
                Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    Icon(Icons.Outlined.RssFeed, null, tint = MaterialTheme.colorScheme.primary)
                    Column {
                        Text("Choose your first feeds", style = MaterialTheme.typography.titleSmall)
                        Text("Your briefing is made from the feeds you follow.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
        }
        if (briefing.isNotEmpty()) {
            item(key = "briefing") { Caption("Briefing") }
            itemsIndexed(briefing, key = { _, e -> "e" + e.feed.url + e.stored.item.id }) { i, e ->
                Line(i, briefing.size + 1, { onItem(selectionKey(e.feed.url, e.stored.item.id)) }) {
                    Text(e.stored.item.title, style = MaterialTheme.typography.titleSmall, fontWeight = if (e.stored.read) FontWeight.Normal else FontWeight.SemiBold, maxLines = 3, overflow = TextOverflow.Ellipsis)
                    Text(listOf(e.feed.title, relativeTime(e.stored.item.published)).filter { it.isNotBlank() }.joinToString(" · "), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            item(key = "listen") {
                Line(briefing.size, briefing.size + 1, onListen) {
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(Icons.Filled.PlayArrow, null, tint = MaterialTheme.colorScheme.primary)
                        Text("Listen", style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.primary)
                    }
                }
            }
        }
    }
    val yours: LazyListScope.() -> Unit = {
        if (started.isNotEmpty()) {
            item(key = "continue") { Caption("Continue reading") }
            itemsIndexed(started, key = { _, a -> "a" + a.id }) { i, a ->
                Line(i, started.size, { onArticle(a.id) }) {
                    Text(a.title.ifBlank { a.url }, style = MaterialTheme.typography.titleSmall, fontFamily = FontFamily.Serif, maxLines = 3, overflow = TextOverflow.Ellipsis)
                    LinearProgressIndicator(progress = { model.articles.progress(a.id) }, modifier = Modifier.fillMaxWidth().padding(vertical = 6.dp))
                    Text(a.site, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
        remembered?.let { (article, words) ->
            item(key = "remember") { Caption("Worth remembering") }
            item(key = "quote") {
                val (ground, ink) = markColors(false)
                Surface(Modifier.fillMaxWidth().clickable(onClickLabel = "Open the article") { onArticle(article.id) }, shape = MaterialTheme.shapes.large, color = ground, contentColor = ink) {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("“$words”", style = MaterialTheme.typography.titleMedium, fontFamily = FontFamily.Serif, fontStyle = FontStyle.Italic)
                        Text(article.site.ifBlank { article.title }, style = MaterialTheme.typography.labelMedium)
                    }
                }
            }
        }
        if (started.isEmpty() && remembered == null) item(key = "quiet") {
            Text("What you start reading and what you highlight shows up here.", Modifier.padding(8.dp), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }

    Scaffold(
        modifier = if (!wide) Modifier.nestedScroll(folding.nestedScrollConnection) else Modifier,
        containerColor = groupGround(),
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        snackbarHost = { SnackbarHost(snackbar) },
        topBar = {
            FoldingBar(!wide, folding, { Text("Today", fontWeight = FontWeight.Bold) }, actions = {
                IconButton(onClick = { onSettings("alarm") }) { Icon(Icons.Outlined.Alarm, contentDescription = "Wake") }
                IconButton(onClick = { onSettings("") }) { Icon(Icons.Outlined.Settings, contentDescription = "Settings") }
            })
        },
    ) { padding ->
        PullToRefreshBox(isRefreshing = model.checking, onRefresh = { scope.launch { model.refreshAll(force = true); if (model.library.isConnected()) snackbar.showSnackbar(model.syncLibrary()) } }, modifier = Modifier.padding(padding).fillMaxSize()) {
            val inside = PaddingValues(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 24.dp)
            // wide: what is new on one side, what you are in the middle of on the other
            if (wide) Row(Modifier.fillMaxSize()) {
                LazyColumn(Modifier.weight(1f), contentPadding = inside, verticalArrangement = Arrangement.spacedBy(2.dp), content = fresh)
                LazyColumn(Modifier.weight(1f), contentPadding = inside, verticalArrangement = Arrangement.spacedBy(2.dp), content = yours)
            } else LazyColumn(Modifier.fillMaxSize(), contentPadding = inside, verticalArrangement = Arrangement.spacedBy(2.dp)) { fresh(); yours() }
        }
    }
}

@Composable
private fun Caption(text: String) =
    Text(text, Modifier.padding(start = 4.dp, top = 16.dp, bottom = 8.dp).semantics { heading() }, style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)

@Composable
private fun Line(index: Int, count: Int, onClick: () -> Unit, content: @Composable () -> Unit) {
    Surface(onClick = onClick, modifier = Modifier.fillMaxWidth(), shape = groupShape(index, count), color = groupRow()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) { content() }
    }
}
