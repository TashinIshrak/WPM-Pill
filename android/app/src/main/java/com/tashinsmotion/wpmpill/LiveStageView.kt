package com.tashinsmotion.wpmpill

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.view.View
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

enum class StageBackdrop(val id: Int) {
    PAPER(0),
    CODE(1),
    GLASS(2);

    companion object {
        fun fromId(id: Int): StageBackdrop = entries.firstOrNull { it.id == id } ?: PAPER
    }
}

/**
 * Interactive mobile Live Typing Stage (Paper / Code / Glass backdrops) rendering the real
 * WPMPill with live separable frosted Gaussian blur from the cached stage pixels underneath.
 */
class LiveStageView(context: Context, private val settings: AppSettings) : View(context) {
    private val density = context.resources.displayMetrics.density

    var backdrop: StageBackdrop = StageBackdrop.PAPER
        set(v) {
            if (field != v) {
                field = v
                cachedBackdropKey = ""
                invalidate()
            }
        }

    private var wpm: Int = 84
    private var isLive: Boolean = false
    private var typed: String = ""

    // Reusable offscreen backdrop cache (avoids redrawing gradients/text during 60Hz shake or slider drags)
    private var cachedBackdrop: Bitmap? = null
    private var cachedBackdropKey: String = ""
    private var cachedCaretX = 0f
    private var cachedCaretY = 0f
    private var cachedCaretH = 0f

    private val clipPath = Path()
    private val pillRect = RectF()
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { isSubpixelText = true }
    private val ribbonPath = Path()

    fun setLiveState(newWpm: Int, live: Boolean) {
        if (wpm != newWpm || isLive != live) {
            wpm = newWpm
            isLive = live
            invalidate()
        }
    }

    fun setTypedSnippet(text: String) {
        val clean = if (text.length > 26) text.takeLast(26) else text
        if (typed != clean) {
            typed = clean
            cachedBackdropKey = ""
            invalidate()
        }
    }

    fun releaseBuffers() {
        cachedBackdrop?.recycle()
        cachedBackdrop = null
        cachedBackdropKey = ""
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(getDefaultSize(suggestedMinimumWidth, widthMeasureSpec), resolveSize(context.dpInt(106f), heightMeasureSpec))
    }

    override fun onDraw(canvas: Canvas) {
        if (width <= 8 || height <= 8) return
        val w = width
        val h = height

        // 1. Render or reuse cached backdrop bitmap
        val key = "${backdrop.id}|$typed|${w}x$h"
        if (cachedBackdrop == null || cachedBackdrop?.width != w || cachedBackdrop?.height != h || cachedBackdropKey != key) {
            cachedBackdrop?.recycle()
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val bgCanvas = Canvas(bmp)
            drawStageScene(bgCanvas, w.toFloat(), h.toFloat())
            cachedBackdrop = bmp
            cachedBackdropKey = key
        }
        val bgBmp = cachedBackdrop ?: return

        // Clip top corners (11dp) to nest inside the 12dp stage card
        val rad = 11f * density
        clipPath.reset()
        clipPath.addRoundRect(
            0f, 0f, w.toFloat(), h.toFloat(),
            floatArrayOf(rad, rad, rad, rad, 0f, 0f, 0f, 0f),
            Path.Direction.CW
        )

        canvas.save()
        canvas.clipPath(clipPath)
        canvas.drawBitmap(bgBmp, 0f, 0f, null)

        // 2. Measure & place pill beside caret + optional >100 WPM shake
        val metrics = PillRenderer.measureMetrics(context, wpm, density, settings)
        val pw = metrics.widthPx.toFloat()
        val ph = metrics.heightPx.toFloat()
        var (px, py) = computePreviewPillPos(pw, ph, w.toFloat(), h.toFloat())

        val shakeEnv = PillRenderer.computeTargetShakeStrength(wpm, true, settings)
        if (shakeEnv > 0.0) {
            val (sdx, sdy) = PillRenderer.computeShakeOffset(
                WpmTracker.nowSeconds(),
                shakeEnv,
                density,
                settings.shakeIntensityPercent
            )
            px = (px + sdx.toFloat()).coerceIn(4f * density, max(4f * density, w - pw - 4f * density))
            py = (py + sdy.toFloat()).coerceIn(4f * density, max(4f * density, h - ph - 4f * density))
        }

        // 3. Crop real stage pixels behind pill & blur for frosted glass preview
        var frosted: Bitmap? = null
        if (settings.glassEnabled) {
            val cx = px.roundToInt().coerceIn(0, max(0, w - 1))
            val cy = py.roundToInt().coerceIn(0, max(0, h - 1))
            val cw = ceil(pw).toInt().coerceIn(1, max(1, w - cx))
            val ch = ceil(ph).toInt().coerceIn(1, max(1, h - cy))
            val crop = Bitmap.createBitmap(bgBmp, cx, cy, cw, ch)
            frosted = PillRenderer.createFrostedBitmap(
                crop,
                max(2, (settings.glassBlurRadius * density * 0.45f).roundToInt()),
                settings.glassVibrancyPercent
            )
            crop.recycle()
        }

        val alphaSave = canvas.saveLayerAlpha(
            0f, 0f, w.toFloat(), h.toFloat(),
            ((settings.opacityPercent / 100f).coerceIn(0.25f, 1f) * 255f).roundToInt()
        )
        pillRect.set(px, py, px + pw, py + ph)
        PillRenderer.drawPill(
            context = context,
            canvas = canvas,
            pillRect = pillRect,
            wpm = wpm,
            metrics = metrics,
            density = density,
            settings = settings,
            frostedStageBackdrop = frosted,
            liveWindowBlurBehind = false
        )
        canvas.restoreToCount(alphaSave)
        frosted?.recycle()

        // 4. Quiet Live / Preview badge in top-right corner
        drawStageBadge(canvas, w.toFloat())
        canvas.restore()
    }

