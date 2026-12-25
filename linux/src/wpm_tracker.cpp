#include "wpm_tracker.hpp"

#include <algorithm>
#include <cmath>
#include <ctime>

namespace wpmpill {

WpmTracker::WpmTracker(AppSettings& settings) : settings_(settings) {}

double WpmTracker::nowSeconds() {
    struct timespec ts{};
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return static_cast<double>(ts.tv_sec) + static_cast<double>(ts.tv_nsec) * 1e-9;
}

void WpmTracker::reset() {
    std::lock_guard<std::mutex> lock(mutex_);
    resetLocked();
}

void WpmTracker::flushPendingWordLocked() {
    if (inWord_) {
        if (stats) stats->recordWord(1);
        inWord_ = false;
    }
}

void WpmTracker::resetLocked() {
    flushPendingWordLocked();
    charHead_ = 0;
    charCount_ = 0;
    wordHead_ = 0;
    wordCount_ = 0;
    burstTotalChars_ = 0;
    burstTotalWords_ = 0;
    inWord_ = false;
    currentWordStart_ = 0.0;
    sentenceStartTime_ = 0.0;
    sentenceLastCharTime_ = 0.0;
    sentenceCharCount_ = 0;
    sentenceCompleted_ = false;
    smoothedWpm_ = 0.0;
    hasShownInBurst_ = false;
    lastKeyTime_ = -100.0;
    lastActivityTime_ = -100.0;
    activelyTyping_.store(false, std::memory_order_relaxed);
}

void WpmTracker::pushCharLocked(double ts) {
    if (charCount_ == kCharRingCap) {
        charRing_[charHead_] = ts;
        charHead_ = (charHead_ + 1) & kCharRingMask;
    } else {
        charRing_[(charHead_ + charCount_) & kCharRingMask] = ts;
        charCount_++;
    }
}

void WpmTracker::pushWordLocked(double start, double end) {
    WordSpan ws{start, end};
    if (wordCount_ == kWordRingCap) {
        wordRing_[wordHead_] = ws;
        wordHead_ = (wordHead_ + 1) & kWordRingMask;
    } else {
        wordRing_[(wordHead_ + wordCount_) & kWordRingMask] = ws;
        wordCount_++;
    }
}

void WpmTracker::recordKeyEvent(KeyKind kind, EventSource source) {
    if (settings_.paused) return;
    const double now = nowSeconds();
    const double bubbleDur = settings_.bubbleDurationSeconds;
    const double sessionReset = std::max(bubbleDur + 0.6, kBurstBreakSeconds);

    bool notify = false;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (source == EventSource::XInput) {
            lastXInputEventTime_ = now;
        } else if ((now - lastXInputEventTime_) < kCrossEngineDedupeSeconds) {
            // XInput2 already recorded this keystroke on X11 -> prevent double-counting
            return;
        }

        const double gap = now - lastActivityTime_;
        if (gap > sessionReset) {
            flushPendingWordLocked();
            charHead_ = 0;
            charCount_ = 0;
            wordHead_ = 0;
            wordCount_ = 0;
            burstTotalChars_ = 0;
            burstTotalWords_ = 0;
            inWord_ = false;
            sentenceCharCount_ = 0;
            sentenceCompleted_ = false;
            hasShownInBurst_ = false;
            smoothedWpm_ = 0.0;
        } else if (gap > kBurstBreakSeconds) {
            flushPendingWordLocked();
            charHead_ = 0;
            charCount_ = 0;
            wordHead_ = 0;
            wordCount_ = 0;
            burstTotalChars_ = 0;
            burstTotalWords_ = 0;
            inWord_ = false;
            if (sentenceCompleted_) {
                sentenceCharCount_ = 0;
                sentenceCompleted_ = false;
            }
        }

        if (kind != KeyKind::SentenceEnd || sentenceCharCount_ > 0) {
            pushCharLocked(now);
            burstTotalChars_++;
            if (stats) stats->recordChar(1);
        }

        if (kind == KeyKind::WordChar) {
            if (!inWord_) {
                inWord_ = true;
                currentWordStart_ = now;
            }
        } else if (inWord_) {
            pushWordLocked(currentWordStart_, now);
            burstTotalWords_++;
            if (stats) stats->recordWord(1);
            inWord_ = false;
        }

        if (kind == KeyKind::SentenceEnd) {
            if (sentenceCharCount_ > 0 && !sentenceCompleted_) {
                sentenceCharCount_++;
                sentenceLastCharTime_ = now;
                sentenceCompleted_ = true;
            }
        } else {
            if (sentenceCompleted_ || sentenceCharCount_ == 0 || (now - sentenceStartTime_) > kMaxSentenceAgeSeconds) {
                if (kind == KeyKind::WordChar) {
                    sentenceStartTime_ = now;
                    sentenceLastCharTime_ = now;
                    sentenceCharCount_ = 1;
                    sentenceCompleted_ = false;
                }
            } else {
                sentenceCharCount_++;
                sentenceLastCharTime_ = now;
            }
        }

        lastKeyTime_ = now;
        lastActivityTime_ = now;
        activelyTyping_.store(true, std::memory_order_relaxed);
        notify = true;
    }

