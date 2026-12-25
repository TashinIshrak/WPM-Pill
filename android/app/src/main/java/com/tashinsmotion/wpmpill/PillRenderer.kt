package com.tashinsmotion.wpmpill

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

data class PillMetrics(
    val widthPx: Int,
    val heightPx: Int,
    val shadowPadPx: Int,
    val inkCenterX: Float,
    val inkCenterY: Float
)

/**
 * Single-source-of-truth Android Canvas renderer shared by the live floating PillOverlay
 * and the Settings LiveStageView.
 * Features O(1) bounded ink-bounds centering cache, fast 3-pass separable box blur for
 * frosted glass preview, analytical critically damped 2D spring, and >100 WPM shake math.
 */
object PillRenderer {
    private data class RefY(val inkHeight: Float, val centerY: Float)
    private data class InkBox(val inkWidth: Float, val inkHeight: Float, val centerX: Float, val centerY: Float)

    private val cacheLock = Any()
    private val refYCache = HashMap<String, RefY>(16)
    private val inkCache = HashMap<String, InkBox>(64)

    // Reusable scratch paints/rects for zero-alloc rendering
    private val measurePaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val tempBounds = Rect()
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        isSubpixelText = true
        textAlign = Paint.Align.LEFT
    }
    private val shadowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val bitmapPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val clipPath = Path()
    private val scratchRect = RectF()
    private val innerRect = RectF()

    fun measureMetrics(context: Context, wpm: Int, density: Float, settings: AppSettings): PillMetrics {
        val text = wpm.toString()
        val fontPx = settings.fontSizeSp * density
        val refKey = "${settings.fontFamily}|${(fontPx * 10f).roundToInt()}|${settings.fontBold}"
        val inkKey = "$refKey|$text"

        val ink: InkBox = synchronized(cacheLock) {
            inkCache[inkKey]
        } ?: run {
            val tf = FontLibrary.getTypeface(context, settings.fontFamily, settings.fontBold)
            synchronized(cacheLock) {
                measurePaint.typeface = tf
                measurePaint.textSize = fontPx

                val refY = refYCache[refKey] ?: run {
                    measurePaint.getTextBounds("08", 0, 2, tempBounds)
                    val computed = RefY(
                        inkHeight = max(1f, tempBounds.height().toFloat()),
                        centerY = (tempBounds.top + tempBounds.bottom) * 0.5f
                    )
                    if (refYCache.size >= 32) refYCache.clear()
                    refYCache[refKey] = computed
                    computed
                }

                measurePaint.getTextBounds(text, 0, text.length, tempBounds)
                val computed = InkBox(
                    inkWidth = max(1f, tempBounds.width().toFloat()),
                    inkHeight = refY.inkHeight,
                    centerX = (tempBounds.left + tempBounds.right) * 0.5f,
                    centerY = refY.centerY
                )
                if (inkCache.size >= 256) inkCache.clear()
                inkCache[inkKey] = computed
                computed
            }
        }

        val padX = settings.horizontalPaddingDp * density
        val padY = settings.verticalPaddingDp * density
        val minW = settings.minWidthDp * density
        val minH = settings.pillHeightDp * density
        val pillW = ceil(max(minW, ink.inkWidth + padX * 2f)).toInt()
        val pillH = ceil(max(minH, ink.inkHeight + padY * 2f)).toInt()
        val shadowPad = if (settings.showShadow) ceil(7f * density).toInt() else ceil(2f * density).toInt()

        return PillMetrics(pillW, pillH, shadowPad, ink.centerX, ink.centerY)
    }

    /**
     * Draws the pill centered at [pillRect] on [canvas].
     * @param frostedStageBackdrop Optional blurred backdrop bitmap for Settings LiveStageView.
     * @param liveWindowBlurBehind True when drawing inside the live overlay backed by Android 12+ blurBehindRadius.
     */
    fun drawPill(
        context: Context,
        canvas: Canvas,
        pillRect: RectF,
        wpm: Int,
        metrics: PillMetrics,
        density: Float,
        settings: AppSettings,
        frostedStageBackdrop: Bitmap? = null,
        liveWindowBlurBehind: Boolean = false
    ) {
        val maxR = min(pillRect.width(), pillRect.height()) * 0.5f
        val radius = (settings.cornerRadiusDp * density).coerceIn(0f, maxR)

        // 1. Soft multi-pass neutral drop shadow
        if (settings.showShadow) {
            for (s in 3 downTo 1) {
                val expand = s * 1.15f * density
                val dy = s * 0.75f * density
                scratchRect.set(
                    pillRect.left - expand * 0.45f,
                    pillRect.top + dy - expand * 0.2f,
                    pillRect.right + expand * 0.45f,
                    pillRect.bottom + dy + expand * 0.2f
                )
                val sr = if (radius > 0.5f) min(radius + expand * 0.35f, min(scratchRect.width(), scratchRect.height()) * 0.5f) else density
                val alpha = (if (settings.glassEnabled) 12 else 15) * (4 - s)
                shadowPaint.color = Color.argb(alpha, 0, 0, 0)
                canvas.drawRoundRect(scratchRect, sr, sr, shadowPaint)
            }
        }

        // Resolve effective colors (including dynamic speed tint)
        var baseBg = settings.backgroundColor
        var baseText = settings.textColor
        if (settings.useSpeedColors) {
            val speedCol = when {
                wpm < settings.slowWpmThreshold -> settings.slowColor
                wpm >= settings.fastWpmThreshold -> settings.fastColor
                else -> settings.normalColor
            }
            if (settings.speedColorTarget == SpeedColorTarget.TEXT) baseText = speedCol
            else baseBg = speedCol
        }

        // 2. Pill body (clipped to rounded pill path)
        canvas.save()
        clipPath.reset()
        clipPath.addRoundRect(pillRect, radius, radius, Path.Direction.CW)
        canvas.clipPath(clipPath)

        if (settings.glassEnabled) {
            if (frostedStageBackdrop != null && !liveWindowBlurBehind) {
                canvas.drawBitmap(frostedStageBackdrop, null, pillRect, bitmapPaint)
            }

            val tintAlpha = ((settings.glassTintPercent / 100f).coerceIn(0.05f, 0.90f) * 255f).roundToInt()
            val topCol = AppSettings.adjustColor(baseBg, 1.10f, tintAlpha)
            val botCol = AppSettings.adjustColor(baseBg, 0.90f, min(235, tintAlpha + 14))
            fillPaint.shader = LinearGradient(
                pillRect.centerX(), pillRect.top,
                pillRect.centerX(), pillRect.bottom,
                topCol, botCol, Shader.TileMode.CLAMP
            )
            canvas.drawRect(pillRect, fillPaint)
            fillPaint.shader = null

            // Top specular glass sheen + inner 1px rim
            if (settings.glassHighlightPercent > 0) {
                val hf = settings.glassHighlightPercent / 100f
                val sheenH = max(2f * density, pillRect.height() * 0.52f)
                fillPaint.shader = LinearGradient(
                    pillRect.centerX(), pillRect.top,
                    pillRect.centerX(), pillRect.top + sheenH,
                    Color.argb((62f * hf).roundToInt().coerceIn(0, 255), 255, 255, 255),
                    Color.TRANSPARENT,
                    Shader.TileMode.CLAMP
                )
                canvas.drawRect(pillRect.left, pillRect.top, pillRect.right, pillRect.top + sheenH, fillPaint)
                fillPaint.shader = null

                val inset = 0.9f * density
                innerRect.set(
                    pillRect.left + inset,
                    pillRect.top + inset,
                    pillRect.right - inset,
                    pillRect.bottom - inset
                )
                strokePaint.color = Color.argb((115f * hf).roundToInt().coerceIn(0, 255), 255, 255, 255)
                strokePaint.strokeWidth = 0.9f * density
                canvas.drawRoundRect(innerRect, max(0f, radius - inset), max(0f, radius - inset), strokePaint)
            }
        } else {
            val topCol = AppSettings.adjustColor(baseBg, 1.06f, 250)
            val botCol = AppSettings.adjustColor(baseBg, 0.94f, 250)
            fillPaint.shader = LinearGradient(
                pillRect.centerX(), pillRect.top,
                pillRect.centerX(), pillRect.bottom,
                topCol, botCol, Shader.TileMode.CLAMP
            )
            canvas.drawRect(pillRect, fillPaint)
            fillPaint.shader = null
        }
        canvas.restore()

        // 3. Outer border hairline
        if (settings.showBorder && settings.borderAlpha > 0 && settings.borderWidthDp >= 0.4f) {
            val effAlpha = if (settings.glassEnabled) {
                min(220, max(settings.borderAlpha, (40 + settings.glassHighlightPercent * 0.7f).roundToInt()))
            } else {
                min(220, settings.borderAlpha)
            }
            val bw = max(0.5f, settings.borderWidthDp) * density
            val half = bw * 0.5f
            innerRect.set(pillRect.left + half, pillRect.top + half, pillRect.right - half, pillRect.bottom - half)
            strokePaint.color = Color.argb(effAlpha, Color.red(settings.borderColor), Color.green(settings.borderColor), Color.blue(settings.borderColor))
            strokePaint.strokeWidth = bw
            canvas.drawRoundRect(innerRect, max(0f, radius - half), max(0f, radius - half), strokePaint)
        }

        // 4. Pixel-exact optically centered WPM digits ONLY
        val tf = FontLibrary.getTypeface(context, settings.fontFamily, settings.fontBold)
        textPaint.typeface = tf
        textPaint.textSize = settings.fontSizeSp * density
        textPaint.color = baseText
        val drawX = pillRect.centerX() - metrics.inkCenterX
        val drawY = pillRect.centerY() - metrics.inkCenterY
        canvas.drawText(wpm.toString(), drawX, drawY, textPaint)
    }

    /**
     * Fast 3-pass separable box blur + saturation boost for Settings Live Stage frosted glass preview.
     */
    fun createFrostedBitmap(source: Bitmap, radiusPx: Int, vibrancyPercent: Int): Bitmap {
        val w = source.width
        val h = source.height
        val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val pix = IntArray(w * h)
        val tmp = IntArray(w * h)
        source.getPixels(pix, 0, w, 0, 0, w, h)

        val r = radiusPx.coerceIn(1, 24)
        val div = r * 2 + 1

        repeat(3) {
            // Horizontal pass
            for (y in 0 until h) {
                val row = y * w
                var sr = 0; var sg = 0; var sb = 0
                for (k in -r..r) {
                    val px = pix[row + k.coerceIn(0, w - 1)]
                    sr += (px shr 16) and 0xFF
                    sg += (px shr 8) and 0xFF
                    sb += px and 0xFF
                }
                for (x in 0 until w) {
                    tmp[row + x] = (0xFF shl 24) or ((sr / div) shl 16) or ((sg / div) shl 8) or (sb / div)
                    val add = pix[row + (x + r + 1).coerceAtMost(w - 1)]
                    val rem = pix[row + (x - r).coerceAtLeast(0)]
                    sr += ((add shr 16) and 0xFF) - ((rem shr 16) and 0xFF)
                    sg += ((add shr 8) and 0xFF) - ((rem shr 8) and 0xFF)
                    sb += (add and 0xFF) - (rem and 0xFF)
                }
            }
            // Vertical pass
            for (x in 0 until w) {
                var sr = 0; var sg = 0; var sb = 0
                for (k in -r..r) {
                    val px = tmp[k.coerceIn(0, h - 1) * w + x]
                    sr += (px shr 16) and 0xFF
                    sg += (px shr 8) and 0xFF
                    sb += px and 0xFF
                }
                for (y in 0 until h) {
                    pix[y * w + x] = (0xFF shl 24) or ((sr / div) shl 16) or ((sg / div) shl 8) or (sb / div)
                    val add = tmp[(y + r + 1).coerceAtMost(h - 1) * w + x]
                    val rem = tmp[(y - r).coerceAtLeast(0) * w + x]
                    sr += ((add shr 16) and 0xFF) - ((rem shr 16) and 0xFF)
                    sg += ((add shr 8) and 0xFF) - ((rem shr 8) and 0xFF)
                    sb += (add and 0xFF) - (rem and 0xFF)
                }
            }
        }

        // Vibrancy boost
        val sat = vibrancyPercent / 100f
        if (sat > 1.01f) {
            for (i in pix.indices) {
                val c = pix[i]
                val cr = (c shr 16) and 0xFF
                val cg = (c shr 8) and 0xFF
                val cb = c and 0xFF
                val luma = 0.299f * cr + 0.587f * cg + 0.114f * cb
                val nr = (luma + (cr - luma) * sat).roundToInt().coerceIn(0, 255)
                val ng = (luma + (cg - luma) * sat).roundToInt().coerceIn(0, 255)
                val nb = (luma + (cb - luma) * sat).roundToInt().coerceIn(0, 255)
                pix[i] = (0xFF shl 24) or (nr shl 16) or (ng shl 8) or nb
            }
        }

        out.setPixels(pix, 0, w, 0, 0, w, h)
        return out
    }

    // --- Shared Physics: Closed-form Critically Damped 2D Spring ---
    class SpringAxis(var pos: Double = 0.0, var vel: Double = 0.0) {
        fun step(target: Double, omega: Double, dt: Double) {
            val d = pos - target
            val e = exp(-omega * dt)
            val vPlusWd = vel + omega * d
            pos = target + (d + vPlusWd * dt) * e
            vel = (vel - omega * vPlusWd * dt) * e
            if (abs(pos - target) < 0.04 && abs(vel) < 0.5) {
                pos = target
                vel = 0.0
            }
        }
    }

    // --- Shared Physics: High-Speed (> threshold WPM) Multi-Harmonic Shake ---
    fun computeTargetShakeStrength(wpm: Int, active: Boolean, settings: AppSettings): Double {
        if (!active || !settings.shakeEnabled || wpm <= settings.shakeWpmThreshold) return 0.0
        val excess = (wpm - settings.shakeWpmThreshold).toDouble()
        return 0.42 + min(1.03, (excess / 45.0) * 0.78)
    }

    fun computeShakeOffset(timeSec: Double, envelope: Double, density: Float, intensityPercent: Int): Pair<Double, Double> {
        val amp = 1.65 * density * (intensityPercent / 100.0) * envelope
        val nx = sin(timeSec * 58.0) * 0.65 + cos(timeSec * 97.0) * 0.35
        val ny = cos(timeSec * 69.0) * 0.62 + sin(timeSec * 113.0) * 0.38
        return Pair(nx * amp, ny * amp * 0.72)
    }
}