    private fun drawStageScene(c: Canvas, w: Float, h: Float) {
        val d = density
        cachedCaretH = 20f * d
        cachedCaretY = (h - cachedCaretH) * 0.5f

        when (backdrop) {
            StageBackdrop.PAPER -> {
                c.drawColor(Color.rgb(245, 242, 234))
                paint.style = Paint.Style.STROKE
                paint.strokeWidth = 1f * d
                paint.color = Color.argb(16, 31, 27, 22)
                c.drawLine(0f, 24f * d, w, 24f * d, paint)
                c.drawLine(0f, h - 24f * d, w, h - 24f * d, paint)

                textPaint.typeface = Typeface.SANS_SERIF
                textPaint.textSize = 10f * d
                textPaint.color = Color.rgb(148, 140, 130)
                c.drawText("Draft · Paragraph 2", 18f * d, 16f * d, textPaint)

                val sample = if (typed.isEmpty()) "The rhythm of keys" else typed
                textPaint.typeface = Typeface.SERIF
                textPaint.textSize = 15.5f * d
                textPaint.color = Color.rgb(31, 27, 22)
                val fm = textPaint.fontMetrics
                val by = h * 0.5f - (fm.ascent + fm.descent) * 0.5f
                c.drawText(sample, 18f * d, by, textPaint)

                cachedCaretX = min(w - 92f * d, 18f * d + textPaint.measureText(sample) + 3f * d)
                paint.style = Paint.Style.FILL
                paint.color = Color.rgb(31, 27, 22)
                c.drawRect(cachedCaretX, cachedCaretY, cachedCaretX + 2f * d, cachedCaretY + cachedCaretH, paint)
            }

            StageBackdrop.CODE -> {
                c.drawColor(Color.rgb(22, 22, 24))
                paint.style = Paint.Style.FILL
                paint.color = Color.rgb(18, 18, 20)
                c.drawRect(0f, 0f, 36f * d, h, paint)
                paint.color = UiPalette.hairlineSoft
                c.drawRect(36f * d, 0f, 37f * d, h, paint)

                textPaint.typeface = Typeface.MONOSPACE
                textPaint.textSize = 12f * d

                textPaint.color = Color.rgb(78, 78, 86)
                c.drawText("14", 10f * d, 28f * d, textPaint)
                textPaint.color = UiPalette.accent
                c.drawText("15", 10f * d, 56f * d, textPaint)
                textPaint.color = Color.rgb(78, 78, 86)
                c.drawText("16", 10f * d, 84f * d, textPaint)

                textPaint.color = Color.rgb(100, 100, 108)
                c.drawText("// rolling 5s pace", 46f * d, 28f * d, textPaint)
                val line = if (typed.isEmpty()) "const pace = wpm();" else typed
                textPaint.color = Color.rgb(232, 232, 236)
                c.drawText(line, 46f * d, 56f * d, textPaint)
                textPaint.color = Color.rgb(100, 100, 108)
                c.drawText("return round(pace);", 46f * d, 84f * d, textPaint)

                cachedCaretX = min(w - 92f * d, 46f * d + textPaint.measureText(line) + 3f * d)
                cachedCaretY = 42f * d
                cachedCaretH = 18f * d
                paint.color = UiPalette.accent
                c.drawRect(cachedCaretX, cachedCaretY, cachedCaretX + 2f * d, cachedCaretY + cachedCaretH, paint)
            }

            StageBackdrop.GLASS -> {
                // Vivid multi-stop luminous gradient backdrop matching Windows & macOS Glass stage 1:1
                paint.style = Paint.Style.FILL
                paint.shader = LinearGradient(
                    0f, 0f, w, h * 0.25f,
                    intArrayOf(
                        Color.rgb(24, 20, 44),
                        Color.rgb(124, 52, 138),
                        Color.rgb(236, 122, 72),
                        Color.rgb(248, 198, 92),
                        Color.rgb(52, 196, 178),
                        Color.rgb(32, 92, 178)
                    ),
                    floatArrayOf(0f, 0.24f, 0.48f, 0.64f, 0.82f, 1f),
                    Shader.TileMode.CLAMP
                )
                c.drawRect(0f, 0f, w, h, paint)
                paint.shader = null

                // Crossing luminous ribbons right behind the floating pill
                paint.style = Paint.Style.STROKE
                paint.strokeCap = Paint.Cap.ROUND
                paint.strokeWidth = 18f * d
                paint.color = Color.argb(145, 255, 236, 196)
                ribbonPath.reset()
                ribbonPath.moveTo(w * 0.42f, h + 8 * d)
                ribbonPath.cubicTo(w * 0.54f, 12 * d, w * 0.68f, h * 0.72f, w * 0.88f, -8 * d)
                c.drawPath(ribbonPath, paint)

                paint.strokeWidth = 14f * d
                paint.color = Color.argb(130, 64, 24, 118)
                ribbonPath.reset()
                ribbonPath.moveTo(w * 0.50f, -10 * d)
                ribbonPath.cubicTo(w * 0.62f, h * 0.60f, w * 0.74f, h * 0.22f, w * 0.94f, h + 10 * d)
                c.drawPath(ribbonPath, paint)

                // Left dark scrim so preview text reads crisply
                paint.style = Paint.Style.FILL
                paint.shader = LinearGradient(
                    0f, 0f, w * 0.56f, 0f,
                    Color.argb(148, 12, 12, 18),
                    Color.TRANSPARENT,
                    Shader.TileMode.CLAMP
                )
                c.drawRect(0f, 0f, w * 0.56f, h, paint)
                paint.shader = null

                val line = if (typed.isEmpty()) "Frosted glass" else typed
                textPaint.typeface = Typeface.SANS_SERIF
                textPaint.textSize = 14.5f * d
                textPaint.color = Color.rgb(248, 248, 252)
                val fm = textPaint.fontMetrics
                val by = h * 0.5f - (fm.ascent + fm.descent) * 0.5f
                c.drawText(line, 18f * d, by, textPaint)

                cachedCaretX = min(w - 92f * d, max(w * 0.52f, 18f * d + textPaint.measureText(line) + 6f * d))
                paint.color = Color.WHITE
                c.drawRect(cachedCaretX, cachedCaretY, cachedCaretX + 2f * d, cachedCaretY + cachedCaretH, paint)
            }
        }
    }

