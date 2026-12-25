package com.tashinsmotion.wpmpill

import android.os.SystemClock
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * O(1) live WPM engine sharing the exact mathematical model of Windows & macOS WPMPill:
 * - Fixed-size power-of-2 circular ring buffers (512 chars / 128 words, bitmask indexing)
 * - Characters, Words, and Sentence measurement modes
 * - Handles mobile single-key typing, swipe/autocorrect word bursts (2..24 chars),
 *   and Backspace linger keepalive while ignoring clipboard pastes (>24 chars).
 * Privacy-first: never stores or logs typed characters; only records monotonic timestamps.
 */
class WpmTracker(private val settings: AppSettings) {
    enum class KeyKind {
        WORD_CHAR,
        WORD_DELIMITER,
        SENTENCE_END
    }

    private data class WordSpan(var startTime: Double = 0.0, var endTime: Double = 0.0)

    companion object {
        private const val CHAR_RING_CAP = 512
        private const val CHAR_RING_MASK = CHAR_RING_CAP - 1
        private const val WORD_RING_CAP = 128
        private const val WORD_RING_MASK = WORD_RING_CAP - 1

        private const val LINGER_FREEZE_SECONDS = 0.45
        private const val BURST_BREAK_SECONDS = 2.0
        private const val MAX_SENTENCE_AGE_SECONDS = 90.0

        fun nowSeconds(): Double = SystemClock.elapsedRealtimeNanos() / 1_000_000_000.0
    }

    private val lock = Any()

    // O(1) circular ring for Characters mode
    private val charRing = DoubleArray(CHAR_RING_CAP)
    private var charHead = 0
    private var charCount = 0
    private var burstTotalChars = 0

    // O(1) circular ring for Words mode
    private val wordRing = Array(WORD_RING_CAP) { WordSpan() }
    private var wordHead = 0
    private var wordCount = 0
    private var inWord = false
    private var currentWordStart = 0.0
    private var burstTotalWords = 0

    // O(1) Sentence accumulator
    private var sentenceStartTime = 0.0
    private var sentenceLastCharTime = 0.0
    private var sentenceCharCount = 0
    private var sentenceCompleted = false

    // Shared activity & smoothing
    private var lastKeyTime = -100.0
    private var lastActivityTime = -100.0
    private var smoothedWpm = 0.0
    private var hasShownInBurst = false

    @Volatile var isActivelyTyping: Boolean = false
        private set

    var onTypingActivity: (() -> Unit)? = null
    var onCountChar: ((Int) -> Unit)? = null
    var onCountWord: ((Int) -> Unit)? = null

    fun reset() {
        synchronized(lock) { resetLocked() }
    }

    private fun flushPendingWordLocked() {
        if (inWord) {
            onCountWord?.invoke(1)
            inWord = false
        }
    }

    private fun resetLocked() {
        flushPendingWordLocked()
        charHead = 0; charCount = 0
        wordHead = 0; wordCount = 0
        burstTotalChars = 0; burstTotalWords = 0
        inWord = false; currentWordStart = 0.0
        sentenceCharCount = 0; sentenceStartTime = 0.0
        sentenceLastCharTime = 0.0; sentenceCompleted = false
        smoothedWpm = 0.0; hasShownInBurst = false
        isActivelyTyping = false
        lastKeyTime = -100.0; lastActivityTime = -100.0
    }

    private fun pushCharLocked(ts: Double) {
        if (charCount == CHAR_RING_CAP) {
            charRing[charHead] = ts
            charHead = (charHead + 1) and CHAR_RING_MASK
        } else {
            charRing[(charHead + charCount) and CHAR_RING_MASK] = ts
            charCount++
        }
    }

    private fun pushWordLocked(start: Double, end: Double) {
        if (wordCount == WORD_RING_CAP) {
            val slot = wordRing[wordHead]
            slot.startTime = start
            slot.endTime = end
            wordHead = (wordHead + 1) and WORD_RING_MASK
        } else {
            val slot = wordRing[(wordHead + wordCount) and WORD_RING_MASK]
            slot.startTime = start
            slot.endTime = end
            wordCount++
        }
    }

