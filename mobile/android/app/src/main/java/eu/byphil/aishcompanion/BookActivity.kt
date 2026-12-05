package eu.byphil.aishcompanion

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.WindowInsets
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import eu.byphil.aishcompanion.sync.Book
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.File

/**
 * A book opened to be read. The text, its bars and the highlighting are the extension's reading view (bundled into the app, see
 * build.gradle.kts) in a web view that reaches nothing but the app: every address is answered from the app's own files and the one book.
 */
class BookActivity : ComponentActivity() {
    private lateinit var web: WebView

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val id = intent.getStringExtra(ID).orEmpty()
        val shelf = Shelf(this)
        val book = shelf.books.firstOrNull { it.id == id }
        val file = shelf.file(id)
        if (book == null || file == null || !file.exists()) { finish(); return }
        web = WebView(this)
        web.settings.javaScriptEnabled = true
        web.settings.allowFileAccess = false
        web.settings.allowContentAccess = false
        web.addJavascriptInterface(Bridge(book), "KaivoHost")
        web.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest) = serve(request.url.host, request.url.path.orEmpty(), file)
            // the page is the only one: a book leads nowhere else
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = true
        }
        val frame = FrameLayout(this)
        frame.addView(web)
        // clear of the system's bars and the camera
        frame.setOnApplyWindowInsetsListener { v, insets ->
            if (android.os.Build.VERSION.SDK_INT >= 30) insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()).let { v.setPadding(it.left, it.top, it.right, it.bottom) }
            else @Suppress("DEPRECATION") v.setPadding(insets.systemWindowInsetLeft, insets.systemWindowInsetTop, insets.systemWindowInsetRight, insets.systemWindowInsetBottom)
            insets
        }
        setContentView(frame)
        // through the page, which keeps the place first; a page that does not answer must not hold the reader
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() { web.evaluateJavascript("window.kaivoBook ? (window.kaivoBook.close(), true) : false") { if (it != "true") finish() } }
        })
        web.loadUrl("https://$HOST/book.html")
        web.requestFocus()   // a keyboard turns pages from the start
    }

    override fun onDestroy() {
        if (::web.isInitialized) web.destroy()
        super.onDestroy()
    }

    private fun serve(host: String?, path: String, book: File): WebResourceResponse {
        val name = path.trimStart('/')
        val data = if (host != HOST || name.split('/').contains("..")) null else runCatching {
            when (name) {
                "book.epub" -> book.inputStream()
                "book.html", "book.js" -> assets.open("bookpage/$name")
                else -> assets.open("reader/" + if (name.startsWith("_locales/")) name.removePrefix("_") else name)
            }
        }.getOrNull()
        val type = when (name.substringAfterLast('.')) { "js" -> "text/javascript"; "html" -> "text/html"; "css" -> "text/css"; "json" -> "application/json"; "ttf" -> "font/ttf"; "woff2" -> "font/woff2"; "svg" -> "image/svg+xml"; else -> "application/octet-stream" }
        return if (data != null) WebResourceResponse(type, null, data)
        else WebResourceResponse("text/plain", null, 404, "Not found", emptyMap(), ByteArrayInputStream(ByteArray(0)))
    }

    /** What the page asks of the app (assets/bookpage/book.js). Called on a thread of the web view's own. */
    private inner class Bridge(private val book: Book) {
        private val prefs = getSharedPreferences("aish-books", Context.MODE_PRIVATE)
        private val library = libraryOf(this@BookActivity)
        private val marks = BookMarks(library.records, bookMarksFile(this@BookActivity))

        @JavascriptInterface
        fun ask(request: Int, message: String) {
            val answer = runCatching { reply(JSONObject(message)) }
            val ok = answer.isSuccess
            val value = JSONObject().put("value", answer.getOrNull() ?: JSONObject.NULL).put("error", answer.exceptionOrNull()?.message.orEmpty()).toString()
            runOnUiThread { if (!isDestroyed) web.evaluateJavascript("window.__kaivoReply($request, $ok, ${JSONObject.quote(value)})", null) }
        }

        private fun reply(m: JSONObject): Any = when (m.optString("what")) {
            "open" -> JSONObject()
                .put("card", JSONObject().put("id", book.id).put("title", book.title).put("authors", JSONArray(book.authors)).put("language", book.language))
                .put("highlights", marks.of(book.id)).put("writes", library.isConnected())
            "mark" -> synchronized(marks) {
                val clock = library.clock()
                val gone = marks.apply(book.id, m.optJSONArray("ops") ?: JSONArray(), clock, System.currentTimeMillis())
                library.saveClock(clock)
                syncLibrarySoon(applicationContext)
                JSONObject().put("removed", JSONArray(gone))
            }
            // places and the look, as the reading view keeps them
            "get" -> JSONObject(prefs.getString("store", null) ?: "{}")
            "set" -> synchronized(prefs) {
                val store = JSONObject(prefs.getString("store", null) ?: "{}"); val items = m.getJSONObject("items")
                for (k in items.keys()) store.put(k, items.get(k))
                prefs.edit().putString("store", store.toString()).apply(); true
            }
            "close" -> { runOnUiThread { finish() }; true }
            else -> { android.util.Log.e("KaivoBooks", m.optString("message").take(500)); true }
        }
    }

    companion object {
        private const val ID = "book"
        /** A name that resolves nowhere: whatever is asked of it is answered by [serve]. */
        private const val HOST = "kaivo.invalid"
        fun open(context: Context, id: String) = context.startActivity(Intent(context, BookActivity::class.java).putExtra(ID, id))
    }
}
