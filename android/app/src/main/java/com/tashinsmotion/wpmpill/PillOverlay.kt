package com.tashinsmotion.wpmpill

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.RectF
import android.os.Build
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Click-through, focus-safe floating Android TYPE_APPLICATION_OVERLAY showing only the live WPM pill.
 * Features:
 * - Smart mobile placement: Beside input box / Above keyboard / Free drag
 * - 120Hz critically damped 2D spring following + smooth fade + >100 WPM shake
 * - Native Android 12+ blurBehindRadius live frosted glassmorphism
 * - O(1) WindowManager IPC elision (zero updateViewLayout calls while stationary)
 * - Optional interactive drag calibration mode for Free Drag placement
 */
class PillOverlay(private val context: Context) {
    private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val density = context.resources.displayMetrics.density

    private val view = PillOverlayView(context)
    private val layoutParams = WindowManager.LayoutParams(
        WindowManager.LayoutParams.WRAP_CONTENT,
        WindowManager.LayoutParams.WRAP_CONTENT,
        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
        BASE_FLAGS,
        PixelFormat.TRANSLUCENT
    ).apply {
        gravity = Gravity.TOP or Gravity.START
        x = 0
        y = 0
    }

    private var attached = false
    private var hasPos = false
    private val springX = PillRenderer.SpringAxis()
    private val springY = PillRenderer.SpringAxis()
    private var opacity = 0.0
    private var shakeEnvelope = 0.0

    private var renderedWpm = -1
    private var renderedVisualVersion = -1
    private var currentMetrics = PillMetrics(80, 48, 12, 0f, 0f)

    // Dirty-diff WindowManager elision state
    private var lastPushedX = Int.MIN_VALUE
    private var lastPushedY = Int.MIN_VALUE
    private var lastPushedW = -1
    private var lastPushedH = -1
    private var lastPushedAlpha = -1f
    private var lastBlurRadius = -1

    // Interactive free-drag calibration mode
    @Volatile var isDragCalibrationActive = false
        private set
    private var dragStartRawX = 0f
    private var dragStartRawY = 0f
    private var dragStartWinX = 0
    private var dragStartWinY = 0

    val isAnimatingOrVisible: Boolean
        get() = attached || opacity > 0.005 || isDragCalibrationActive

    companion object {
        private const val BASE_FLAGS =
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS

        private const val DRAG_FLAGS =
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
    }

    init {
        setupDragTouchListener()
    }

    fun canDrawOverlay(): Boolean = Settings.canDrawOverlays(context)

    fun hideImmediately() {
        isDragCalibrationActive = false
        detachIfNeeded()
        hasPos = false
        springX.vel = 0.0
        springY.vel = 0.0
        opacity = 0.0
        shakeEnvelope = 0.0
        lastPushedX = Int.MIN_VALUE
        lastPushedY = Int.MIN_VALUE
        lastPushedW = -1
        lastPushedH = -1
        lastPushedAlpha = -1f
    }

    /**
     * Temporarily shows a live draggable pill so the user can place it anywhere on screen
     * for Free Drag mode, saving its normalized screen fraction on release.
     */
    fun setDragCalibration(enable: Boolean, settings: AppSettings) {
        if (!canDrawOverlay()) return
        isDragCalibrationActive = enable
        if (!enable) {
            layoutParams.flags = BASE_FLAGS
            if (attached) {
                try { windowManager.updateViewLayout(view, layoutParams) } catch (_: Throwable) {}
            }
            hideImmediately()
            return
        }

        val (sw, sh) = screenSize()
        currentMetrics = PillRenderer.measureMetrics(context, 84, density, settings)
        val totalW = currentMetrics.widthPx + currentMetrics.shadowPadPx * 2
        val totalH = currentMetrics.heightPx + currentMetrics.shadowPadPx * 2

        val px = (settings.freeXFraction * (sw - currentMetrics.widthPx)).roundToInt()
            .coerceIn(0, max(0, sw - currentMetrics.widthPx))
        val py = (settings.freeYFraction * (sh - currentMetrics.heightPx)).roundToInt()
            .coerceIn(0, max(0, sh - currentMetrics.heightPx))

        view.bind(84, currentMetrics, settings)
        layoutParams.flags = DRAG_FLAGS
        layoutParams.width = totalW
        layoutParams.height = totalH
        layoutParams.x = px - currentMetrics.shadowPadPx
        layoutParams.y = py - currentMetrics.shadowPadPx
        applyBlurParam(settings)
        view.alpha = (settings.opacityPercent / 100f).coerceIn(0.25f, 1f)

        attachOrUpdate()
    }

