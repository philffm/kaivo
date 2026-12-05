package eu.byphil.aishcompanion

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.ripple
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.zIndex
import kotlinx.coroutines.delay
import kotlin.math.hypot
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * The topics of the reading list, as on the iPhone: first a cluster of bubbles (larger and deeper in colour the more articles carry the topic);
 * choosing one leads to the net, with that topic in the middle and around it the topics that share articles with it. Tapping one of those narrows
 * the list further, and so does holding and pulling it onto the middle; tapping the middle goes back a step. Dashed, further out: topics reached
 * only through a connected one. In the cluster, holding a bubble and pulling it onto another puts the two together: both, or either.
 */
@Composable
fun TopicSection(
    base: List<ArticleMeta>, shown: List<ArticleMeta>, chosen: List<String>, onChoose: (List<String>) -> Unit,
    either: Boolean = false, onJoin: (List<String>, Boolean) -> Unit = { pair, _ -> onChoose(pair) },
) {
    val tags = remember(base) { base.map { it.tags } }
    if (tags.all { it.isEmpty() } && chosen.isEmpty()) return
    val count = { pair: List<String>, any: Boolean -> tags.count { Topics.carries(it, pair, any) } }
    if (chosen.isEmpty()) {
        val top = remember(tags) { Topics.all(tags).take(6) }
        TopicBubbles(top, count, onJoin) { onChoose(listOf(it)) }
    } else {
        val shownTags = remember(shown) { shown.map { it.tags } }
        val related = remember(shownTags, chosen, either) { if (either) emptyList() else Topics.related(shownTags, chosen) }
        // further out only from a single topic: with two, the way back would be lost
        val beyond = remember(tags, chosen, related) { if (chosen.size == 1) Topics.beyond(tags, chosen, related.take(NetLayout.MOST), NetLayout.OUTER_MOST) else emptyList() }
        val pair = if (chosen.size == 2) count(chosen, false) to count(chosen, true) else null
        TopicNet(chosen, shown.size, related, beyond, onChoose, either, pair) { onJoin(chosen, it) }
    }
}

/**
 * Press, hold and pull: [onMove] tells where the finger is (dp, from the circle's centre) and how far it came, [onEnd] where it let go
 * (null: given up). Holding first keeps a plain swipe for scrolling the list.
 */
private fun Modifier.pull(key: Any, onMove: (finger: Offset, moved: Offset) -> Unit, onEnd: (finger: Offset?) -> Unit): Modifier = pointerInput(key) {
    var start = Offset.Zero; var moved = Offset.Zero
    fun finger() = (start - Offset(size.width / 2f, size.height / 2f) + moved) / density
    detectDragGesturesAfterLongPress(
        onDragStart = { start = it; moved = Offset.Zero; onMove(finger(), Offset.Zero) },
        onDrag = { change, amount -> change.consume(); moved += amount; onMove(finger(), moved / density) },
        onDragEnd = { onEnd(finger()) },
        onDragCancel = { onEnd(null) },
    )
}

/** A circle of the cluster or the net: it can be tapped, reached with a keyboard, and (with [drag]) held and pulled, while it moves under the finger. */
@Composable
private fun Circle(
    at: NetSpot, radius: Float, label: String, hint: String, onTap: () -> Unit, modifier: Modifier = Modifier, drag: Modifier = Modifier,
    moved: Offset = Offset.Zero, scale: Float = 1f, alpha: Float = 1f, actions: List<CustomAccessibilityAction> = emptyList(),
    look: Modifier = Modifier, content: @Composable () -> Unit,
) {
    val source = remember { MutableInteractionSource() }
    Box(
        modifier.offset((at.x - radius).dp, (at.y - radius).dp).size((2 * radius).dp)
            .combinedClickable(source, indication = null, onClickLabel = hint, role = Role.Button, onLongClick = {}, onClick = onTap)
            .then(drag)
            .semantics(mergeDescendants = true) { contentDescription = label; customActions = actions },
    ) {
        // what moves is inside what listens: the finger is measured from a place that stays
        Box(
            Modifier.fillMaxSize().graphicsLayer { translationX = moved.x.dp.toPx(); translationY = moved.y.dp.toPx(); scaleX = scale; scaleY = scale; this.alpha = alpha }
                .clip(CircleShape).then(look).indication(source, ripple()),
            contentAlignment = Alignment.Center,
        ) { content() }
    }
}

