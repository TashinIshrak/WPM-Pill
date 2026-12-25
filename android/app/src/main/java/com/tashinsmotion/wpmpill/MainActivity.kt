package com.tashinsmotion.wpmpill

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.Editable
import android.text.TextWatcher
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Responsive mobile Settings UI for WPMPill (Graphite + Warm Brass unslopped design).
 * Adapts cleanly from compact 360dp phones up to tablets/foldables (640dp max column width),
 * with sticky Live Typing Stage, permission guide, all 5 customization tabs, and TashinsMotion links.
 */
class MainActivity : Activity() {
    companion object {
        const val BRAND_NAME = "TashinsMotion"
        const val LINKTREE_URL = "https://linktr.ee/tashinsmotion"
        const val YOUTUBE_URL = "https://www.youtube.com/@tashinsmotion"
        const val INSTAGRAM_URL = "https://www.instagram.com/tashinsmotion"
        const val FACEBOOK_URL = "https://www.facebook.com/tashinishrak/"
        const val WEBSITE_URL = "https://tashinsmotion.framer.website/"
    }

    private lateinit var settings: AppSettings
    private lateinit var localPreviewTracker: WpmTracker
    private lateinit var stageView: LiveStageView
    private lateinit var backdropSeg: SegmentedControlView
    private lateinit var speedSeg: SegmentedControlView
    private lateinit var statusBtn: FlatButtonView
    private lateinit var setupCard: RuledGroupLayout
    private lateinit var overlayPermBtn: FlatButtonView
    private lateinit var accPermBtn: FlatButtonView
    private var restrictedPermBtn: FlatButtonView? = null
    private var restrictedHintLbl: TextView? = null
    private var dragCalibBtn: FlatButtonView? = null
    private var topUpdateBannerBtn: FlatButtonView? = null
    private var updateStatusLbl: TextView? = null
    private var checkUpdateBtn: FlatButtonView? = null

    // Daily stats UI
    private var wordsCardTitleLbl: TextView? = null
    private var charsCardTitleLbl: TextView? = null
    private var todayWordsValLbl: TextView? = null
    private var todayWordsSubLbl: TextView? = null
    private var todayCharsValLbl: TextView? = null
    private var todayCharsSubLbl: TextView? = null
    private var recordsListContainer: LinearLayout? = null
    private var statsChartView: StatsChartView? = null
    private var chartReadoutLbl: TextView? = null
    private var statsRange: StatsRange = StatsRange.MONTHLY
    private var statsChartShowChars = false
    private var lastRenderedStatsChars = -1L
    private var lastRenderedStatsWords = -1L

    private val navTabs = mutableListOf<NavTabButtonView>()
    private val tabPages = mutableListOf<View>()
    private val syncActions = mutableListOf<() -> Unit>()

    private var previewSampleWpm = 84
    private var syncing = false
    private var activeTab = 0
    private var dragCalibrationOn = false

    private val uiHandler = Handler(Looper.getMainLooper())
    private var previewLoopRunning = false
    private val previewTick = object : Runnable {
        override fun run() {
            if (!previewLoopRunning) return
            val svcWpm = WpmAccessibilityService.liveWpm
            val localSample = localPreviewTracker.sample(0.05)
            val live = if (svcWpm > 0) svcWpm else if (localSample.shouldShow) localSample.displayWpm else 0
            val shown = if (live > 0) live else previewSampleWpm

            stageView.setLiveState(shown, live > 0)
            refreshDailyStatsUi(force = false)
            val shaking = settings.shakeEnabled && shown > settings.shakeWpmThreshold
            if (shaking) stageView.invalidate()
            uiHandler.postDelayed(this, if (shaking) 16L else 80L)
        }
    }

    private val externalSettingsListener: () -> Unit = {
        runOnUiThread {
            if (!syncing && !isFinishing) syncAllControls()
        }
    }

    private val updaterListener: () -> Unit = {
        runOnUiThread {
            if (!isFinishing) syncUpdateUi()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        settings = SettingsStore.get(this)
        localPreviewTracker = WpmTracker(settings).apply {
            onCountChar = { n -> if (!WpmAccessibilityService.isServiceConnected) DailyStatsStore.recordChar(this@MainActivity, n) }
            onCountWord = { n -> if (!WpmAccessibilityService.isServiceConnected) DailyStatsStore.recordWord(this@MainActivity, n) }
        }
        AutoUpdater.ensureInitialMessage(this)
        SettingsStore.addListener(externalSettingsListener)
        AutoUpdater.addListener(updaterListener)

        buildRootLayout()
        syncAllControls()
        syncUpdateUi()

        if (settings.autoUpdateEnabled) {
            AutoUpdater.checkInBackground(this, autoDownload = true)
        }
    }

    override fun onResume() {
        super.onResume()
        refreshPermissionBanner()
        syncAllControls()
        if (!previewLoopRunning) {
            previewLoopRunning = true
            uiHandler.post(previewTick)
        }
    }

    override fun onPause() {
        previewLoopRunning = false
        uiHandler.removeCallbacks(previewTick)
        if (!WpmAccessibilityService.isServiceConnected) {
            localPreviewTracker.reset()
        }
        DailyStatsStore.flush(this)
        if (dragCalibrationOn) {
            dragCalibrationOn = false
            WpmAccessibilityService.instance?.setDragCalibration(false)
            dragCalibBtn?.title = "Drag pill on screen"
        }
        super.onPause()
    }

    override fun onDestroy() {
        SettingsStore.removeListener(externalSettingsListener)
        AutoUpdater.removeListener(updaterListener)
        previewLoopRunning = false
        uiHandler.removeCallbacks(previewTick)
        stageView.releaseBuffers()
        FontLibrary.clearSystemFontCache()
        super.onDestroy()
    }

    private fun saveSettings() {
        syncing = true
        SettingsStore.saveAndNotify(this, settings)
        stageView.invalidate()
        syncing = false
    }

    private fun syncAllControls() {
        syncing = true
        for (a in syncActions) a()
        updatePauseBadge()
        stageView.invalidate()
        syncing = false
    }

    private fun updatePauseBadge() {
        statusBtn.title = if (settings.paused) "Paused" else "Active"
        statusBtn.rightMeta = if (settings.paused) "Off" else "On"
        statusBtn.swatchColor = if (settings.paused) UiPalette.accent else UiPalette.positive
    }

    private fun syncUpdateUi() {
        val st = AutoUpdater.status
        val ready = st == UpdateStatus.READY_TO_RESTART
        val busy = st == UpdateStatus.CHECKING || st == UpdateStatus.DOWNLOADING
        val tag = AutoUpdater.latestTag ?: ""

        topUpdateBannerBtn?.let { b ->
            b.visibility = if (ready) View.VISIBLE else View.GONE
            if (ready) {
                b.title = "Updated to $tag — Tap to restart"
                b.rightMeta = "Restart"
            }
        }

        updateStatusLbl?.let { lbl ->
            lbl.text = AutoUpdater.statusMessage.ifEmpty { "Current version · ${AutoUpdater.currentVersionTag(this)}" }
            lbl.setTextColor(if (ready) UiPalette.accent else UiPalette.textSecondary)
        }

        checkUpdateBtn?.let { btn ->
            btn.isEnabled = !busy
            if (ready) {
                btn.title = "Tap to restart & apply $tag"
                btn.textColor = UiPalette.accent
                btn.swatchColor = UiPalette.accent
            } else {
                btn.title = if (busy) "Checking..." else "Check for update"
                btn.textColor = UiPalette.textPrimary
                btn.swatchColor = null
            }
        }
    }

    private fun refreshPermissionBanner() {
        val hasOverlay = Settings.canDrawOverlays(this)
        val hasAcc = WpmAccessibilityService.isServiceConnected

        overlayPermBtn.swatchColor = if (hasOverlay) UiPalette.positive else UiPalette.accent
        overlayPermBtn.rightMeta = if (hasOverlay) "Ready" else "Grant"
        accPermBtn.swatchColor = if (hasAcc) UiPalette.positive else UiPalette.accent
        accPermBtn.rightMeta = if (hasAcc) "Ready" else "Enable"

        val showRestrictedHelp = !hasAcc && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
        restrictedPermBtn?.visibility = if (showRestrictedHelp) View.VISIBLE else View.GONE
        restrictedHintLbl?.visibility = if (showRestrictedHelp) View.VISIBLE else View.GONE

        setupCard.visibility = if (hasOverlay && hasAcc) View.GONE else View.VISIBLE
    }

    // ============================================================
    // RESPONSIVE ROOT LAYOUT
    // ============================================================
    private fun buildRootLayout() {
        val outer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(UiPalette.canvas)
        }

        // Edge-to-edge inset safety for Android 15 (API 35) status & gesture bars
        ViewCompat.setOnApplyWindowInsetsListener(outer) { v, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime())
            v.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            insets
        }

