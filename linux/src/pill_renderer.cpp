#include "pill_renderer.hpp"
#include "font_library.hpp"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <mutex>
#include <pango/pangocairo.h>
#include <string>
#include <unordered_map>
#include <vector>

namespace wpmpill {

namespace {

constexpr double kPi = 3.14159265358979323846;

struct RefYCacheEntry {
    double inkHeight = 10.0;
    double centerY = 5.0;
};

struct InkCacheEntry {
    double inkWidth = 14.0;
    double inkHeight = 10.0;
    double centerX = 7.0;
    double centerY = 5.0;
};

std::mutex g_cacheMutex;
std::unordered_map<std::string, RefYCacheEntry> g_refYCache;
std::unordered_map<std::string, InkCacheEntry> g_inkCache;

void addRoundedRectPath(cairo_t* cr, double x, double y, double w, double h, double r) {
    const double maxR = std::min(w, h) * 0.5;
    const double rad = std::max(0.0, std::min(r, maxR));
    if (rad <= 0.5) {
        cairo_rectangle(cr, x, y, w, h);
        return;
    }
    cairo_new_sub_path(cr);
    cairo_arc(cr, x + w - rad, y + rad, rad, -kPi * 0.5, 0.0);
    cairo_arc(cr, x + w - rad, y + h - rad, rad, 0.0, kPi * 0.5);
    cairo_arc(cr, x + rad, y + h - rad, rad, kPi * 0.5, kPi);
    cairo_arc(cr, x + rad, y + rad, rad, kPi, kPi * 1.5);
    cairo_close_path(cr);
}

void boxBlurH(const uint32_t* src, uint32_t* dst, int w, int h, int radius) {
    if (radius <= 0 || w <= 1) {
        std::copy(src, src + static_cast<size_t>(w) * h, dst);
        return;
    }
    const int diam = radius * 2 + 1;
    for (int y = 0; y < h; ++y) {
        const uint32_t* rowIn = src + static_cast<size_t>(y) * w;
        uint32_t* rowOut = dst + static_cast<size_t>(y) * w;
        int sumA = 0, sumR = 0, sumG = 0, sumB = 0;

        auto addPx = [&](uint32_t p, int mult) {
            sumA += static_cast<int>((p >> 24) & 0xFF) * mult;
            sumR += static_cast<int>((p >> 16) & 0xFF) * mult;
            sumG += static_cast<int>((p >> 8) & 0xFF) * mult;
            sumB += static_cast<int>(p & 0xFF) * mult;
        };

        addPx(rowIn[0], radius + 1);
        for (int i = 1; i <= radius; ++i) {
            addPx(rowIn[std::min(i, w - 1)], 1);
        }

        for (int x = 0; x < w; ++x) {
            const uint32_t a = static_cast<uint32_t>(std::clamp(sumA / diam, 0, 255));
            const uint32_t r = static_cast<uint32_t>(std::clamp(sumR / diam, 0, 255));
            const uint32_t g = static_cast<uint32_t>(std::clamp(sumG / diam, 0, 255));
            const uint32_t b = static_cast<uint32_t>(std::clamp(sumB / diam, 0, 255));
            rowOut[x] = (a << 24) | (r << 16) | (g << 8) | b;

            const uint32_t pOut = rowIn[std::max(0, x - radius)];
            const uint32_t pIn = rowIn[std::min(w - 1, x + radius + 1)];
            sumA += static_cast<int>((pIn >> 24) & 0xFF) - static_cast<int>((pOut >> 24) & 0xFF);
            sumR += static_cast<int>((pIn >> 16) & 0xFF) - static_cast<int>((pOut >> 16) & 0xFF);
            sumG += static_cast<int>((pIn >> 8) & 0xFF) - static_cast<int>((pOut >> 8) & 0xFF);
            sumB += static_cast<int>(pIn & 0xFF) - static_cast<int>(pOut & 0xFF);
        }
    }
}

void boxBlurV(const uint32_t* src, uint32_t* dst, int w, int h, int radius) {
    if (radius <= 0 || h <= 1) {
        std::copy(src, src + static_cast<size_t>(w) * h, dst);
        return;
    }
    const int diam = radius * 2 + 1;
    for (int x = 0; x < w; ++x) {
        int sumA = 0, sumR = 0, sumG = 0, sumB = 0;
        auto addPx = [&](uint32_t p, int mult) {
            sumA += static_cast<int>((p >> 24) & 0xFF) * mult;
            sumR += static_cast<int>((p >> 16) & 0xFF) * mult;
            sumG += static_cast<int>((p >> 8) & 0xFF) * mult;
            sumB += static_cast<int>(p & 0xFF) * mult;
        };

        addPx(src[x], radius + 1);
        for (int i = 1; i <= radius; ++i) {
            addPx(src[static_cast<size_t>(std::min(i, h - 1)) * w + x], 1);
        }

        for (int y = 0; y < h; ++y) {
            const uint32_t a = static_cast<uint32_t>(std::clamp(sumA / diam, 0, 255));
            const uint32_t r = static_cast<uint32_t>(std::clamp(sumR / diam, 0, 255));
            const uint32_t g = static_cast<uint32_t>(std::clamp(sumG / diam, 0, 255));
            const uint32_t b = static_cast<uint32_t>(std::clamp(sumB / diam, 0, 255));
            dst[static_cast<size_t>(y) * w + x] = (a << 24) | (r << 16) | (g << 8) | b;

            const uint32_t pOut = src[static_cast<size_t>(std::max(0, y - radius)) * w + x];
            const uint32_t pIn = src[static_cast<size_t>(std::min(h - 1, y + radius + 1)) * w + x];
            sumA += static_cast<int>((pIn >> 24) & 0xFF) - static_cast<int>((pOut >> 24) & 0xFF);
            sumR += static_cast<int>((pIn >> 16) & 0xFF) - static_cast<int>((pOut >> 16) & 0xFF);
            sumG += static_cast<int>((pIn >> 8) & 0xFF) - static_cast<int>((pOut >> 8) & 0xFF);
            sumB += static_cast<int>(pIn & 0xFF) - static_cast<int>(pOut & 0xFF);
        }
    }
}

}  // namespace

void SpringAxis::step(double target, double omega, double dt) {
    const double d = pos - target;
    const double e = std::exp(-omega * dt);
    const double vPlusWd = vel + omega * d;
    pos = target + (d + vPlusWd * dt) * e;
    vel = (vel - omega * vPlusWd * dt) * e;
    if (std::abs(pos - target) < 0.04 && std::abs(vel) < 0.5) {
        pos = target;
        vel = 0.0;
    }
}

void PillRenderer::clearMetricsCache() {
    std::lock_guard<std::mutex> lock(g_cacheMutex);
    g_refYCache.clear();
    g_inkCache.clear();
}

PillMetrics PillRenderer::measureMetrics(int wpm, const AppSettings& settings) {
    const std::string text = std::to_string(wpm);
    const int sizeTenths = static_cast<int>(std::lround(settings.fontSize * 10.0));
    const std::string refKey = settings.fontFamily + "|" + std::to_string(sizeTenths) + "|" + (settings.fontBold ? "1" : "0");
    const std::string inkKey = refKey + "|" + text;

    InkCacheEntry ink;
    bool found = false;
    {
        std::lock_guard<std::mutex> lock(g_cacheMutex);
        auto it = g_inkCache.find(inkKey);
        if (it != g_inkCache.end()) {
            ink = it->second;
            found = true;
        }
    }

    if (!found) {
        cairo_surface_t* scratch = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 4, 4);
        cairo_t* cr = cairo_create(scratch);
        PangoLayout* layout = pango_cairo_create_layout(cr);
        PangoFontDescription* desc = FontLibrary::createDescription(settings.fontFamily, settings.fontSize, settings.fontBold);
        pango_layout_set_font_description(layout, desc);

        RefYCacheEntry refY;
        bool hasRef = false;
        {
            std::lock_guard<std::mutex> lock(g_cacheMutex);
            auto it = g_refYCache.find(refKey);
            if (it != g_refYCache.end()) {
                refY = it->second;
                hasRef = true;
            }
        }
        if (!hasRef) {
            pango_layout_set_text(layout, "08", -1);
            PangoRectangle refInk{};
            pango_layout_get_extents(layout, &refInk, nullptr);
            const double ih = std::max(1.0, static_cast<double>(refInk.height) / PANGO_SCALE);
            const double cy = (static_cast<double>(refInk.y) + static_cast<double>(refInk.height) * 0.5) / PANGO_SCALE;
            refY = {ih, cy};
            std::lock_guard<std::mutex> lock(g_cacheMutex);
            if (g_refYCache.size() >= 32) g_refYCache.clear();
            g_refYCache[refKey] = refY;
        }

        pango_layout_set_text(layout, text.c_str(), -1);
        PangoRectangle textInk{};
        pango_layout_get_extents(layout, &textInk, nullptr);
        ink.inkWidth = std::max(1.0, static_cast<double>(textInk.width) / PANGO_SCALE);
        ink.inkHeight = refY.inkHeight;
        ink.centerX = (static_cast<double>(textInk.x) + static_cast<double>(textInk.width) * 0.5) / PANGO_SCALE;
        ink.centerY = refY.centerY;

        pango_font_description_free(desc);
        g_object_unref(layout);
        cairo_destroy(cr);
        cairo_surface_destroy(scratch);

        std::lock_guard<std::mutex> lock(g_cacheMutex);
        if (g_inkCache.size() >= 256) g_inkCache.clear();
        g_inkCache[inkKey] = ink;
    }

