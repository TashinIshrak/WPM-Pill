package com.tashinsmotion.wpmpill

import android.content.Context
import android.graphics.Typeface
import java.io.File
import java.util.Locale

/**
 * Loads bundled DM Sans (Regular + Bold) from APK assets, provides curated default fonts
 * (DM Sans first), lazily discovers Android system fonts from /system/fonts, and caches
 * Typeface instances in an O(1) bounded table.
 */
object FontLibrary {
    val defaultFonts: List<String> = listOf(
        "DM Sans",
        "Roboto",
        "Sans Serif",
        "Sans Serif Medium",
        "Sans Serif Condensed",
        "Monospace",
        "Serif"
    )

    private val lock = Any()
    private val cache = HashMap<String, Typeface>(16)
    private var dmRegular: Typeface? = null
    private var dmBold: Typeface? = null
    private var systemFontFiles: Map<String, File>? = null
    private var cachedSystemNames: List<String>? = null

    fun isDefaultFont(name: String): Boolean =
        defaultFonts.any { it.equals(name, ignoreCase = true) }

    fun getSystemFonts(): List<String> {
        synchronized(lock) {
            cachedSystemNames?.let { return it }
        }
        val map = LinkedHashMap<String, File>()
        val dirs = listOf(File("/system/fonts"), File("/product/fonts"))
        for (dir in dirs) {
            val files = dir.listFiles() ?: continue
            for (f in files) {
                val lower = f.name.lowercase(Locale.US)
                if (!lower.endsWith(".ttf") && !lower.endsWith(".otf")) continue
                if (lower.contains("emoji") || lower.contains("symbols") || lower.contains("notocolor")) continue
                val base = f.nameWithoutExtension
                    .replace("-Regular", "", ignoreCase = true)
                    .replace("-Bold", "", ignoreCase = true)
                    .replace("-Italic", "", ignoreCase = true)
                    .replace("-Medium", "", ignoreCase = true)
                    .replace("-Light", "", ignoreCase = true)
                    .replace("_", " ")
                    .trim()
                if (base.isEmpty()) continue
                if (!map.containsKey(base) || f.name.contains("Regular", ignoreCase = true)) {
                    map[base] = f
                }
            }
        }
        val sorted = map.keys.sortedWith(String.CASE_INSENSITIVE_ORDER)
        synchronized(lock) {
            systemFontFiles = map
            cachedSystemNames = sorted
        }
        return sorted
    }

    fun clearSystemFontCache() {
        synchronized(lock) {
            cachedSystemNames = null
            systemFontFiles = null
        }
    }

    fun getTypeface(context: Context, family: String, bold: Boolean): Typeface {
        val key = "$family|$bold"
        synchronized(lock) {
            cache[key]?.let { return it }
        }

        val resolved = resolveTypeface(context.applicationContext, family, bold)
        synchronized(lock) {
            if (cache.size >= 32) cache.clear()
            cache[key] = resolved
        }
        return resolved
    }

    private fun resolveTypeface(appCtx: Context, family: String, bold: Boolean): Typeface {
        val style = if (bold) Typeface.BOLD else Typeface.NORMAL

        if (family.equals("DM Sans", ignoreCase = true)) {
            loadDmSans(appCtx)
            val dm = if (bold) (dmBold ?: dmRegular) else (dmRegular ?: dmBold)
            if (dm != null) return dm
        }

        return when (family.lowercase(Locale.US)) {
            "roboto", "sans serif" -> Typeface.create(Typeface.SANS_SERIF, style)
            "sans serif medium" -> Typeface.create("sans-serif-medium", style)
            "sans serif condensed" -> Typeface.create("sans-serif-condensed", style)
            "monospace" -> Typeface.create(Typeface.MONOSPACE, style)
            "serif" -> Typeface.create(Typeface.SERIF, style)
            else -> {
                val file = synchronized(lock) { systemFontFiles?.get(family) }
                    ?: run {
                        getSystemFonts()
                        synchronized(lock) { systemFontFiles?.get(family) }
                    }
                if (file != null && file.exists()) {
                    try {
                        val base = Typeface.createFromFile(file)
                        Typeface.create(base, style)
                    } catch (_: Throwable) {
                        Typeface.create(family, style)
                    }
                } else {
                    Typeface.create(family, style)
                }
            }
        }
    }

    private fun loadDmSans(appCtx: Context) {
        if (dmRegular != null && dmBold != null) return
        try {
            if (dmRegular == null) dmRegular = Typeface.createFromAsset(appCtx.assets, "fonts/DMSans-Regular.ttf")
        } catch (_: Throwable) {}
        try {
            if (dmBold == null) dmBold = Typeface.createFromAsset(appCtx.assets, "fonts/DMSans-Bold.ttf")
        } catch (_: Throwable) {}
    }
}
