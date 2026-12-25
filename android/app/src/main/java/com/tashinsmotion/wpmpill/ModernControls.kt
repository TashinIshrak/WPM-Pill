package com.tashinsmotion.wpmpill

import android.app.Dialog
import android.content.Context
import android.content.Intent
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.text.Editable
import android.text.TextWatcher
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.Window
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.round
import kotlin.math.roundToInt

/**
 * Exact Graphite neutral ramp + single warm brass accent (#E2A44D) matching Windows & macOS WPMPill.
 */
object UiPalette {
    val sidebar = Color.rgb(15, 15, 16)          // #0F0F10
    val canvas = Color.rgb(20, 20, 21)           // #141415
    val surface = Color.rgb(25, 25, 27)          // #19191B
    val raised = Color.rgb(35, 35, 37)           // #232325
    val hover = Color.rgb(43, 43, 46)            // #2B2B2E
    val inputBg = Color.rgb(17, 17, 19)          // #111113
    val trackBg = Color.rgb(46, 46, 50)          // #2E2E32

    val hairline = Color.argb(22, 237, 237, 237)
    val hairlineSoft = Color.argb(14, 237, 237, 237)
    val topHighlight = Color.argb(28, 255, 255, 255)

    val textPrimary = Color.rgb(237, 237, 237)   // #EDEDED
    val textSecondary = Color.rgb(161, 161, 166) // #A1A1A6
    val textMuted = Color.rgb(133, 133, 139)     // #85858B

    val accent = Color.rgb(226, 164, 77)         // #E2A44D
    val accentHover = Color.rgb(236, 178, 96)
    val positive = Color.rgb(76, 195, 138)       // #4CC38A
    val negative = Color.rgb(229, 72, 77)        // #E5484D
}

enum class NavIconKind { APPEARANCE, GLASS, SHAPE, TIMING, STATS, POSITION }
enum class SocialIconKind { LINKTREE, YOUTUBE, INSTAGRAM, FACEBOOK, WEBSITE }

fun Context.dp(v: Float): Float = v * resources.displayMetrics.density
fun Context.dpInt(v: Float): Int = (v * resources.displayMetrics.density).roundToInt()

fun makeRoundedDrawable(context: Context, fill: Int, stroke: Int? = null, radiusDp: Float = 8f, strokeWidthDp: Float = 1f): GradientDrawable {
    return GradientDrawable().apply {
        shape = GradientDrawable.RECTANGLE
        cornerRadius = context.dp(radiusDp)
        setColor(fill)
        if (stroke != null) setStroke(max(1, context.dpInt(strokeWidthDp)), stroke)
    }
}

fun makeLabel(
    context: Context,
    text: String,
    sizeSp: Float = 13f,
    color: Int = UiPalette.textPrimary,
    bold: Boolean = false,
    mono: Boolean = false,
    gravity: Int = Gravity.START or Gravity.CENTER_VERTICAL
): TextView {
    return TextView(context).apply {
        this.text = text
        setTextSize(TypedValue.COMPLEX_UNIT_SP, sizeSp)
        setTextColor(color)
        typeface = when {
            mono -> Typeface.create(Typeface.MONOSPACE, if (bold) Typeface.BOLD else Typeface.NORMAL)
            else -> Typeface.create(Typeface.SANS_SERIF, if (bold) Typeface.BOLD else Typeface.NORMAL)
        }
        this.gravity = gravity
    }
}

/**
 * Two-tone compound wordmark ("WPM" in primary ivory + "Pill" in warm brass).
 */
class TwoToneWordmarkView(context: Context) : View(context) {
    private val p1 = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = UiPalette.textPrimary
        textSize = context.dp(20f)
        typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
    }
    private val p2 = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = UiPalette.accent
        textSize = context.dp(20f)
        typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val w = (p1.measureText("WPM") + p2.measureText("Pill") + context.dp(4f)).roundToInt()
        val h = context.dpInt(26f)
        setMeasuredDimension(resolveSize(w, widthMeasureSpec), resolveSize(h, heightMeasureSpec))
    }

    override fun onDraw(canvas: Canvas) {
        val fm = p1.fontMetrics
        val baseline = height * 0.5f - (fm.ascent + fm.descent) * 0.5f
        val w1 = p1.measureText("WPM")
        canvas.drawText("WPM", 0f, baseline, p1)
        canvas.drawText("Pill", w1 + context.dp(0.5f), baseline, p2)
    }
}

/**
 * Hairline-ruled Graphite card container matching Windows/macOS RuledGroup.
 */
class RuledGroupLayout(context: Context, title: String? = null) : LinearLayout(context) {
    init {
        orientation = VERTICAL
        background = makeRoundedDrawable(context, UiPalette.surface, UiPalette.hairline, radiusDp = 12f)
        val pad = context.dpInt(16f)
        setPadding(pad, context.dpInt(12f), pad, context.dpInt(12f))

        if (!title.isNullOrEmpty()) {
            val tv = makeLabel(context, title, sizeSp = 12.5f, color = UiPalette.textSecondary, bold = true)
            val lp = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT)
            lp.bottomMargin = context.dpInt(8f)
            addView(tv, lp)
        }
    }

    fun addDivider(marginV: Float = 8f) {
        val v = View(context).apply { setBackgroundColor(UiPalette.hairlineSoft) }
        val lp = LayoutParams(LayoutParams.MATCH_PARENT, max(1, context.dpInt(1f)))
        val m = context.dpInt(marginV)
        lp.topMargin = m
        lp.bottomMargin = m
        addView(v, lp)
    }
}

/**
 * Quiet horizontal navigation tab item with 16dp 1.5dp-stroke vector icon & bottom brass tick.
 */
