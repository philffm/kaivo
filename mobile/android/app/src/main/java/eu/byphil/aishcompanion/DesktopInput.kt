package eu.byphil.aishcompanion

import androidx.compose.foundation.layout.Box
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
