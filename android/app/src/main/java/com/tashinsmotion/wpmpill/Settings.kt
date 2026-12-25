package com.tashinsmotion.wpmpill

import android.content.Context
import android.content.SharedPreferences
import android.graphics.Color
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

enum class PlacementMode(val id: Int) {
    BESIDE_INPUT(0),
    ABOVE_KEYBOARD(1),
    FREE_DRAG(2);

    companion object {
        fun fromId(id: Int): PlacementMode = entries.firstOrNull { it.id == id } ?: BESIDE_INPUT
    }
}

enum class PillAnchor(val id: Int) {
    RIGHT(0),
    ABOVE_RIGHT(1),
    ABOVE(2),
    LEFT(3),
    CENTER(4);

    companion object {
        fun fromId(id: Int): PillAnchor = entries.firstOrNull { it.id == id } ?: RIGHT
    }
}

enum class SpeedColorTarget(val id: Int) {
    TEXT(0),
    BACKGROUND(1);

    companion object {
        fun fromId(id: Int): SpeedColorTarget = entries.firstOrNull { it.id == id } ?: TEXT
    }
}

enum class MeasureMode(val id: Int) {
    CHARACTERS(0),
    WORDS(1),
    SENTENCE(2);

    companion object {
        fun fromId(id: Int): MeasureMode = entries.firstOrNull { it.id == id } ?: CHARACTERS
    }
}

/**
 * Shared singleton settings model with exact WPMPill out-of-the-box defaults
 * (Amber preset, Tint by speed ON with Slow < 40 / Fast >= 120, DM Sans default font,
 * 24 / 12 / 8 / 26 / 16 geometry, Follow smoothness = 100%, Shake OFF).
 */
class AppSettings {
    @Volatile var paused: Boolean = false
    @Volatile var visualVersion: Int = 1

    // --- Appearance & Colors (Amber theme default) ---
    var backgroundColor: Int = Color.rgb(34, 27, 18)       // #221B12
    var textColor: Int = Color.rgb(244, 196, 114)          // #F4C472
    var borderColor: Int = Color.rgb(226, 164, 77)         // #E2A44D
    var borderAlpha: Int = 88                              // 0..255
    var showBorder: Boolean = true
    var borderWidthDp: Float = 1.0f                        // 0.5..3.0 dp
    var opacityPercent: Int = 95                           // 25..100
    var showShadow: Boolean = true

    // --- Glassmorphism ---
    var glassEnabled: Boolean = false
    var glassBlurRadius: Int = 10                          // 2..24
    var glassTintPercent: Int = 36                         // 5..85 %
    var glassVibrancyPercent: Int = 125                    // 100..180 %
    var glassHighlightPercent: Int = 55                    // 0..100 %

    // --- Dynamic Speed Colors (ON by default, Fast >= 120 wpm) ---
    var useSpeedColors: Boolean = true
    var speedColorTarget: SpeedColorTarget = SpeedColorTarget.TEXT
    var slowWpmThreshold: Int = 40
    var fastWpmThreshold: Int = 120
    var slowColor: Int = Color.rgb(226, 164, 77)           // #E2A44D
    var normalColor: Int = Color.rgb(242, 242, 245)        // #F2F2F5
    var fastColor: Int = Color.rgb(76, 195, 138)           // #4CC38A

    // --- Shape & Typography (DM Sans default + 24 / 12 / 8 / 26 / 16 geometry) ---
    var cornerRadiusDp: Int = 24
    var pillHeightDp: Int = 16
    var horizontalPaddingDp: Int = 12
    var verticalPaddingDp: Int = 8
    var minWidthDp: Int = 26
    var fontFamily: String = "DM Sans"
    var fontSizeSp: Float = 12.0f
    var fontBold: Boolean = true