class NavTabButtonView(
    context: Context,
    private val title: String,
    private val iconKind: NavIconKind
) : View(context) {
    var active: Boolean = false
        set(value) {
            if (field != value) {
                field = value
                invalidate()
            }
        }
    var onTap: (() -> Unit)? = null

    private val rect = RectF()
    private val tickRect = RectF()
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = context.dp(1.5f)
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = context.dp(1f)
    }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = context.dp(12.5f)
        typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.NORMAL)
    }

    init {
        isClickable = true
        setOnClickListener { onTap?.invoke() }
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        textPaint.typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
        val tw = textPaint.measureText(title)
        val w = (context.dp(12f + 16f + 8f + 12f) + tw).roundToInt()
        val h = context.dpInt(36f)
        setMeasuredDimension(resolveSize(w, widthMeasureSpec), resolveSize(h, heightMeasureSpec))
    }

    override fun onDraw(canvas: Canvas) {
        val d = context.resources.displayMetrics.density
        rect.set(0.5f * d, 0.5f * d, width - 0.5f * d, height - 0.5f * d)
        val rad = 8f * d

        if (active) {
            fillPaint.color = UiPalette.raised
            canvas.drawRoundRect(rect, rad, rad, fillPaint)
            borderPaint.color = UiPalette.hairline
            canvas.drawRoundRect(rect, rad, rad, borderPaint)

            // Signature warm brass tick on bottom center
            val tw = 16f * d
            tickRect.set((width - tw) * 0.5f, height - 3f * d, (width + tw) * 0.5f, height - 1f * d)
            fillPaint.color = UiPalette.accent
            canvas.drawRoundRect(tickRect, d, d, fillPaint)
        }

        val iconCol = if (active) UiPalette.textPrimary else UiPalette.textMuted
        drawNavIcon(canvas, iconKind, 12f * d, (height - 16f * d) * 0.5f, d, iconCol)

        textPaint.color = if (active) UiPalette.textPrimary else UiPalette.textSecondary
        textPaint.typeface = Typeface.create(Typeface.SANS_SERIF, if (active) Typeface.BOLD else Typeface.NORMAL)
        val fm = textPaint.fontMetrics
        val by = height * 0.5f - (fm.ascent + fm.descent) * 0.5f
        canvas.drawText(title, 36f * d, by, textPaint)
    }

    private fun drawNavIcon(c: Canvas, kind: NavIconKind, x: Float, y: Float, d: Float, color: Int) {
        strokePaint.color = color
        when (kind) {
            NavIconKind.APPEARANCE -> {
                c.drawOval(x + 2 * d, y + 2 * d, x + 14 * d, y + 14 * d, strokePaint)
                c.drawArc(x + 5 * d, y + 5 * d, x + 11 * d, y + 11 * d, -35f, 180f, false, strokePaint)
            }
            NavIconKind.GLASS -> {
                c.drawRoundRect(x + 1.5f * d, y + 1.5f * d, x + 10.5f * d, y + 10.5f * d, 2.5f * d, 2.5f * d, strokePaint)
                c.drawRoundRect(x + 5.5f * d, y + 5.5f * d, x + 14.5f * d, y + 14.5f * d, 2.5f * d, 2.5f * d, strokePaint)
            }
            NavIconKind.SHAPE -> {
                c.drawRoundRect(x + 1.5f * d, y + 4 * d, x + 14.5f * d, y + 12 * d, 4 * d, 4 * d, strokePaint)
                c.drawLine(x + 5 * d, y + 8 * d, x + 11 * d, y + 8 * d, strokePaint)
            }
            NavIconKind.TIMING -> {
                c.drawOval(x + 2 * d, y + 3.5f * d, x + 14 * d, y + 15 * d, strokePaint)
                c.drawLine(x + 6 * d, y + 1.5f * d, x + 10 * d, y + 1.5f * d, strokePaint)
                c.drawLine(x + 8 * d, y + 9.2f * d, x + 11 * d, y + 6.8f * d, strokePaint)
            }
            NavIconKind.STATS -> {
                c.drawLine(x + 3.5f * d, y + 13.5f * d, x + 3.5f * d, y + 9.0f * d, strokePaint)
                c.drawLine(x + 8.0f * d, y + 13.5f * d, x + 8.0f * d, y + 4.0f * d, strokePaint)
                c.drawLine(x + 12.5f * d, y + 13.5f * d, x + 12.5f * d, y + 6.5f * d, strokePaint)
            }
            NavIconKind.POSITION -> {
                c.drawLine(x + 3 * d, y + 2.5f * d, x + 6 * d, y + 2.5f * d, strokePaint)
                c.drawLine(x + 4.5f * d, y + 2.5f * d, x + 4.5f * d, y + 13.5f * d, strokePaint)
                c.drawLine(x + 3 * d, y + 13.5f * d, x + 6 * d, y + 13.5f * d, strokePaint)
                c.drawRoundRect(x + 8.5f * d, y + 5.5f * d, x + 15 * d, y + 10.5f * d, 2.5f * d, 2.5f * d, strokePaint)
            }
        }
    }
}

/**
 * Touch-friendly Graphite slider with warm brass active track & ScrollView drag lock.
 */
class ModernSliderView(context: Context) : View(context) {
    var minimum: Double = 0.0
        set(v) { field = v; if (_value < v) _value = v; invalidate() }
    var maximum: Double = 100.0
        set(v) { field = v; if (_value > v) _value = v; invalidate() }
    var step: Double = 1.0
    var onValueChanged: ((Double) -> Unit)? = null