    const int padX = settings.horizontalPadding;
    const int padY = settings.verticalPadding;
    const int pillW = std::max(settings.minWidth, static_cast<int>(std::ceil(ink.inkWidth + padX * 2.0)));
    const int pillH = std::max(settings.pillHeight, static_cast<int>(std::ceil(ink.inkHeight + padY * 2.0)));
    const int shadowPad = settings.showShadow ? 7 : 2;

    return PillMetrics{pillW, pillH, shadowPad, ink.inkWidth, ink.inkHeight, ink.centerX, ink.centerY};
}

void PillRenderer::blurAndBloomSurface(cairo_surface_t* surface, int radiusPx, int vibrancyPercent) {
    if (!surface || cairo_image_surface_get_format(surface) != CAIRO_FORMAT_ARGB32) return;
    cairo_surface_flush(surface);

    const int w = cairo_image_surface_get_width(surface);
    const int h = cairo_image_surface_get_height(surface);
    const int stride = cairo_image_surface_get_stride(surface);
    uint8_t* raw = cairo_image_surface_get_data(surface);
    if (!raw || w <= 1 || h <= 1 || stride != w * 4) return;

    std::vector<uint32_t> bufA(static_cast<size_t>(w) * h);
    std::vector<uint32_t> bufB(static_cast<size_t>(w) * h);
    std::copy(reinterpret_cast<uint32_t*>(raw), reinterpret_cast<uint32_t*>(raw) + static_cast<size_t>(w) * h, bufA.begin());

    const int r = std::clamp(static_cast<int>(std::lround(radiusPx * 0.55)), 1, 16);
    for (int pass = 0; pass < 3; ++pass) {
        boxBlurH(bufA.data(), bufB.data(), w, h, r);
        boxBlurV(bufB.data(), bufA.data(), w, h, r);
    }

    // Optional vibrancy saturation boost
    if (vibrancyPercent > 101) {
        const double sat = static_cast<double>(vibrancyPercent) / 100.0;
        for (uint32_t& px : bufA) {
            const uint32_t a = (px >> 24) & 0xFF;
            double rr = static_cast<double>((px >> 16) & 0xFF);
            double gg = static_cast<double>((px >> 8) & 0xFF);
            double bb = static_cast<double>(px & 0xFF);
            const double luma = 0.299 * rr + 0.587 * gg + 0.114 * bb;
            rr = std::clamp(luma + (rr - luma) * sat, 0.0, 255.0);
            gg = std::clamp(luma + (gg - luma) * sat, 0.0, 255.0);
            bb = std::clamp(luma + (bb - luma) * sat, 0.0, 255.0);
            px = (a << 24)
                | (static_cast<uint32_t>(std::lround(rr)) << 16)
                | (static_cast<uint32_t>(std::lround(gg)) << 8)
                | static_cast<uint32_t>(std::lround(bb));
        }
    }

    std::copy(bufA.begin(), bufA.end(), reinterpret_cast<uint32_t*>(raw));
    cairo_surface_mark_dirty(surface);
}

