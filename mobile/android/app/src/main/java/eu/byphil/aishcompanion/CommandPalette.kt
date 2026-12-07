package eu.byphil.aishcompanion

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties

/** One thing Ctrl+K can find or do. [words] are searched beside the title and the detail. */
class PaletteEntry(
    val group: String, val title: String, val icon: ImageVector,
    val detail: String = "", val shortcut: String = "", val words: String = "", val run: () -> Unit,
)

/** How many of each group show for a search; actions and places show whole. */
private val LIMITS = mapOf("Articles" to 6, "Highlights and notes" to 4, "Feeds" to 3, "Settings" to 4)

/**
 * Ctrl+K (a keyboard, Samsung DeX, a Chromebook): one field that finds articles, highlights and notes, feeds and
 * settings, and runs the app's commands, each with its shortcut, as ⌘K does in the iPhone and Mac app.
 * Arrows move, Enter runs, Escape closes. [all] comes grouped in the order the groups are shown.
 */
@Composable
fun CommandPalette(all: List<PaletteEntry>, onDismiss: () -> Unit) {
    var query by remember { mutableStateOf("") }
    var chosen by remember { mutableIntStateOf(0) }
    val focus = remember { FocusRequester() }
    val list = rememberLazyListState()
    val words = query.lowercase().split(" ").filter { it.isNotBlank() }
    val shown = remember(query, all) {
        if (words.isEmpty()) all.filter { it.group == "Actions" || it.group == "Go to" }
        else all.filter { e -> (e.title + " " + e.detail + " " + e.words).lowercase().let { t -> words.all { it in t } } }
            .groupBy { it.group }.flatMap { (group, found) -> found.take(LIMITS[group] ?: 10) }
    }
    LaunchedEffect(query) { chosen = 0 }
    LaunchedEffect(chosen) { if (shown.isNotEmpty()) list.animateScrollToItem(chosen) }
    LaunchedEffect(Unit) { focus.requestFocus() }
    fun run(i: Int) { shown.getOrNull(i)?.let { onDismiss(); it.run() } }

    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(
            shape = RoundedCornerShape(16.dp), tonalElevation = 6.dp, shadowElevation = 12.dp,
            modifier = Modifier.widthIn(max = 640.dp).fillMaxWidth(0.92f).heightIn(max = 560.dp),
        ) {
            Column {
                TextField(
                    query, { query = it },
                    placeholder = { Text("Find anything or run a command") },
                    leadingIcon = { Icon(Icons.Outlined.Search, contentDescription = null) },
                    singleLine = true,
                    textStyle = MaterialTheme.typography.titleMedium,
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Go),
                    keyboardActions = KeyboardActions(onGo = { run(chosen) }),
                    colors = TextFieldDefaults.colors(
                        focusedContainerColor = Color.Transparent, unfocusedContainerColor = Color.Transparent,
                        focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent,
                    ),
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 6.dp).focusRequester(focus)
                        .onPreviewKeyEvent { e ->
                            if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                            when (e.key) {
                                Key.DirectionDown -> { if (shown.isNotEmpty()) chosen = (chosen + 1) % shown.size; true }
                                Key.DirectionUp -> { if (shown.isNotEmpty()) chosen = (chosen - 1 + shown.size) % shown.size; true }
                                Key.Enter, Key.NumPadEnter -> { run(chosen); true }
                                Key.Escape -> { onDismiss(); true }
                                else -> false
                            }
                        },
                )
                HorizontalDivider()
                LazyColumn(state = list, modifier = Modifier.weight(1f, fill = false).padding(vertical = 6.dp)) {
                    if (shown.isEmpty()) item { Text("Nothing found", color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(20.dp)) }
                    itemsIndexed(shown, key = { i, e -> e.group + i + e.title }) { i, e ->
                        if (i == 0 || shown[i - 1].group != e.group) {
                            Text(e.group.uppercase(), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(start = 20.dp, top = 12.dp, bottom = 4.dp))
                        }
                        PaletteRow(e, selected = i == chosen) { run(i) }
                    }
                }
                HorizontalDivider()
                Row(Modifier.padding(horizontal = 20.dp, vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                    for (hint in listOf("Enter Run", "↑↓ Move", "Esc Close")) Text(hint, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
}

@Composable
private fun PaletteRow(e: PaletteEntry, selected: Boolean, onClick: () -> Unit) {
    val on = if (selected) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurface
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 8.dp)
            .background(if (selected) MaterialTheme.colorScheme.primary else Color.Transparent, RoundedCornerShape(10.dp))
            .clickable(onClick = onClick).heightIn(min = 48.dp).padding(horizontal = 12.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(Modifier.size(28.dp).background(on.copy(alpha = if (selected) 0.2f else 0.08f), RoundedCornerShape(7.dp)), contentAlignment = Alignment.Center) {
            Icon(e.icon, contentDescription = null, tint = if (selected) on else MaterialTheme.colorScheme.primary, modifier = Modifier.size(18.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(e.title, color = on, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (e.detail.isNotEmpty()) Text(e.detail, color = on.copy(alpha = 0.7f), style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (e.shortcut.isNotEmpty()) {
            Spacer(Modifier.size(8.dp))
            Text(e.shortcut, color = on.copy(alpha = 0.7f), style = MaterialTheme.typography.labelMedium, fontFamily = FontFamily.Monospace)
        }
    }
}
