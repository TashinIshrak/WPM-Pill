package com.tashinsmotion.wpmpill

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.PixelFormat
import android.graphics.RectF
import android.os.Build
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Ultra-smooth 120Hz GPU-accelerated floating WPM pill overlay for Android.
 *
 * WHY THIS IS SILKY SMOOTH (Zero SurfaceFlinger/Binder Lag):
 * - During live typing, mounts ONE transparent, click-through full-screen FrameLayout container
 *   and moves the hardware-layered PillOverlayView strictly via GPU `translationX` / `translationY`
 *   and `alpha` — ZERO `windowManager.updateViewLayout()` Binder IPC calls per frame!
 * - Compensates for screen cutouts / status bars via container.getLocationOnScreen() so
 *   EXTRA_DATA_TEXT_CHARACTER_LOCATION_KEY screen coords align 1:1 with the live caret.
 * - Detaches the overlay completely when faded out -> 0% idle CPU and zero overlay footprint.
 * - Uses a compact touchable window ONLY during interactive "Drag pill on screen" calibration.
 */
class PillOverlay(private val context: Context) {
    private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val density = context.resources.displayMetrics.density

    // Mode 1: GPU-animated click-through overlay (full-screen transparent host + hardware-layered pill)
    private val container = FrameLayout(context).apply {
        clipChildren = false
        clipToPadding = false
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
    }
    private val pillView = PillOverlayView(context).apply {
        setLayerType(View.LAYER_TYPE_HARDWARE, null)
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
    }
    private val containerParams = WindowManager.LayoutParams(
        WindowManager.LayoutParams.MATCH_PARENT,
        WindowManager.LayoutParams.MATCH_PARENT,
        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
        LIVE_FLAGS,
        PixelFormat.TRANSLUCENT
    ).apply {
        gravity = Gravity.TOP or Gravity.START
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
    }

    // Mode 2: Compact touchable pill window ONLY for Free Drag calibration
    private val dragView = PillOverlayView(context)
    private val dragParams = WindowManager.LayoutParams(
        WindowManager.LayoutParams.WRAP_CONTENT,
        WindowManager.LayoutParams.WRAP_CONTENT,
        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
        DRAG_FLAGS,
        PixelFormat.TRANSLUCENT
    ).apply {
        gravity = Gravity.TOP or Gravity.START
    }

    private var liveAttached = false
    private var dragAttached = false
    private val containerOrigin = IntArray(2)
    private var hasPos = false
    private val springX = PillRenderer.SpringAxis()
    private val springY = PillRenderer.SpringAxis()
    private var opacity = 0.0
    private var shakeEnvelope = 0.0

    private var renderedWpm = -1
    private var renderedVisualVersion = -1
    private var currentMetrics = PillMetrics(80, 48, 12, 0f, 0f)
    private var lastPillW = -1
    private var lastPillH = -1

    @Volatile var isDragCalibrationActive = false
        private set
    private var dragStartRawX = 0f
    private var dragStartRawY = 0f
    private var dragStartWinX = 0
    private var dragStartWinY = 0

    val isAnimatingOrVisible: Boolean
        get() = liveAttached || opacity > 0.005 || isDragCalibrationActive

    companion object {
        private const val LIVE_FLAGS =
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS or
                WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED

        private const val DRAG_FLAGS =
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
    }