    /**
     * Handles an Android text-change delta from AccessibilityEvent or the inline test EditText.
     * Only inspects addedCount, removedCount, and delimiter category — never stores text.
     */
    fun recordTextDelta(addedCount: Int, removedCount: Int, lastAddedChar: Char?) {
        if (settings.paused) return
        val now = nowSeconds()

        // Ignore huge pastes (e.g. clipboard paste > 24 chars)
        if (addedCount > 24) return

        // Backspace / deletion keeps active bubble lingering without inflating speed
        if (addedCount <= 0) {
            if (removedCount in 1..12) {
                var wasActive = false
                synchronized(lock) {
                    wasActive = hasShownInBurst && (now - lastActivityTime) < settings.bubbleDurationSeconds
                    if (wasActive) lastActivityTime = now
                }
                if (wasActive) onTypingActivity?.invoke()
            }
            return
        }

        if (addedCount == 1) {
            val kind = classifyChar(lastAddedChar ?: 'a')
            recordKeyEvent(now, kind)
            onTypingActivity?.invoke()
            return
        }

        // Mobile glide/swipe or predictive word insertion (2..24 chars):
        // distribute timestamps slightly across the recent gesture window so WPM stays realistic.
        val effectiveCount = addedCount.coerceAtMost(20)
        val kind = classifyChar(lastAddedChar ?: 'a')
        val startOffset = min(0.28, effectiveCount * 0.032)
        val baseTime = max(lastKeyTime + 0.004, now - startOffset)
        val step = if (effectiveCount > 1) (now - baseTime) / (effectiveCount - 1) else 0.0

        for (i in 0 until effectiveCount) {
            val ts = baseTime + step * i
            val k = if (i == effectiveCount - 1) kind else KeyKind.WORD_CHAR
            recordKeyEvent(ts, k)
        }
        onTypingActivity?.invoke()
    }

    private fun classifyChar(c: Char): KeyKind = when (c) {
        '\n', '\r', '.', '!', '?' -> KeyKind.SENTENCE_END
        ' ', ',', ';', '\t' -> KeyKind.WORD_DELIMITER
        else -> KeyKind.WORD_CHAR
    }

    fun recordKeyEvent(now: Double, kind: KeyKind) {
        val bubbleDur = settings.bubbleDurationSeconds
        val sessionReset = max(bubbleDur + 0.6, BURST_BREAK_SECONDS)

        synchronized(lock) {
            val gap = now - lastActivityTime
            if (gap > sessionReset) {
                flushPendingWordLocked()
                charHead = 0; charCount = 0
                wordHead = 0; wordCount = 0
                burstTotalChars = 0; burstTotalWords = 0
                inWord = false
                sentenceCharCount = 0; sentenceCompleted = false
                hasShownInBurst = false; smoothedWpm = 0.0
            } else if (gap > BURST_BREAK_SECONDS) {
                flushPendingWordLocked()
                charHead = 0; charCount = 0
                wordHead = 0; wordCount = 0
                burstTotalChars = 0; burstTotalWords = 0
                inWord = false
                if (sentenceCompleted) {
                    sentenceCharCount = 0
                    sentenceCompleted = false
                }
            }

            if (kind != KeyKind.SENTENCE_END || sentenceCharCount > 0) {
                pushCharLocked(now)
                burstTotalChars++
                onCountChar?.invoke(1)
            }

            if (kind == KeyKind.WORD_CHAR) {
                if (!inWord) {
                    inWord = true
                    currentWordStart = now
                }
            } else if (inWord) {
                pushWordLocked(currentWordStart, now)
                burstTotalWords++
                onCountWord?.invoke(1)
                inWord = false
            }

            if (kind == KeyKind.SENTENCE_END) {
                if (sentenceCharCount > 0 && !sentenceCompleted) {
                    sentenceCharCount++
                    sentenceLastCharTime = now
                    sentenceCompleted = true
                }
            } else {
                if (sentenceCompleted || sentenceCharCount == 0 || (now - sentenceStartTime) > MAX_SENTENCE_AGE_SECONDS) {
                    if (kind == KeyKind.WORD_CHAR) {
                        sentenceStartTime = now
                        sentenceLastCharTime = now
                        sentenceCharCount = 1
                        sentenceCompleted = false
                    }
                } else {
                    sentenceCharCount++
                    sentenceLastCharTime = now
                }
            }

            lastKeyTime = now
            lastActivityTime = now
        }
    }

    data class Sample(val shouldShow: Boolean, val displayWpm: Int)

