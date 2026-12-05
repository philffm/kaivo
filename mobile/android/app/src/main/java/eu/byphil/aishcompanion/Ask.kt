package eu.byphil.aishcompanion

import org.json.JSONArray
import org.json.JSONObject

/** One question about an article and its answer; with [sources] the passages of the page it rests on. An idea is one not asked yet ([a] may be empty). */
data class Turn(val q: String, val a: String, val sources: List<String> = emptyList())

/** Asking about an article with the model on this phone, in the words of the extension (modules/conversation.js). Pure, unit-tested. */
object Ask {
    /** What fits a small model: the article's beginning. */
    const val PAGE = 12_000
    private const val EARLIER = 4

    const val SYSTEM = "You answer follow-up questions about one web page. Use only the page text and the summary below. " +
        "Be concise. Answer in the language of the SUMMARY below (the reader chose it), even if the question is phrased differently. " +
        "Reply in plain text (short paragraphs, \"- \" bullets) — never HTML or code blocks. " +
        "After the answer add one last line: SOURCES: \"quote 1\" | \"quote 2\" — up to 3 short passages copied word for word from the page text " +
        "(each at least 8 words) that support the answer. Omit the line if no passage fits."

    fun prompt(title: String, text: String, summary: String, earlier: List<Turn>, question: String): String {
        val history = earlier.takeLast(EARLIER).joinToString("\n\n") { "Q: ${it.q}\nA: ${it.a}" }
        return "PAGE TITLE: $title\n\nPAGE TEXT:\n${text.take(PAGE)}\n\nSUMMARY:\n$summary\n\n" +
            (if (history.isEmpty()) "" else "EARLIER QUESTIONS:\n$history\n\n") + "QUESTION: $question"
    }

    private val SOURCES = Regex("(?is)\\n?\\s*[*_]*SOURCES?[*_]*\\s*:(.*)$")
    private val QUOTED = Regex("[\"“]([^\"”]{12,400})[\"”]")
    private fun plain(s: String) = s.replace('’', '\'').replace('‘', '\'').replace('“', '"').replace('”', '"').replace(Regex("\\s+"), " ").trim().lowercase()

    /** The answer part of a reply, also of one still being written. */
    fun visible(reply: String): String = reply.replace(SOURCES, "").replace(Regex("(?m)^[ \\t]*#{1,6}\\s+"), "").replace("**", "").trim()

    /** The reply split into the answer and its quotes; a quote that is not in the page is dropped. */
    fun parse(question: String, reply: String, text: String): Turn? {
        val answer = visible(reply)
        if (answer.isEmpty()) return null
        val hay = plain(text)
        val quotes = SOURCES.find(reply)?.groupValues?.get(1)?.let { line -> QUOTED.findAll(line).map { it.groupValues[1].trim() }.toList() }.orEmpty()
        return Turn(question, answer, quotes.filter { plain(it) in hay }.distinctBy { plain(it) }.take(3))
    }

    private fun turns(a: JSONArray?, most: Int): List<Turn> = if (a == null) emptyList() else (0 until a.length()).mapNotNull { i ->
        val o = a.optJSONObject(i) ?: return@mapNotNull null
        val q = o.optString("q").trim()
        if (q.isEmpty()) null else Turn(q.take(400), o.optString("a").trim().take(6000), o.optJSONArray("sources")?.let { s -> (0 until s.length()).map { s.optString(it) }.filter { it.isNotBlank() } }.orEmpty())
    }.takeLast(most)

    /** What was asked elsewhere, as an article's record keeps it. */
    fun asked(values: JSONObject): List<Turn> = turns(values.optJSONArray("conversation"), 30).filter { it.a.isNotEmpty() }

    /** The questions prepared with a summary, some with a short answer. */
    fun ideas(values: JSONObject): List<Turn> = turns(values.optJSONArray("prepared"), 6)

    fun write(list: List<Turn>): JSONArray = JSONArray(list.map { JSONObject().put("q", it.q).put("a", it.a).put("sources", JSONArray(it.sources)) })
    fun read(a: JSONArray?): List<Turn> = turns(a, 40)

    /** Asked here and elsewhere, each question once. */
    fun together(elsewhere: List<Turn>, here: List<Turn>): List<Turn> = (elsewhere + here).distinctBy { plain(it.q) }

    /** The ideas still open. */
    fun open(ideas: List<Turn>, asked: List<Turn>): List<Turn> = asked.map { plain(it.q) }.toSet().let { done -> ideas.filter { plain(it.q) !in done } }
}