    // --- WPM & Timing ---
    var measureBy: MeasureMode = MeasureMode.CHARACTERS
    var charsPerWord: Int = 5
    var minCharsToShow: Int = 3
    var minWordsToShow: Int = 2
    var windowSeconds: Double = 5.0
    var minWpmToShow: Int = 1
    var maxWpmCap: Int = 300
    var bubbleDurationSeconds: Double = 1.8
    var fadeOutSeconds: Double = 0.35
    var holdWpmWhileLingering: Boolean = true
    var hideInPasswordFields: Boolean = true

    // --- High-Speed Shake Animation (OFF by default) ---
    var shakeEnabled: Boolean = false
    var shakeWpmThreshold: Int = 100
    var shakeIntensityPercent: Int = 100

    // --- Mobile Placement & Motion ---
    var placementMode: PlacementMode = PlacementMode.BESIDE_INPUT
    var anchor: PillAnchor = PillAnchor.RIGHT
    var offsetXDp: Int = 12
    var offsetYDp: Int = 0
    var followSmoothness: Int = 100
    var freeXFraction: Float = 0.80f
    var freeYFraction: Float = 0.45f
    var autoUpdateEnabled: Boolean = true

    fun applyPreset(name: String) {
        when (name) {
            "Graphite", "Dark" -> {
                glassEnabled = false
                backgroundColor = Color.rgb(20, 20, 22)
                textColor = Color.rgb(242, 242, 245)
                borderColor = Color.WHITE
                borderAlpha = 38
                showBorder = true
                opacityPercent = 94
                showShadow = true
            }
            "Paper", "Light" -> {
                glassEnabled = false
                backgroundColor = Color.rgb(248, 246, 241)
                textColor = Color.rgb(26, 24, 21)
                borderColor = Color.rgb(30, 26, 22)
                borderAlpha = 42
                showBorder = true
                opacityPercent = 96
                showShadow = true
            }
            "Amber" -> {
                glassEnabled = false
                backgroundColor = Color.rgb(34, 27, 18)
                textColor = Color.rgb(244, 196, 114)
                borderColor = Color.rgb(226, 164, 77)
                borderAlpha = 88
                showBorder = true
                opacityPercent = 95
                showShadow = true
            }
            "Forest" -> {
                glassEnabled = false
                backgroundColor = Color.rgb(18, 32, 26)
                textColor = Color.rgb(148, 232, 184)
                borderColor = Color.rgb(76, 195, 138)
                borderAlpha = 84
                showBorder = true
                opacityPercent = 95
                showShadow = true
            }
            "Smoke" -> {
                glassEnabled = true
                glassBlurRadius = 12
                glassTintPercent = 42
                glassVibrancyPercent = 125
                glassHighlightPercent = 60
                backgroundColor = Color.rgb(18, 19, 22)
                textColor = Color.rgb(248, 248, 250)
                borderColor = Color.WHITE
                borderAlpha = 68
                showBorder = true
                opacityPercent = 98
                showShadow = true
            }
            "Ice" -> {
                glassEnabled = true
                glassBlurRadius = 14
                glassTintPercent = 34
                glassVibrancyPercent = 135
                glassHighlightPercent = 82
                backgroundColor = Color.rgb(245, 247, 252)
                textColor = Color.rgb(20, 22, 26)
                borderColor = Color.WHITE
                borderAlpha = 135
                showBorder = true
                opacityPercent = 98
                showShadow = true
            }
            "Clear lens" -> {
                glassEnabled = true
                glassBlurRadius = 8
                glassTintPercent = 18
                glassVibrancyPercent = 145
                glassHighlightPercent = 92
                backgroundColor = Color.rgb(26, 28, 32)
                textColor = Color.rgb(250, 250, 252)
                borderColor = Color.WHITE
                borderAlpha = 96
                showBorder = true
                opacityPercent = 98
                showShadow = true
            }
            "Warm frost" -> {
                glassEnabled = true
                glassBlurRadius = 14
                glassTintPercent = 38
                glassVibrancyPercent = 130
                glassHighlightPercent = 68
                backgroundColor = Color.rgb(46, 36, 24)
                textColor = Color.rgb(252, 232, 196)
                borderColor = Color.rgb(246, 212, 156)
                borderAlpha = 92
                showBorder = true
                opacityPercent = 98
                showShadow = true
            }
        }
    }

