package eu.byphil.aishcompanion

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.RemoteViews
import java.io.File
import java.time.LocalDate
import kotlin.concurrent.thread

/** What one of the iPhone's widgets shows, on the Android home screen: a heading, a few lines, a word underneath, and the article a tap opens. */
data class Shown3(val text: String, val under: String, val article: String = "")

/**
 * The widgets beside the day recap: the newest headlines, the article begun last, and a highlight a day. Each only shows what is on
 * the phone; none fetches or starts the model. Reading the articles takes a moment, so it happens off the main thread.
 */
abstract class SmallWidget(private val title: Int) : AppWidgetProvider() {
    abstract fun shown(context: Context): Shown3

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val pending = goAsync()
        thread { try { draw(context.applicationContext, manager, ids) } finally { pending.finish() } }
    }

    fun draw(context: Context, manager: AppWidgetManager, ids: IntArray) {
        if (ids.isEmpty()) return
        val now = runCatching { shown(context) }.getOrDefault(Shown3("", ""))
        val v = RemoteViews(context.packageName, R.layout.widget_recap)
        v.setTextViewText(R.id.widget_title, context.getString(title))
        v.setTextViewText(R.id.widget_text, now.text.ifEmpty { context.getString(R.string.widget_nothing) })
        v.setTextViewText(R.id.widget_when, now.under)
        val open = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        // its own address, so that the widgets' taps do not share one intent
        open.data = Uri.parse("kaivo-widget://${javaClass.simpleName}")
        if (now.article.isNotEmpty()) open.putExtra(MainActivity.EXTRA_OPEN_ARTICLE, now.article)
        v.setOnClickPendingIntent(R.id.widget_root, PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        for (id in ids) manager.updateAppWidget(id, v)
    }

    companion object {
        /** Redraws what is placed; call when feeds or articles changed. */
        fun refresh(context: Context) {
            val app = context.applicationContext
            thread {
                val manager = AppWidgetManager.getInstance(app) ?: return@thread
                for (widget in listOf(HeadlinesWidget(), ContinueWidget(), HighlightWidget()))
                    runCatching { widget.draw(app, manager, manager.getAppWidgetIds(ComponentName(app, widget.javaClass))) }
            }
        }
    }
}

class HeadlinesWidget : SmallWidget(R.string.widget_headlines) {
    override fun shown(context: Context): Shown3 {
        val newest = FeedStore(File(context.filesDir, "feeds")).everything().take(3)
        return Shown3(newest.joinToString("\n") { "• " + it.stored.item.title }, newest.firstOrNull()?.let { relativeTime(it.stored.item.published) }.orEmpty())
    }
}

class ContinueWidget : SmallWidget(R.string.widget_continue) {
    override fun shown(context: Context): Shown3 {
        val store = ArticleStore(context)
        val list = store.list()
        val id = Today.started(list.map { it.id }, store::progress, Store(context).lastArticle, 1).firstOrNull() ?: return Shown3("", "")
        val article = list.first { it.id == id }
        return Shown3(article.title, "${article.site} · ${(store.progress(id) * 100).toInt()} %", id)
    }
}

class HighlightWidget : SmallWidget(R.string.widget_highlight) {
    override fun shown(context: Context): Shown3 {
        val store = ArticleStore(context)
        val (article, words) = Today.ofTheDay(Today.marked(store), LocalDate.now().toEpochDay()) ?: return Shown3("", "")
        return Shown3("“$words”", article.site.ifBlank { article.title }, article.id)
    }
}