    fun updateState(
        visibleTarget: Boolean,
        wpm: Int,
        isActivelyTyping: Boolean,
        caretAnchor: CaretAnchor,
        settings: AppSettings,
        dtSeconds: Double
    ) {
        if (isDragCalibrationActive) return
        if (!canDrawOverlay()) {
            if (attached) hideImmediately()
            return
        }

        val maxOpacity = (settings.opacityPercent / 100.0).coerceIn(0.25, 1.0)
        val targetOpacity = if (visibleTarget && wpm > 0) maxOpacity else 0.0

        val fadeOutDur = max(0.08, settings.fadeOutSeconds)
        val fadeRate = if (targetOpacity > opacity) 16.0 else (3.4 / fadeOutDur)
        opacity += (targetOpacity - opacity) * (1.0 - exp(-dtSeconds * fadeRate))
        if (abs(opacity - targetOpacity) < 0.006) opacity = targetOpacity

        if (opacity <= 0.005) {
            if (attached) hideImmediately()
            return
        }

        val displayNum = if (wpm > 0) wpm else max(1, renderedWpm)
        if (renderedWpm != displayNum || renderedVisualVersion != settings.visualVersion) {
            currentMetrics = PillRenderer.measureMetrics(context, displayNum, density, settings)
            view.bind(displayNum, currentMetrics, settings)
            renderedWpm = displayNum
            renderedVisualVersion = settings.visualVersion
        }

        val (targetX, targetY) = computeTargetTopLeft(caretAnchor, settings)
        if (!hasPos || settings.followSmoothness <= 1) {
            springX.pos = targetX.toDouble()
            springY.pos = targetY.toDouble()
            springX.vel = 0.0
            springY.vel = 0.0
            hasPos = true
        } else {
            val dx = targetX - springX.pos
            val dy = targetY - springY.pos
            val jumpLimit = 260.0 * density
            if (dx * dx + dy * dy > jumpLimit * jumpLimit) {
                springX.pos = targetX.toDouble()
                springY.pos = targetY.toDouble()
                springX.vel = 0.0
                springY.vel = 0.0
            } else {
                val omega = 44.0 - (settings.followSmoothness / 100.0) * 32.0
                springX.step(targetX.toDouble(), omega, dtSeconds)
                springY.step(targetY.toDouble(), omega, dtSeconds)
            }
        }

        // High-speed overdrive shake (> threshold WPM)
        val targetShake = PillRenderer.computeTargetShakeStrength(wpm, isActivelyTyping && visibleTarget, settings)
        val shakeRate = if (targetShake > shakeEnvelope) 15.0 else 10.0
        shakeEnvelope += (targetShake - shakeEnvelope) * (1.0 - exp(-dtSeconds * shakeRate))
        if (shakeEnvelope < 0.005 && targetShake == 0.0) shakeEnvelope = 0.0

        var shakeDx = 0.0
        var shakeDy = 0.0
        if (shakeEnvelope > 0.005) {
            val (sdx, sdy) = PillRenderer.computeShakeOffset(
                WpmTracker.nowSeconds(),
                shakeEnvelope,
                density,
                settings.shakeIntensityPercent
            )
            shakeDx = sdx
            shakeDy = sdy
        }

        val pad = currentMetrics.shadowPadPx
        val winX = (springX.pos + shakeDx).roundToInt() - pad
        val winY = (springY.pos + shakeDy).roundToInt() - pad
        val winW = currentMetrics.widthPx + pad * 2
        val winH = currentMetrics.heightPx + pad * 2
        val alphaF = opacity.toFloat().coerceIn(0f, 1f)

        if (abs(alphaF - lastPushedAlpha) > 0.004f) {
            view.alpha = alphaF
            lastPushedAlpha = alphaF
        }

        val blurChanged = applyBlurParam(settings)
        val geomChanged = (winX != lastPushedX || winY != lastPushedY || winW != lastPushedW || winH != lastPushedH)
        if (!attached || geomChanged || blurChanged) {
            layoutParams.flags = BASE_FLAGS
            if (settings.glassEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                layoutParams.flags = layoutParams.flags or WindowManager.LayoutParams.FLAG_BLUR_BEHIND
            }
            layoutParams.x = winX
            layoutParams.y = winY
            layoutParams.width = winW
            layoutParams.height = winH
            attachOrUpdate()
            lastPushedX = winX
            lastPushedY = winY
            lastPushedW = winW
            lastPushedH = winH
        }
    }