    private var _value: Double = 50.0
    private var dragging = false
    private val trackPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val rimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = context.dp(1f)
        color = Color.argb(140, 0, 0, 0)
    }
    private val rect = RectF()

    var value: Double
        get() = _value
        set(v) {
            val s = snap(v)
            if (abs(s - _value) > 1e-9) {
                _value = s
                invalidate()
                onValueChanged?.invoke(s)
            }
        }

    fun setValueSilent(v: Double) {
        _value = snap(v)
        invalidate()
    }

    private fun snap(raw: Double): Double {
        val clamped = raw.coerceIn(minimum, maximum)
        val st = if (step > 0) step else 1.0
        val snapped = (minimum + round((clamped - minimum) / st) * st).coerceIn(minimum, maximum)
        return round(snapped * 10000.0) / 10000.0
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(getDefaultSize(suggestedMinimumWidth, widthMeasureSpec), resolveSize(context.dpInt(36f), heightMeasureSpec))
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (!isEnabled) return false
        when (event.action) {
            MotionEvent.ACTION_DOWN -> {
                parent?.requestDisallowInterceptTouchEvent(true)
                dragging = true
                updateFromX(event.x)
                invalidate()
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                if (dragging) updateFromX(event.x)
                return true
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                dragging = false
                parent?.requestDisallowInterceptTouchEvent(false)
                invalidate()
                return true
            }
        }
        return super.onTouchEvent(event)
    }

    private fun updateFromX(x: Float) {
        val pad = context.dp(10f)
        val trackW = max(1f, width - pad * 2f)
        val t = ((x - pad) / trackW).coerceIn(0f, 1f).toDouble()
        value = minimum + t * (maximum - minimum)
    }

    override fun onDraw(canvas: Canvas) {
        val d = context.resources.displayMetrics.density
        val pad = 10f * d
        val cy = height * 0.5f
        val trackH = 3.8f * d
        val trackW = max(1f, width - pad * 2f)
        val ratio = if (maximum > minimum) ((_value - minimum) / (maximum - minimum)).coerceIn(0.0, 1.0) else 0.0
        val thumbX = pad + (ratio * trackW).toFloat()

        trackPaint.color = UiPalette.trackBg
        rect.set(pad, cy - trackH * 0.5f, pad + trackW, cy + trackH * 0.5f)
        canvas.drawRoundRect(rect, trackH * 0.5f, trackH * 0.5f, trackPaint)

        if (ratio > 0.002) {
            trackPaint.color = if (isEnabled) UiPalette.accent else UiPalette.textMuted
            val activeW = max(trackH, min(trackW, thumbX - pad))
            rect.set(pad, cy - trackH * 0.5f, pad + activeW, cy + trackH * 0.5f)
            canvas.drawRoundRect(rect, trackH * 0.5f, trackH * 0.5f, trackPaint)
        }

        val r = (if (dragging) 8.5f else 7.0f) * d
        trackPaint.color = if (isEnabled) UiPalette.textPrimary else UiPalette.textMuted
        canvas.drawCircle(thumbX, cy, r, trackPaint)
        canvas.drawCircle(thumbX, cy, r, rimPaint)
    }
}

/**
 * Quiet Graphite toggle switch (42x24dp) with warm brass active state.
 */
class ModernToggleView(context: Context) : View(context) {
    var onCheckedChanged: ((Boolean) -> Unit)? = null
    private var _checked = false
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val rect = RectF()

    var isChecked: Boolean
        get() = _checked
        set(v) {
            if (_checked != v) {
                _checked = v
                invalidate()
                onCheckedChanged?.invoke(v)
            }
        }

    fun setCheckedSilent(v: Boolean) {
        _checked = v
        invalidate()
    }

    init {
        isClickable = true
        setOnClickListener { isChecked = !_checked }
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(resolveSize(context.dpInt(44f), widthMeasureSpec), resolveSize(context.dpInt(24f), heightMeasureSpec))
    }

    override fun onDraw(canvas: Canvas) {
        val d = context.resources.displayMetrics.density
        rect.set(0.5f * d, 0.5f * d, width - 0.5f * d, height - 0.5f * d)
        val rad = rect.height() * 0.5f

        paint.color = if (_checked) UiPalette.accent else UiPalette.trackBg
        canvas.drawRoundRect(rect, rad, rad, paint)

        val knobR = (rect.height() - 6f * d) * 0.5f
        val cx = if (_checked) (rect.right - knobR - 3f * d) else (rect.left + knobR + 3f * d)
        val cy = rect.centerY()
        paint.color = if (_checked) Color.rgb(20, 18, 15) else UiPalette.textPrimary
        canvas.drawCircle(cx, cy, knobR, paint)
    }
}

/**
 * Quiet recessed segmented control (outer 8dp, inner 6dp nested radius).
 */
class SegmentedControlView(context: Context, itemsList: List<String> = emptyList()) : View(context) {
    var items: List<String> = itemsList
        set(v) { field = v; invalidate() }
    var onSelectedIndexChanged: ((Int) -> Unit)? = null

    private var _selectedIndex = 0
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = context.dp(1f)
    }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = context.dp(11.8f)
        textAlign = Paint.Align.CENTER
    }
    private val outer = RectF()
    private val seg = RectF()

    var selectedIndex: Int
        get() = _selectedIndex
        set(v) {
            if (v in items.indices && _selectedIndex != v) {
                _selectedIndex = v
                invalidate()
                onSelectedIndexChanged?.invoke(v)
            }
        }

    fun setSelectedSilent(idx: Int) {
        if (idx in items.indices) {
            _selectedIndex = idx
            invalidate()
        }
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(getDefaultSize(suggestedMinimumWidth, widthMeasureSpec), resolveSize(context.dpInt(34f), heightMeasureSpec))
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (event.action == MotionEvent.ACTION_DOWN && items.isNotEmpty()) {
            val idx = ((event.x / max(1f, width.toFloat())) * items.size).toInt().coerceIn(0, items.lastIndex)
            selectedIndex = idx
            return true
        }
        return super.onTouchEvent(event)
    }

    override fun onDraw(canvas: Canvas) {
        val d = context.resources.displayMetrics.density
        outer.set(0.5f * d, 0.5f * d, width - 0.5f * d, height - 0.5f * d)
        fillPaint.color = UiPalette.inputBg
        canvas.drawRoundRect(outer, 8f * d, 8f * d, fillPaint)
        strokePaint.color = UiPalette.hairline
        canvas.drawRoundRect(outer, 8f * d, 8f * d, strokePaint)

        if (items.isEmpty()) return
        val pad = 2.5f * d
        val segW = (width - pad * 2f) / items.size
        val fm = textPaint.fontMetrics
        val baseline = height * 0.5f - (fm.ascent + fm.descent) * 0.5f

        for (i in items.indices) {
            val sel = (i == _selectedIndex)
            val left = pad + i * segW
            seg.set(left + 0.5f * d, pad, left + segW - 0.5f * d, height - pad)
            if (sel) {
                fillPaint.color = UiPalette.raised
                canvas.drawRoundRect(seg, 5.5f * d, 5.5f * d, fillPaint)
                strokePaint.color = UiPalette.hairline
                canvas.drawRoundRect(seg, 5.5f * d, 5.5f * d, strokePaint)
                strokePaint.color = UiPalette.topHighlight
                canvas.drawLine(seg.left + 6 * d, seg.top + 0.5f * d, seg.right - 6 * d, seg.top + 0.5f * d, strokePaint)
            }
            textPaint.color = if (sel) UiPalette.textPrimary else UiPalette.textMuted
            textPaint.typeface = Typeface.create(Typeface.SANS_SERIF, if (sel) Typeface.BOLD else Typeface.NORMAL)
            canvas.drawText(items[i], seg.centerX(), baseline, textPaint)
        }
    }
}

