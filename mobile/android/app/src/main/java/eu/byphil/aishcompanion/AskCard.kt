package eu.byphil.aishcompanion

import android.content.Context
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.outlined.ChatBubbleOutline
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SuggestionChip
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/** The question being answered, if any: one at a time, and it goes on when the reader moves elsewhere. */
object Asking {
    data class Now(val article: String, val question: String, val written: String = "")

    var now by mutableStateOf<Now?>(null)
        private set
    var failure by mutableStateOf<Pair<String, String>?>(null)
        private set
    /** Counts answers, so that the open article reads them again. */
    var answered by mutableStateOf(0)
        private set
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    /** An answer that came with its question needs no model. */
    fun keep(store: ArticleStore, id: String, turn: Turn) { store.addAsked(id, turn); answered++ }

    fun send(context: Context, store: ArticleStore, article: Article, question: String) {
        val q = question.trim().take(400)
        if (q.isEmpty() || now != null) return
        val app = context.applicationContext
        val id = article.id
        val text = article.blocks.filter { it.type != "img" }.joinToString("\n") { it.text }
        val earlier = Ask.together(article.asked, store.asked(id))
        failure = null
        now = Now(id, q)
        scope.launch {
            var reply: String? = null
            LocalLlm.sessionWithStream(app) { _, stream ->
                reply = stream(Ask.SYSTEM, Ask.prompt(article.title, text, article.summary, earlier, q)) { so -> now = Now(id, q, Ask.visible(so)) }
            }
            val turn = reply?.let { Ask.parse(q, it, text) }
            if (turn != null) keep(store, id, turn) else failure = id to "The model could not answer. Try again."
            now = null
        }
    }
}

/** Under the summary: what was asked about the article, the questions prepared for it, and the field to ask more. Folded to one row until asked for. */
@Composable
fun AskCard(model: AppModel, article: Article) {
    val context = LocalContext.current
    var open by rememberSaveable(article.id) { mutableStateOf(false) }
    var draft by rememberSaveable(article.id) { mutableStateOf("") }
    val turns = remember(article, Asking.answered) { Ask.together(article.asked, model.articles.asked(article.id)) }
    val ideas = remember(article, turns) { Ask.open(article.ideas, turns) }
    val waiting = Asking.now?.takeIf { it.article == article.id }
    val installed = remember(open) { LocalLlm.installed(context) }
    val scheme = MaterialTheme.colorScheme
    // an answer or a failure that arrives while the article is open is felt
    val view = LocalView.current
    val seen = remember(article.id) { Asking.answered to Asking.failure }
    LaunchedEffect(Asking.answered) { if (Asking.answered != seen.first) Haptic.done(view) }
    LaunchedEffect(Asking.failure) { if (Asking.failure != null && Asking.failure !== seen.second) Haptic.failed(view) }
    val send = { q: String -> Asking.send(context, model.articles, article, q); draft = "" }

    AishCard(Modifier.fillMaxWidth(), tone = CardTone.Summary) {
        Row(Modifier.fillMaxWidth().clickable(onClickLabel = if (open) "Fold away" else "Open") { open = !open }.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.ChatBubbleOutline, null, Modifier.size(20.dp))
            Text("Ask", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
            Text(if (turns.isEmpty()) "" else "${turns.size}", Modifier.weight(1f), style = MaterialTheme.typography.labelMedium)
            Icon(if (open || waiting != null) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null)
        }
        if (open || waiting != null) Column(Modifier.padding(start = 16.dp, end = 16.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            for (t in turns) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(t.q, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
                PlainText(t.a)
                for (s in t.sources) Text("“$s”", style = MaterialTheme.typography.bodySmall, color = scheme.onSurfaceVariant)
            }
            if (waiting != null) Column(Modifier.semantics { liveRegion = LiveRegionMode.Polite }, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(waiting.question, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
                if (waiting.written.isNotEmpty()) PlainText(waiting.written)
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    Text("Thinking on this phone…", style = MaterialTheme.typography.labelMedium)
                }
            } else for (idea in ideas) {
                if (idea.a.isNotEmpty() || installed) SuggestionChip(onClick = { if (idea.a.isNotEmpty()) Asking.keep(model.articles, article.id, idea) else send(idea.q) }, label = { Text(idea.q) })
            }
            Asking.failure?.takeIf { it.first == article.id }?.let { Text(it.second, color = scheme.error, style = MaterialTheme.typography.bodySmall) }
            if (!installed) Text("To ask your own questions, download the on-device AI in Settings → On-device AI.", style = MaterialTheme.typography.bodySmall)
            else {
                if (article.blocks.sumOf { it.text.length } > Ask.PAGE) Text("The article is long: the answer comes from its beginning.", style = MaterialTheme.typography.bodySmall)
                OutlinedTextField(
                    draft, { draft = it }, Modifier.fillMaxWidth(), placeholder = { Text("Ask about this article…") }, maxLines = 4, shape = MaterialTheme.shapes.large,
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send), keyboardActions = KeyboardActions(onSend = { send(draft) }),
                    trailingIcon = { IconButton(onClick = { send(draft) }, enabled = draft.isNotBlank() && Asking.now == null) { Icon(Icons.AutoMirrored.Filled.Send, contentDescription = "Ask") } },
                )
            }
        }
    }
}