    fun resetToDefaults() {
        val d = AppSettings()
        backgroundColor = d.backgroundColor
        textColor = d.textColor
        borderColor = d.borderColor
        borderAlpha = d.borderAlpha
        showBorder = d.showBorder
        borderWidthDp = d.borderWidthDp
        opacityPercent = d.opacityPercent
        showShadow = d.showShadow

        glassEnabled = d.glassEnabled
        glassBlurRadius = d.glassBlurRadius
        glassTintPercent = d.glassTintPercent
        glassVibrancyPercent = d.glassVibrancyPercent
        glassHighlightPercent = d.glassHighlightPercent

        useSpeedColors = d.useSpeedColors
        speedColorTarget = d.speedColorTarget
        slowWpmThreshold = d.slowWpmThreshold
        fastWpmThreshold = d.fastWpmThreshold
        slowColor = d.slowColor
        normalColor = d.normalColor
        fastColor = d.fastColor

        cornerRadiusDp = d.cornerRadiusDp
        pillHeightDp = d.pillHeightDp
        horizontalPaddingDp = d.horizontalPaddingDp
        verticalPaddingDp = d.verticalPaddingDp
        minWidthDp = d.minWidthDp
        fontFamily = d.fontFamily
        fontSizeSp = d.fontSizeSp
        fontBold = d.fontBold

        measureBy = d.measureBy
        charsPerWord = d.charsPerWord
        minCharsToShow = d.minCharsToShow
        minWordsToShow = d.minWordsToShow
        windowSeconds = d.windowSeconds
        minWpmToShow = d.minWpmToShow
        maxWpmCap = d.maxWpmCap
        bubbleDurationSeconds = d.bubbleDurationSeconds
        fadeOutSeconds = d.fadeOutSeconds
        holdWpmWhileLingering = d.holdWpmWhileLingering
        hideInPasswordFields = d.hideInPasswordFields

        shakeEnabled = d.shakeEnabled
        shakeWpmThreshold = d.shakeWpmThreshold
        shakeIntensityPercent = d.shakeIntensityPercent

        placementMode = d.placementMode
        anchor = d.anchor
        offsetXDp = d.offsetXDp
        offsetYDp = d.offsetYDp
        followSmoothness = d.followSmoothness
        freeXFraction = d.freeXFraction
        freeYFraction = d.freeYFraction
        autoUpdateEnabled = d.autoUpdateEnabled
    }

    fun clampAll() {
        borderAlpha = borderAlpha.coerceIn(0, 255)
        borderWidthDp = borderWidthDp.coerceIn(0.5f, 3.0f)
        opacityPercent = opacityPercent.coerceIn(25, 100)
        glassBlurRadius = glassBlurRadius.coerceIn(2, 24)
        glassTintPercent = glassTintPercent.coerceIn(5, 85)
        glassVibrancyPercent = glassVibrancyPercent.coerceIn(100, 180)
        glassHighlightPercent = glassHighlightPercent.coerceIn(0, 100)
        slowWpmThreshold = slowWpmThreshold.coerceIn(10, 200)
        fastWpmThreshold = fastWpmThreshold.coerceIn(slowWpmThreshold + 5, 300)
        cornerRadiusDp = cornerRadiusDp.coerceIn(0, 24)
        pillHeightDp = pillHeightDp.coerceIn(14, 44)
        horizontalPaddingDp = horizontalPaddingDp.coerceIn(4, 24)
        verticalPaddingDp = verticalPaddingDp.coerceIn(1, 20)
        minWidthDp = minWidthDp.coerceIn(20, 72)
        fontSizeSp = fontSizeSp.coerceIn(9f, 26f)
        charsPerWord = charsPerWord.coerceIn(3, 8)
        minCharsToShow = minCharsToShow.coerceIn(2, 50)
        minWordsToShow = minWordsToShow.coerceIn(1, 15)
        windowSeconds = windowSeconds.coerceIn(2.0, 15.0)
        minWpmToShow = minWpmToShow.coerceIn(0, 150)
        maxWpmCap = maxWpmCap.coerceIn(80, 500)
        bubbleDurationSeconds = bubbleDurationSeconds.coerceIn(0.5, 10.0)
        fadeOutSeconds = fadeOutSeconds.coerceIn(0.10, 1.50)
        shakeWpmThreshold = shakeWpmThreshold.coerceIn(60, 200)
        shakeIntensityPercent = shakeIntensityPercent.coerceIn(25, 200)
        offsetXDp = offsetXDp.coerceIn(-24, 48)
        offsetYDp = offsetYDp.coerceIn(-48, 48)
        followSmoothness = followSmoothness.coerceIn(0, 100)
        freeXFraction = freeXFraction.coerceIn(0.02f, 0.98f)
        freeYFraction = freeYFraction.coerceIn(0.05f, 0.90f)
    }

