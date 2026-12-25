#pragma once

#include "settings.hpp"

#include <cairo/cairo.h>
#include <utility>

namespace wpmpill {

struct PillMetrics {
    int widthPx = 40;
    int heightPx = 24;
    int shadowPadPx = 7;
    double inkWidth = 14.0;
    double inkHeight = 10.0;
    double inkCenterX = 7.0;
    double inkCenterY = 5.0;
};

struct SpringAxis {
    double pos = 0.0;
    double vel = 0.0;

    void step(double target, double omega, double dt);
};

class PillRenderer {
public:
    static PillMetrics measureMetrics(int wpm, const AppSettings& settings);

    static void drawPill(
        cairo_t* cr,
        double x,
        double y,
        int wpm,
        const PillMetrics& metrics,
        const AppSettings& settings,
        cairo_surface_t* backdropSurface = nullptr,
        double backdropOffsetX = 0.0,
        double backdropOffsetY = 0.0
    );

    /// Fast O(W*H) 3-pass separable box blur + optional saturation bloom on an ARGB32 surface.
    static void blurAndBloomSurface(cairo_surface_t* surface, int radiusPx, int vibrancyPercent);

    static double computeTargetShakeStrength(int wpm, bool active, const AppSettings& settings);
    static std::pair<double, double> computeShakeOffset(double timeSec, double envelope, int intensityPercent);

    static void clearMetricsCache();
};

}  // namespace wpmpill