    private fun applyBlurParam(settings: AppSettings): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
        val desired = if (settings.glassEnabled) (settings.glassBlurRadius * density).roundToInt().coerceIn(4, 64) else 0
        if (desired == lastBlurRadius) return false
        lastBlurRadius = desired
        layoutParams.blurBehindRadius = desired
        return true
    }

    private fun computeTargetTopLeft(caretAnchor: CaretAnchor, settings: AppSettings): Pair<Int, Int> {
        val (sw, sh) = screenSize()
        val pw = currentMetrics.widthPx
        val ph = currentMetrics.heightPx
        val ox = (settings.offsetXDp * density).roundToInt()
        val oy = (settings.offsetYDp * density).roundToInt()
        val margin = (8f * density).roundToInt()
        val topSafe = (32f * density).roundToInt()
        val kbCeiling = (sh * 0.56f).roundToInt()
        val container = caretAnchor.containerBounds

        var x: Int
        var y: Int

        when (settings.placementMode) {
            PlacementMode.FREE_DRAG -> {
                x = (settings.freeXFraction * (sw - pw)).roundToInt() + ox
                y = (settings.freeYFraction * (sh - ph)).roundToInt() + oy
            }

            PlacementMode.ABOVE_KEYBOARD -> {
                val baseY = when {
                    container != null && !container.isEmpty && container.top in topSafe..(sh * 0.80f).roundToInt() ->
                        container.top - ph - (10f * density).roundToInt()
                    caretAnchor.hasCaret && caretAnchor.rect.top > topSafe ->
                        caretAnchor.rect.top.roundToInt() - ph - (12f * density).roundToInt()
                    else ->
                        kbCeiling - ph - (12f * density).roundToInt()
                }
                y = baseY + oy
                x = when (settings.anchor) {
                    PillAnchor.LEFT -> margin + ox
                    PillAnchor.CENTER, PillAnchor.ABOVE -> (sw - pw) / 2 + ox
                    PillAnchor.RIGHT, PillAnchor.ABOVE_RIGHT -> sw - pw - margin - ox
                }
            }

            PlacementMode.BESIDE_INPUT -> {
                if (caretAnchor.hasCaret && caretAnchor.isExactCaret) {
                    // Live character-by-character caret tracking!
                    val c = caretAnchor.rect
                    val cx = c.centerX().roundToInt()
                    val cy = c.centerY().roundToInt()
                    val liftGap = (6f * density).roundToInt()

                    when (settings.anchor) {
                        PillAnchor.ABOVE_RIGHT -> {
                            x = c.right.roundToInt() + ox
                            y = c.top.roundToInt() - ph - liftGap + oy
                        }
                        PillAnchor.ABOVE -> {
                            x = cx - pw / 2 + ox
                            y = c.top.roundToInt() - ph - liftGap + oy
                        }
                        PillAnchor.LEFT -> {
                            x = c.left.roundToInt() - pw - ox
                            y = cy - ph / 2 + oy
                            // If caret is near left edge, smoothly lift above caret
                            if (x < margin) {
                                x = max(margin, c.left.roundToInt())
                                y = c.top.roundToInt() - ph - liftGap + oy
                            }
                        }
                        PillAnchor.CENTER -> {
                            x = (sw - pw) / 2 + ox
                            y = c.top.roundToInt() - ph - liftGap + oy
                        }
                        PillAnchor.RIGHT -> {
                            x = c.right.roundToInt() + ox
                            y = cy - ph / 2 + oy
                            // Near right edge of phone screen: lift cleanly above the caret instead of clipping or jumping far left
                            if (x + pw > sw - margin) {
                                x = min(c.right.roundToInt() - pw / 2, sw - pw - margin)
                                y = c.top.roundToInt() - ph - liftGap + oy
                            }
                        }
                    }
                } else if (container != null && !container.isEmpty) {
                    // Fallback when focused app provides only box bounds
                    val boxRight = min(container.right, sw - margin)
                    val boxTop = container.top
                    x = when (settings.anchor) {
                        PillAnchor.LEFT -> container.left + (8f * density).roundToInt() + ox
                        PillAnchor.ABOVE, PillAnchor.CENTER -> (container.left + container.right - pw) / 2 + ox
                        else -> boxRight - pw - (6f * density).roundToInt()
                    }
                    y = boxTop - ph - (8f * density).roundToInt() + oy
                } else {
                    x = sw - pw - margin - max(0, ox)
                    y = kbCeiling - ph - (12f * density).roundToInt() + oy
                }
            }
        }

        x = x.coerceIn(margin, max(margin, sw - pw - margin))
        y = y.coerceIn(topSafe, max(topSafe, sh - ph - margin))
        return Pair(x, y)
    }

    private fun screenSize(): Pair<Int, Int> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val b = windowManager.currentWindowMetrics.bounds
            Pair(b.width(), b.height())
        } else {
            val dm = context.resources.displayMetrics
            Pair(dm.widthPixels, dm.heightPixels)
        }
    }

    private fun attachOrUpdate() {
        try {
            if (!attached) {
                windowManager.addView(view, layoutParams)
                attached = true
            } else {
                windowManager.updateViewLayout(view, layoutParams)
            }
        } catch (_: Throwable) {
            attached = false
        }
    }

    private fun detachIfNeeded() {
        if (!attached) return
        try {
            windowManager.removeViewImmediate(view)
        } catch (_: Throwable) {
            try { windowManager.removeView(view) } catch (_: Throwable) {}
        }
        attached = false
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun setupDragTouchListener() {
        view.setOnTouchListener { _, event ->
            if (!isDragCalibrationActive) return@setOnTouchListener false
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    dragStartRawX = event.rawX
                    dragStartRawY = event.rawY
                    dragStartWinX = layoutParams.x
                    dragStartWinY = layoutParams.y
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val (sw, sh) = screenSize()
                    val pad = currentMetrics.shadowPadPx
                    val nx = (dragStartWinX + (event.rawX - dragStartRawX)).roundToInt()
                        .coerceIn(-pad, sw - currentMetrics.widthPx - pad)
                    val ny = (dragStartWinY + (event.rawY - dragStartRawY)).roundToInt()
                        .coerceIn(-pad, sh - currentMetrics.heightPx - pad)
                    layoutParams.x = nx
                    layoutParams.y = ny
                    try { windowManager.updateViewLayout(view, layoutParams) } catch (_: Throwable) {}
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    val (sw, sh) = screenSize()
                    val pad = currentMetrics.shadowPadPx
                    val settings = SettingsStore.get(context)
                    settings.freeXFraction = ((layoutParams.x + pad).toFloat() / max(1, sw - currentMetrics.widthPx)).coerceIn(0.02f, 0.98f)
                    settings.freeYFraction = ((layoutParams.y + pad).toFloat() / max(1, sh - currentMetrics.heightPx)).coerceIn(0.05f, 0.90f)
                    SettingsStore.saveAndNotify(context, settings)
                    true
                }
                else -> false
            }
        }
    }

    private class PillOverlayView(context: Context) : View(context) {
        private val density = context.resources.displayMetrics.density
        private var wpm: Int = 84
        private var metrics: PillMetrics = PillMetrics(80, 48, 12, 0f, 0f)
        private var settings: AppSettings? = null
        private val pillRect = RectF()

        fun bind(wpm: Int, metrics: PillMetrics, settings: AppSettings) {
            this.wpm = wpm
            this.metrics = metrics
            this.settings = settings
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            val s = settings ?: return
            val pad = metrics.shadowPadPx.toFloat()
            pillRect.set(pad, pad, pad + metrics.widthPx, pad + metrics.heightPx)
            PillRenderer.drawPill(
                context = context,
                canvas = canvas,
                pillRect = pillRect,
                wpm = wpm,
                metrics = metrics,
                density = density,
                settings = s,
                frostedStageBackdrop = null,
                liveWindowBlurBehind = s.glassEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
            )
        }
    }
}