void PillRenderer::drawPill(
    cairo_t* cr,
    double x,
    double y,
    int wpm,
    const PillMetrics& metrics,
    const AppSettings& settings,
    cairo_surface_t* backdropSurface,
    double backdropOffsetX,
    double backdropOffsetY
) {
    cairo_save(cr);
    cairo_set_antialias(cr, CAIRO_ANTIALIAS_BEST);

    const double w = static_cast<double>(metrics.widthPx);
    const double h = static_cast<double>(metrics.heightPx);
    const double maxR = std::min(w, h) * 0.5;
    const double radius = std::clamp(static_cast<double>(settings.cornerRadius), 0.0, maxR);

    // 1. Soft multi-pass neutral drop shadow
    if (settings.showShadow) {
        for (int s = 3; s >= 1; --s) {
            const double sf = static_cast<double>(s);
            const double expand = sf * 1.15;
            const double dy = sf * 0.75;
            const double sx = x - expand * 0.45;
            const double sy = y + dy - expand * 0.20;
            const double sw = w + expand * 0.90;
            const double sh = h + expand * 0.40;
            const double sr = radius > 0.5 ? std::min(radius + expand * 0.35, std::min(sw, sh) * 0.5) : 1.0;
            const double alpha = ((settings.glassEnabled ? 12.0 : 15.0) * (4 - s)) / 255.0;
            cairo_new_path(cr);
            addRoundedRectPath(cr, sx, sy, sw, sh, sr);
            cairo_set_source_rgba(cr, 0.0, 0.0, 0.0, alpha);
            cairo_fill(cr);
        }
    }

    // Resolve effective colors (including dynamic speed tinting)
    RgbColor baseBg = settings.backgroundColor;
    RgbColor baseText = settings.textColor;
    if (settings.useSpeedColors) {
        RgbColor speedCol = settings.normalColor;
        if (wpm < settings.slowWpmThreshold) speedCol = settings.slowColor;
        else if (wpm >= settings.fastWpmThreshold) speedCol = settings.fastColor;

        if (settings.speedColorTarget == SpeedColorTarget::Text) baseText = speedCol;
        else baseBg = speedCol;
    }

    // 2. Pill fill (Frosted Glassmorphism or Matte)
    cairo_save(cr);
    cairo_new_path(cr);
    addRoundedRectPath(cr, x, y, w, h, radius);
    cairo_clip(cr);

    if (settings.glassEnabled) {
        if (backdropSurface) {
            cairo_set_source_surface(cr, backdropSurface, x - backdropOffsetX, y - backdropOffsetY);
            cairo_paint(cr);
        }

        const double tintAlpha = std::clamp(static_cast<double>(settings.glassTintPercent) / 100.0, 0.05, 0.90);
        const RgbColor topCol = baseBg.adjusted(1.10);
        const RgbColor botCol = baseBg.adjusted(0.90);

        cairo_pattern_t* tintGrad = cairo_pattern_create_linear(x, y, x, y + h);
        cairo_pattern_add_color_stop_rgba(tintGrad, 0.0, topCol.r / 255.0, topCol.g / 255.0, topCol.b / 255.0, tintAlpha);
        cairo_pattern_add_color_stop_rgba(tintGrad, 1.0, botCol.r / 255.0, botCol.g / 255.0, botCol.b / 255.0, std::min(0.92, tintAlpha + 0.06));
        cairo_set_source(cr, tintGrad);
        cairo_rectangle(cr, x, y, w, h);
        cairo_fill(cr);
        cairo_pattern_destroy(tintGrad);

        // Specular top-rim refraction highlight + crisp 1px inner glass edge
        if (settings.glassHighlightPercent > 0) {
            const double hf = static_cast<double>(settings.glassHighlightPercent) / 100.0;
            const double sheenH = std::max(2.0, h * 0.52);
            cairo_pattern_t* sheen = cairo_pattern_create_linear(x, y, x, y + sheenH);
            cairo_pattern_add_color_stop_rgba(sheen, 0.0, 1.0, 1.0, 1.0, (66.0 / 255.0) * hf);
            cairo_pattern_add_color_stop_rgba(sheen, 1.0, 1.0, 1.0, 1.0, 0.0);
            cairo_set_source(cr, sheen);
            cairo_rectangle(cr, x, y, w, sheenH);
            cairo_fill(cr);
            cairo_pattern_destroy(sheen);

            cairo_new_path(cr);
            addRoundedRectPath(cr, x + 0.9, y + 0.9, w - 1.8, h - 1.8, std::max(0.0, radius - 0.9));
            cairo_set_source_rgba(cr, 1.0, 1.0, 1.0, (118.0 / 255.0) * hf);
            cairo_set_line_width(cr, 0.9);
            cairo_stroke(cr);
        }
    } else {
        const RgbColor topCol = baseBg.adjusted(1.06);
        const RgbColor botCol = baseBg.adjusted(0.94);
        cairo_pattern_t* matte = cairo_pattern_create_linear(x, y, x, y + h);
        cairo_pattern_add_color_stop_rgba(matte, 0.0, topCol.r / 255.0, topCol.g / 255.0, topCol.b / 255.0, 0.98);
        cairo_pattern_add_color_stop_rgba(matte, 1.0, botCol.r / 255.0, botCol.g / 255.0, botCol.b / 255.0, 0.98);
        cairo_set_source(cr, matte);
        cairo_rectangle(cr, x, y, w, h);
        cairo_fill(cr);
        cairo_pattern_destroy(matte);
    }
    cairo_restore(cr);

    // 3. Outer border hairline
    if (settings.showBorder && settings.borderAlpha > 0 && settings.borderWidth >= 0.4) {
        double effAlpha = static_cast<double>(settings.borderAlpha);
        if (settings.glassEnabled) {
            effAlpha = std::max(effAlpha, 40.0 + settings.glassHighlightPercent * 0.7);
        }
        effAlpha = std::min(220.0, effAlpha) / 255.0;
        cairo_new_path(cr);
        addRoundedRectPath(cr, x + 0.5, y + 0.5, w - 1.0, h - 1.0, std::max(0.0, radius - 0.5));
        cairo_set_source_rgba(
            cr,
            settings.borderColor.r / 255.0,
            settings.borderColor.g / 255.0,
            settings.borderColor.b / 255.0,
            effAlpha
        );
        cairo_set_line_width(cr, std::max(0.5, settings.borderWidth));
        cairo_stroke(cr);
    }

    // 4. Pixel-exact optically centered WPM digits ONLY
    PangoLayout* layout = pango_cairo_create_layout(cr);
    PangoFontDescription* desc = FontLibrary::createDescription(settings.fontFamily, settings.fontSize, settings.fontBold);
    pango_layout_set_font_description(layout, desc);
    const std::string text = std::to_string(wpm);
    pango_layout_set_text(layout, text.c_str(), -1);

    const double drawX = (x + w * 0.5) - metrics.inkCenterX;
    const double drawY = (y + h * 0.5) - metrics.inkCenterY;

    cairo_set_source_rgba(cr, baseText.r / 255.0, baseText.g / 255.0, baseText.b / 255.0, 1.0);
    cairo_move_to(cr, drawX, drawY);
    pango_cairo_show_layout(cr, layout);

    pango_font_description_free(desc);
    g_object_unref(layout);
    cairo_restore(cr);
}

double PillRenderer::computeTargetShakeStrength(int wpm, bool active, const AppSettings& settings) {
    if (!active || !settings.shakeEnabled || wpm <= settings.shakeWpmThreshold) return 0.0;
    const double excess = static_cast<double>(wpm - settings.shakeWpmThreshold);
    return 0.42 + std::min(1.03, (excess / 45.0) * 0.78);
}

std::pair<double, double> PillRenderer::computeShakeOffset(double timeSec, double envelope, int intensityPercent) {
    const double amp = 1.65 * (static_cast<double>(intensityPercent) / 100.0) * envelope;
    const double nx = std::sin(timeSec * 58.0) * 0.65 + std::cos(timeSec * 97.0) * 0.35;
    const double ny = std::cos(timeSec * 69.0) * 0.62 + std::sin(timeSec * 113.0) * 0.38;
    return {nx * amp, ny * amp * 0.72};
}

}  // namespace wpmpill
