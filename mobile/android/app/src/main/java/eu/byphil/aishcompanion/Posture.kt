package eu.byphil.aishcompanion

import android.app.Activity
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker
import kotlinx.coroutines.flow.map

/**
 * The hinge of a foldable, in window pixels, where it matters: it separates the screen (a hinge with a gap, or a fold
 * that is half open). [vertical]: book posture, two pages side by side; otherwise tabletop, the top half stands up.
 */
data class Hinge(val vertical: Boolean, val halfOpen: Boolean, val left: Float, val top: Float, val right: Float, val bottom: Float)

val LocalHinge = compositionLocalOf<Hinge?> { null }

@Composable
fun ProvideHinge(activity: Activity, content: @Composable () -> Unit) {
    val hinge by remember(activity) {
        WindowInfoTracker.getOrCreate(activity).windowLayoutInfo(activity).map { info ->
            info.displayFeatures.filterIsInstance<FoldingFeature>()
                .firstOrNull { it.isSeparating || it.state == FoldingFeature.State.HALF_OPENED }
                ?.let { f ->
                    val b = f.bounds
                    Hinge(f.orientation == FoldingFeature.Orientation.VERTICAL, f.state == FoldingFeature.State.HALF_OPENED,
                        b.left.toFloat(), b.top.toFloat(), b.right.toFloat(), b.bottom.toFloat())
                }
        }
    }.collectAsState(null)
    CompositionLocalProvider(LocalHinge provides hinge, content = content)
}