    companion object {
        const val CURRENT_VERSION = 5

        fun toHex(color: Int): String =
            String.format("#%02X%02X%02X", Color.red(color), Color.green(color), Color.blue(color))

        fun adjustColor(color: Int, factor: Float, alpha: Int): Int {
            var r = (Color.red(color) * factor).roundToInt()
            var g = (Color.green(color) * factor).roundToInt()
            var b = (Color.blue(color) * factor).roundToInt()
            if (factor > 1f) {
                if (r == Color.red(color) && r < 245) r += 5
                if (g == Color.green(color) && g < 245) g += 5
                if (b == Color.blue(color) && b < 245) b += 5
            }
            return Color.argb(
                alpha.coerceIn(0, 255),
                max(0, min(255, r)),
                max(0, min(255, g)),
                max(0, min(255, b))
            )
        }
    }
}

/**
 * Thread-safe SharedPreferences-backed settings store shared across MainActivity,
 * WpmAccessibilityService, and WpmQuickTileService.
 */
object SettingsStore {
    private const val PREFS_NAME = "wpmpill_settings"
    private val listeners = CopyOnWriteArrayList<() -> Unit>()
    @Volatile private var instance: AppSettings? = null

    fun get(context: Context): AppSettings {
        instance?.let { return it }
        synchronized(this) {
            instance?.let { return it }
            val loaded = loadFromPrefs(context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE))
            instance = loaded
            return loaded
        }
    }

    fun addListener(listener: () -> Unit) {
        listeners.addIfAbsent(listener)
    }

    fun removeListener(listener: () -> Unit) {
        listeners.remove(listener)
    }

    fun saveAndNotify(context: Context, settings: AppSettings) {
        settings.clampAll()
        settings.visualVersion++
        saveToPrefs(context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE), settings)
        for (l in listeners) l()
    }

    fun notifyPausedChanged(context: Context, paused: Boolean) {
        val s = get(context)
        s.paused = paused
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit().putBoolean("paused", paused).apply()
        for (l in listeners) l()
    }

    private fun loadFromPrefs(p: SharedPreferences): AppSettings {
        val s = AppSettings()
        if (p.getInt("settingsVersion", 0) < AppSettings.CURRENT_VERSION) {
            saveToPrefs(p, s)
            return s
        }
        s.paused = p.getBoolean("paused", false)
        s.backgroundColor = p.getInt("backgroundColor", s.backgroundColor)
        s.textColor = p.getInt("textColor", s.textColor)
        s.borderColor = p.getInt("borderColor", s.borderColor)
        s.borderAlpha = p.getInt("borderAlpha", s.borderAlpha)
        s.showBorder = p.getBoolean("showBorder", s.showBorder)
        s.borderWidthDp = p.getFloat("borderWidthDp", s.borderWidthDp)
        s.opacityPercent = p.getInt("opacityPercent", s.opacityPercent)
        s.showShadow = p.getBoolean("showShadow", s.showShadow)

        s.glassEnabled = p.getBoolean("glassEnabled", s.glassEnabled)
        s.glassBlurRadius = p.getInt("glassBlurRadius", s.glassBlurRadius)
        s.glassTintPercent = p.getInt("glassTintPercent", s.glassTintPercent)
        s.glassVibrancyPercent = p.getInt("glassVibrancyPercent", s.glassVibrancyPercent)
        s.glassHighlightPercent = p.getInt("glassHighlightPercent", s.glassHighlightPercent)

        s.useSpeedColors = p.getBoolean("useSpeedColors", s.useSpeedColors)
        s.speedColorTarget = SpeedColorTarget.fromId(p.getInt("speedColorTarget", s.speedColorTarget.id))
        s.slowWpmThreshold = p.getInt("slowWpmThreshold", s.slowWpmThreshold)
        s.fastWpmThreshold = p.getInt("fastWpmThreshold", s.fastWpmThreshold)
        s.slowColor = p.getInt("slowColor", s.slowColor)
        s.normalColor = p.getInt("normalColor", s.normalColor)
        s.fastColor = p.getInt("fastColor", s.fastColor)

        s.cornerRadiusDp = p.getInt("cornerRadiusDp", s.cornerRadiusDp)
        s.pillHeightDp = p.getInt("pillHeightDp", s.pillHeightDp)
        s.horizontalPaddingDp = p.getInt("horizontalPaddingDp", s.horizontalPaddingDp)
        s.verticalPaddingDp = p.getInt("verticalPaddingDp", s.verticalPaddingDp)
        s.minWidthDp = p.getInt("minWidthDp", s.minWidthDp)
        s.fontFamily = p.getString("fontFamily", s.fontFamily) ?: "DM Sans"
        s.fontSizeSp = p.getFloat("fontSizeSp", s.fontSizeSp)
        s.fontBold = p.getBoolean("fontBold", s.fontBold)

        s.measureBy = MeasureMode.fromId(p.getInt("measureBy", s.measureBy.id))
        s.charsPerWord = p.getInt("charsPerWord", s.charsPerWord)
        s.minCharsToShow = p.getInt("minCharsToShow", s.minCharsToShow)
        s.minWordsToShow = p.getInt("minWordsToShow", s.minWordsToShow)
        s.windowSeconds = p.getFloat("windowSeconds", s.windowSeconds.toFloat()).toDouble()
        s.minWpmToShow = p.getInt("minWpmToShow", s.minWpmToShow)
        s.maxWpmCap = p.getInt("maxWpmCap", s.maxWpmCap)
        s.bubbleDurationSeconds = p.getFloat("bubbleDurationSeconds", s.bubbleDurationSeconds.toFloat()).toDouble()
        s.fadeOutSeconds = p.getFloat("fadeOutSeconds", s.fadeOutSeconds.toFloat()).toDouble()
        s.holdWpmWhileLingering = p.getBoolean("holdWpmWhileLingering", s.holdWpmWhileLingering)
        s.hideInPasswordFields = p.getBoolean("hideInPasswordFields", s.hideInPasswordFields)

        s.shakeEnabled = p.getBoolean("shakeEnabled", s.shakeEnabled)
        s.shakeWpmThreshold = p.getInt("shakeWpmThreshold", s.shakeWpmThreshold)
        s.shakeIntensityPercent = p.getInt("shakeIntensityPercent", s.shakeIntensityPercent)

        s.placementMode = PlacementMode.fromId(p.getInt("placementMode", s.placementMode.id))
        s.anchor = PillAnchor.fromId(p.getInt("anchor", s.anchor.id))
        s.offsetXDp = p.getInt("offsetXDp", s.offsetXDp)
        s.offsetYDp = p.getInt("offsetYDp", s.offsetYDp)
        s.followSmoothness = p.getInt("followSmoothness", s.followSmoothness)
        s.freeXFraction = p.getFloat("freeXFraction", s.freeXFraction)
        s.freeYFraction = p.getFloat("freeYFraction", s.freeYFraction)
        s.autoUpdateEnabled = p.getBoolean("autoUpdateEnabled", true)

        s.clampAll()
        return s
    }

    private fun saveToPrefs(p: SharedPreferences, s: AppSettings) {
        p.edit()
            .putInt("settingsVersion", AppSettings.CURRENT_VERSION)
            .putBoolean("paused", s.paused)
            .putInt("backgroundColor", s.backgroundColor)
            .putInt("textColor", s.textColor)
            .putInt("borderColor", s.borderColor)
            .putInt("borderAlpha", s.borderAlpha)
            .putBoolean("showBorder", s.showBorder)
            .putFloat("borderWidthDp", s.borderWidthDp)
            .putInt("opacityPercent", s.opacityPercent)
            .putBoolean("showShadow", s.showShadow)
            .putBoolean("glassEnabled", s.glassEnabled)
            .putInt("glassBlurRadius", s.glassBlurRadius)
            .putInt("glassTintPercent", s.glassTintPercent)
            .putInt("glassVibrancyPercent", s.glassVibrancyPercent)
            .putInt("glassHighlightPercent", s.glassHighlightPercent)
            .putBoolean("useSpeedColors", s.useSpeedColors)
            .putInt("speedColorTarget", s.speedColorTarget.id)
            .putInt("slowWpmThreshold", s.slowWpmThreshold)
            .putInt("fastWpmThreshold", s.fastWpmThreshold)
            .putInt("slowColor", s.slowColor)
            .putInt("normalColor", s.normalColor)
            .putInt("fastColor", s.fastColor)
            .putInt("cornerRadiusDp", s.cornerRadiusDp)
            .putInt("pillHeightDp", s.pillHeightDp)
            .putInt("horizontalPaddingDp", s.horizontalPaddingDp)
            .putInt("verticalPaddingDp", s.verticalPaddingDp)
            .putInt("minWidthDp", s.minWidthDp)
            .putString("fontFamily", s.fontFamily)
            .putFloat("fontSizeSp", s.fontSizeSp)
            .putBoolean("fontBold", s.fontBold)
            .putInt("measureBy", s.measureBy.id)
            .putInt("charsPerWord", s.charsPerWord)
            .putInt("minCharsToShow", s.minCharsToShow)
            .putInt("minWordsToShow", s.minWordsToShow)
            .putFloat("windowSeconds", s.windowSeconds.toFloat())
            .putInt("minWpmToShow", s.minWpmToShow)
            .putInt("maxWpmCap", s.maxWpmCap)
            .putFloat("bubbleDurationSeconds", s.bubbleDurationSeconds.toFloat())
            .putFloat("fadeOutSeconds", s.fadeOutSeconds.toFloat())
            .putBoolean("holdWpmWhileLingering", s.holdWpmWhileLingering)
            .putBoolean("hideInPasswordFields", s.hideInPasswordFields)
            .putBoolean("shakeEnabled", s.shakeEnabled)
            .putInt("shakeWpmThreshold", s.shakeWpmThreshold)
            .putInt("shakeIntensityPercent", s.shakeIntensityPercent)
            .putInt("placementMode", s.placementMode.id)
            .putInt("anchor", s.anchor.id)
            .putInt("offsetXDp", s.offsetXDp)
            .putInt("offsetYDp", s.offsetYDp)
            .putInt("followSmoothness", s.followSmoothness)
            .putFloat("freeXFraction", s.freeXFraction)
            .putFloat("freeYFraction", s.freeYFraction)
            .putBoolean("autoUpdateEnabled", s.autoUpdateEnabled)
            .apply()
    }
}