/**
 * Quiet Graphite flat button with optional swatch dot & right mono meta.
 */
class FlatButtonView(context: Context, titleText: String = "") : View(context) {
    var title: String = titleText
        set(v) { field = v; invalidate() }
    var swatchColor: Int? = null
        set(v) { field = v; invalidate() }
    var textColor: Int = UiPalette.textPrimary
        set(v) { field = v; invalidate() }
    var rightMeta: String? = null
        set(v) { field = v; invalidate() }
    var leftAlign: Boolean = false
    var radiusDp: Float = 8f
    var textSizeDp: Float = 12.2f
    var onTap: (() -> Unit)? = null

    private var pressedState = false
    private val rect = RectF()
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = context.dp(1f)
    }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val metaPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = Typeface.MONOSPACE
        textSize = context.dp(10.8f)
        color = UiPalette.textMuted
        textAlign = Paint.Align.RIGHT
    }

    init {
        isClickable = true
        setOnClickListener { onTap?.invoke() }
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.action) {
            MotionEvent.ACTION_DOWN -> { pressedState = true; invalidate() }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> { pressedState = false; invalidate() }
        }
        return super.onTouchEvent(event)
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(getDefaultSize(context.dpInt(84f), widthMeasureSpec), resolveSize(context.dpInt(36f), heightMeasureSpec))
    }

    override fun onDraw(canvas: Canvas) {
        val d = context.resources.displayMetrics.density
        rect.set(0.5f * d, 0.5f * d, width - 0.5f * d, height - 0.5f * d)
        fillPaint.color = if (pressedState) UiPalette.hover else UiPalette.raised
        canvas.drawRoundRect(rect, radiusDp * d, radiusDp * d, fillPaint)
        strokePaint.color = UiPalette.hairline
        canvas.drawRoundRect(rect, radiusDp * d, radiusDp * d, strokePaint)

        var leftPad = 10f * d
        val sw = swatchColor
        if (sw != null) {
            val r = 4.2f * d
            val cx = 12f * d
            val cy = height * 0.5f
            fillPaint.color = sw
            canvas.drawCircle(cx, cy, r, fillPaint)
            strokePaint.color = Color.argb(70, 255, 255, 255)
            canvas.drawCircle(cx, cy, r, strokePaint)
            leftPad = 23f * d
        }

        textPaint.color = textColor
        textPaint.textSize = textSizeDp * d
        val fm = textPaint.fontMetrics
        val baseline = height * 0.5f - (fm.ascent + fm.descent) * 0.5f

        if (leftAlign || !rightMeta.isNullOrEmpty()) {
            textPaint.textAlign = Paint.Align.LEFT
            canvas.drawText(title, leftPad, baseline, textPaint)
        } else {
            textPaint.textAlign = Paint.Align.CENTER
            val cx = if (sw != null) leftPad + (width - leftPad - 6f * d) * 0.5f else width * 0.5f
            canvas.drawText(title, cx, baseline, textPaint)
        }

        val meta = rightMeta
        if (!meta.isNullOrEmpty()) {
            val mfm = metaPaint.fontMetrics
            val mBase = height * 0.5f - (mfm.ascent + mfm.descent) * 0.5f
            canvas.drawText(meta, width - 10f * d, mBase, metaPaint)
        }
    }
}

/**
 * Dark selector field with downward chevron (used for Default fonts & searchable System fonts).
 */
class SelectFieldView(context: Context, private val placeholder: String) : View(context) {
    var selectedText: String = ""
        set(v) { field = v; invalidate() }
    var onTap: (() -> Unit)? = null

    private val rect = RectF()
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = context.dp(1f)
    }
    private val chevPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = context.dp(1.5f)
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
        color = UiPalette.textMuted
    }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = context.dp(12.5f)
    }

    init {
        isClickable = true
        setOnClickListener { onTap?.invoke() }
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(getDefaultSize(suggestedMinimumWidth, widthMeasureSpec), resolveSize(context.dpInt(36f), heightMeasureSpec))
    }

    override fun onDraw(canvas: Canvas) {
        val d = context.resources.displayMetrics.density
        rect.set(0.5f * d, 0.5f * d, width - 0.5f * d, height - 0.5f * d)
        fillPaint.color = UiPalette.raised
        canvas.drawRoundRect(rect, 8f * d, 8f * d, fillPaint)
        strokePaint.color = UiPalette.hairline
        canvas.drawRoundRect(rect, 8f * d, 8f * d, strokePaint)

        val hasVal = selectedText.isNotEmpty()
        textPaint.color = if (hasVal) UiPalette.textPrimary else UiPalette.textMuted
        val fm = textPaint.fontMetrics
        val by = height * 0.5f - (fm.ascent + fm.descent) * 0.5f
        canvas.drawText(if (hasVal) selectedText else placeholder, 12f * d, by, textPaint)

        val cx = width - 16f * d
        val cy = height * 0.5f - 1.5f * d
        canvas.drawLine(cx - 3.5f * d, cy, cx, cy + 3.5f * d, chevPaint)
        canvas.drawLine(cx, cy + 3.5f * d, cx + 3.5f * d, cy, chevPaint)
    }
}

