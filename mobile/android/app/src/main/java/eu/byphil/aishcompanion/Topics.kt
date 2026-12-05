package eu.byphil.aishcompanion

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** A topic (a tag of the library's articles) and how many articles carry it. */
data class Topic(val name: String, val count: Int)

/** A topic that is reached only through one of the connected ones. */
data class Beyond(val topic: Topic, val via: String)

/** The topics of the reading list, as on the iPhone: the most used first, what comes together with a choice, and what lies one step further out. Pure, unit-tested. */
object Topics {
    private const val MAX_TAGS = 24

    /** The tags of one article as the list keeps them: the language mark the extension puts among them is no topic; blanks and repeats go. */
    fun clean(tags: List<String>): List<String> {
        val seen = HashSet<String>()
        return tags.map { it.trim() }.filter { it.isNotEmpty() && !it.startsWith("🌐") && seen.add(it.lowercase()) }.take(MAX_TAGS)
    }

    /** The most used tags first; ties in alphabetical order. */
    fun ranked(tags: List<String>): List<Topic> =
        tags.groupingBy { it }.eachCount().entries.sortedWith(compareBy({ -it.value }, { it.key })).map { Topic(it.key, it.value) }

    fun all(articles: List<List<String>>): List<Topic> = ranked(articles.flatten())

    /** Whether an article with these [tags] stays listed: with every chosen topic, or (`either`) with at least one of them. */
    fun carries(tags: List<String>, chosen: List<String>, either: Boolean): Boolean =
        chosen.isEmpty() || if (either) chosen.any { it in tags } else chosen.all { it in tags }

    /** "a or b", the two named in the same order as together. */
    fun eitherNames(chosen: List<String>): String = together(chosen).joinToString(" or ")

    /** The topics that come together with all of [chosen], counted in articles, the most shared first. */
    fun related(articles: List<List<String>>, chosen: List<String>): List<Topic> =
        ranked(articles.filter { tags -> chosen.all { it in tags } }.flatMap { tags -> tags.toSet() - chosen.toSet() })

    /** Topics that share no article with [chosen], but one with a topic of the [ring] around it; each with the connected topic that leads to it most often. */
    fun beyond(articles: List<List<String>>, chosen: List<String>, ring: List<Topic>, most: Int): List<Beyond> {
        val near = related(articles, chosen).map { it.name }.toSet() + chosen
        val best = HashMap<String, Beyond>()
        // the ring comes ranked, so of two equally strong ways the first stays
        for (bridge in ring) for (topic in related(articles, listOf(bridge.name))) {
            if (topic.name !in near && topic.count > (best[topic.name]?.topic?.count ?: 0)) best[topic.name] = Beyond(topic, bridge.name)
        }
        return best.values.sortedWith(compareBy({ -it.topic.count }, { it.topic.name })).take(most)
    }

    /** The chosen topics as they are named together: always in the same order, since the articles are the same whichever was chosen first. */
    fun together(chosen: List<String>): List<String> = chosen.sortedWith(String.CASE_INSENSITIVE_ORDER)
}

data class NetSpot(val x: Float, val y: Float)

/** Where the circles of the topic net lie, in dp. Pure, so that the lines and the circles share it. */
object NetLayout {
    const val HEIGHT = 220f
    const val CENTRE = 46f
    /** The smallest and the largest circle around the middle. */
    const val SMALL = 26f
    const val LARGE = 34f
    const val OUTER = 22f
    const val MOST = 6
    const val OUTER_MOST = 4
    /** In degrees, clockwise from the right; the most shared topic first. Straight above and below the middle stays free. */
    private val PLACES = listOf(180.0, 0.0, 240.0, 60.0, 300.0, 120.0)

    /** The middle and the places around it, moved up or down so that the whole net sits in the middle of its room. */
    fun positions(count: Int, width: Float): Pair<NetSpot, List<NetSpot>> {
        val rx = min(150f, width / 2 - LARGE - 4); val ry = HEIGHT / 2 - LARGE - 2
        val offsets = PLACES.take(count).map { degrees -> val a = degrees * PI / 180; NetSpot((cos(a) * rx).toFloat(), (sin(a) * ry).toFloat()) }
        val top = offsets.fold(-CENTRE) { acc, o -> min(acc, o.y - LARGE) }
        val bottom = offsets.fold(CENTRE) { acc, o -> max(acc, o.y + LARGE) }
        val middle = NetSpot(width / 2, (HEIGHT - top - bottom) / 2)
        return middle to offsets.map { NetSpot(middle.x + it.x, middle.y + it.y) }
    }

    /** For each circle of the ring a second one is reached through (an index into [around]): the free corner of the room nearest to it, or null where none is left clear. */
    fun corners(through: List<Int>, middle: NetSpot, around: List<NetSpot>, width: Float): List<NetSpot?> {
        val reach = min(width / 2 - OUTER - 2, 150 + LARGE + 24)
        val free = ArrayList<NetSpot>()
        for (x in listOf(width / 2 - reach, width / 2 + reach)) for (y in listOf(OUTER + 2, HEIGHT - OUTER - 2)) {
            val corner = NetSpot(x, y)
            if (around.all { distance(corner, it) >= LARGE + OUTER + 2 } && distance(corner, middle) >= CENTRE + OUTER + 2) free.add(corner)
        }
        return through.map { index ->
            val from = around.getOrNull(index)
            val best = if (from == null) null else free.minByOrNull { distance(it, from) }
            best?.also { free.remove(it) }
        }
    }

    /** The area follows how many articles are shared. */
    fun radius(count: Int, of: Int): Float = SMALL + (LARGE - SMALL) * sqrt(count.toFloat() / max(1, of))

    private fun distance(a: NetSpot, b: NetSpot) = hypot(a.x - b.x, a.y - b.y)
}

/** Places circles close together without overlap, wider than tall. The same input always gives the same picture. As on the iPhone. */
object CirclePacking {
    /** Area follows how often a topic is used; a small taper keeps equally used topics from looking like a row of coins. */
    fun radii(counts: List<Int>): List<Float> {
        val most = max(1, counts.maxOrNull() ?: 1).toFloat()
        return counts.mapIndexed { i, c -> max(0.5f, sqrt(c / most) - 0.07f * i) }
    }

    fun centers(radii: List<Float>, gap: Float): List<NetSpot> {
        val placed = ArrayList<NetSpot>()
        radii.forEachIndexed { index, radius ->
            if (index == 0) { placed.add(NetSpot(0f, 0f)); return@forEachIndexed }
            var best: NetSpot? = null; var cost = Float.MAX_VALUE
            // candidates: touching one of the circles already there, all the way round
            for (other in 0 until index) {
                val distance = radii[other] + radius + gap
                for (step in 0 until 72) {
                    val angle = step * PI / 36
                    val p = NetSpot(placed[other].x + (cos(angle) * distance).toFloat(), placed[other].y + (sin(angle) * distance).toFloat())
                    val free = (0 until index).all { hypot(p.x - placed[it].x, p.y - placed[it].y) >= radii[it] + radius + gap - 0.0001f }
                    // height costs more than width, so the cluster spreads sideways
                    val c = hypot(p.x, p.y * 2.2f)
                    if (free && c < cost) { best = p; cost = c }
                }
            }
            placed.add(best ?: NetSpot(placed.maxOf { it.x } + 2 + gap, 0f))
        }
        return placed
    }

    /** The cluster fitted into a room [width] wide and at most [maxHeight] high: where each circle lies, its radius, and the height taken. */
    fun fit(radii: List<Float>, width: Float, maxHeight: Float): Triple<List<NetSpot>, List<Float>, Float> {
        if (radii.isEmpty()) return Triple(emptyList(), emptyList(), 0f)
        val c = centers(radii, 0.05f)
        val left = c.indices.minOf { c[it].x - radii[it] }; val right = c.indices.maxOf { c[it].x + radii[it] }
        val top = c.indices.minOf { c[it].y - radii[it] }; val bottom = c.indices.maxOf { c[it].y + radii[it] }
        // room for the ring around the outer bubbles
        val scale = min((width - 12) / (right - left), (maxHeight - 12) / (bottom - top))
        val start = (width - (right - left) * scale) / 2
        return Triple(c.map { NetSpot(start + (it.x - left) * scale, 6 + (it.y - top) * scale) }, radii.map { it * scale }, (bottom - top) * scale + 12)
    }

    /** The circle under [point], other than [except]. */
    fun target(point: NetSpot, centers: List<NetSpot>, radii: List<Float>, except: Int): Int? =
        centers.indices.filter { it != except && hypot(point.x - centers[it].x, point.y - centers[it].y) < radii[it] }
            .minByOrNull { hypot(point.x - centers[it].x, point.y - centers[it].y) }
}
