package com.tashinsmotion.wpmpill

import android.accessibilityservice.AccessibilityService
import android.graphics.Rect
import android.graphics.RectF
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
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
 * - Non-blocking Caret Worker Thread (10ms layout settle coalescing, matching Windows CaretTracker):
 *   Never runs synchronous Binder IPC on the Main / Choreographer VSync thread!
 * - Anti-jitter Layer 1 lock-in: once exact character bounds (EXTRA_DATA_TEXT_CHARACTER_LOCATION_KEY)
 *   succeed in an app, transient misses never bounce back to Layer 2 estimation.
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

    private var caretThread: HandlerThread? = null
    private var caretHandler: Handler? = null

    private var frameLoopRunning = false
    private var lastFrameNanos = 0L

    @Volatile private var latestAnchor = CaretAnchor()
    @Volatile private var focusedIsPassword = false

    // Anti-jitter state (thread-safe handoff between Main event thread and caretThread)
    private var lastLayer1TimeSec = -100.0
    private var lastTypingPackage: String? = null
    @Volatile private var pendingCaretHint = -1
    @Volatile private var pendingCharCountHint = 0
    @Volatile private var pendingLineIndexHint = 0
    @Volatile private var pendingColInLineHint = 0
    @Volatile private var caretRefreshScheduled = false
    @Volatile private var caretPollDirty = false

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

    private val backgroundCaretPoll = object : Runnable {
        override fun run() {
            caretPollDirty = false
            pollFocusedCaretOnWorker()
            if (caretPollDirty) {
                caretPollDirty = false
                caretHandler?.postDelayed(this, 10L)
            } else {
                caretRefreshScheduled = false
            }
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        settings = SettingsStore.get(this)
        tracker = WpmTracker(settings)
        overlay = PillOverlay(this)

        val ht = HandlerThread("WPMPill-CaretWorker", android.os.Process.THREAD_PRIORITY_DISPLAY)
        ht.start()
        caretThread = ht
        caretHandler = Handler(ht.looper)

        tracker.onTypingActivity = { wakeFrameLoop() }
        tracker.onCountChar = { n -> DailyStatsStore.recordChar(this, n) }
        tracker.onCountWord = { n -> DailyStatsStore.recordWord(this, n) }
        SettingsStore.addListener(settingsListener)
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null || !::settings.isInitialized) return

        when (event.eventType) {
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> {
                val pkg = event.packageName?.toString()
                val cls = event.className?.toString() ?: ""
                // CRITICAL: Never reset/hide on our own PillOverlay window, soft keyboards,
                // system UI, or transient popups/autocomplete dropdowns inside the active app!
                if (pkg.isNullOrEmpty() ||
                    pkg == packageName ||
                    pkg == "com.android.systemui" ||
                    pkg == "android" ||
                    isKeyboardOrTransientWindow(pkg, cls)
                ) {
                    return
                }
                if (lastTypingPackage != null && pkg != lastTypingPackage) {
                    lastTypingPackage = null
                    focusedIsPassword = false
                    latestAnchor = CaretAnchor()
                    lastLayer1TimeSec = -100.0
                    tracker.reset()
                    overlay.hideImmediately()
                    stopFrameLoop()
                }
            }

            AccessibilityEvent.TYPE_VIEW_FOCUSED,
            AccessibilityEvent.TYPE_VIEW_TEXT_SELECTION_CHANGED -> {
                if (event.isPassword) {
                    focusedIsPassword = true
                    overlay.hideImmediately()
                    return
                }
                val caretHint = if (event.toIndex >= 0) event.toIndex else -1
                captureTextLineMetrics(event.text?.firstOrNull(), caretHint)
                scheduleCaretPoll(delayMs = 8L)
            }

            AccessibilityEvent.TYPE_VIEW_TEXT_CHANGED -> {
                if (settings.paused) return
                if (event.isPassword) {
                    focusedIsPassword = true
                    overlay.hideImmediately()
                    return
                }
                // Zero-IPC guard: ignore non-human bulk text dumps on plain read-only TextViews
                val cls = event.className?.toString() ?: ""
                val added = event.addedCount
                val removed = event.removedCount
                if (cls == "android.widget.TextView" && added > 4 && removed == 0) return

                event.packageName?.toString()?.let { pkg ->
                    if (pkg != packageName && !isKeyboardOrTransientWindow(pkg, cls)) {
                        lastTypingPackage = pkg
                    }
                }

                val fullText = event.text?.firstOrNull()
                val caretHint = when {
                    event.fromIndex >= 0 && added >= 0 -> event.fromIndex + added
                    fullText != null -> fullText.length
                    else -> -1
                }

                captureTextLineMetrics(fullText, caretHint)
                scheduleCaretPoll(delayMs = 12L)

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
        if (::tracker.isInitialized) tracker.reset()
        DailyStatsStore.flush(this)
        caretHandler?.removeCallbacksAndMessages(null)
        caretThread?.quitSafely()
        caretThread = null
        caretHandler = null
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

    /**
     * Captures only anonymous numeric line/column offsets up to caretHint (zero characters stored)
     * in O(n) microseconds on the event callback without any Binder IPC.
     */
    private fun captureTextLineMetrics(text: CharSequence?, caretHint: Int) {
        pendingCaretHint = caretHint
        if (text != null) {
            pendingCharCountHint = text.length
            val end = (if (caretHint >= 0) caretHint else text.length).coerceIn(0, text.length)
            var lines = 0
            var lastNl = -1
            for (i in 0 until end) {
                if (text[i] == '\n') {
                    lines++
                    lastNl = i
                }
            }
            pendingLineIndexHint = lines
            pendingColInLineHint = end - lastNl - 1
        }
    }

    private fun scheduleCaretPoll(delayMs: Long) {
        val h = caretHandler ?: return
        if (caretRefreshScheduled) {
            // Coalesce without cancelling -> never starves caret updates during rapid typing!
            caretPollDirty = true
            return
        }
        caretRefreshScheduled = true
        h.postDelayed(backgroundCaretPoll, delayMs)
    }

    /**
     * Runs on dedicated background HandlerThread so Binder IPC never stalls 120Hz Choreographer rendering.
     */
    private fun pollFocusedCaretOnWorker() {
        val node = try {
            findFocus(AccessibilityNodeInfo.FOCUS_INPUT)
        } catch (_: Throwable) {
            null
        } ?: return

        val isPwd = node.isPassword || isPasswordInputType(node.inputType)
        focusedIsPassword = isPwd
        if (isPwd) return

        val box = Rect()
        node.getBoundsInScreen(box)
        val hasBox = !box.isEmpty && box.width() >= 20 && box.height() >= 14

        val selEnd = node.textSelectionEnd
        val caretHint = pendingCaretHint
        val caretIndex = when {
            selEnd >= 0 -> selEnd
            caretHint >= 0 -> caretHint
            else -> pendingCharCountHint
        }.coerceAtLeast(0)

        val nowSec = WpmTracker.nowSeconds()

        // Layer 1: Exact OS character screen bounds via API 26+ EXTRA_DATA_TEXT_CHARACTER_LOCATION_KEY
        val exactRect = queryExactCaretRect(node, caretIndex)
            ?: if (caretIndex > 1) queryExactCaretRect(node, caretIndex - 1) else null

        if (exactRect != null) {
            lastLayer1TimeSec = nowSec
            latestAnchor = CaretAnchor(
                rect = exactRect,
                hasCaret = true,
                isExactCaret = true,
                containerBounds = if (hasBox) box else null
            )
            return
        }

        // Anti-jitter lock-in: if Layer 1 succeeded recently in this app, keep smooth Layer 1 coord
        // instead of bouncing to a Layer 2 estimate on a transient layout miss!
        if ((nowSec - lastLayer1TimeSec) < 1.2 && latestAnchor.hasCaret && latestAnchor.isExactCaret) {
            return
        }

        // Layer 2: Smart line-wrap caret estimation inside input box (for WebViews / custom views)
        if (hasBox) {
            val estRect = estimateCaretInsideBox(box, pendingLineIndexHint, pendingColInLineHint)
            latestAnchor = CaretAnchor(
                rect = estRect,
                hasCaret = true,
                isExactCaret = true,
                containerBounds = box
            )
        }
    }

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

    private fun estimateCaretInsideBox(box: Rect, explicitLines: Int, colInLine: Int): RectF {
        val d = resources.displayMetrics.density
        val padX = 14f * d
        val padY = 10f * d
        val usableW = max(40f * d, box.width() - padX * 2f)
        val charAdvance = 8.4f * d
        val charsPerVisualLine = max(8, (usableW / charAdvance).toInt())

        val wrappedLines = max(0, colInLine) / charsPerVisualLine
        val visualCol = max(0, colInLine) % charsPerVisualLine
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

    private fun isKeyboardOrTransientWindow(pkg: String, cls: String): Boolean {
        val p = pkg.lowercase()
        if (p.contains("inputmethod") ||
            p.contains("keyboard") ||
            p.contains("gboard") ||
            p.contains("honeyboard") ||
            p.contains("swiftkey") ||
            p.contains("ime")
        ) {
            return true
        }
        val c = cls.lowercase()
        return c.contains("popup") ||
            c.contains("toast") ||
            c.contains("autofill") ||
            c.contains("snackbar") ||
            c.contains("tooltip") ||
            c.contains("framelayout") ||
            c.contains("linearlayout")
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
        DailyStatsStore.flush(this)
    }
}