/**
 * Compact color swatch chip (#RRGGBB) opening a custom dark Graphite HSV/Hex Color Picker dialog.
 */
class ColorChipView(context: Context) : View(context) {
    var onColorChanged: ((Int) -> Unit)? = null
    private var _color: Int = Color.BLACK

    private val rect = RectF()
    private val swRect = RectF()
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = context.dp(1f)
    }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = Typeface.MONOSPACE
        textSize = context.dp(11.5f)
        color = UiPalette.textPrimary
    }

    var selectedColor: Int
        get() = _color
        set(v) {
            val opaque = Color.rgb(Color.red(v), Color.green(v), Color.blue(v))
            if (_color != opaque) {
                _color = opaque
                invalidate()
                onColorChanged?.invoke(opaque)
            }
        }

    fun setColorSilent(v: Int) {
        _color = Color.rgb(Color.red(v), Color.green(v), Color.blue(v))
        invalidate()
    }

    init {
        isClickable = true
        setOnClickListener {
            showColorPickerDialog(context, _color) { picked ->
                selectedColor = picked
            }
        }
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(getDefaultSize(context.dpInt(104f), widthMeasureSpec), resolveSize(context.dpInt(34f), heightMeasureSpec))
    }

    override fun onDraw(canvas: Canvas) {
        val d = context.resources.displayMetrics.density
        rect.set(0.5f * d, 0.5f * d, width - 0.5f * d, height - 0.5f * d)
        fillPaint.color = UiPalette.inputBg
        canvas.drawRoundRect(rect, 8f * d, 8f * d, fillPaint)
        strokePaint.color = UiPalette.hairline
        canvas.drawRoundRect(rect, 8f * d, 8f * d, strokePaint)

        swRect.set(7f * d, 7f * d, 25f * d, height - 7f * d)
        fillPaint.color = _color
        canvas.drawRoundRect(swRect, 4f * d, 4f * d, fillPaint)
        strokePaint.color = Color.argb(70, 255, 255, 255)
        canvas.drawRoundRect(swRect, 4f * d, 4f * d, strokePaint)

        val fm = textPaint.fontMetrics
        val by = height * 0.5f - (fm.ascent + fm.descent) * 0.5f
        canvas.drawText(AppSettings.toHex(_color), 31f * d, by, textPaint)
    }
}

/**
 * 1.5dp vector social icon button opening TashinsMotion links cleanly.
 */
class SocialIconView(context: Context, private val kind: SocialIconKind, private val url: String) : View(context) {
    private var pressedState = false
    private val rect = RectF()
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = context.dp(1f)
    }
    private val iconStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = context.dp(1.5f)
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val iconFill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val triPath = Path()

    init {
        isClickable = true
        setOnClickListener {
            try {
                context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
            } catch (_: Throwable) {}
        }
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.action) {
            MotionEvent.ACTION_DOWN -> { pressedState = true; invalidate() }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> { pressedState = false; invalidate() }
        }
        return super.onTouchEvent(event)
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(resolveSize(context.dpInt(40f), widthMeasureSpec), resolveSize(context.dpInt(36f), heightMeasureSpec))
    }

    override fun onDraw(canvas: Canvas) {
        val d = context.resources.displayMetrics.density
        rect.set(0.5f * d, 0.5f * d, width - 0.5f * d, height - 0.5f * d)
        fillPaint.color = if (pressedState) UiPalette.raised else UiPalette.surface
        canvas.drawRoundRect(rect, 8f * d, 8f * d, fillPaint)
        borderPaint.color = if (pressedState) Color.argb(60, 226, 164, 77) else UiPalette.hairline
        canvas.drawRoundRect(rect, 8f * d, 8f * d, borderPaint)

        val col = if (pressedState) UiPalette.accent else UiPalette.textSecondary
        iconStroke.color = col
        iconFill.color = col
        val cx = width * 0.5f
        val cy = height * 0.5f

        when (kind) {
            SocialIconKind.LINKTREE -> {
                canvas.drawLine(cx, cy - 6 * d, cx, cy + 1.5f * d, iconStroke)
                canvas.drawLine(cx, cy + 2.5f * d, cx, cy + 6 * d, iconStroke)
                canvas.drawLine(cx - 5.2f * d, cy - 1.2f * d, cx + 5.2f * d, cy - 1.2f * d, iconStroke)
                canvas.drawLine(cx - 3.8f * d, cy - 4.8f * d, cx + 3.8f * d, cy + 2.4f * d, iconStroke)
                canvas.drawLine(cx + 3.8f * d, cy - 4.8f * d, cx - 3.8f * d, cy + 2.4f * d, iconStroke)
            }
            SocialIconKind.YOUTUBE -> {
                canvas.drawRoundRect(cx - 7.5f * d, cy - 5.2f * d, cx + 7.5f * d, cy + 5.2f * d, 3 * d, 3 * d, iconStroke)
                triPath.reset()
                triPath.moveTo(cx - 2 * d, cy - 2.6f * d)
                triPath.lineTo(cx - 2 * d, cy + 2.6f * d)
                triPath.lineTo(cx + 3 * d, cy)
                triPath.close()
                canvas.drawPath(triPath, iconFill)
            }
            SocialIconKind.INSTAGRAM -> {
                canvas.drawRoundRect(cx - 6 * d, cy - 6 * d, cx + 6 * d, cy + 6 * d, 3.2f * d, 3.2f * d, iconStroke)
                canvas.drawCircle(cx, cy, 2.8f * d, iconStroke)
                canvas.drawCircle(cx + 3.6f * d, cy - 3.3f * d, 0.9f * d, iconFill)
            }
            SocialIconKind.FACEBOOK -> {
                canvas.drawArc(cx - 0.5f * d, cy - 6.2f * d, cx + 5.7f * d, cy - 0.6f * d, 180f, 95f, false, iconStroke)
                canvas.drawLine(cx - 0.5f * d, cy - 3.4f * d, cx - 0.5f * d, cy + 6.2f * d, iconStroke)
                canvas.drawLine(cx - 3.2f * d, cy - 0.4f * d, cx + 2.4f * d, cy - 0.4f * d, iconStroke)
            }
            SocialIconKind.WEBSITE -> {
                canvas.drawCircle(cx, cy, 6 * d, iconStroke)
                canvas.drawOval(cx - 2.8f * d, cy - 6 * d, cx + 2.8f * d, cy + 6 * d, iconStroke)
                canvas.drawLine(cx - 5.6f * d, cy, cx + 5.6f * d, cy, iconStroke)
            }
        }
    }
}