        // --- 1. Sticky Top Bar (#0F0F10, wordmark + TashinsMotion link + Active/Paused toggle) ---
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(UiPalette.sidebar)
            setPadding(dpInt(16f), dpInt(12f), dpInt(16f), dpInt(12f))
        }

        val brandCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        brandCol.addView(TwoToneWordmarkView(this))
        val subRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val subLink = makeLabel(this, BRAND_NAME, sizeSp = 11.5f, color = UiPalette.textMuted).apply {
            setOnClickListener { openUrl(FACEBOOK_URL) }
        }
        val verLbl = makeLabel(
            this,
            " · ${AutoUpdater.currentVersionTag(this)}",
            sizeSp = 10.8f,
            color = UiPalette.textMuted,
            mono = true
        )
        subRow.addView(subLink)
        subRow.addView(verLbl)
        brandCol.addView(subRow)
        header.addView(brandCol, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))

        statusBtn = FlatButtonView(this, "Active").apply {
            leftAlign = true
            rightMeta = "On"
            swatchColor = UiPalette.positive
            radiusDp = 8f
            onTap = {
                SettingsStore.notifyPausedChanged(this@MainActivity, !settings.paused)
                updatePauseBadge()
            }
        }
        header.addView(statusBtn, LinearLayout.LayoutParams(dpInt(112f), dpInt(34f)))
        outer.addView(header, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))

        // Hairline under header
        outer.addView(View(this).apply { setBackgroundColor(UiPalette.hairline) }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, max(1, dpInt(1f))))

        // --- 2. Scrollable Responsive Body (centered max 640dp on tablets, full width on phones) ---
        val scroll = ScrollView(this).apply {
            isVerticalScrollBarEnabled = false
            isFillViewport = true
        }
        val centerFrame = FrameLayout(this)
        val contentCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            val pad = dpInt(16f)
            setPadding(pad, dpInt(12f), pad, dpInt(28f))
        }

        val screenWidthPx = resources.displayMetrics.widthPixels
        val maxColW = min(screenWidthPx, dpInt(640f))
        centerFrame.addView(
            contentCol,
            FrameLayout.LayoutParams(maxColW, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.CENTER_HORIZONTAL)
        )
        scroll.addView(centerFrame)
        outer.addView(scroll, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))

        // --- Update Ready Banner (appears automatically once SHA-256 verified update downloads) ---
        val banner = FlatButtonView(this, "Updated — Tap to restart").apply {
            leftAlign = true
            rightMeta = "Restart"
            swatchColor = UiPalette.accent
            textColor = UiPalette.accent
            radiusDp = 10f
            visibility = View.GONE
            onTap = { AutoUpdater.applyUpdate(this@MainActivity) }
        }
        topUpdateBannerBtn = banner
        contentCol.addView(banner, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(42f)).apply {
            bottomMargin = dpInt(10f)
        })

        // --- Permission Setup Checklist (auto-hides once both granted) ---
        buildPermissionSetupCard(contentCol)

        // --- Live Interactive Typing Stage ---
        buildLiveStageCard(contentCol)

        // --- Horizontally Scrollable 5-Tab Navigation Bar ---
        buildTabBar(contentCol)

        // --- Tab Content Container ---
        val pageHost = FrameLayout(this)
        contentCol.addView(pageHost, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            topMargin = dpInt(12f)
        })

        val pages = listOf(
            buildStatsTab(),
            buildAppearanceTab(),
            buildGlassTab(),
            buildShapeTab(),
            buildTimingTab(),
            buildPositionTab()
        )
        for (p in pages) {
            p.visibility = View.GONE
            tabPages.add(p)
            pageHost.addView(p, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT))
        }

        selectTab(0)
        setContentView(outer)
    }

    private fun buildPermissionSetupCard(parent: LinearLayout) {
        setupCard = RuledGroupLayout(this, "Enable live floating pill")
        setupCard.addView(makeLabel(
            this,
            "Grant both permissions so WPMPill floats over every app. Zero keylogging — timestamps only.",
            sizeSp = 11.5f,
            color = UiPalette.textMuted
        ).apply {
            setPadding(0, 0, 0, dpInt(10f))
        })

        overlayPermBtn = FlatButtonView(this, "Display over other apps").apply {
            leftAlign = true
            swatchColor = UiPalette.accent
            rightMeta = "Grant"
            onTap = {
                try {
                    startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                } catch (_: Throwable) {
                    startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION))
                }
            }
        }
        setupCard.addView(overlayPermBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(38f)).apply {
            bottomMargin = dpInt(8f)
        })

        accPermBtn = FlatButtonView(this, "Accessibility typing rhythm").apply {
            leftAlign = true
            swatchColor = UiPalette.accent
            rightMeta = "Enable"
            onTap = {
                try {
                    startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                } catch (_: Throwable) {}
            }
        }
        setupCard.addView(accPermBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(38f)))

        // Android 13+ sideloaded APKs show "Restricted setting" until user taps "Allow restricted settings" in App info
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val hintLbl = makeLabel(
                this,
                "Blocked by Android \"Restricted setting\"? First tap WPMPill in Accessibility so the popup appears, then tap App info below \u2192 \u22ee (top right) or bottom switch \u2192 Allow restricted settings.",
                sizeSp = 11.2f,
                color = UiPalette.textMuted
            )
            restrictedHintLbl = hintLbl
            setupCard.addView(hintLbl, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dpInt(10f)
                bottomMargin = dpInt(6f)
            })

            val appInfoBtn = FlatButtonView(this, "Allow restricted settings (App info)").apply {
                leftAlign = true
                textColor = UiPalette.accent
                rightMeta = "Open"
                onTap = {
                    try {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                    } catch (_: Throwable) {}
                }
            }
            restrictedPermBtn = appInfoBtn
            setupCard.addView(appInfoBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(36f)))
        }

        parent.addView(setupCard, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            bottomMargin = dpInt(12f)
        })
    }

    private fun buildLiveStageCard(parent: LinearLayout) {
        val frame = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = makeRoundedDrawable(this@MainActivity, UiPalette.surface, UiPalette.hairline, 12f)
        }

        stageView = LiveStageView(this, settings)
        frame.addView(stageView, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(106f)).apply {
            val m = max(1, dpInt(1f))
            setMargins(m, m, m, 0)
        })

        frame.addView(View(this).apply { setBackgroundColor(UiPalette.hairlineSoft) }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, max(1, dpInt(1f))))

        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dpInt(10f), dpInt(10f), dpInt(10f), dpInt(10f))
        }

        // Row 1: Backdrop switcher + Sample speeds
        val segRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        backdropSeg = SegmentedControlView(this, listOf("Paper", "Code", "Glass")).apply {
            onSelectedIndexChanged = { idx -> stageView.backdrop = StageBackdrop.fromId(idx) }
        }
        val sampleSpeeds = intArrayOf(34, 84, 128)
        speedSeg = SegmentedControlView(this, listOf("34", "84", "128")).apply {
            setSelectedSilent(1)
            onSelectedIndexChanged = { idx ->
                previewSampleWpm = sampleSpeeds[idx]
                stageView.setLiveState(previewSampleWpm, false)
            }
        }
        segRow.addView(backdropSeg, LinearLayout.LayoutParams(0, dpInt(32f), 1.45f).apply { marginEnd = dpInt(8f) })
        segRow.addView(speedSeg, LinearLayout.LayoutParams(0, dpInt(32f), 1f))
        bar.addView(segRow, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))

        // Row 2: Recessed live typing sandbox EditText
        val sandbox = EditText(this).apply {
            hint = "Type here to test live WPM"
            setTextColor(UiPalette.textPrimary)
            setHintTextColor(UiPalette.textMuted)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            background = makeRoundedDrawable(this@MainActivity, UiPalette.inputBg, UiPalette.hairline, 7f)
            setPadding(dpInt(10f), dpInt(7f), dpInt(10f), dpInt(7f))
            isSingleLine = true
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                    val lastChar = if (count > 0 && s != null && start + count - 1 < s.length) s[start + count - 1] else null
                    localPreviewTracker.recordTextDelta(count, before, lastChar)
                }
                override fun afterTextChanged(s: Editable?) {
                    stageView.setTypedSnippet(s?.toString() ?: "")
                }
            })
        }
        bar.addView(sandbox, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(34f)).apply {
            topMargin = dpInt(8f)
        })

        frame.addView(bar)
        parent.addView(frame, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            bottomMargin = dpInt(12f)
        })
    }

    private fun buildTabBar(parent: LinearLayout) {
        val hScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
        }
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        // Top menu item: Daily stats first, then clean gap + Configure divider + remaining tabs
        val statsBtn = NavTabButtonView(this, "Daily stats", NavIconKind.STATS).apply {
            onTap = { selectTab(0) }
        }
        navTabs.add(statsBtn)
        row.addView(statsBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dpInt(36f)))

        // Gap + subtle vertical hairline + Configure label
        val sep = View(this).apply { setBackgroundColor(UiPalette.hairline) }
        row.addView(sep, LinearLayout.LayoutParams(max(1, dpInt(1f)), dpInt(20f)).apply {
            marginStart = dpInt(10f)
            marginEnd = dpInt(10f)
        })

        val cfgLbl = makeLabel(this, "Configure", sizeSp = 11f, color = UiPalette.textMuted)
        row.addView(cfgLbl, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            marginEnd = dpInt(8f)
        })

        val defs = listOf(
            "Appearance" to NavIconKind.APPEARANCE,
            "Glass" to NavIconKind.GLASS,
            "Shape" to NavIconKind.SHAPE,
            "Timing" to NavIconKind.TIMING,
            "Position" to NavIconKind.POSITION
        )
        for ((i, def) in defs.withIndex()) {
            val tabIdx = i + 1
            val btn = NavTabButtonView(this, def.first, def.second).apply {
                onTap = { selectTab(tabIdx) }
            }
            navTabs.add(btn)
            row.addView(btn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dpInt(36f)).apply {
                marginEnd = dpInt(6f)
            })
        }
        hScroll.addView(row)
        parent.addView(hScroll, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
    }

    private fun selectTab(idx: Int) {
        activeTab = idx
        for (i in tabPages.indices) {
            tabPages[i].visibility = if (i == idx) View.VISIBLE else View.GONE
            navTabs[i].active = (i == idx)
        }
        if (idx == 2) {
            backdropSeg.selectedIndex = StageBackdrop.GLASS.id
        }
        if (idx == 0) {
            refreshDailyStatsUi(force = true)
        }
    }

    // ============================================================
    // TAB 0: APPEARANCE
    // ============================================================
    private fun buildAppearanceTab(): LinearLayout {
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        // Group 1: Separated Solid & Glass Presets
        val presets = RuledGroupLayout(this, "Presets")
        presets.addView(makeLabel(this, "Solid", sizeSp = 11.5f, color = UiPalette.textMuted).apply {
            setPadding(0, 0, 0, dpInt(6f))
        })
        addPresetGrid(
            presets,
            listOf(
                "Amber" to Color.rgb(226, 164, 77),
                "Graphite" to Color.rgb(24, 24, 26),
                "Paper" to Color.rgb(246, 243, 236),
                "Forest" to Color.rgb(76, 195, 138)
            ),
            switchToGlassStage = false
        )
        presets.addDivider(10f)
        presets.addView(makeLabel(this, "Glass", sizeSp = 11.5f, color = UiPalette.textMuted).apply {
            setPadding(0, 0, 0, dpInt(6f))
        })
        addPresetGrid(
            presets,
            listOf(
                "Smoke" to Color.rgb(62, 66, 74),
                "Ice" to Color.rgb(224, 234, 246),
                "Clear lens" to Color.rgb(148, 152, 160),
                "Warm frost" to Color.rgb(226, 164, 77)
            ),
            switchToGlassStage = true
        )
        col.addView(presets, groupLp())

        // Group 2: Surface
        val surface = RuledGroupLayout(this, "Surface")
        addColorRow(surface, listOf(
            Triple("Background", { settings.backgroundColor }, { c: Int -> settings.backgroundColor = c; saveSettings() }),
            Triple("Number text", { settings.textColor }, { c: Int -> settings.textColor = c; saveSettings() }),
            Triple("Border", { settings.borderColor }, { c: Int -> settings.borderColor = c; saveSettings() })
        ))
        surface.addDivider()
        addSliderRow(surface, "Opacity", 25.0, 100.0, 1.0,
            { settings.opacityPercent.toDouble() },
            { settings.opacityPercent = it.roundToInt(); saveSettings() },
            { "${it.roundToInt()}%" })
        surface.addDivider()
        addSliderRow(surface, "Border width", 0.5, 3.0, 0.5,
            { settings.borderWidthDp.toDouble() },
            { settings.borderWidthDp = it.toFloat(); saveSettings() },
            { String.format("%.1f dp", it) })
        surface.addDivider()
        addToggleRow(surface, "Show border", null, { settings.showBorder }, { settings.showBorder = it; saveSettings() })
        surface.addDivider()
        addToggleRow(surface, "Drop shadow", null, { settings.showShadow }, { settings.showShadow = it; saveSettings() })
        col.addView(surface, groupLp())

        // Group 3: Speed Colors
        val speed = RuledGroupLayout(this, "Speed colors")
        addToggleRow(speed, "Tint by speed", null, { settings.useSpeedColors }, { settings.useSpeedColors = it; saveSettings() })
        speed.addDivider()
        addSegmentedRow(speed, "Apply to", listOf("Text", "Background"),
            { settings.speedColorTarget.id },
            { settings.speedColorTarget = SpeedColorTarget.fromId(it); saveSettings() })
        speed.addDivider()
        addColorRow(speed, listOf(
            Triple("Slow", { settings.slowColor }, { c: Int -> settings.slowColor = c; saveSettings() }),
            Triple("Normal", { settings.normalColor }, { c: Int -> settings.normalColor = c; saveSettings() }),
            Triple("Fast", { settings.fastColor }, { c: Int -> settings.fastColor = c; saveSettings() })
        ))
        speed.addDivider()
        addSliderRow(speed, "Slow <", 15.0, 140.0, 5.0,
            { settings.slowWpmThreshold.toDouble() },
            {
                settings.slowWpmThreshold = it.roundToInt()
                if (settings.fastWpmThreshold < settings.slowWpmThreshold + 5) {
                    settings.fastWpmThreshold = settings.slowWpmThreshold + 5
                }
                saveSettings()
                syncAllControls()
            },
            { "${it.roundToInt()} wpm" })
        speed.addDivider()
        addSliderRow(speed, "Fast \u2265", 30.0, 220.0, 5.0,
            { settings.fastWpmThreshold.toDouble() },
            {
                settings.fastWpmThreshold = max(settings.slowWpmThreshold + 5, it.roundToInt())
                saveSettings()
            },
            { "${it.roundToInt()} wpm" })
        col.addView(speed, groupLp())

        return col
    }

    // ============================================================
    // TAB 1: GLASSMORPHISM
    // ============================================================
    private fun buildGlassTab(): LinearLayout {
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        val glass = RuledGroupLayout(this, "Frosted glass")
        addToggleRow(
            glass,
            "Enable glassmorphism",
            "Live behind-pill blur on Android 12+ and frosted tint on all devices",
            { settings.glassEnabled },
            { b ->
                settings.glassEnabled = b
                if (b && settings.opacityPercent < 95) settings.opacityPercent = 98
                saveSettings()
                syncAllControls()
            }
        )
        glass.addDivider()
        addSliderRow(glass, "Blur radius", 2.0, 24.0, 1.0,
            { settings.glassBlurRadius.toDouble() },
            { settings.glassBlurRadius = it.roundToInt(); saveSettings() },
            { "${it.roundToInt()} px" })
        glass.addDivider()
        addSliderRow(glass, "Tint opacity", 5.0, 85.0, 1.0,
            { settings.glassTintPercent.toDouble() },
            { settings.glassTintPercent = it.roundToInt(); saveSettings() },
            { "${it.roundToInt()}%" })
        glass.addDivider()
        addSliderRow(glass, "Vibrancy", 100.0, 180.0, 5.0,
            { settings.glassVibrancyPercent.toDouble() },
            { settings.glassVibrancyPercent = it.roundToInt(); saveSettings() },
            { "${it.roundToInt()}%" })
        glass.addDivider()
        addSliderRow(glass, "Specular edge", 0.0, 100.0, 5.0,
            { settings.glassHighlightPercent.toDouble() },
            { settings.glassHighlightPercent = it.roundToInt(); saveSettings() },
            { "${it.roundToInt()}%" })
        col.addView(glass, groupLp())

        val mats = RuledGroupLayout(this, "Glass materials")
        addPresetGrid(
            mats,
            listOf(
                "Smoke" to Color.rgb(40, 42, 48),
                "Ice" to Color.rgb(228, 236, 248),
                "Clear lens" to Color.rgb(148, 152, 160),
                "Warm frost" to Color.rgb(226, 164, 77)
            ),
            switchToGlassStage = true
        )
        col.addView(mats, groupLp())

        return col
    }

    // ============================================================
    // TAB 2: SHAPE AND TYPE
    // ============================================================
    private fun buildShapeTab(): LinearLayout {
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        val geom = RuledGroupLayout(this, "Geometry")
        val effH: () -> Int = { max(settings.pillHeightDp, (settings.fontSizeSp * 0.8f).roundToInt() + settings.verticalPaddingDp * 2) }
        val radLbl = addSliderRow(geom, "Corner radius", 0.0, 24.0, 1.0,
            { settings.cornerRadiusDp.toDouble() },
            { settings.cornerRadiusDp = it.roundToInt(); saveSettings() },
            { formatRadius(it.roundToInt(), effH()) })
        geom.addDivider()
        addSliderRow(geom, "Horizontal padding", 4.0, 24.0, 1.0,
            { settings.horizontalPaddingDp.toDouble() },
            { settings.horizontalPaddingDp = it.roundToInt(); saveSettings() },
            { "${it.roundToInt()} dp" })
        geom.addDivider()
        addSliderRow(geom, "Vertical padding", 1.0, 20.0, 1.0,
            { settings.verticalPaddingDp.toDouble() },
            {
                settings.verticalPaddingDp = it.roundToInt()
                radLbl.text = formatRadius(settings.cornerRadiusDp, effH())
                saveSettings()
            },
            { "${it.roundToInt()} dp" })
        geom.addDivider()
        addSliderRow(geom, "Minimum width", 20.0, 72.0, 2.0,
            { settings.minWidthDp.toDouble() },
            { settings.minWidthDp = it.roundToInt(); saveSettings() },
            { "${it.roundToInt()} dp" })
        geom.addDivider()
        addSliderRow(geom, "Minimum height", 14.0, 44.0, 1.0,
            { settings.pillHeightDp.toDouble() },
            {
                settings.pillHeightDp = it.roundToInt()
                radLbl.text = formatRadius(settings.cornerRadiusDp, effH())
                saveSettings()
            },
            { "${it.roundToInt()} dp" })
        col.addView(geom, groupLp())

        val typo = RuledGroupLayout(this, "Typography")
        val defField = SelectFieldView(this, "Choose default font")
        val sysField = SelectFieldView(this, "Browse system fonts")

        val syncFonts: () -> Unit = {
            val isDef = FontLibrary.isDefaultFont(settings.fontFamily)
            defField.selectedText = if (isDef) settings.fontFamily else ""
            sysField.selectedText = if (isDef) "" else settings.fontFamily
        }
        defField.onTap = {
            showFontPickerDialog(this, "Default fonts", FontLibrary.defaultFonts, settings.fontFamily, searchable = false) { chosen ->
                settings.fontFamily = chosen
                syncFonts()
                saveSettings()
            }
        }
        sysField.onTap = {
            val sysFonts = FontLibrary.getSystemFonts()
            showFontPickerDialog(this, "System fonts (${sysFonts.size})", sysFonts, settings.fontFamily, searchable = true) { chosen ->
                settings.fontFamily = chosen
                syncFonts()
                saveSettings()
            }
        }
        syncActions.add(syncFonts)

        typo.addView(makeLabel(this, "Default fonts", sizeSp = 12f, color = UiPalette.textSecondary))
        typo.addView(defField, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(36f)).apply { topMargin = dpInt(6f) })
        typo.addDivider()
        typo.addView(makeLabel(this, "System fonts", sizeSp = 12f, color = UiPalette.textSecondary))
        typo.addView(sysField, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(36f)).apply { topMargin = dpInt(6f) })
        typo.addDivider()
        addSliderRow(typo, "Font size", 9.0, 26.0, 0.5,
            { settings.fontSizeSp.toDouble() },
            { settings.fontSizeSp = it.toFloat(); saveSettings() },
            { String.format("%.1f sp", it) })
        typo.addDivider()
        addToggleRow(typo, "Bold digits", null, { settings.fontBold }, { settings.fontBold = it; saveSettings() })
        col.addView(typo, groupLp())

        return col
    }

    // ============================================================
    // TAB 3: WPM AND TIMING
    // ============================================================
    private fun buildTimingTab(): LinearLayout {
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        val bubble = RuledGroupLayout(this, "Bubble and shake")
        addSliderRow(bubble, "Stay duration", 0.5, 10.0, 0.1,
            { settings.bubbleDurationSeconds },
            { settings.bubbleDurationSeconds = it; saveSettings() },
            { String.format("%.1f s", it) })
        bubble.addDivider()
        addSliderRow(bubble, "Fade out", 0.10, 1.50, 0.05,
            { settings.fadeOutSeconds },
            { settings.fadeOutSeconds = it; saveSettings() },
            { String.format("%.2f s", it) })
        bubble.addDivider()
        addToggleRow(bubble, "Hold final speed", "Keeps final reading steady while fading", { settings.holdWpmWhileLingering }, { settings.holdWpmWhileLingering = it; saveSettings() })
        bubble.addDivider()
        addToggleRow(bubble, "Hide in passwords", "Auto-hides inside secure password fields", { settings.hideInPasswordFields }, { settings.hideInPasswordFields = it; saveSettings() })
        bubble.addDivider()
        addToggleRow(bubble, "High-speed shake", null, { settings.shakeEnabled }, { settings.shakeEnabled = it; saveSettings() })
        bubble.addDivider()
        addSliderRow(bubble, "Shake over", 60.0, 200.0, 5.0,
            { settings.shakeWpmThreshold.toDouble() },
            { settings.shakeWpmThreshold = it.roundToInt(); saveSettings() },
            { "${it.roundToInt()} wpm" })
        bubble.addDivider()
        addSliderRow(bubble, "Shake intensity", 25.0, 200.0, 5.0,
            { settings.shakeIntensityPercent.toDouble() },
            { settings.shakeIntensityPercent = it.roundToInt(); saveSettings() },
            { "${it.roundToInt()}%" })
        col.addView(bubble, groupLp())

        val measure = RuledGroupLayout(this, "Measurement and speed")
        val modeSeg = SegmentedControlView(this, listOf("Characters", "Words", "Sentence"))
        measure.addView(makeLabel(this, "Measure by", sizeSp = 12f, color = UiPalette.textSecondary))
        measure.addView(modeSeg, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(34f)).apply { topMargin = dpInt(6f) })
        measure.addDivider()

        val (cpwLbl, cpwVal, cpwSlider) = addRawSliderRow(measure, "Characters per word", 3.0, 8.0, 1.0)
        measure.addDivider()
        val (minLbl, minVal, minSlider) = addRawSliderRow(measure, "Minimum characters", 2.0, 50.0, 1.0)
        measure.addDivider()
        val (winLbl, winVal, winSlider) = addRawSliderRow(measure, "Average window", 2.0, 15.0, 0.5)

        val refreshModeRows: () -> Unit = {
            val m = settings.measureBy
            modeSeg.setSelectedSilent(m.id)

            val usesCpw = m != MeasureMode.WORDS
            cpwSlider.isEnabled = usesCpw
            cpwLbl.setTextColor(if (usesCpw) UiPalette.textPrimary else UiPalette.textMuted)
            cpwSlider.setValueSilent(settings.charsPerWord.toDouble())
            cpwVal.text = if (usesCpw) "${settings.charsPerWord} ch" else "Word count"

            if (m == MeasureMode.WORDS) {
                minLbl.text = "Minimum words"
                minSlider.minimum = 1.0
                minSlider.maximum = 15.0
                minSlider.step = 1.0
                minSlider.setValueSilent(settings.minWordsToShow.toDouble())
                minVal.text = if (settings.minWordsToShow == 1) "1 word" else "${settings.minWordsToShow} words"
            } else {
                minLbl.text = if (m == MeasureMode.SENTENCE) "Min sentence chars" else "Minimum characters"
                minSlider.minimum = 2.0
                minSlider.maximum = 50.0
                minSlider.step = 1.0
                minSlider.setValueSilent(settings.minCharsToShow.toDouble())
                val words = settings.minCharsToShow.toDouble() / max(1, settings.charsPerWord)
                minVal.text = String.format("%d ch (%.1fw)", settings.minCharsToShow, words)
            }

            val usesWin = m != MeasureMode.SENTENCE
            winSlider.isEnabled = usesWin
            winLbl.setTextColor(if (usesWin) UiPalette.textPrimary else UiPalette.textMuted)
            winSlider.setValueSilent(settings.windowSeconds)
            winVal.text = if (usesWin) String.format("%.1f s", settings.windowSeconds) else "Full line"
        }

        modeSeg.onSelectedIndexChanged = { idx ->
            settings.measureBy = MeasureMode.fromId(idx)
            refreshModeRows()
            saveSettings()
        }
        cpwSlider.onValueChanged = { v ->
            settings.charsPerWord = v.roundToInt()
            refreshModeRows()
            saveSettings()
        }
        minSlider.onValueChanged = { v ->
            if (settings.measureBy == MeasureMode.WORDS) settings.minWordsToShow = v.roundToInt()
            else settings.minCharsToShow = v.roundToInt()
            refreshModeRows()
            saveSettings()
        }
        winSlider.onValueChanged = { v ->
            settings.windowSeconds = v
            refreshModeRows()
            saveSettings()
        }
        syncActions.add(refreshModeRows)

        measure.addDivider()
        addSliderRow(measure, "Minimum WPM", 0.0, 150.0, 1.0,
            { settings.minWpmToShow.toDouble() },
            { settings.minWpmToShow = it.roundToInt(); saveSettings() },
            { if (it.roundToInt() <= 1) "Any" else "\u2265 ${it.roundToInt()}" })
        measure.addDivider()
        addSliderRow(measure, "Maximum WPM", 80.0, 500.0, 10.0,
            { settings.maxWpmCap.toDouble() },
            { settings.maxWpmCap = it.roundToInt(); saveSettings() },
            { "${it.roundToInt()} wpm" })

        col.addView(measure, groupLp())
        return col
    }

    // ============================================================
    // TAB 0: DAILY STATS (Summary Cards -> Daily Records -> Activity Graph)
    // ============================================================
    private fun buildStatsTab(): LinearLayout {
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        // Row 1: Words + Characters summary cards
        val topRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }

        val wordsCard = RuledGroupLayout(this, null)
        val wTitle = makeLabel(this, "Words · 30 days", sizeSp = 12f, color = UiPalette.textSecondary, bold = true)
        val wVal = makeLabel(this, "0", sizeSp = 24f, color = UiPalette.accent, bold = true, mono = true).apply {
            setPadding(0, dpInt(4f), 0, 0)
        }
        val wSub = makeLabel(this, "Last 30 days", sizeSp = 11f, color = UiPalette.textMuted).apply {
            setPadding(0, dpInt(3f), 0, 0)
        }
        wordsCard.addView(wTitle)
        wordsCard.addView(wVal)
        wordsCard.addView(wSub)
        wordsCardTitleLbl = wTitle
        todayWordsValLbl = wVal
        todayWordsSubLbl = wSub
        topRow.addView(wordsCard, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
            marginEnd = dpInt(5f)
        })

        val charsCard = RuledGroupLayout(this, null)
        val cTitle = makeLabel(this, "Characters · 30 days", sizeSp = 12f, color = UiPalette.textSecondary, bold = true)
        val cVal = makeLabel(this, "0", sizeSp = 24f, color = UiPalette.textPrimary, bold = true, mono = true).apply {
            setPadding(0, dpInt(4f), 0, 0)
        }
        val cSub = makeLabel(this, "Zero keylogging", sizeSp = 11f, color = UiPalette.textMuted).apply {
            setPadding(0, dpInt(3f), 0, 0)
        }
        charsCard.addView(cTitle)
        charsCard.addView(cVal)
        charsCard.addView(cSub)
        charsCardTitleLbl = cTitle
        todayCharsValLbl = cVal
        todayCharsSubLbl = cSub
        topRow.addView(charsCard, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
            marginStart = dpInt(5f)
        })

        col.addView(topRow, groupLp())

        // Row 2: Daily records card (above graph)
        val recCard = RuledGroupLayout(this, null)
        val headRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        headRow.addView(
            makeLabel(this, "Daily records", sizeSp = 12.5f, color = UiPalette.textSecondary, bold = true),
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )
        val resetTodayBtn = FlatButtonView(this, "Reset today").apply {
            textColor = UiPalette.textMuted
            radiusDp = 6f
            onTap = {
                DailyStatsStore.resetToday(this@MainActivity)
                refreshDailyStatsUi(force = true)
            }
        }
        headRow.addView(resetTodayBtn, LinearLayout.LayoutParams(dpInt(96f), dpInt(28f)))
        recCard.addView(headRow, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            bottomMargin = dpInt(8f)
        })

        val recList = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        recordsListContainer = recList
        recCard.addView(recList, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        col.addView(recCard, groupLp())

        // Row 3: Activity Graph BELOW daily records (selectable Daily / Weekly / Monthly + Words / Chars)
        val chartCard = RuledGroupLayout(this, null)
        val chartHead = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val titleCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        titleCol.addView(makeLabel(this, "Activity graph", sizeSp = 12.5f, color = UiPalette.textSecondary, bold = true))
        val readout = makeLabel(this, "Last 30 days · tap bars", sizeSp = 11f, color = UiPalette.textMuted, mono = true)
        chartReadoutLbl = readout
        titleCol.addView(readout)
        chartHead.addView(titleCol, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))

        val metricSeg = SegmentedControlView(this, listOf("Words", "Chars")).apply {
            setSelectedSilent(0)
            onSelectedIndexChanged = { idx ->
                statsChartShowChars = (idx == 1)
                refreshDailyStatsUi(force = true)
            }
        }
        chartHead.addView(metricSeg, LinearLayout.LayoutParams(dpInt(112f), dpInt(28f)))
        chartCard.addView(chartHead, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))

        val rangeSeg = SegmentedControlView(this, listOf("Daily", "Weekly", "Monthly")).apply {
            setSelectedSilent(statsRange.id)
            onSelectedIndexChanged = { idx ->
                statsRange = StatsRange.fromId(idx)
                refreshDailyStatsUi(force = true)
            }
        }
        chartCard.addView(rangeSeg, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(30f)).apply {
            topMargin = dpInt(10f)
            bottomMargin = dpInt(8f)
        })

        val chart = StatsChartView(this).apply {
            onSelectionChanged = { pt ->
                val lbl = chartReadoutLbl
                if (lbl != null) {
                    if (pt != null) {
                        lbl.setTextColor(UiPalette.accent)
                        lbl.text = "${pt.detailLabel} · ${DailyStatsStore.formatCount(pt.words)} w · ${DailyStatsStore.formatCount(pt.chars)} ch"
                    } else {
                        lbl.setTextColor(UiPalette.textMuted)
                        lbl.text = defaultChartSubtitle(statsRange)
                    }
                }
            }
        }
        statsChartView = chart
        chartCard.addView(chart, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(168f)))
        col.addView(chartCard, groupLp())

        syncActions.add { refreshDailyStatsUi(force = true) }
        return col
    }

    private fun defaultChartSubtitle(range: StatsRange): String = when (range) {
        StatsRange.DAILY -> "Today by hour · tap bars"
        StatsRange.WEEKLY -> "Last 7 days · tap bars"
        StatsRange.MONTHLY -> "Last 30 days · tap bars"
    }

    private fun refreshDailyStatsUi(force: Boolean) {
        val wVal = todayWordsValLbl ?: return
        val wSub = todayWordsSubLbl ?: return
        val cVal = todayCharsValLbl ?: return
        val cSub = todayCharsSubLbl ?: return

        val today = DailyStatsStore.today(this)
        if (!force && today.chars == lastRenderedStatsChars && today.words == lastRenderedStatsWords) {
            return
        }
        lastRenderedStatsChars = today.chars
        lastRenderedStatsWords = today.words

        val (totWords, totChars, activeDays) = DailyStatsStore.rangeTotals(this, statsRange)
        when (statsRange) {
            StatsRange.DAILY -> {
                wordsCardTitleLbl?.text = "Words today"
                charsCardTitleLbl?.text = "Characters today"
                val yest = DailyStatsStore.yesterday(this)
                wSub.text = if (yest.words > 0) {
                    "vs ${DailyStatsStore.formatCount(yest.words)} yesterday"
                } else {
                    DailyStatsStore.formatFriendlyDate(today.dateKey)
                }
            }
            StatsRange.WEEKLY -> {
                wordsCardTitleLbl?.text = "Words · 7d"
                charsCardTitleLbl?.text = "Chars · 7d"
                val avgDay = if (activeDays > 0) totWords / activeDays else 0L
                wSub.text = if (activeDays > 0) {
                    "${DailyStatsStore.formatCount(avgDay)}/day · $activeDays active"
                } else {
                    "Last 7 calendar days"
                }
            }
            StatsRange.MONTHLY -> {
                wordsCardTitleLbl?.text = "Words · 30d"
                charsCardTitleLbl?.text = "Chars · 30d"
                val avgDay = if (activeDays > 0) totWords / activeDays else 0L
                wSub.text = if (activeDays > 0) {
                    "${DailyStatsStore.formatCount(avgDay)}/day · $activeDays active"
                } else {
                    "Last 30 calendar days"
                }
            }
        }

        wVal.text = DailyStatsStore.formatCount(totWords)
        cVal.text = DailyStatsStore.formatCount(totChars)
        cSub.text = if (totWords > 0) {
            val avg = totChars.toDouble() / totWords.toDouble()
            String.format(java.util.Locale.US, "%.1f chars/word", avg)
        } else {
            "Text fields only · zero logging"
        }

        // Populate daily records list
        val recContainer = recordsListContainer
        if (recContainer != null) {
            recContainer.removeAllViews()
            val records = DailyStatsStore.recordsForRange(this, statsRange)
            for ((i, d) in records.withIndex()) {
                if (i > 0) {
                    val div = View(this).apply { setBackgroundColor(UiPalette.hairlineSoft) }
                    recContainer.addView(div, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, max(1, dpInt(1f))).apply {
                        topMargin = dpInt(6f)
                        bottomMargin = dpInt(6f)
                    })
                }
                val row = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                }
                val dLbl = makeLabel(
                    this,
                    DailyStatsStore.formatFriendlyDate(d.dateKey),
                    sizeSp = 12.2f,
                    color = if (i == 0) UiPalette.textPrimary else UiPalette.textSecondary
                )
                val cLbl = makeLabel(
                    this,
                    "${DailyStatsStore.formatCount(d.words)} w · ${DailyStatsStore.formatCount(d.chars)} ch",
                    sizeSp = 11.6f,
                    color = if (i == 0) UiPalette.accent else UiPalette.textSecondary,
                    mono = true,
                    gravity = Gravity.END or Gravity.CENTER_VERTICAL
                )
                row.addView(dLbl, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
                row.addView(cLbl, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT))
                recContainer.addView(row, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
            }
        }

        statsChartView?.setData(
            DailyStatsStore.series(this, statsRange),
            statsRange,
            statsChartShowChars
        )
        if (force) {
            chartReadoutLbl?.setTextColor(UiPalette.textMuted)
            chartReadoutLbl?.text = defaultChartSubtitle(statsRange)
        }
    }

    // ============================================================
    // TAB 5: POSITION & APP
    // ============================================================
    private fun buildPositionTab(): LinearLayout {
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        val pos = RuledGroupLayout(this, "Mobile placement")
        addSegmentedRow(
            pos,
            "Anchor mode",
            listOf("Follow caret", "Above keyboard", "Free drag"),
            { settings.placementMode.id },
            { idx ->
                settings.placementMode = PlacementMode.fromId(idx)
                saveSettings()
                syncAllControls()
            }
        )
        pos.addDivider()

        val anchorSeg = SegmentedControlView(this, listOf("Right", "Above-R", "Above", "Left", "Center"))
        anchorSeg.onSelectedIndexChanged = { idx ->
            settings.anchor = PillAnchor.fromId(idx)
            saveSettings()
        }
        val anchorLbl = makeLabel(this, "Position anchor", sizeSp = 12f, color = UiPalette.textSecondary)
        pos.addView(anchorLbl)
        pos.addView(anchorSeg, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(34f)).apply { topMargin = dpInt(6f) })

        val dragBtn = FlatButtonView(this, "Drag pill on screen").apply {
            textColor = UiPalette.accent
            onTap = {
                val svc = WpmAccessibilityService.instance
                if (svc != null && Settings.canDrawOverlays(this@MainActivity)) {
                    dragCalibrationOn = !dragCalibrationOn
                    svc.setDragCalibration(dragCalibrationOn)
                    title = if (dragCalibrationOn) "Done placing pill" else "Drag pill on screen"
                } else {
                    refreshPermissionBanner()
                }
            }
        }
        dragCalibBtn = dragBtn
        pos.addView(dragBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(38f)).apply { topMargin = dpInt(10f) })

        syncActions.add {
            anchorSeg.setSelectedSilent(settings.anchor.id)
            val isFree = settings.placementMode == PlacementMode.FREE_DRAG
            anchorLbl.visibility = if (isFree) View.GONE else View.VISIBLE
            anchorSeg.visibility = if (isFree) View.GONE else View.VISIBLE
            dragBtn.visibility = if (isFree) View.VISIBLE else View.GONE
        }

        pos.addDivider()
        addSliderRow(pos, "Horizontal offset", -24.0, 48.0, 1.0,
            { settings.offsetXDp.toDouble() },
            { settings.offsetXDp = it.roundToInt(); saveSettings() },
            { "${it.roundToInt()} dp" })
        pos.addDivider()
        addSliderRow(pos, "Vertical offset", -48.0, 48.0, 1.0,
            { settings.offsetYDp.toDouble() },
            { settings.offsetYDp = it.roundToInt(); saveSettings() },
            { "${it.roundToInt()} dp" })
        pos.addDivider()
        addSliderRow(pos, "Follow smoothness", 0.0, 100.0, 5.0,
            { settings.followSmoothness.toDouble() },
            { settings.followSmoothness = it.roundToInt(); saveSettings() },
            { if (it.roundToInt() == 0) "Instant" else "${it.roundToInt()}%" })
        col.addView(pos, groupLp())

        // Updates card (automatic background check + SHA-256 download + Tap to restart)
        val updates = RuledGroupLayout(this, "Updates")
        addToggleRow(
            updates,
            "Automatic updates",
            "Checks GitHub Releases and downloads verified APK updates automatically",
            { settings.autoUpdateEnabled },
            { enabled ->
                settings.autoUpdateEnabled = enabled
                saveSettings()
                if (enabled) AutoUpdater.checkInBackground(this, autoDownload = true)
            }
        )
        updates.addDivider()

        val uStatus = makeLabel(
            this,
            AutoUpdater.statusMessage.ifEmpty { "Current version · ${AutoUpdater.currentVersionTag(this)}" },
            sizeSp = 12f,
            color = UiPalette.textSecondary
        ).apply { setPadding(0, 0, 0, dpInt(10f)) }
        updateStatusLbl = uStatus
        updates.addView(uStatus)

        val uBtn = FlatButtonView(this, "Check for update").apply {
            textColor = UiPalette.textPrimary
            onTap = {
                if (AutoUpdater.status == UpdateStatus.READY_TO_RESTART) {
                    AutoUpdater.applyUpdate(this@MainActivity)
                } else {
                    AutoUpdater.checkInBackground(this@MainActivity, autoDownload = true)
                }
            }
        }
        checkUpdateBtn = uBtn
        updates.addView(uBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(38f)))
        col.addView(updates, groupLp())

        // Reset defaults
        val actions = RuledGroupLayout(this, "Application")
        actions.addView(makeLabel(
            this,
            "Tip: Add the WPMPill tile to your Quick Settings shade for one-tap Pause/Resume.",
            sizeSp = 11.5f,
            color = UiPalette.textMuted
        ).apply { setPadding(0, 0, 0, dpInt(10f)) })

        val resetBtn = FlatButtonView(this, "Reset defaults").apply {
            textColor = UiPalette.textSecondary
            onTap = {
                settings.resetToDefaults()
                saveSettings()
                syncAllControls()
            }
        }
        actions.addView(resetBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(38f)))
        col.addView(actions, groupLp())

        // Made by TashinsMotion creator card + all 5 social icons
        val about = RuledGroupLayout(this, null)
        val topRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        val textCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        textCol.addView(makeLabel(this, "Made by $BRAND_NAME", sizeSp = 13.5f, color = UiPalette.textPrimary, bold = true))
        textCol.addView(makeLabel(this, "linktr.ee/tashinsmotion · ${AutoUpdater.currentVersionTag(this)}", sizeSp = 11.2f, color = UiPalette.textMuted, mono = true).apply {
            setOnClickListener { openUrl(LINKTREE_URL) }
        })
        topRow.addView(textCol, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))

        val ltBtn = FlatButtonView(this, "Linktree \u2197").apply {
            textColor = UiPalette.accent
            onTap = { openUrl(LINKTREE_URL) }
        }
        topRow.addView(ltBtn, LinearLayout.LayoutParams(dpInt(104f), dpInt(34f)))
        about.addView(topRow)

        val socialRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val socials = listOf(
            SocialIconKind.LINKTREE to LINKTREE_URL,
            SocialIconKind.YOUTUBE to YOUTUBE_URL,
            SocialIconKind.INSTAGRAM to INSTAGRAM_URL,
            SocialIconKind.FACEBOOK to FACEBOOK_URL,
            SocialIconKind.WEBSITE to WEBSITE_URL
        )
        for ((i, s) in socials.withIndex()) {
            val iconBtn = SocialIconView(this, s.first, s.second)
            socialRow.addView(iconBtn, LinearLayout.LayoutParams(0, dpInt(38f), 1f).apply {
                if (i < socials.lastIndex) marginEnd = dpInt(6f)
            })
        }
        about.addView(socialRow, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            topMargin = dpInt(12f)
        })
        col.addView(about, groupLp())

        return col
    }

    // ============================================================
    // ALIGNED ROW HELPERS (4dp grid)
    // ============================================================
    private fun groupLp() = LinearLayout.LayoutParams(
        LinearLayout.LayoutParams.MATCH_PARENT,
        LinearLayout.LayoutParams.WRAP_CONTENT
    ).apply { bottomMargin = dpInt(12f) }

    private fun addPresetGrid(parent: LinearLayout, presets: List<Pair<String, Int>>, switchToGlassStage: Boolean) {
        // 2 rows x 2 columns cleanly fits narrow 360dp phones without truncating "Clear lens" or "Warm frost"!
        for (rowIdx in 0..1) {
            val row = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
            for (colIdx in 0..1) {
                val idx = rowIdx * 2 + colIdx
                if (idx >= presets.size) break
                val (name, dot) = presets[idx]
                val btn = FlatButtonView(this, name).apply {
                    swatchColor = dot
                    radiusDp = 8f
                    onTap = {
                        settings.applyPreset(name)
                        if (switchToGlassStage) backdropSeg.selectedIndex = StageBackdrop.GLASS.id
                        saveSettings()
                        syncAllControls()
                    }
                }
                row.addView(btn, LinearLayout.LayoutParams(0, dpInt(36f), 1f).apply {
                    if (colIdx == 0) marginEnd = dpInt(8f)
                })
            }
            parent.addView(row, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                if (rowIdx == 0) bottomMargin = dpInt(8f)
            })
        }
    }

    private fun addColorRow(parent: LinearLayout, defs: List<Triple<String, () -> Int, (Int) -> Unit>>) {
        val row = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        for ((i, def) in defs.withIndex()) {
            val item = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
            item.addView(makeLabel(this, def.first, sizeSp = 11f, color = UiPalette.textMuted))
            val chip = ColorChipView(this).apply {
                onColorChanged = def.third
            }
            syncActions.add { chip.setColorSilent(def.second()) }
            item.addView(chip, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(34f)).apply {
                topMargin = dpInt(4f)
            })
            row.addView(item, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                if (i < defs.lastIndex) marginEnd = dpInt(8f)
            })
        }
        parent.addView(row)
    }

    private fun addSliderRow(
        parent: LinearLayout,
        label: String,
        min: Double,
        max: Double,
        step: Double,
        getter: () -> Double,
        setter: (Double) -> Unit,
        formatter: (Double) -> String
    ): TextView {
        val (_, valLbl, slider) = addRawSliderRow(parent, label, min, max, step)
        slider.onValueChanged = { v ->
            setter(v)
            valLbl.text = formatter(v)
        }
        syncActions.add {
            val v = getter()
            slider.setValueSilent(v)
            valLbl.text = formatter(v)
        }
        return valLbl
    }

    private fun addRawSliderRow(
        parent: LinearLayout,
        label: String,
        min: Double,
        max: Double,
        step: Double
    ): Triple<TextView, TextView, ModernSliderView> {
        val head = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        val lbl = makeLabel(this, label, sizeSp = 13f, color = UiPalette.textPrimary)
        val valLbl = makeLabel(this, "", sizeSp = 12f, color = UiPalette.textSecondary, mono = true, gravity = Gravity.END or Gravity.CENTER_VERTICAL)
        head.addView(lbl, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        head.addView(valLbl, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        parent.addView(head)

        val slider = ModernSliderView(this).apply {
            minimum = min
            maximum = max
            this.step = step
        }
        parent.addView(slider, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(34f)))
        return Triple(lbl, valLbl, slider)
    }

    private fun addToggleRow(
        parent: LinearLayout,
        label: String,
        subtitle: String?,
        getter: () -> Boolean,
        setter: (Boolean) -> Unit
    ) {
        val row = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        col.addView(makeLabel(this, label, sizeSp = 13f, color = UiPalette.textPrimary))
        if (!subtitle.isNullOrEmpty()) {
            col.addView(makeLabel(this, subtitle, sizeSp = 11.2f, color = UiPalette.textMuted).apply {
                setPadding(0, dpInt(2f), dpInt(8f), 0)
            })
        }
        row.addView(col, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        val toggle = ModernToggleView(this).apply { onCheckedChanged = setter }
        syncActions.add { toggle.setCheckedSilent(getter()) }
        row.addView(toggle, LinearLayout.LayoutParams(dpInt(44f), dpInt(24f)))
        parent.addView(row)
    }

    private fun addSegmentedRow(
        parent: LinearLayout,
        label: String,
        items: List<String>,
        getter: () -> Int,
        setter: (Int) -> Unit
    ) {
        parent.addView(makeLabel(this, label, sizeSp = 12f, color = UiPalette.textSecondary))
        val seg = SegmentedControlView(this, items).apply { onSelectedIndexChanged = setter }
        syncActions.add { seg.setSelectedSilent(getter()) }
        parent.addView(seg, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dpInt(34f)).apply {
            topMargin = dpInt(6f)
        })
    }

    private fun formatRadius(radius: Int, pillH: Int): String = when {
        radius <= 0 -> "0 dp (Sq)"
        radius >= pillH / 2 -> "$radius dp (Pill)"
        else -> "$radius dp"
    }

    private fun openUrl(url: String) {
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
        } catch (_: Throwable) {}
    }
}
