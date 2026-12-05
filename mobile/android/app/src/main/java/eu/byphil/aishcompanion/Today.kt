package eu.byphil.aishcompanion

/** What the Today screen chooses from the library. Pure, unit-tested. */
object Today {
    /** Articles begun and not finished, the one opened last first. */
    fun started(ids: List<String>, progress: (String) -> Float, last: String, most: Int = 5): List<String> =
        ids.filter { progress(it).let { p -> p > 0f && p < 0.98f } }.sortedBy { if (it == last) 0 else 1 }.take(most)

    /** The articles that hold an own mark, made here or brought along by the library, each with its first. Reads every article. */
    fun marked(store: ArticleStore): List<Pair<ArticleMeta, String>> = store.list().mapNotNull { m ->
        (store.userHighlights(m.id).firstOrNull() ?: store.load(m.id)?.highlights?.firstOrNull { !it.ghost }?.text)?.let { m to it }
    }

    /** One highlighted article a day, the same all day; null where nothing is highlighted. */
    fun <T> ofTheDay(all: List<T>, day: Long): T? = if (all.isEmpty()) null else all[Math.floorMod(day, all.size.toLong()).toInt()]
}