/**
 * Custom Graphite HSV + Hex color picker dialog (zero stock Android dialog clutter).
 */
fun showColorPickerDialog(context: Context, initialColor: Int, onPicked: (Int) -> Unit) {
    val dialog = Dialog(context)
    dialog.requestWindowFeature(Window.FEATURE_NO_TITLE)
    dialog.window?.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))

    val hsv = FloatArray(3)
    Color.colorToHSV(initialColor, hsv)
    var currentColor = initialColor

    val root = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        background = makeRoundedDrawable(context, UiPalette.surface, UiPalette.hairline, 14f)
        val p = context.dpInt(16f)
        setPadding(p, p, p, p)
    }

    root.addView(makeLabel(context, "Choose color", sizeSp = 14f, color = UiPalette.textPrimary, bold = true))

    val previewBar = View(context).apply {
        background = makeRoundedDrawable(context, currentColor, UiPalette.hairline, 8f)
    }
    val hexInput = EditText(context).apply {
        setText(AppSettings.toHex(currentColor))
        setTextColor(UiPalette.textPrimary)
        setHintTextColor(UiPalette.textMuted)
        typeface = Typeface.MONOSPACE
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
        background = makeRoundedDrawable(context, UiPalette.inputBg, UiPalette.hairline, 8f)
        setPadding(context.dpInt(10f), context.dpInt(8f), context.dpInt(10f), context.dpInt(8f))
        isSingleLine = true
    }

    var updatingHex = false
    fun refreshColorFromHsv() {
        currentColor = Color.HSVToColor(hsv)
        previewBar.background = makeRoundedDrawable(context, currentColor, UiPalette.hairline, 8f)
        updatingHex = true
        hexInput.setText(AppSettings.toHex(currentColor))
        hexInput.setSelection(hexInput.text.length)
        updatingHex = false
    }

    // 2D Saturation / Value canvas
    val svBox = object : View(context) {
        private val p = Paint(Paint.ANTI_ALIAS_FLAG)
        private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = context.dp(2f)
            color = Color.WHITE
        }
        override fun onMeasure(wSpec: Int, hSpec: Int) {
            setMeasuredDimension(resolveSize(context.dpInt(260f), wSpec), resolveSize(context.dpInt(156f), hSpec))
        }
        override fun onTouchEvent(e: MotionEvent): Boolean {
            if (e.action == MotionEvent.ACTION_DOWN || e.action == MotionEvent.ACTION_MOVE) {
                hsv[1] = (e.x / max(1f, width.toFloat())).coerceIn(0f, 1f)
                hsv[2] = (1f - e.y / max(1f, height.toFloat())).coerceIn(0f, 1f)
                refreshColorFromHsv()
                invalidate()
                return true
            }
            return super.onTouchEvent(e)
        }
        override fun onDraw(c: Canvas) {
            val hueCol = Color.HSVToColor(floatArrayOf(hsv[0], 1f, 1f))
            p.shader = LinearGradient(0f, 0f, width.toFloat(), 0f, Color.WHITE, hueCol, Shader.TileMode.CLAMP)
            c.drawRoundRect(0f, 0f, width.toFloat(), height.toFloat(), context.dp(8f), context.dp(8f), p)
            p.shader = LinearGradient(0f, 0f, 0f, height.toFloat(), Color.TRANSPARENT, Color.BLACK, Shader.TileMode.CLAMP)
            c.drawRoundRect(0f, 0f, width.toFloat(), height.toFloat(), context.dp(8f), context.dp(8f), p)
            p.shader = null
            c.drawCircle(hsv[1] * width, (1f - hsv[2]) * height, context.dp(7f), ring)
        }
    }

    // Hue bar
    val hueBar = object : View(context) {
        private val p = Paint(Paint.ANTI_ALIAS_FLAG)
        private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = context.dp(2f)
            color = Color.WHITE
        }
        private val rainbow = intArrayOf(Color.RED, Color.YELLOW, Color.GREEN, Color.CYAN, Color.BLUE, Color.MAGENTA, Color.RED)
        override fun onMeasure(wSpec: Int, hSpec: Int) {
            setMeasuredDimension(resolveSize(context.dpInt(260f), wSpec), resolveSize(context.dpInt(26f), hSpec))
        }
        override fun onTouchEvent(e: MotionEvent): Boolean {
            if (e.action == MotionEvent.ACTION_DOWN || e.action == MotionEvent.ACTION_MOVE) {
                hsv[0] = ((e.x / max(1f, width.toFloat())).coerceIn(0f, 1f)) * 360f
                refreshColorFromHsv()
                svBox.invalidate()
                invalidate()
                return true
            }
            return super.onTouchEvent(e)
        }
        override fun onDraw(c: Canvas) {
            p.shader = LinearGradient(0f, 0f, width.toFloat(), 0f, rainbow, null, Shader.TileMode.CLAMP)
            c.drawRoundRect(0f, context.dp(5f), width.toFloat(), height - context.dp(5f), context.dp(8f), context.dp(8f), p)
            p.shader = null
            c.drawCircle((hsv[0] / 360f) * width, height * 0.5f, context.dp(8f), ring)
        }
    }

    hexInput.addTextChangedListener(object : TextWatcher {
        override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
        override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
        override fun afterTextChanged(s: Editable?) {
            if (updatingHex) return
            val str = s?.toString()?.trim() ?: return
            if (str.matches(Regex("^#[0-9A-Fa-f]{6}$"))) {
                currentColor = Color.parseColor(str)
                Color.colorToHSV(currentColor, hsv)
                previewBar.background = makeRoundedDrawable(context, currentColor, UiPalette.hairline, 8f)
                svBox.invalidate()
                hueBar.invalidate()
            }
        }
    })

    root.addView(svBox, LinearLayout.LayoutParams(context.dpInt(268f), context.dpInt(156f)).apply { topMargin = context.dpInt(12f) })
    root.addView(hueBar, LinearLayout.LayoutParams(context.dpInt(268f), context.dpInt(26f)).apply { topMargin = context.dpInt(10f) })

    val previewRow = LinearLayout(context).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
    previewRow.addView(previewBar, LinearLayout.LayoutParams(context.dpInt(44f), context.dpInt(36f)).apply { marginEnd = context.dpInt(10f) })
    previewRow.addView(hexInput, LinearLayout.LayoutParams(0, context.dpInt(36f), 1f))
    root.addView(previewRow, LinearLayout.LayoutParams(context.dpInt(268f), LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = context.dpInt(10f) })

    val btnRow = LinearLayout(context).apply { orientation = LinearLayout.HORIZONTAL }
    val cancelBtn = FlatButtonView(context, "Cancel").apply {
        textColor = UiPalette.textSecondary
        onTap = { dialog.dismiss() }
    }
    val applyBtn = FlatButtonView(context, "Apply").apply {
        textColor = UiPalette.accent
        onTap = {
            onPicked(currentColor)
            dialog.dismiss()
        }
    }
    btnRow.addView(cancelBtn, LinearLayout.LayoutParams(0, context.dpInt(38f), 1f).apply { marginEnd = context.dpInt(8f) })
    btnRow.addView(applyBtn, LinearLayout.LayoutParams(0, context.dpInt(38f), 1f))
    root.addView(btnRow, LinearLayout.LayoutParams(context.dpInt(268f), LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = context.dpInt(14f) })

    dialog.setContentView(root)
    dialog.show()
}

