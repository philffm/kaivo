package eu.byphil.aishcompanion

import android.graphics.BitmapFactory
import android.util.Base64
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.isSecondaryPressed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import eu.byphil.aishcompanion.sync.Book
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The books a search and the chosen topics leave. */
fun narrowBooks(books: List<Book>, query: String, chosen: List<String>, either: Boolean = false): List<Book> = books.filter { b ->
    Topics.carries(b.topics, chosen, either) && (query.isBlank() || (listOf(b.title, b.byline) + b.topics).any { it.contains(query.trim(), ignoreCase = true) })
}

/** The library's books above the reading list: a row of covers. A tap reads (the book is taken down first), a long press offers the rest. */
@Composable
fun BooksRow(model: AppModel, query: String, chosen: List<String>, either: Boolean = false, onProblem: (String) -> Unit) {
    val run by LibraryRun.state.collectAsState()
    LaunchedEffect(run.revision, run.running) { if (!run.running) withContext(Dispatchers.IO) { model.shelf.refresh() } }
    val books = remember(model.shelf.books, query, chosen, either) { narrowBooks(model.shelf.books, query, chosen, either) }
    if (books.isEmpty()) return
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var loading by remember { mutableStateOf("") }
    var about by remember { mutableStateOf<Book?>(null) }
    fun load(book: Book, then: () -> Unit) {
        if (loading.isNotEmpty()) return
        loading = book.id
        scope.launch {
            val ok = withContext(Dispatchers.IO) { model.shelf.keep(book.id) }
            loading = ""
            if (ok) then() else onProblem("The book could not be loaded.")
        }
    }
    Column(Modifier.fillMaxWidth().padding(bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Books", style = MaterialTheme.typography.titleSmall, modifier = Modifier.padding(start = 4.dp).semantics { heading() })
        LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp), contentPadding = PaddingValues(horizontal = 4.dp)) {
            items(books, key = { it.id }) { book -> BookItem(book, book.id in model.shelf.here, loading == book.id,
                open = { load(book) { BookActivity.open(context, book.id) } }, download = { load(book) {} },
                offload = { model.shelf.remove(book.id) }, about = { about = book }) }
        }
    }
    about?.let { AboutBook(it) { about = null } }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun BookItem(book: Book, here: Boolean, loading: Boolean, open: () -> Unit, download: () -> Unit, offload: () -> Unit, about: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    val cover = remember(book.cover) {
        if (!book.cover.startsWith("data:image/")) null
        else runCatching { val bytes = Base64.decode(book.cover.substringAfter(','), Base64.DEFAULT); BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.asImageBitmap() }.getOrNull()
    }
    Column(
        Modifier.width(96.dp)
            // a mouse or trackpad: the right button opens what a long press does
            .pointerInput(Unit) { awaitPointerEventScope { while (true) { val e = awaitPointerEvent(); if (e.type == PointerEventType.Press && e.buttons.isSecondaryPressed) { e.changes.forEach { it.consume() }; menu = true } } } }
            .onSecondaryClick { menu = true }.combinedClickable(onClick = open, onLongClick = { menu = true }, onLongClickLabel = "More about this book", onClickLabel = "Read")
            .semantics(mergeDescendants = true) { contentDescription = listOf(book.title, book.byline, if (here) "on this phone" else "only in the library").filter { it.isNotBlank() }.joinToString(", ") },
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Box(Modifier.size(96.dp, 144.dp).clip(RoundedCornerShape(8.dp)).background(groupRow()).border(1.dp, MaterialTheme.colorScheme.outlineVariant, RoundedCornerShape(8.dp)), contentAlignment = if (cover != null) Alignment.Center else Alignment.TopStart) {
            if (cover != null) Image(cover, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            else Text(book.title, Modifier.padding(8.dp), style = MaterialTheme.typography.labelMedium, fontFamily = FontFamily.Serif, maxLines = 6, overflow = TextOverflow.Ellipsis)
            if (loading) CircularProgressIndicator(Modifier.size(32.dp).align(Alignment.Center))
        }
        Text(book.title, style = MaterialTheme.typography.labelMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
            DropdownMenuItem(text = { Text("Read") }, onClick = { menu = false; open() })
            if (book.briefing != null) DropdownMenuItem(text = { Text("About this book") }, onClick = { menu = false; about() })
            if (here) DropdownMenuItem(text = { Text("Remove from this phone") }, onClick = { menu = false; offload() })
            else DropdownMenuItem(text = { Text("Download") }, onClick = { menu = false; download() })
        }
    }
}

/** The briefing the browser made and kept on the book's card. */
@Composable
private fun AboutBook(book: Book, close: () -> Unit) {
    val b = book.briefing ?: return
    AlertDialog(
        onDismissRequest = close, confirmButton = { TextButton(onClick = close) { Text("Close") } },
        title = { Text(book.title) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                if (!b.optBoolean("known", false)) Text("The model did not know this book.")
                b.optString("about").takeIf { it.isNotBlank() }?.let { Text(it) }
                val ideas = b.optJSONArray("ideas")
                if (ideas != null && ideas.length() > 0) Text((0 until ideas.length()).joinToString("\n") { "• " + ideas.optString(it) })
                b.optString("audience").takeIf { it.isNotBlank() }?.let { Text(it) }
                val quotes = b.optJSONArray("quotes")
                if (quotes != null) for (i in 0 until quotes.length()) quotes.optJSONObject(i)?.let { q ->
                    Text("“${q.optString("text")}”", fontFamily = FontFamily.Serif)
                    Text(if (q.optBoolean("found")) q.optString("chapter").ifBlank { "Found in your copy" } else "Not found in your copy", style = MaterialTheme.typography.labelSmall)
                }
                Text("From the model's knowledge, not from reading this copy.", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        },
    )
}
