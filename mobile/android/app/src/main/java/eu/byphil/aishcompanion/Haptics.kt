package eu.byphil.aishcompanion

import android.os.Build
import android.view.HapticFeedbackConstants
import android.view.View

/**
 * What the phone's vibration motor says, in one place (the iPhone's App/Haptics.swift). Used where something is chosen, done, or
 * has taken a while and arrived. Goes through the view, so it is silent where touch vibration is switched off.
 */
object Haptic {
    /** Something was chosen among others. */
    fun chosen(view: View) { view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK) }
    /** A small thing changed: marked read, put away. */
    fun light(view: View) { view.performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK) }
    /** It is done: saved, or an answer or summary has arrived. */
    fun done(view: View) { view.performHapticFeedback(if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.CONTEXT_CLICK) }
    /** Something is gone. */
    fun removed(view: View) { view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS) }
    fun failed(view: View) { view.performHapticFeedback(if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.REJECT else HapticFeedbackConstants.LONG_PRESS) }
}