/**
 * Searchable Graphite modal dialog for picking Default or Android System fonts.
 */
fun showFontPickerDialog(
    context: Context,
    title: String,
    fonts: List<String>,
    selected: String,
    searchable: Boolean,
    onChoose: (String) -> Unit
) {
    val dialog = Dialog(context)
    dialog.requestWindowFeature(Window.FEATURE_NO_TITLE)
    dialog.window?.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))

    val root = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        background = makeRoundedDrawable(context, UiPalette.surface, UiPalette.hairline, 14f)
        val p = context.dpInt(14f)
        setPadding(p, p, p, p)
    }

    root.addView(makeLabel(context, title, sizeSp = 14f, color = UiPalette.textPrimary, bold = true))

    val listContainer = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL }
    val scroll = ScrollView(context).apply {
        isVerticalScrollBarEnabled = false
        addView(listContainer)
    }

    fun populate(query: String) {
        listContainer.removeAllViews()
        val q = query.trim()
        val matches = if (q.isEmpty()) fonts else fonts.filter { it.contains(q, ignoreCase = true) }
        if (matches.isEmpty()) {
            listContainer.addView(makeLabel(context, "No matching fonts", sizeSp = 12.5f, color = UiPalette.textMuted, gravity = Gravity.CENTER).apply {
                setPadding(0, context.dpInt(20f), 0, context.dpInt(20f))
            })
            return
        }
        for (name in matches) {
            val isSel = name.equals(selected, ignoreCase = true)
            val row = TextView(context).apply {
                text = name
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
                setTextColor(if (isSel) UiPalette.accent else UiPalette.textPrimary)
                typeface = Typeface.create(Typeface.SANS_SERIF, if (isSel) Typeface.BOLD else Typeface.NORMAL)
                background = if (isSel) makeRoundedDrawable(context, UiPalette.raised, null, 7f) else null
                setPadding(context.dpInt(12f), context.dpInt(10f), context.dpInt(12f), context.dpInt(10f))
                setOnClickListener {
                    onChoose(name)
                    dialog.dismiss()
                }
            }
            listContainer.addView(row, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        }
    }

    if (searchable) {
        val search = EditText(context).apply {
            hint = "Search fonts"
            setTextColor(UiPalette.textPrimary)
            setHintTextColor(UiPalette.textMuted)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            background = makeRoundedDrawable(context, UiPalette.inputBg, UiPalette.hairline, 8f)
            setPadding(context.dpInt(10f), context.dpInt(8f), context.dpInt(10f), context.dpInt(8f))
            isSingleLine = true
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
                override fun afterTextChanged(s: Editable?) { populate(s?.toString() ?: "") }
            })
        }
        root.addView(search, LinearLayout.LayoutParams(context.dpInt(280f), LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = context.dpInt(10f) })
    }

    populate("")
    root.addView(scroll, LinearLayout.LayoutParams(context.dpInt(280f), context.dpInt(if (searchable) 280f else 240f)).apply {
        topMargin = context.dpInt(10f)
    })

    dialog.setContentView(root)
    dialog.show()
}

/**
 * Precision Graphite + Warm Brass Canvas bar chart for Daily (24h), Weekly (7d), and Monthly (30d)
 * word/character typing activity with tap & drag-scrub inspection.
 */
