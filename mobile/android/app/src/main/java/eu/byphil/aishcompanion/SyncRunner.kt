package eu.byphil.aishcompanion

import android.content.Context
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import eu.byphil.aishcompanion.sync.LibrarySync
import eu.byphil.aishcompanion.sync.StoreError
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext

/** What a run of the library sync is doing, for the screens. The runs themselves are WorkManager's: they go on when the app is closed. */
object LibraryRun {
    data class State(
        val running: Boolean = false,
        /** "checking", "pulling" or "uploading". */
        val phase: String = "",
        val done: Int = 0, val total: Int = 0,
        /** What the last run ended with. */
        val message: String? = null, val failed: Boolean = false,
        /** Counts up whenever something new has arrived, so that lists are read again. */
        val revision: Int = 0,
    )

    val state = MutableStateFlow(State())
    private const val NOW = "aish-library-run"
    /** No longer than this in one piece: Android ends a background job after ten minutes. */
    const val PIECE_MS = 8L * 60 * 1000

    private fun request() = OneTimeWorkRequestBuilder<LibrarySyncWorker>().setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()).build()

    /** Starts a run, unless one is going. One that waits to be tried again later is started now instead. */
    fun start(context: Context) {
        val going = state.value.running
        if (!going) state.update { it.copy(running = true, phase = "checking", done = 0, total = 0, message = null, failed = false) }
        WorkManager.getInstance(context.applicationContext).enqueueUniqueWork(NOW, if (going) ExistingWorkPolicy.KEEP else ExistingWorkPolicy.REPLACE, request())
    }
    /** What one piece could not finish follows it. */
    fun carryOn(context: Context) { WorkManager.getInstance(context.applicationContext).enqueueUniqueWork(NOW, ExistingWorkPolicy.APPEND_OR_REPLACE, request()) }
    fun stop(context: Context) {
        WorkManager.getInstance(context.applicationContext).cancelUniqueWork(NOW)
        state.update { State(revision = it.revision + 1) }
    }
}

class LibrarySyncWorker(ctx: Context, params: WorkerParameters) : CoroutineWorker(ctx, params) {
    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        val library = libraryOf(applicationContext)
        if (!library.isConnected()) { LibraryRun.state.update { it.copy(running = false) }; return@withContext Result.success() }
        LibraryRun.state.update { it.copy(running = true, message = null, failed = false) }
        var added = 0
        fun arrived() { added += materializeLibrary(applicationContext); LibraryRun.state.update { it.copy(revision = it.revision + 1) } }
        try {
            val done = library.syncAll(
                until = System.currentTimeMillis() + LibraryRun.PIECE_MS,
                shouldStop = { isStopped },
                onProgress = { phase, n, total -> LibraryRun.state.update { it.copy(running = true, phase = phase, done = n, total = total) } },
                // what has arrived shows while the rest is on its way
                afterPart = { part -> if (part.applied > 0) arrived() },
            )
            arrived()
            val more = done.more && !isStopped && (done.pulled > 0 || done.pushed > 0)
            if (more) LibraryRun.carryOn(applicationContext)
            LibraryRun.state.update { it.copy(running = more, message = summaryLine(done, added), failed = done.errors.isNotEmpty()) }
            Result.success()
        } catch (e: StoreError) {
            LibraryRun.state.update { it.copy(running = false, message = e.message, failed = true) }
            if (e.kind == StoreError.Kind.RETRY) Result.retry() else Result.failure()   // the screen shows the last problem
        } catch (e: Exception) {
            LibraryRun.state.update { it.copy(running = false, message = e.message ?: e.javaClass.simpleName, failed = true) }
            Result.failure()
        }
    }
}

/** One sentence about a finished run. */
fun summaryLine(s: LibrarySync.Summary, articles: Int): String =
    if (s.errors.isNotEmpty()) "${s.errors.size} problem(s): ${s.errors.first()}"
    else if (s.needsConfirm > 0) "${s.needsConfirm} deletion(s) from other devices are waiting for your OK."
    else "${s.pulled} received, ${s.pushed} sent." + (if (articles > 0) " $articles article(s) added to your reading list." else "")
