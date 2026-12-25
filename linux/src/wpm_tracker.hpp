#pragma once

#include "daily_stats.hpp"
#include "settings.hpp"

#include <atomic>
#include <functional>
#include <mutex>

namespace wpmpill {

enum class KeyKind : int {
    WordChar = 0,
    WordDelimiter = 1,
    SentenceEnd = 2
};

enum class EventSource : int {
    XInput = 0,
    AtSpi = 1
};

struct WpmSample {
    bool shouldShow = false;
    int displayWpm = 0;
};

/**
 * O(1) ring-buffer live WPM calculator with zero heap allocations on hot path
 * and zero character logging (monotonic timestamps only).
 * Matches Windows WpmTracker.cs and macOS WpmTracker.swift formulas identically.
 */
class WpmTracker {
public:
    explicit WpmTracker(AppSettings& settings);

    static double nowSeconds();

    void reset();
    void recordKeyEvent(KeyKind kind, EventSource source);
    void recordBackspace(EventSource source);
    WpmSample sample(double dtSeconds);

    bool isActivelyTyping() const { return activelyTyping_.load(std::memory_order_relaxed); }

    DailyStats* stats = nullptr;
    std::function<void()> onTypingActivity;

private:
    static constexpr int kCharRingCap = 512;
    static constexpr int kCharRingMask = kCharRingCap - 1;
    static constexpr int kWordRingCap = 128;
    static constexpr int kWordRingMask = kWordRingCap - 1;
    static constexpr double kLingerFreezeSeconds = 0.45;
    static constexpr double kBurstBreakSeconds = 2.0;
    static constexpr double kMaxSentenceAgeSeconds = 90.0;
    static constexpr double kCrossEngineDedupeSeconds = 0.032;

    struct WordSpan {
        double startTime = 0.0;
        double endTime = 0.0;
    };

    void flushPendingWordLocked();
    void resetLocked();
    void pushCharLocked(double ts);
    void pushWordLocked(double start, double end);

    AppSettings& settings_;
    mutable std::mutex mutex_;

    double charRing_[kCharRingCap]{};
    int charHead_ = 0;
    int charCount_ = 0;
    int burstTotalChars_ = 0;

    WordSpan wordRing_[kWordRingCap]{};
    int wordHead_ = 0;
    int wordCount_ = 0;
    bool inWord_ = false;
    double currentWordStart_ = 0.0;
    int burstTotalWords_ = 0;

    double sentenceStartTime_ = 0.0;
    double sentenceLastCharTime_ = 0.0;
    int sentenceCharCount_ = 0;
    bool sentenceCompleted_ = false;

    double lastKeyTime_ = -100.0;
    double lastActivityTime_ = -100.0;
    double lastXInputEventTime_ = -100.0;
    double smoothedWpm_ = 0.0;
    bool hasShownInBurst_ = false;
    std::atomic<bool> activelyTyping_{false};
};

}  // namespace wpmpill