    if (notify && onTypingActivity) {
        onTypingActivity();
    }
}

void WpmTracker::recordBackspace(EventSource source) {
    if (settings_.paused) return;
    const double now = nowSeconds();
    bool notify = false;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (source == EventSource::XInput) {
            lastXInputEventTime_ = now;
        } else if ((now - lastXInputEventTime_) < kCrossEngineDedupeSeconds) {
            return;
        }
        if (hasShownInBurst_ && (now - lastActivityTime_) < settings_.bubbleDurationSeconds) {
            lastActivityTime_ = now;
            notify = true;
        }
    }
    if (notify && onTypingActivity) {
        onTypingActivity();
    }
}

WpmSample WpmTracker::sample(double dtSeconds) {
    const double now = nowSeconds();
    const MeasureMode mode = settings_.measureBy;
    const double windowSec = settings_.windowSeconds;
    const double bubbleDur = settings_.bubbleDurationSeconds;
    const double sessionReset = std::max(bubbleDur + 0.6, kBurstBreakSeconds);
    const int charsPerWord = std::max(1, settings_.charsPerWord);
    const int minChars = std::max(2, settings_.minCharsToShow);
    const int minWords = std::max(1, settings_.minWordsToShow);
    const int minWpm = std::max(0, settings_.minWpmToShow);
    const int maxWpm = std::max(50, settings_.maxWpmCap);
    const bool holdOnLinger = settings_.holdWpmWhileLingering;

    std::lock_guard<std::mutex> lock(mutex_);
    if (settings_.paused) {
        activelyTyping_.store(false, std::memory_order_relaxed);
        return {false, 0};
    }

    const double idle = now - lastActivityTime_;
    if (idle > sessionReset) {
        resetLocked();
        return {false, 0};
    }

    const bool active = idle < kLingerFreezeSeconds;
    activelyTyping_.store(active, std::memory_order_relaxed);
    const bool isLingering = holdOnLinger && hasShownInBurst_ && idle >= kLingerFreezeSeconds;

    if (!isLingering) {
        bool hasRaw = false;
        double rawWpm = 0.0;

        if (mode == MeasureMode::Characters) {
            const double cutoff = now - windowSec;
            while (charCount_ > 0 && charRing_[charHead_] < cutoff) {
                charHead_ = (charHead_ + 1) & kCharRingMask;
                charCount_--;
            }
            if (charCount_ >= 2 && (burstTotalChars_ >= minChars || hasShownInBurst_)) {
                const double oldest = charRing_[charHead_];
                const double span = std::max(0.0, lastKeyTime_ - oldest);
                const double age = std::max(0.0, now - oldest);
                const double denom = holdOnLinger ? std::max(span, 0.45) : std::max(std::max(span, age), 0.45);
                rawWpm = ((charCount_ - 1) * (60.0 / charsPerWord)) / denom;
                hasRaw = true;
            }
        } else if (mode == MeasureMode::Words) {
            const double cutoff = now - windowSec;
            while (wordCount_ > 0 && wordRing_[wordHead_].endTime < cutoff) {
                wordHead_ = (wordHead_ + 1) & kWordRingMask;
                wordCount_--;
            }
            if (wordCount_ >= 1 && (burstTotalWords_ >= minWords || hasShownInBurst_)) {
                const double oldestStart = wordRing_[wordHead_].startTime;
                const double latestEnd = wordRing_[(wordHead_ + wordCount_ - 1) & kWordRingMask].endTime;
                const double span = std::max(0.0, latestEnd - oldestStart);
                const double age = std::max(0.0, now - oldestStart);
                const double denom = holdOnLinger ? std::max(span, 0.45) : std::max(std::max(span, age), 0.45);
                rawWpm = (wordCount_ * 60.0) / denom;
                hasRaw = true;
            }
        } else {
            if (sentenceCharCount_ >= 2 && (sentenceCharCount_ >= minChars || sentenceCompleted_ || hasShownInBurst_)) {
                const double span = std::max(0.0, sentenceLastCharTime_ - sentenceStartTime_);
                const double age = std::max(0.0, now - sentenceStartTime_);
                const double denom = (holdOnLinger || sentenceCompleted_)
                    ? std::max(span, 0.45)
                    : std::max(std::max(span, age), 0.45);
                rawWpm = ((sentenceCharCount_ - 1) * (60.0 / charsPerWord)) / denom;
                hasRaw = true;
            }
        }

        if (hasRaw) {
            rawWpm = std::max(0.0, std::min(static_cast<double>(maxWpm), rawWpm));
            if (!hasShownInBurst_) {
                smoothedWpm_ = rawWpm;
                hasShownInBurst_ = true;
            } else {
                const double alpha = std::min(1.0, 1.0 - std::exp(-std::max(0.001, dtSeconds) / 0.18));
                smoothedWpm_ += (rawWpm - smoothedWpm_) * alpha;
            }
        }
    }

    int display = static_cast<int>(std::lround(smoothedWpm_));
    display = std::max(0, std::min(maxWpm, display));
    const bool show = hasShownInBurst_ && idle < bubbleDur && display >= std::max(1, minWpm);
    return {show, display};
}

}  // namespace wpmpill
