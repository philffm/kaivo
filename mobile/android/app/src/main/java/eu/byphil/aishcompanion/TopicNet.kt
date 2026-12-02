package eu.byphil.aishcompanion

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
import kotlin.math.sqrt

/**
 * The topics of the reading list, as on the iPhone: first a cluster of bubbles (larger and deeper in colour the more articles carry the topic);
 * choosing one leads to the net, with that topic in the middle and around it the topics that share articles with it. Tapping one of those narrows
 * the list further, tapping the middle goes back a step. Dashed, further out: topics reached only through a connected one.
 */
@Composable
fun TopicSection(base: List<ArticleMeta>, shown: List<ArticleMeta>, chosen: List<String>, onChoose: (List<String>) -> Unit) {
    val tags = remember(base) { base.map { it.tags } }
    if (tags.all { it.isEmpty() } && chosen.isEmpty()) return
    if (chosen.isEmpty()) {
        val top = remember(tags) { Topics.all(tags).take(6) }
        TopicBubbles(top) { onChoose(listOf(it)) }
    } else {
        val shownTags = remember(shown) { shown.map { it.tags } }
        val related = remember(shownTags, chosen) { Topics.related(shownTags, chosen) }
        // further out only from a single topic: with two, the way back would be lost
        val beyond = remember(tags, chosen, related) { if (chosen.size == 1) Topics.beyond(tags, chosen, related.take(NetLayout.MOST), NetLayout.OUTER_MOST) else emptyList() }
        TopicNet(chosen, shown.size, related, beyond, onChoose)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TopicBubbles(topics: List<Topic>, onPick: (String) -> Unit) {
    val most = (topics.maxOfOrNull { it.count } ?: 1).coerceAtLeast(1)
    FlowRow(
        Modifier.fillMaxWidth().padding(vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        for (t in topics) {
            val share = sqrt(t.count.toFloat() / most)
            Box(
                Modifier.size((64 + 30 * share).dp).clip(CircleShape)
                    .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.12f + 0.26f * share))
                    .clickable(onClickLabel = "Narrow to ${t.name}", role = Role.Button) { onPick(t.name) }
                    .semantics { contentDescription = "Topic ${t.name}, ${t.count}" },
                contentAlignment = Alignment.Center,
            ) {
                Column(Modifier.padding(6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(t.name, style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
                    Text("${t.count}", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
}

@Composable
fun TopicNet(chosen: List<String>, articles: Int, related: List<Topic>, beyond: List<Beyond>, onChoose: (List<String>) -> Unit) {
    val scheme = MaterialTheme.colorScheme
    Column(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
        // All topics › the chosen ones; each step leads back to itself
        Row(Modifier.horizontalScroll(rememberScrollState()), verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = { onChoose(emptyList()) }) { Text("All topics") }
            chosen.forEachIndexed { i, name ->
                Text("›", color = scheme.onSurfaceVariant)
                TextButton(onClick = { onChoose(chosen.take(i + 1)) }, enabled = i < chosen.size - 1) { Text(name, maxLines = 1) }
            }
        }
        BoxWithConstraints(Modifier.fillMaxWidth().height(NetLayout.HEIGHT.dp)) {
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
            Box(
                Modifier.offset((middle.x - NetLayout.CENTRE).dp, (middle.y - NetLayout.CENTRE).dp).size((2 * NetLayout.CENTRE).dp).clip(CircleShape).background(scheme.primary)
                    .clickable(onClickLabel = "Go back one step", role = Role.Button) { onChoose(chosen.dropLast(1)) }
                    .semantics { contentDescription = "Topic ${names.joinToString(" + ")}, $articles" },
                contentAlignment = Alignment.Center,
            ) {
                Column(Modifier.padding(5.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(names.joinToString(" +\n"), color = scheme.onPrimary, style = if (names.size > 1) MaterialTheme.typography.labelMedium else MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold, maxLines = maxOf(1, names.size), overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
                    Text("$articles", color = scheme.onPrimary.copy(alpha = 0.8f), style = MaterialTheme.typography.labelSmall)
                }
            }
            shown.forEachIndexed { i, t ->
                val r = NetLayout.radius(t.count, most); val p = places[i]
                Box(
                    Modifier.offset((p.x - r).dp, (p.y - r).dp).size((2 * r).dp).clip(CircleShape).background(scheme.surface).background(scheme.primary.copy(alpha = 0.24f))
                        .clickable(onClickLabel = "Narrow to ${t.name}", role = Role.Button) { onChoose(chosen + t.name) }
                        .semantics { contentDescription = "Topic ${t.name}, ${t.count}" },
                    contentAlignment = Alignment.Center,
                ) {
                    Column(Modifier.padding(4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(t.name, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
                        Text("${t.count}", style = MaterialTheme.typography.labelSmall, color = scheme.onSurfaceVariant)
                    }
                }
            }
            // the way back, where the eyes are
            Box(
                Modifier.offset((middle.x - 15).dp, (middle.y + NetLayout.CENTRE - 15).dp).size(30.dp).clip(CircleShape).background(scheme.surface).border(1.5.dp, scheme.primary, CircleShape)
                    .clickable(onClickLabel = "Go back one step", role = Role.Button) { onChoose(chosen.dropLast(1)) },
                contentAlignment = Alignment.Center,
            ) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Go back one step", tint = scheme.primary, modifier = Modifier.size(16.dp)) }
        }
    }
}
