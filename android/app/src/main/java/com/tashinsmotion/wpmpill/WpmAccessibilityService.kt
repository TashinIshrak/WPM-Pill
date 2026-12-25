package com.tashinsmotion.wpmpill

import android.accessibilityservice.AccessibilityService
import android.graphics.Rect
import android.graphics.RectF
import android.os.Build
import android.os.Bundle
import android.text.InputType
import android.view.Choreographer
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import kotlin.math.max

data class CaretAnchor(
    val rect: RectF = RectF(),
    val hasCaret: Boolean = false,
    val isExactCaret: Boolean = false,
    val containerBounds: Rect? = null
)

/**
 * Listen-only Android AccessibilityService driving WPMPill across every app.
 * - Zero keylogging: inspects only text deltas / delimiter category / line offsets; never stores text.
 * - 3-Layer Live Caret Tracking:
 *   1. Exact OS character bounding box via AccessibilityNodeInfo.refreshWithExtraData
 *      (EXTRA_DATA_TEXT_CHARACTER_LOCATION_KEY, API 26+) -> pixel-exact caret X/Y in EditText,
 *      WhatsApp, Notes, Keep, Messages, Telegram, Gmail, Compose, etc.
 *   2. Smart proportional caret estimation inside getBoundsInScreen() for custom WebViews
 *      that do not expose character locations.
 *   3. Clean focused-box fallback.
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
    private var latestAnchor = CaretAnchor()
    private var focusedIsPassword = false

    private val settingsListener: () -> Unit = {
        if (::settings.isInitialized && settings.paused) {
            tracker.reset()
            overlay.hideImmediately()
            stopFrameLoop()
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
                caretAnchor = latestAnchor,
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
                latestAnchor = CaretAnchor()
            }

            AccessibilityEvent.TYPE_VIEW_FOCUSED,
            AccessibilityEvent.TYPE_VIEW_TEXT_SELECTION_CHANGED -> {
                val caretHint = if (event.toIndex >= 0) event.toIndex else -1
                val textHint = event.text?.firstOrNull()
                updateCaretFromNode(event.source, event.isPassword, caretHint, textHint)
            }

            AccessibilityEvent.TYPE_VIEW_TEXT_CHANGED -> {
                if (settings.paused) return
                val added = event.addedCount
                val removed = event.removedCount
                val fullText = event.text?.firstOrNull()
                val caretHint = when {
                    event.fromIndex >= 0 && added >= 0 -> event.fromIndex + added
                    fullText != null -> fullText.length
                    else -> -1
                }

                updateCaretFromNode(event.source, event.isPassword, caretHint, fullText)
                if (settings.hideInPasswordFields && focusedIsPassword) {
                    overlay.hideImmediately()
                    return
                }

                var lastChar: Char? = null
                if (added > 0 && fullText != null && fullText.isNotEmpty()) {
                    val idx = (event.fromIndex + added - 1).coerceIn(0, fullText.length - 1)
                    lastChar = fullText[idx]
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

    private fun updateCaretFromNode(
        source: AccessibilityNodeInfo?,
        eventIsPassword: Boolean,
        caretHint: Int,
        eventText: CharSequence?
    ) {
        if (eventIsPassword) {
            focusedIsPassword = true
            return
        }
        val node = source ?: try {
            findFocus(AccessibilityNodeInfo.FOCUS_INPUT)
        } catch (_: Throwable) {
            null
        } ?: return
        focusedIsPassword = node.isPassword || isPasswordInputType(node.inputType)
        if (focusedIsPassword) return

        val box = Rect()
        node.getBoundsInScreen(box)
        val hasBox = !box.isEmpty && box.width() >= 20 && box.height() >= 14

        // Resolve best known caret index inside the focused text control
        val selEnd = node.textSelectionEnd
        val nodeTextLen = node.text?.length ?: eventText?.length ?: 0
        val caretIndex = when {
            selEnd >= 0 -> selEnd
            caretHint >= 0 -> caretHint
            else -> nodeTextLen
        }.coerceIn(0, max(0, max(nodeTextLen, caretHint)))

        // Layer 1: Exact character screen bounds via Android API 26+ refreshWithExtraData
        val exactRect = queryExactCaretRect(node, caretIndex)
            ?: if (caretIndex > 1) queryExactCaretRect(node, caretIndex - 1) else null

        if (exactRect != null) {
            latestAnchor = CaretAnchor(
                rect = exactRect,
                hasCaret = true,
                isExactCaret = true,
                containerBounds = if (hasBox) box else null
            )
            return
        }

        // Layer 2: Smart line-wrap caret estimation inside input box (for WebViews / custom views)
        if (hasBox) {
            val textForLayout = node.text ?: eventText
            val estRect = estimateCaretInsideBox(box, textForLayout, caretIndex)
            if (estRect != null) {
                latestAnchor = CaretAnchor(
                    rect = estRect,
                    hasCaret = true,
                    isExactCaret = true,
                    containerBounds = box
                )
            } else {
                // Layer 3: Focused input box fallback
                latestAnchor = CaretAnchor(
                    rect = RectF(box),
                    hasCaret = true,
                    isExactCaret = false,
                    containerBounds = box
                )
            }
        }
    }

    /**
     * Queries exact screen coordinates of the character immediately before the typing caret
     * using Android's native EXTRA_DATA_TEXT_CHARACTER_LOCATION_KEY (API 26+).
     */
    private fun queryExactCaretRect(node: AccessibilityNodeInfo, caretIndex: Int): RectF? {
        val targetIdx = if (caretIndex > 0) caretIndex - 1 else 0
        val useRightEdge = caretIndex > 0

        val args = Bundle().apply {
            putInt(AccessibilityNodeInfo.EXTRA_DATA_TEXT_CHARACTER_LOCATION_ARG_START_INDEX, targetIdx)
            putInt(AccessibilityNodeInfo.EXTRA_DATA_TEXT_CHARACTER_LOCATION_ARG_LENGTH, 1)
        }

        val ok = try {
            node.refreshWithExtraData(AccessibilityNodeInfo.EXTRA_DATA_TEXT_CHARACTER_LOCATION_KEY, args)
        } catch (_: Throwable) {
            false
        }
        if (!ok) return null

        val rects: Array<RectF>? = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                node.extras.getParcelableArray(
                    AccessibilityNodeInfo.EXTRA_DATA_TEXT_CHARACTER_LOCATION_KEY,
                    RectF::class.java
                )
            } else {
                @Suppress("DEPRECATION")
                val raw = node.extras.getParcelableArray(AccessibilityNodeInfo.EXTRA_DATA_TEXT_CHARACTER_LOCATION_KEY)
                raw?.mapNotNull { it as? RectF }?.toTypedArray()
            }
        } catch (_: Throwable) {
            null
        }

        val charRect = rects?.firstOrNull() ?: return null
        if (charRect.height() < 6f || charRect.height() > 340f) return null
        if (charRect.left == 0f && charRect.top == 0f && charRect.right == 0f && charRect.bottom == 0f) return null
        if (charRect.left < -500f || charRect.top < -500f || charRect.right > 8000f || charRect.bottom > 8000f) return null

        val caretX = if (useRightEdge) charRect.right else charRect.left
        return RectF(caretX, charRect.top, caretX + 2f, charRect.bottom)
    }

    /**
     * Estimates moving caret position inside custom views/WebViews that omit character-location extra data.
     * Inspects only character counts & newline count up to caretIndex (never stores or logs text).
     */
    private fun estimateCaretInsideBox(box: Rect, text: CharSequence?, caretIndex: Int): RectF? {
        val d = resources.displayMetrics.density
        val padX = 14f * d
        val padY = 10f * d
        val usableW = max(40f * d, box.width() - padX * 2f)
        val charAdvance = 8.4f * d
        val charsPerVisualLine = max(8, (usableW / charAdvance).toInt())

        var explicitLines = 0
        var colInLine = caretIndex
        if (text != null && text.isNotEmpty()) {
            val end = caretIndex.coerceIn(0, text.length)
            var lastNl = -1
            for (i in 0 until end) {
                if (text[i] == '\n') {
                    explicitLines++
                    lastNl = i
                }
            }
            colInLine = end - lastNl - 1
        }

        val wrappedLines = colInLine / charsPerVisualLine
        val visualCol = colInLine % charsPerVisualLine
        val estX = (box.left + padX + visualCol * charAdvance)
            .coerceIn(box.left + padX, max(box.left + padX, box.right - padX))

        val lineH = 22f * d
        val estTop: Float
        val estBottom: Float
        if (box.height() <= 68f * d) {
            val cy = (box.top + box.bottom) * 0.5f
            estTop = cy - 10f * d
            estBottom = cy + 10f * d
        } else {
            val totalLine = explicitLines + wrappedLines
            val maxTop = max(box.top + padY, box.bottom - lineH - padY)
            estTop = (box.top + padY + totalLine * lineH).coerceIn(box.top + padY, maxTop)
            estBottom = estTop + lineH
        }
        return RectF(estX, estTop, estX + 2f, estBottom)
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
