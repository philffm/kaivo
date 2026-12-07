package eu.byphil.aishcompanion

import androidx.compose.foundation.layout.Box
import androidx.compose.material.icons.outlined.Search
import androidx.compose.ui.unit.dp
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.isSecondaryPressed
import androidx.compose.ui.input.pointer.pointerInput

/**
 * A right click (a mouse or touchpad in Samsung DeX, on a Chromebook or a tablet) runs [action]. Touch and the left
 * button are left to what the view does with them.
 */
fun Modifier.onSecondaryClick(action: () -> Unit): Modifier = composed {
    val now by rememberUpdatedState(action)
    pointerInput(Unit) {
        awaitPointerEventScope {
            while (true) {
                val event = awaitPointerEvent(PointerEventPass.Initial)
                if (event.type == PointerEventType.Press && event.buttons.isSecondaryPressed) {
                    event.changes.forEach { it.consume() }
                    now()
                }
            }
        }
    }
}

/** One choice of a right-click menu. */
class MenuChoice(val label: String, val run: () -> Unit)

/** [content] with a menu on a right click: the choices a swipe or a long press offers on a phone. */
@Composable
fun ContextMenuArea(choices: List<MenuChoice>, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(modifier.onSecondaryClick { open = true }) {
        content()
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            for (choice in choices) DropdownMenuItem(text = { Text(choice.label) }, onClick = { open = false; choice.run() })
        }
    }
}

/**
 * Pulling a list down opens the search (Ctrl+K). The lists keep themselves up to date, so the pull no longer refreshes;
 * "Sync now" is one of the search's commands. A magnifier grows with the pull and says when letting go will search.
 */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
fun PullToSearch(onSearch: () -> Unit, modifier: Modifier = Modifier, content: @Composable androidx.compose.foundation.layout.BoxScope.() -> Unit) {
    val state = androidx.compose.material3.pulltorefresh.rememberPullToRefreshState()
    androidx.compose.material3.pulltorefresh.PullToRefreshBox(
        isRefreshing = false, onRefresh = onSearch, modifier = modifier, state = state,
        indicator = {
            val pulled = state.distanceFraction.coerceIn(0f, 1.2f)
            if (pulled > 0.05f) {
                androidx.compose.material3.Surface(
                    shape = androidx.compose.foundation.shape.CircleShape,
                    tonalElevation = 3.dp, shadowElevation = 2.dp,
                    modifier = Modifier.align(androidx.compose.ui.Alignment.TopCenter)
                        .padding(top = (12 * pulled).dp)
                        .graphicsLayer { alpha = pulled.coerceAtMost(1f); scaleX = 0.7f + 0.3f * pulled.coerceAtMost(1f); scaleY = scaleX },
                ) {
                    androidx.compose.material3.Icon(
                        androidx.compose.material.icons.Icons.Outlined.Search,
                        contentDescription = null,
                        tint = if (pulled >= 1f) androidx.compose.material3.MaterialTheme.colorScheme.primary else androidx.compose.material3.MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(10.dp),
                    )
                }
            }
        },
        content = content,
    )
}
