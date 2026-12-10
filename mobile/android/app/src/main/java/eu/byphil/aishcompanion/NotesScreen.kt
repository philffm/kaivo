package eu.byphil.aishcompanion

import androidx.compose.ui.text.font.FontWeight
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.FilterChip
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.draw.clip
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.AssistChipDefaults
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.staggeredgrid.LazyVerticalStaggeredGrid
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridCells
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridItemSpan
import androidx.compose.foundation.lazy.staggeredgrid.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Sync
import androidx.compose.material3.AssistChip
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material.icons.automirrored.outlined.MenuBook
import androidx.compose.material.icons.outlined.ChevronRight
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.ExpandMore
import androidx.compose.material.icons.automirrored.outlined.StickyNote2
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import eu.byphil.aishcompanion.sync.Note
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.Instant

/**
 * Notes of this phone and of the browser, newest first. Writing works offline: a note is saved at once and goes to the library with the next
 * sync (right away when a library is joined and there is a network). A trailing #tag becomes a tag, like in the browser.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NotesScreen(model: AppModel, onOpenArticle: (String) -> Unit = {}) {
    val context = LocalContext.current
    val view = androidx.compose.ui.platform.LocalView.current
    val scope = rememberCoroutineScope()
    var notes by remember { mutableStateOf(model.notes.list()) }
    var draft by remember { mutableStateOf("") }
    var editing by remember { mutableStateOf("") }
    var editText by remember { mutableStateOf("") }
    var deleting by remember { mutableStateOf("") }
    var syncing by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf<String?>(null) }
    val connected = model.library.isConnected()
    var filter by rememberSaveable { mutableStateOf(NoteFilter.ALL) }
    val prefs = remember { context.getSharedPreferences("aish-notes", android.content.Context.MODE_PRIVATE) }
    var bySource by remember { mutableStateOf(prefs.getBoolean("bySource", false)) }
    // the sources opened or closed by hand, and those shown whole; the first one is open by itself
    var opened by rememberSaveable { mutableStateOf(HashMap<String, Boolean>()) }
    var whole by rememberSaveable { mutableStateOf(ArrayList<String>()) }
    // highlights and questions come from many files: what was read last stands at once, and is read again beside the screen
    val others = model.noteStream
    var version by remember { mutableIntStateOf(0) }
    LaunchedEffect(version, model.articleList) { model.readNotes() }

    fun reload() { notes = model.notes.list(); version++ }
    fun syncQuietly() {
        if (!connected) return
        syncLibrarySoon(context)
    }
    fun syncNow() {
        syncing = true; status = null
        scope.launch {
            status = try { withContext(Dispatchers.IO) { val s = model.library.syncNow(); model.materialize(); if (s.errors.isEmpty()) null else s.errors.first() } } catch (e: Exception) { e.message ?: "Could not sync." }
            reload(); syncing = false
        }
    }

    val folding = androidx.compose.material3.TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    Column(Modifier.fillMaxSize().background(groupGround()).imePadding().nestedScroll(folding.nestedScrollConnection)) {
        FoldingBar(!isWide(), folding, title = { Text("Notes", fontWeight = FontWeight.Bold) }, actions = {
            if (connected) IconButton(onClick = { syncNow() }, enabled = !syncing) { Icon(Icons.Outlined.Sync, contentDescription = "Sync now") }
        })
        val sub = when {
            syncing -> "Syncing…"
            !connected -> "Saved on this phone. Join your library in Settings → Library sync to share them with the browser."
            model.library.lastSyncAt() > 0 -> "Synced ${relativeTime(model.library.lastSyncAt())}."
            else -> "Not synced yet."
        }
        Text(sub, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = 16.dp))
        status?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error, modifier = Modifier.padding(horizontal = 16.dp, vertical = 2.dp)) }
        // the notes come from this screen's own list, which follows each edit at once; the read beside it knows their pages' names
        val (read, rest) = others.orEmpty().partition { it.kind == NoteEntry.Kind.NOTE }
        val titles = read.associate { it.id to it.title }
        val all = notes.map { NoteStream.entryOf(it, titles[it.id]?.ifBlank { null } ?: it.title) } + rest
        val offered = NoteFilter.offered(all)
        // the last book is gone: so is its view (not before everything is read)
        LaunchedEffect(others != null, offered) { if (others != null && filter !in offered) filter = NoteFilter.ALL }
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp)) {
            listOf(false to "By date", true to "By source").forEachIndexed { i, (value, label) ->
                SegmentedButton(selected = bySource == value, onClick = { bySource = value; prefs.edit().putBoolean("bySource", value).apply() },
                    shape = SegmentedButtonDefaults.itemShape(i, 2), icon = {}) { Text(label, maxLines = 1, overflow = TextOverflow.Ellipsis) }
            }
        }
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (f in offered) FilterChip(selected = f == filter, onClick = { filter = f }, label = { Text(f.title) }, shape = PillShape)
        }
        val shown = all.filter { filter.holds(it) }.sortedByDescending { it.created }
        // where an article of the reading list holds the page an entry belongs to
        val pages = remember(model.articleList) { model.articleList.associate { ArticleIdentity.key(it.url) to it.id } - "" }
        // cards side by side where there is room for two (an unfolded phone, a tablet); a phone has one column
        LazyVerticalStaggeredGrid(StaggeredGridCells.Adaptive(260.dp), Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(16.dp), verticalItemSpacing = 10.dp, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            if (shown.isEmpty()) item(span = StaggeredGridItemSpan.FullLine) { Text(if (others == null && filter != NoteFilter.NOTES) "Loading…" else emptyText(filter), color = MaterialTheme.colorScheme.onSurfaceVariant) }
            val card: @Composable (NoteEntry, Boolean) -> Unit = { entry, grouped ->
                val n = entry.note
                if (n == null) {
                    val article = pages[ArticleIdentity.key(entry.url)]
                    EntryCard(entry, grouped, open = article?.let { id -> { onOpenArticle(id) } })
                } else NoteCard(n, entry.book, grouped, editing = editing == n.id, editText = editText, confirmDelete = deleting == n.id,
                    onEditText = { editText = it },
                    onEdit = { editing = n.id; editText = (listOf(n.text) + n.tags.map { "#$it" }).joinToString(" ") },
                    onSave = { if (model.notes.update(n.id, editText)) { editing = ""; reload(); syncQuietly() } },
                    onCancel = { editing = "" },
                    onDelete = { if (deleting == n.id) { Haptic.removed(view); model.notes.delete(n.id); deleting = ""; reload(); syncQuietly() } else deleting = n.id },
                    onKeep = { deleting = "" })
            }
            if (!bySource) items(shown, key = { it.kind.name + it.id }) { card(it, false) }
            else NoteStream.sources(shown).forEachIndexed { i, source ->
                val open = opened[source.id] ?: (i == 0)
                item(key = "source:" + source.id, span = StaggeredGridItemSpan.FullLine) { SourceHeading(source, open) { opened = HashMap(opened).apply { put(source.id, !open) } } }
                if (open) {
                    val part = if (source.id in whole) source.items else source.items.take(SHOWN_OF_A_SOURCE)
                    items(part, key = { it.kind.name + it.id }) { card(it, true) }
                    if (part.size < source.items.size) item(key = "more:" + source.id, span = StaggeredGridItemSpan.FullLine) {
                        TextButton(onClick = { whole = ArrayList(whole).apply { add(source.id) } }) { Text("Show ${source.items.size - part.size} more") }
                    }
                    val article = source.items.firstNotNullOfOrNull { pages[ArticleIdentity.key(it.url)] }
                    if (article != null) item(key = "open:" + source.id, span = StaggeredGridItemSpan.FullLine) { TextButton(onClick = { onOpenArticle(article) }) { Text("Open article") } }
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(draft, { draft = it }, Modifier.weight(1f), placeholder = { Text("Write a note… end with #tags") }, maxLines = 5)
            Button(onClick = { if (model.notes.add(draft) != null) { Haptic.done(view); draft = ""; if (filter != NoteFilter.ALL && filter != NoteFilter.NOTES) filter = NoteFilter.NOTES; reload(); syncQuietly() } }, enabled = draft.isNotBlank()) { Text("Add") }
        }
    }
}

private const val SHOWN_OF_A_SOURCE = 5

/** A source in "By source": it opens and closes; its entries follow one by one. */
@Composable
private fun SourceHeading(source: NoteSource, open: Boolean, toggle: () -> Unit) {
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(onClickLabel = if (open) "Close" else "Open", role = Role.Button, onClick = toggle)
        .semantics { stateDescription = if (open) "Expanded" else "Collapsed" }.heightIn(min = 56.dp).padding(horizontal = 4.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Icon(when (source.kind) { NoteSource.Kind.BOOK -> Icons.AutoMirrored.Outlined.MenuBook; NoteSource.Kind.NONE -> Icons.AutoMirrored.Outlined.StickyNote2; else -> Icons.Outlined.Description },
            contentDescription = null, tint = MaterialTheme.colorScheme.primary)
        Column(Modifier.weight(1f)) {
            Text(source.title.ifBlank { "Without a source" }, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
            val line = listOf(source.detail, when (source.kind) { NoteSource.Kind.BOOK -> "Book"; NoteSource.Kind.ARTICLE -> "Article"; else -> "" }).filter { it.isNotBlank() }.joinToString(" · ")
            if (line.isNotEmpty()) Text(line, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Text("${source.items.size}", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Icon(if (open) Icons.Outlined.ExpandMore else Icons.Outlined.ChevronRight, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

private fun emptyText(filter: NoteFilter) = when (filter) {
    NoteFilter.ALL -> "Nothing here yet. Write a note below, or share text from any app to Kaivou."
    NoteFilter.MINE -> "Nothing marked by you yet. Select words in an article to mark them."
    NoteFilter.AI -> "No AI highlights yet."
    NoteFilter.NOTES -> "No notes yet. Write one below, or share text from any app to Kaivou."
    NoteFilter.QUESTIONS -> "No questions yet. Save an answer to your notes in the browser to see it here."
    NoteFilter.BOOKS -> "Nothing from a book."
}

/** A highlight or a saved question. Read only here: it is changed in the browser. */
@Composable
private fun EntryCard(e: NoteEntry, grouped: Boolean, open: (() -> Unit)?) {
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(groupRow()).padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        // below its source's heading a card says where in the source it is
        val place = if (grouped) listOf(e.chapter, whenOf(e.created)).filter { it.isNotBlank() }.joinToString(" · ") else ""
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(when { e.kind == NoteEntry.Kind.AI -> "AI highlight"; e.kind == NoteEntry.Kind.QUESTION -> "Question"; e.book -> "From the book"; else -> "Your highlight" },
                style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(place, Modifier.weight(1f), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.End, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (e.kind == NoteEntry.Kind.QUESTION) {
            Text(e.text, style = MaterialTheme.typography.titleMedium)
            if (e.answer.isNotBlank()) Text(marked(e.answer), style = MaterialTheme.typography.bodyMedium)
        } else {
            val (bg, fg) = markColors(e.kind == NoteEntry.Kind.AI)
            Text(e.text, style = MaterialTheme.typography.bodyLarge, color = fg, modifier = Modifier.clip(RoundedCornerShape(4.dp)).background(bg).padding(horizontal = 6.dp, vertical = 2.dp))
        }
        if (e.comment.isNotBlank()) {
            if (e.fromReader) Text("Your note from the reader", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold)
            Text(e.comment, style = MaterialTheme.typography.bodyMedium)
        }
        if (e.tags.isNotEmpty()) Text(e.tags.joinToString(" ") { "#$it" }, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary)
        if (grouped) return@Column
        if (open != null) TextButton(onClick = open, contentPadding = PaddingValues(0.dp)) { Text(e.title.ifBlank { "Open article" }, maxLines = 1, overflow = TextOverflow.Ellipsis) }
        else if (e.title.isNotBlank()) Text(e.title, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        val at = whenOf(e.created)
        if (at.isNotEmpty()) Text(at, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** An answer as the model writes it: "- " points become dots, **words** are bold. */
private fun marked(answer: String): AnnotatedString = buildAnnotatedString {
    answer.lines().joinToString("\n") { if (it.startsWith("- ")) "• " + it.drop(2) else it }.split("**").forEachIndexed { i, part ->
        if (i % 2 == 1) withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append(part) } else append(part)
    }
}

/** The colours of a note's sticky, the same as in the extension (plugin/src/styles.css, --st-note-*). Text on the card is 8:1 or better, the delete link 5.5:1. */
private class Sticky(val bg: Color, val fg: Color, val bar: Color, val danger: Color)

@Composable
private fun stickyColors(): Sticky {
    val dark = MaterialTheme.colorScheme.background.luminance() < 0.5f
    return if (dark) Sticky(Color(0xFF35182D), Color(0xFFF7D6E8), Color(0xFFF472B6), Color(0xFFFCA5A5))
    else Sticky(Color(0xFFFCE7F3), Color(0xFF831843), Color(0xFFDB2777), Color(0xFFB91C1C))
}

@Composable
private fun NoteCard(
    n: Note, book: Boolean, grouped: Boolean, editing: Boolean, editText: String, confirmDelete: Boolean, onEditText: (String) -> Unit,
    onEdit: () -> Unit, onSave: () -> Unit, onCancel: () -> Unit, onDelete: () -> Unit, onKeep: () -> Unit,
) {
    val c = stickyColors()
    val text = ButtonDefaults.textButtonColors(contentColor = c.fg)
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min).clip(RoundedCornerShape(12.dp)).background(c.bg)) {
        Box(Modifier.width(4.dp).fillMaxHeight().background(c.bar))
        CompositionLocalProvider(LocalContentColor provides c.fg) {
            Column(Modifier.weight(1f).padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (editing) {
                    OutlinedTextField(editText, onEditText, Modifier.fillMaxWidth(), maxLines = 8)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { Button(onClick = onSave, enabled = editText.isNotBlank()) { Text("Save") }; OutlinedButton(onClick = onCancel) { Text("Cancel") } }
                } else {
                    Text(if (book) "Your note on the book" else "Your note", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold)
                    Text(n.text, style = MaterialTheme.typography.bodyLarge)
                    if (n.quote.isNotBlank()) Text("“${n.quote}”", style = MaterialTheme.typography.bodyMedium.copy(fontStyle = androidx.compose.ui.text.font.FontStyle.Italic), color = c.fg.copy(alpha = 0.85f))
                    if (n.title.isNotBlank() && !grouped) Text(n.title, style = MaterialTheme.typography.bodySmall, color = c.fg.copy(alpha = 0.85f))
                    if (n.tags.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        for (t in n.tags) AssistChip(shape = PillShape, onClick = {}, label = { Text("#$t") }, colors = AssistChipDefaults.assistChipColors(labelColor = c.fg), border = AssistChipDefaults.assistChipBorder(true, borderColor = c.bar))
                    }
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
                        Text(whenOf(n.created), style = MaterialTheme.typography.labelMedium, color = c.fg.copy(alpha = 0.85f))
                        Row {
                            if (confirmDelete) { TextButton(onClick = onDelete) { Text("Delete for good", color = c.danger) }; TextButton(onClick = onKeep, colors = text) { Text("Keep") } }
                            else { TextButton(onClick = onEdit, colors = text) { Text("Edit") }; TextButton(onClick = onDelete, colors = text) { Text("Delete") } }
                        }
                    }
                }
            }
        }
    }
}

private fun whenOf(iso: String): String = runCatching { relativeTime(Instant.parse(iso).toEpochMilli()) }.getOrDefault("")