    private fun computePreviewPillPos(pw: Float, ph: Float, w: Float, h: Float): Pair<Float, Float> {
        val cy = cachedCaretY + cachedCaretH * 0.5f
        val ox = settings.offsetXDp * density
        val oy = settings.offsetYDp * density

        var px: Float
        var py: Float
        when (settings.anchor) {
            PillAnchor.ABOVE_RIGHT -> {
                px = cachedCaretX + 2 * density + ox
                py = cachedCaretY - ph - 6 * density + oy
            }
            PillAnchor.ABOVE, PillAnchor.CENTER -> {
                px = cachedCaretX + 1 * density - pw * 0.5f + ox
                py = cachedCaretY - ph - 6 * density + oy
            }
            PillAnchor.LEFT -> {
                px = cachedCaretX - pw - ox
                py = cy - ph * 0.5f + oy
            }
            PillAnchor.RIGHT -> {
                px = cachedCaretX + 2 * density + ox
                py = cy - ph * 0.5f + oy
            }
        }
        val m = 8f * density
        px = px.coerceIn(m, max(m, w - pw - m))
        py = py.coerceIn(6f * density, max(6f * density, h - ph - 6f * density))
        return Pair(px, py)
    }

    private fun drawStageBadge(c: Canvas, w: Float) {
        val tag = if (isLive) "Live  $wpm" else "Preview"
        val light = backdrop == StageBackdrop.PAPER
        textPaint.typeface = Typeface.MONOSPACE
        textPaint.textSize = 10.5f * density
        textPaint.textAlign = Paint.Align.RIGHT
        textPaint.color = when {
            isLive && light -> Color.rgb(148, 92, 18)
            isLive -> UiPalette.accent
            light -> Color.rgb(128, 120, 110)
            else -> Color.rgb(156, 158, 166)
        }
        c.drawText(tag, w - 12f * density, 16f * density, textPaint)
        textPaint.textAlign = Paint.Align.LEFT
    }
}