    fun sample(dtSeconds: Double, now: Double = nowSeconds()): Sample {
        val mode = settings.measureBy
        val windowSec = settings.windowSeconds
        val bubbleDur = settings.bubbleDurationSeconds
        val sessionReset = max(bubbleDur + 0.6, BURST_BREAK_SECONDS)
        val charsPerWord = max(1, settings.charsPerWord)
        val minChars = max(2, settings.minCharsToShow)
        val minWords = max(1, settings.minWordsToShow)
        val minWpm = max(0, settings.minWpmToShow)
        val maxWpm = max(50, settings.maxWpmCap)
        val holdOnLinger = settings.holdWpmWhileLingering

        synchronized(lock) {
            if (settings.paused) {
                isActivelyTyping = false
                return Sample(false, 0)
            }

            val idle = now - lastActivityTime
            if (idle > sessionReset) {
                flushPendingWordLocked()
                charHead = 0; charCount = 0
                wordHead = 0; wordCount = 0
                burstTotalChars = 0; burstTotalWords = 0
                inWord = false
                sentenceCharCount = 0; sentenceCompleted = false
                smoothedWpm = 0.0; hasShownInBurst = false
                isActivelyTyping = false
                return Sample(false, 0)
            }

            isActivelyTyping = idle < LINGER_FREEZE_SECONDS
            val isLingering = holdOnLinger && hasShownInBurst && idle >= LINGER_FREEZE_SECONDS

            if (!isLingering) {
                var hasRaw = false
                var rawWpm = 0.0

                when (mode) {
                    MeasureMode.CHARACTERS -> {
                        val cutoff = now - windowSec
                        while (charCount > 0 && charRing[charHead] < cutoff) {
                            charHead = (charHead + 1) and CHAR_RING_MASK
                            charCount--
                        }
                        if (charCount >= 2 && (burstTotalChars >= minChars || hasShownInBurst)) {
                            val oldest = charRing[charHead]
                            val span = max(0.0, lastKeyTime - oldest)
                            val age = max(0.0, now - oldest)
                            val denom = if (holdOnLinger) max(span, 0.45) else max(max(span, age), 0.45)
                            rawWpm = ((charCount - 1).toDouble() * (60.0 / charsPerWord)) / denom
                            hasRaw = true
                        }
                    }
                    MeasureMode.WORDS -> {
                        val cutoff = now - windowSec
                        while (wordCount > 0 && wordRing[wordHead].endTime < cutoff) {
                            wordHead = (wordHead + 1) and WORD_RING_MASK
                            wordCount--
                        }
                        if (wordCount >= 1 && (burstTotalWords >= minWords || hasShownInBurst)) {
                            val oldestStart = wordRing[wordHead].startTime
                            val latestEnd = wordRing[(wordHead + wordCount - 1) and WORD_RING_MASK].endTime
                            val span = max(0.0, latestEnd - oldestStart)
                            val age = max(0.0, now - oldestStart)
                            val denom = if (holdOnLinger) max(span, 0.45) else max(max(span, age), 0.45)
                            rawWpm = (wordCount.toDouble() * 60.0) / denom
                            hasRaw = true
                        }
                    }
                    MeasureMode.SENTENCE -> {
                        if (sentenceCharCount >= 2 && (sentenceCharCount >= minChars || sentenceCompleted || hasShownInBurst)) {
                            val span = max(0.0, sentenceLastCharTime - sentenceStartTime)
                            val age = max(0.0, now - sentenceStartTime)
                            val denom = if (holdOnLinger || sentenceCompleted) max(span, 0.45) else max(max(span, age), 0.45)
                            rawWpm = ((sentenceCharCount - 1).toDouble() * (60.0 / charsPerWord)) / denom
                            hasRaw = true
                        }
                    }
                }

                if (hasRaw) {
                    rawWpm = rawWpm.coerceIn(0.0, maxWpm.toDouble())
                    if (!hasShownInBurst) {
                        smoothedWpm = rawWpm
                        hasShownInBurst = true
                    } else {
                        val alpha = min(1.0, 1.0 - exp(-max(0.001, dtSeconds) / 0.18))
                        smoothedWpm += (rawWpm - smoothedWpm) * alpha
                    }
                }
            }

            val displayWpm = smoothedWpm.roundToInt().coerceIn(0, maxWpm)
            val shouldShow = hasShownInBurst && idle < bubbleDur && displayWpm >= max(1, minWpm)
            return Sample(shouldShow, displayWpm)
        }
    }
}