private data class Held(val index: Int, val moved: Offset, val over: Int?)

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TopicBubbles(topics: List<Topic>, count: (List<String>, Boolean) -> Int, onJoin: (List<String>, Boolean) -> Unit, onPick: (String) -> Unit) {
    val scheme = MaterialTheme.colorScheme
    // bubbles cannot hold very large words: the topics stand in rows then, each in full
    if (LocalDensity.current.fontScale >= 1.6f) {
        FlowRow(Modifier.fillMaxWidth().padding(vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            for (t in topics) androidx.compose.material3.SuggestionChip(
                onClick = { onPick(t.name) }, label = { Text(t.name) }, modifier = Modifier.semantics { contentDescription = "Topic ${t.name}, ${t.count}" },
            )
        }
        return
    }
    val reduce = LocalReduceMotion.current
    val haptic = LocalHapticFeedback.current
    var held by remember(topics) { mutableStateOf<Held?>(null) }
    var pair by remember(topics) { mutableStateOf<List<String>>(emptyList()) }
    // they spring in once, when the list first shows them, not each time it is scrolled back
    var shown by rememberSaveable { mutableStateOf(false) }
    val first = remember { !shown }
    LaunchedEffect(Unit) { shown = true }
    BoxWithConstraints(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
        val width = maxWidth.value
        val (centers, radii, height) = remember(topics, width) { CirclePacking.fit(CirclePacking.radii(topics.map { it.count }), width, 220f) }
        Box(Modifier.fillMaxWidth().height(height.dp)) {
            topics.forEachIndexed { rank, t ->
                val pulled = held?.takeIf { it.index == rank }
                val under = held?.over == rank
                val grown = remember { Animatable(if (first && !reduce) 0.3f else 1f) }
                LaunchedEffect(Unit) { if (grown.value < 1f) { delay(rank * 50L); grown.animateTo(1f, spring(dampingRatio = 0.6f, stiffness = Spring.StiffnessMediumLow)) } }
                val grow by animateFloatAsState(if (reduce) 1f else if (under) 1.14f else if (pulled != null) 1.06f else 1f, label = "bubble")
                val strong = rank == 0
                val depth = listOf(1f, 0.55f, 0.34f, 0.24f, 0.18f, 0.14f)[minOf(rank, 5)]
                Circle(
                    centers[rank], radii[rank], "Topic ${t.name}, ${t.count}", "Narrow to ${t.name}", { onPick(t.name) },
                    modifier = Modifier.zIndex(if (pulled != null) 1f else 0f),
                    drag = Modifier.pull(t.name to width, onMove = { finger, moved ->
                        val over = CirclePacking.target(NetSpot(centers[rank].x + finger.x, centers[rank].y + finger.y), centers, radii, rank)
                        if (over != null && over != held?.over || held == null) haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                        held = Held(rank, moved, over)
                    }, onEnd = { finger ->
                        val over = finger?.let { CirclePacking.target(NetSpot(centers[rank].x + it.x, centers[rank].y + it.y), centers, radii, rank) }
                        held = null
                        if (over != null) pair = listOf(t.name, topics[over].name)
                    }),
                    moved = pulled?.moved ?: Offset.Zero, scale = grow * grown.value, alpha = minOf(1f, grown.value),
                    actions = topics.filter { it.name != t.name }.map { other -> CustomAccessibilityAction("Combine with ${other.name}") { pair = listOf(t.name, other.name); true } },
                    look = Modifier.background(scheme.surface).background(scheme.primary.copy(alpha = depth))
                        .then(if (under) Modifier.border(3.dp, scheme.primary, CircleShape) else Modifier),
                ) {
                    Text(
                        t.name, Modifier.padding(5.dp), color = if (strong) scheme.onPrimary else scheme.onSurface,
                        style = if (strong) MaterialTheme.typography.titleMedium else if (radii[rank] < 34f) MaterialTheme.typography.labelSmall else MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center,
                    )
                }
            }
            held?.let { h -> h.over?.let { over -> Note("${topics[h.index].name} + ${topics[over].name}", Modifier.align(Alignment.BottomCenter)) } }
        }
    }
    if (pair.isNotEmpty()) {
        val two = pair
        val both = count(two, false)
        AlertDialog(
            onDismissRequest = { pair = emptyList() }, title = { Text(Topics.together(two).joinToString(" · ")) },
            text = {
                Column {
                    if (both > 0) TextButton(onClick = { pair = emptyList(); onJoin(two, false) }, Modifier.fillMaxWidth()) { Text("Both topics · $both") }
                    TextButton(onClick = { pair = emptyList(); onJoin(two, true) }, Modifier.fillMaxWidth()) { Text("Either topic · ${count(two, true)}") }
                }
            },
            confirmButton = { TextButton(onClick = { pair = emptyList() }) { Text("Cancel") } },
        )
    }
}

/** A few words afloat over the bubbles, while one is held. */
@Composable
private fun Note(text: String, modifier: Modifier) {
    Surface(modifier.zIndex(2f), shape = CircleShape, color = MaterialTheme.colorScheme.inverseSurface) {
        Text(text, Modifier.padding(horizontal = 12.dp, vertical = 6.dp), style = MaterialTheme.typography.labelMedium, maxLines = 1)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TopicNet(
    chosen: List<String>, articles: Int, related: List<Topic>, beyond: List<Beyond>, onChoose: (List<String>) -> Unit,
    /** With two topics: the articles with either of them. Nothing stands around the middle then. */
    either: Boolean = false,
    /** With two topics: how many articles carry both, and how many at least one. */
    pair: Pair<Int, Int>? = null, onEither: (Boolean) -> Unit = {},
) {
    val scheme = MaterialTheme.colorScheme
    val reduce = LocalReduceMotion.current
    val haptic = LocalHapticFeedback.current
    // a connected topic held and pulled; `over`: it lies on the middle (0), and letting go narrows
    var held by remember(chosen, either) { mutableStateOf<Held?>(null) }
    // a new choice is a new picture
    val arrive = remember(chosen, either) { Animatable(if (reduce) 1f else 0.7f) }
    LaunchedEffect(chosen, either) { arrive.animateTo(1f, spring(dampingRatio = 0.75f, stiffness = Spring.StiffnessMediumLow)) }
    Column(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
        // All topics › the chosen ones; each step leads back to itself
        Row(Modifier.horizontalScroll(rememberScrollState()), verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = { onChoose(emptyList()) }) { Text("All topics") }
            if (either) {
                Text("›", color = scheme.onSurfaceVariant)
                Text(Topics.eitherNames(chosen), Modifier.padding(horizontal = 12.dp), color = scheme.onSurfaceVariant, style = MaterialTheme.typography.labelLarge, maxLines = 1)
            } else chosen.forEachIndexed { i, name ->
                Text("›", color = scheme.onSurfaceVariant)
                TextButton(onClick = { onChoose(chosen.take(i + 1)) }, enabled = i < chosen.size - 1) { Text(name, maxLines = 1) }
            }
        }
        if (pair != null) SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
            listOf("Both topics · ${pair.first}", "Either topic · ${pair.second}").forEachIndexed { i, label ->
                SegmentedButton(selected = either == (i == 1), onClick = { onEither(i == 1) }, shape = SegmentedButtonDefaults.itemShape(i, 2), icon = {}) { Text(label, maxLines = 1) }
            }
        }
        BoxWithConstraints(Modifier.fillMaxWidth().height(NetLayout.HEIGHT.dp).graphicsLayer { scaleX = arrive.value; scaleY = arrive.value }) {
            val width = maxWidth.value
            val shown = related.take(NetLayout.MOST)
            val (middle, places) = NetLayout.positions(shown.size, width)
            val most = shown.firstOrNull()?.count ?: 1
            val far = beyond.mapNotNull { b -> shown.indexOfFirst { it.name == b.via }.takeIf { it >= 0 }?.let { b to it } }
            val corners = NetLayout.corners(far.map { it.second }, middle, places, width)
            val outer = far.zip(corners).mapNotNull { (pair, corner) -> corner?.let { Triple(pair.first, places[pair.second], it) } }
            val line = scheme.primary
            Canvas(Modifier.fillMaxSize()) {
                fun at(s: NetSpot) = Offset(s.x.dp.toPx(), s.y.dp.toPx())
                for ((_, from, to) in outer) drawLine(line.copy(alpha = 0.45f), at(from), at(to), 1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 5.dp.toPx())))
                shown.forEachIndexed { i, t ->
                    // thicker the more of the articles the two topics share
                    drawLine(line.copy(alpha = 0.35f), at(middle), at(places[i]), (1.5f + 5f * t.count / maxOf(1, articles)).dp.toPx())
                }
            }
            for ((item, _, to) in outer) {
                val r = NetLayout.OUTER
                Box(
                    Modifier.offset((to.x - r).dp, (to.y - r).dp).size((2 * r).dp).clip(CircleShape).background(scheme.surface)
                        .border(1.5.dp, scheme.primary, CircleShape)
                        .clickable(onClickLabel = "Reached through ${item.via}", role = Role.Button) { onChoose(listOf(item.via, item.topic.name)) }
                        .semantics { contentDescription = "Topic ${item.topic.name}, reached through ${item.via}" },
                    contentAlignment = Alignment.Center,
                ) { Text(item.topic.name, fontSize = 10.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center, modifier = Modifier.padding(3.dp)) }
            }
            // the middle: every chosen topic, and how many articles carry them all; tapping goes back a step
            val names = Topics.together(chosen)
            val said = if (either) Topics.eitherNames(chosen) else names.joinToString(" + ")
            val covered = held?.over == 0
            val swell by animateFloatAsState(if (covered && !reduce) 1.14f else 1f, label = "middle")
            Circle(middle, NetLayout.CENTRE, "Topic $said, $articles", "Go back one step", { onChoose(chosen.dropLast(1)) }, scale = swell, look = Modifier.background(scheme.primary)) {
                Column(Modifier.padding(5.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(if (either) said else names.joinToString(" +\n"), color = scheme.onPrimary, style = if (names.size > 1) MaterialTheme.typography.labelMedium else MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold, maxLines = maxOf(2, names.size), overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
                    Text("$articles", color = scheme.onPrimary.copy(alpha = 0.8f), style = MaterialTheme.typography.labelSmall)
                }
            }
            shown.forEachIndexed { i, t ->
                val r = NetLayout.radius(t.count, most); val p = places[i]
                val pulled = held?.takeIf { it.index == i }
                fun onMiddle(finger: Offset) = hypot(p.x + finger.x - middle.x, p.y + finger.y - middle.y) < NetLayout.CENTRE + r * 0.4f
                Circle(
                    p, r, "Topic ${t.name}, ${t.count}", "Narrow to ${t.name}", { onChoose(chosen + t.name) },
                    modifier = Modifier.zIndex(if (pulled != null) 1f else 0f),
                    drag = Modifier.pull(t.name to width, onMove = { finger, moved ->
                        val over = if (onMiddle(finger)) 0 else null
                        if (over != null && held?.over == null || held == null) haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                        held = Held(i, moved, over)
                    }, onEnd = { finger -> held = null; if (finger != null && onMiddle(finger)) onChoose(chosen + t.name) }),
                    moved = pulled?.moved ?: Offset.Zero, scale = if (pulled != null && !reduce) 1.08f else 1f,
                    look = Modifier.background(scheme.surface).background(scheme.primary.copy(alpha = 0.24f)),
                ) {
                    Column(Modifier.padding(4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(t.name, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
                        Text("${t.count}", style = MaterialTheme.typography.labelSmall, color = scheme.onSurfaceVariant)
                    }
                }
            }
            held?.let { h -> if (h.over != null) shown.getOrNull(h.index)?.let { Note("Release to narrow · ${it.count}", Modifier.align(Alignment.BottomCenter)) } }
            // the way back, where the eyes are
            if (held == null) Box(
                Modifier.offset((middle.x - 15).dp, (middle.y + NetLayout.CENTRE - 15).dp).size(30.dp).clip(CircleShape).background(scheme.surface).border(1.5.dp, scheme.primary, CircleShape)
                    .clickable(onClickLabel = "Go back one step", role = Role.Button) { onChoose(chosen.dropLast(1)) },
                contentAlignment = Alignment.Center,
            ) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Go back one step", tint = scheme.primary, modifier = Modifier.size(16.dp)) }
        }
    }
}
