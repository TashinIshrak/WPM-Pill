package com.tashinsmotion.wpmpill

import android.accessibilityservice.AccessibilityService
import android.graphics.Rect
import android.text.InputType
import android.view.Choreographer
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

/**
 * Listen-only Android AccessibilityService driving WPMPill across every app.
 * - Zero keylogging: inspects only addedCount / removedCount / delimiter category + timestamp.
 * - Auto-hides inside password fields (node.isPassword or password inputType).
 * - Event-driven VSync Choreographer loop (60/90/120 Hz): completely stopped when idle -> 0.00% idle CPU.
 */
class WpmAccessibilityService : AccessibilityService() {
    companion object {
        @Volatile var instance: WpmAccessibilityService? = null
            private set
        @Volatile var liveWpm: Int = 0
            private set
        val isServiceConnected: Boolean
            get() = instance != null
    }

    private lateinit var settings: AppSettings
    private lateinit var tracker: WpmTracker
    private lateinit var overlay: PillOverlay

    private var frameLoopRunning = false
    private var lastFrameNanos = 0L
    private val latestInputRect = Rect()
    private var hasInputRect = false
    private var focusedIsPassword = false

    private val settingsListener: () -> Unit = {
        if (::settings.isInitialized) {
            if (settings.paused) {
                tracker.reset()
                overlay.hideImmediately()
                stopFrameLoop()
            }
        }
    }

    private val frameCallback = object : Choreographer.FrameCallback {
        override fun doFrame(frameTimeNanos: Long) {
            if (!frameLoopRunning) return
            val dt = if (lastFrameNanos == 0L) {
                0.008
            } else {
                ((frameTimeNanos - lastFrameNanos) / 1_000_000_000.0).coerceIn(0.001, 0.12)
            }
            lastFrameNanos = frameTimeNanos

            val sample = tracker.sample(dt)
            var shouldShow = sample.shouldShow
            if (settings.hideInPasswordFields && focusedIsPassword) {
                shouldShow = false
            }
            liveWpm = if (shouldShow) sample.displayWpm else 0

            overlay.updateState(
                visibleTarget = shouldShow,
                wpm = sample.displayWpm,
                isActivelyTyping = tracker.isActivelyTyping,
                inputBounds = if (hasInputRect) latestInputRect else null,
                settings = settings,
                dtSeconds = dt
            )

            val keepRunning = shouldShow || overlay.isAnimatingOrVisible || tracker.isActivelyTyping
            if (keepRunning && !overlay.isDragCalibrationActive) {
                Choreographer.getInstance().postFrameCallback(this)
            } else {
                stopFrameLoop()
            }
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        settings = SettingsStore.get(this)
        tracker = WpmTracker(settings)
        overlay = PillOverlay(this)

        tracker.onTypingActivity = { wakeFrameLoop() }
        SettingsStore.addListener(settingsListener)
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null || !::settings.isInitialized) return

        when (event.eventType) {
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> {
                focusedIsPassword = false
                hasInputRect = false
            }
            AccessibilityEvent.TYPE_VIEW_FOCUSED,
            AccessibilityEvent.TYPE_VIEW_TEXT_SELECTION_CHANGED -> {
                updateNodeMetadata(event.source, event.isPassword)
            }
            AccessibilityEvent.TYPE_VIEW_TEXT_CHANGED -> {
                if (settings.paused) return
                updateNodeMetadata(event.source, event.isPassword)
                if (settings.hideInPasswordFields && focusedIsPassword) {
                    overlay.hideImmediately()
                    return
                }

                val added = event.addedCount
                val removed = event.removedCount
                var lastChar: Char? = null
                if (added > 0) {
                    val textList = event.text
                    if (!textList.isNullOrEmpty()) {
                        val full = textList[0]
                        val idx = (event.fromIndex + added - 1).coerceIn(0, (full.length - 1).coerceAtLeast(0))
                        if (full.isNotEmpty()) lastChar = full[idx]
                    }
                }
                tracker.recordTextDelta(added, removed, lastChar)
            }
        }
    }

    override fun onInterrupt() {
        stopFrameLoop()
        if (::overlay.isInitialized) overlay.hideImmediately()
    }

    override fun onDestroy() {
        SettingsStore.removeListener(settingsListener)
        stopFrameLoop()
        if (::overlay.isInitialized) overlay.hideImmediately()
        instance = null
        liveWpm = 0
        super.onDestroy()
    }

    fun setDragCalibration(enable: Boolean) {
        if (!::overlay.isInitialized || !::settings.isInitialized) return
        if (enable) stopFrameLoop()
        overlay.setDragCalibration(enable, settings)
    }

    private fun updateNodeMetadata(source: AccessibilityNodeInfo?, eventIsPassword: Boolean) {
        if (eventIsPassword) {
            focusedIsPassword = true
            return
        }
        if (source == null) return
        focusedIsPassword = source.isPassword || isPasswordInputType(source.inputType)
        val rect = Rect()
        source.getBoundsInScreen(rect)
        if (!rect.isEmpty && rect.width() >= 20 && rect.height() >= 16) {
            latestInputRect.set(rect)
            hasInputRect = true
        }
    }

    private fun isPasswordInputType(inputType: Int): Boolean {
        val cls = inputType and InputType.TYPE_MASK_CLASS
        val variation = inputType and InputType.TYPE_MASK_VARIATION
        return (cls == InputType.TYPE_CLASS_TEXT && (
            variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD
            )) || (cls == InputType.TYPE_CLASS_NUMBER && variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD)
    }

    private fun wakeFrameLoop() {
        if (frameLoopRunning || overlay.isDragCalibrationActive) return
        frameLoopRunning = true
        lastFrameNanos = 0L
        Choreographer.getInstance().postFrameCallback(frameCallback)
    }

    private fun stopFrameLoop() {
        if (!frameLoopRunning) return
        frameLoopRunning = false
        liveWpm = 0
        Choreographer.getInstance().removeFrameCallback(frameCallback)
    }
}