class StatsChartView(context: Context) : View(context) {
    private var points: List<StatsBarPoint> = emptyList()
    private var range: StatsRange = StatsRange.MONTHLY
    private var showChars: Boolean = false
    private var selectedIndex: Int = -1

    var onSelectionChanged: ((StatsBarPoint?) -> Unit)? = null

    private val gridPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = UiPalette.hairlineSoft
        strokeWidth = context.dp(1f)
    }
    private val basePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = UiPalette.hairline
        strokeWidth = context.dp(1f)
    }
    private val barActivePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = UiPalette.accent }
    private val barHoverPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = UiPalette.accentHover }
    private val barNormalPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(150, 226, 164, 77) }
    private val barEmptyPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(26, 237, 237, 237) }
    private val highlightPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(18, 226, 164, 77) }
    private val axisPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = UiPalette.textMuted
        textSize = context.dp(9.5f)
        typeface = Typeface.MONOSPACE
    }
    private val barRect = RectF()

    fun setData(pts: List<StatsBarPoint>, r: StatsRange, chars: Boolean) {
        points = pts
        range = r
        showChars = chars
        if (selectedIndex >= pts.size) selectedIndex = -1
        invalidate()
    }

    private fun niceCeiling(maxVal: Long): Long {
        if (maxVal <= 10L) return 10L
        val exp = Math.pow(10.0, Math.floor(Math.log10(maxVal.toDouble())))
        val frac = maxVal.toDouble() / exp
        val nice = when {
            frac <= 1.0 -> 1.0
            frac <= 2.0 -> 2.0
            frac <= 5.0 -> 5.0
            else -> 10.0
        }
        return max(10L, Math.ceil(nice * exp).toLong())
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        val pLeft = context.dp(4f)
        val pRight = max(pLeft + 10f, width - context.dp(38f))
        when (event.action) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_MOVE -> {
                if (points.isNotEmpty() && event.x in pLeft..pRight) {
                    val slotW = (pRight - pLeft) / points.size.toFloat()
                    val idx = ((event.x - pLeft) / slotW).toInt().coerceIn(0, points.size - 1)
                    if (idx != selectedIndex) {
                        selectedIndex = idx
                        invalidate()
                        onSelectionChanged?.invoke(points[idx])
                    }
                    parent?.requestDisallowInterceptTouchEvent(true)
                    return true
                }
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                parent?.requestDisallowInterceptTouchEvent(false)
            }
        }
        return super.onTouchEvent(event)
    }

    override fun onDraw(canvas: Canvas) {
        val d = context.resources.displayMetrics.density
        val pLeft = 4f * d
        val pRight = max(pLeft + 16f, width - 38f * d)
        val pTop = 10f * d
        val pBottom = max(pTop + 16f, height - 20f * d)
        val pW = pRight - pLeft
        val pH = pBottom - pTop

        var rawMax = 0L
        for (p in points) {
            val v = if (showChars) p.chars else p.words
            if (v > rawMax) rawMax = v
        }
        val ceilVal = niceCeiling(rawMax)
        val midY = pTop + pH * 0.5f

        canvas.drawLine(pLeft, pTop, pRight, pTop, gridPaint)
        canvas.drawLine(pLeft, midY, pRight, midY, gridPaint)
        canvas.drawLine(pLeft, pBottom, pRight, pBottom, basePaint)

        axisPaint.color = UiPalette.textMuted
        axisPaint.textAlign = Paint.Align.RIGHT
        val fm = axisPaint.fontMetrics
        val yOff = -(fm.ascent + fm.descent) * 0.5f
        canvas.drawText(DailyStatsStore.formatCompact(ceilVal), width - 2f * d, pTop + yOff, axisPaint)
        canvas.drawText(DailyStatsStore.formatCompact(ceilVal / 2L), width - 2f * d, midY + yOff, axisPaint)
        canvas.drawText("0", width - 2f * d, pBottom + yOff, axisPaint)

        if (points.isEmpty()) return

        val n = points.size
        val slotW = pW / n.toFloat()
        val gap = (if (n <= 7) 10f else if (n <= 24) 3f else 2.2f) * d
        val barW = max(2.5f * d, min(28f * d, slotW - gap))

        for (i in 0 until n) {
            val pt = points[i]
            val slotX = pLeft + i * slotW
            val bx = slotX + (slotW - barW) * 0.5f

            if (i == selectedIndex) {
                canvas.drawRect(slotX + d, pTop, slotX + slotW - d, pBottom, highlightPaint)
            }

            val v = if (showChars) pt.chars else pt.words
            if (v <= 0L) {
                canvas.drawRect(bx, pBottom - 2f * d, bx + barW, pBottom, barEmptyPaint)
            } else {
                val bh = max(3f * d, (v.toFloat() / ceilVal.toFloat()) * (pH - 2f * d))
                val by = pBottom - bh
                val rad = min(3f * d, min(barW * 0.4f, bh * 0.4f))
                barRect.set(bx, by, bx + barW, pBottom)
                val paint = when {
                    i == selectedIndex -> barHoverPaint
                    pt.isCurrent -> barActivePaint
                    else -> barNormalPaint
                }
                canvas.drawRoundRect(barRect, rad, rad, paint)
            }
        }

        axisPaint.textAlign = Paint.Align.CENTER
        val tickBaseline = pBottom + 13f * d
        for (i in 0 until n) {
            val drawTick = when (range) {
                StatsRange.WEEKLY -> true
                StatsRange.DAILY -> i == 0 || i == 6 || i == 12 || i == 18 || i == 23
                StatsRange.MONTHLY -> i == 0 || i == 9 || i == 19 || i == n - 1
            }
            if (!drawTick) continue
            val cx = (pLeft + (i + 0.5f) * slotW).coerceIn(pLeft + 16f * d, pRight - 16f * d)
            axisPaint.color = if (points[i].isCurrent) UiPalette.textSecondary else UiPalette.textMuted
            canvas.drawText(points[i].label, cx, tickBaseline, axisPaint)
        }
    }
}