    init {
        container.addView(pillView, FrameLayout.LayoutParams(1, 1, Gravity.TOP or Gravity.START))
        container.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            container.getLocationOnScreen(containerOrigin)
        }
        setupDragTouchListener()
    }

    fun canDrawOverlay(): Boolean = Settings.canDrawOverlays(context)

    fun hideImmediately() {
        isDragCalibrationActive = false
        detachLive()
        detachDrag()
        hasPos = false
        springX.vel = 0.0
        springY.vel = 0.0
        opacity = 0.0
        shakeEnvelope = 0.0
    }

    fun setDragCalibration(enable: Boolean, settings: AppSettings) {
        if (!canDrawOverlay()) return
        isDragCalibrationActive = enable
        detachLive()
        if (!enable) {
            detachDrag()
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

        dragView.bind(84, currentMetrics, settings)
        dragView.alpha = (settings.opacityPercent / 100f).coerceIn(0.25f, 1f)
        dragParams.width = totalW
        dragParams.height = totalH
        dragParams.x = px - currentMetrics.shadowPadPx
        dragParams.y = py - currentMetrics.shadowPadPx
        attachOrUpdateDrag()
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
            if (liveAttached) hideImmediately()
            return
        }

        val maxOpacity = (settings.opacityPercent / 100.0).coerceIn(0.25, 1.0)
        val targetOpacity = if (visibleTarget && wpm > 0) maxOpacity else 0.0

        val fadeOutDur = max(0.08, settings.fadeOutSeconds)
        val fadeRate = if (targetOpacity > opacity) 18.0 else (3.6 / fadeOutDur)
        opacity += (targetOpacity - opacity) * (1.0 - exp(-dtSeconds * fadeRate))
        if (abs(opacity - targetOpacity) < 0.006) opacity = targetOpacity

        if (opacity <= 0.005) {
            if (liveAttached) hideImmediately()
            return
        }

        // Attach transparent full-screen GPU host ONCE when becoming visible
        if (!liveAttached) {
            attachLive()
        }

        // Update pill bitmap/size ONLY when WPM digits or style actually changed
        val displayNum = if (wpm > 0) wpm else max(1, renderedWpm)
        if (renderedWpm != displayNum || renderedVisualVersion != settings.visualVersion) {
            currentMetrics = PillRenderer.measureMetrics(context, displayNum, density, settings)
            val totalW = currentMetrics.widthPx + currentMetrics.shadowPadPx * 2
            val totalH = currentMetrics.heightPx + currentMetrics.shadowPadPx * 2
            if (totalW != lastPillW || totalH != lastPillH) {
                val lp = pillView.layoutParams as FrameLayout.LayoutParams
                lp.width = totalW
                lp.height = totalH
                pillView.layoutParams = lp
                lastPillW = totalW
                lastPillH = totalH
            }
            pillView.bind(displayNum, currentMetrics, settings)
            renderedWpm = displayNum
            renderedVisualVersion = settings.visualVersion
        }

        // Critically damped 2D spring in exact screen pixels (snappy & silky on mobile screens)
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
            val jumpLimit = 280.0 * density
            if (dx * dx + dy * dy > jumpLimit * jumpLimit) {
                springX.pos = targetX.toDouble()
                springY.pos = targetY.toDouble()
                springX.vel = 0.0
                springY.vel = 0.0
            } else {
                // Tuned mobile omega (48 snappy .. 20 silky) -> glued tightly to caret with zero sluggish drift
                val omega = 48.0 - (settings.followSmoothness / 100.0) * 28.0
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

        // Pure GPU RenderNode transforms: ZERO WindowManager Binder IPC, ZERO relayout, TRUE 120 FPS!
        val pad = currentMetrics.shadowPadPx
        val tx = (springX.pos + shakeDx - pad - containerOrigin[0]).toFloat()
        val ty = (springY.pos + shakeDy - pad - containerOrigin[1]).toFloat()
        pillView.translationX = tx
        pillView.translationY = ty
        pillView.alpha = opacity.toFloat().coerceIn(0f, 1f)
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
        val containerBox = caretAnchor.containerBounds

        var x: Int
        var y: Int

        when (settings.placementMode) {
            PlacementMode.FREE_DRAG -> {
                x = (settings.freeXFraction * (sw - pw)).roundToInt() + ox
                y = (settings.freeYFraction * (sh - ph)).roundToInt() + oy
            }

            PlacementMode.ABOVE_KEYBOARD -> {
                val baseY = when {
                    containerBox != null && !containerBox.isEmpty && containerBox.top in topSafe..(sh * 0.80f).roundToInt() ->
                        containerBox.top - ph - (10f * density).roundToInt()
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
                            if (x + pw > sw - margin) {
                                x = min(c.right.roundToInt() - pw / 2, sw - pw - margin)
                                y = c.top.roundToInt() - ph - liftGap + oy
                            }
                        }
                    }
                } else if (containerBox != null && !containerBox.isEmpty) {
                    val boxRight = min(containerBox.right, sw - margin)
                    val boxTop = containerBox.top
                    x = when (settings.anchor) {
                        PillAnchor.LEFT -> containerBox.left + (8f * density).roundToInt() + ox
                        PillAnchor.ABOVE, PillAnchor.CENTER -> (containerBox.left + containerBox.right - pw) / 2 + ox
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

    private fun attachLive() {
        if (liveAttached) return
        try {
            windowManager.addView(container, containerParams)
            liveAttached = true
            container.getLocationOnScreen(containerOrigin)
        } catch (_: Throwable) {
            liveAttached = false
        }
    }

    private fun detachLive() {
        if (!liveAttached) return
        try {
            windowManager.removeViewImmediate(container)
        } catch (_: Throwable) {
            try { windowManager.removeView(container) } catch (_: Throwable) {}
        }
        liveAttached = false
    }

    private fun attachOrUpdateDrag() {
        try {
            if (!dragAttached) {
                windowManager.addView(dragView, dragParams)
                dragAttached = true
            } else {
                windowManager.updateViewLayout(dragView, dragParams)
            }
        } catch (_: Throwable) {
            dragAttached = false
        }
    }

    private fun detachDrag() {
        if (!dragAttached) return
        try {
            windowManager.removeViewImmediate(dragView)
        } catch (_: Throwable) {
            try { windowManager.removeView(dragView) } catch (_: Throwable) {}
        }
        dragAttached = false
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun setupDragTouchListener() {
        dragView.setOnTouchListener { _, event ->
            if (!isDragCalibrationActive) return@setOnTouchListener false
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    dragStartRawX = event.rawX
                    dragStartRawY = event.rawY
                    dragStartWinX = dragParams.x
                    dragStartWinY = dragParams.y
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val (sw, sh) = screenSize()
                    val pad = currentMetrics.shadowPadPx
                    val nx = (dragStartWinX + (event.rawX - dragStartRawX)).roundToInt()
                        .coerceIn(-pad, sw - currentMetrics.widthPx - pad)
                    val ny = (dragStartWinY + (event.rawY - dragStartRawY)).roundToInt()
                        .coerceIn(-pad, sh - currentMetrics.heightPx - pad)
                    dragParams.x = nx
                    dragParams.y = ny
                    try { windowManager.updateViewLayout(dragView, dragParams) } catch (_: Throwable) {}
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    val (sw, sh) = screenSize()
                    val pad = currentMetrics.shadowPadPx
                    val settings = SettingsStore.get(context)
                    settings.freeXFraction = ((dragParams.x + pad).toFloat() / max(1, sw - currentMetrics.widthPx)).coerceIn(0.02f, 0.98f)
                    settings.freeYFraction = ((dragParams.y + pad).toFloat() / max(1, sh - currentMetrics.heightPx)).coerceIn(0.05f, 0.90f)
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
                liveWindowBlurBehind = false
            )
        }
    }
}
