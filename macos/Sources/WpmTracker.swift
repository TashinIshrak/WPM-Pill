import Cocoa
import CoreGraphics
import QuartzCore

/// Tracks live typing speed (WPM) via a listen-only macOS CGEventTap.
/// Uses the exact same O(1) DSA architecture as Windows WPMPill:
/// - O(1) direct-indexed array [Double](256) for key-repeat protection
/// - O(1) power-of-2 circular ring buffers (512 chars / 128 words, bitmask indexing)
/// - O(1) head & tail lookup across Characters, Words, and Sentence modes
/// Privacy-first: only records monotonic timestamps & delimiter boundaries; never logs characters.
final class WpmTracker {
    enum KeyKind {
        case wordChar
        case wordDelimiter
        case sentenceEnd
    }

    private struct WordSpan {
        var startTime: Double = 0
        var endTime: Double = 0
    }

    private static let charRingCap = 512
    private static let charRingMask = charRingCap - 1
    private static let wordRingCap = 128
    private static let wordRingMask = wordRingCap - 1

    private static let repeatStaleSeconds: Double = 1.05
    private static let lingerFreezeSeconds: Double = 0.45
    private static let burstBreakSeconds: Double = 2.0
    private static let maxSentenceAgeSeconds: Double = 90.0

    // macOS virtual keycodes (HIToolbox/Events.h)
    private static let vkReturn: Int64 = 36
    private static let vkEnter: Int64 = 76
    private static let vkSpace: Int64 = 49
    private static let vkBackspace: Int64 = 51
    private static let vkPeriod: Int64 = 47
    private static let vkComma: Int64 = 43
    private static let vkSemicolon: Int64 = 41
    private static let vkSlash: Int64 = 44
    private static let vk1: Int64 = 18

    private let settings: AppSettings
    private let lock = NSLock()

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    // O(1) direct-indexed key-down timestamp table
    private var keyDownAt = [Double](repeating: 0.0, count: 256)

    // O(1) circular ring buffer for Characters mode
    private var charRing = [Double](repeating: 0.0, count: charRingCap)
    private var charHead: Int = 0
    private var charCount: Int = 0
    private var burstTotalChars: Int = 0

    // O(1) circular ring buffer for Words mode
    private var wordRing = [WordSpan](repeating: WordSpan(), count: wordRingCap)
    private var wordHead: Int = 0
    private var wordCount: Int = 0
    private var inWord: Bool = false
    private var currentWordStart: Double = 0.0
    private var burstTotalWords: Int = 0

    // O(1) Sentence mode state
    private var sentenceStartTime: Double = 0.0
    private var sentenceLastCharTime: Double = 0.0
    private var sentenceCharCount: Int = 0
    private var sentenceCompleted: Bool = false

    // Shared smoothing & activity state
    private var lastKeyTime: Double = -100.0
    private var lastActivityTime: Double = -100.0
    private var smoothedWpm: Double = 0.0
    private var hasShownInBurst: Bool = false
    private var _paused: Bool = false
    private var _isActivelyTyping: Bool = false

    var onTypingActivity: (() -> Void)?
    var canRecordTyping: (() -> Bool)?
    var stats: DailyStats?
    var isActivelyTyping: Bool {
        lock.lock(); defer { lock.unlock() }
        return _isActivelyTyping
    }
    var isTapActive: Bool { eventTap != nil }

    var paused: Bool {
        get {
            lock.lock(); defer { lock.unlock() }
            return _paused
        }
        set {
            lock.lock()
            _paused = newValue
            if newValue { resetLocked() }
            lock.unlock()
        }
    }

    init(settings: AppSettings) {
        self.settings = settings
    }

    deinit {
        stop()
    }

    @discardableResult
    func start() -> Bool {
        if eventTap != nil { return true }

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
                let tracker = Unmanaged<WpmTracker>.fromOpaque(refcon).takeUnretainedValue()
                tracker.handleEvent(type: type, event: event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: userInfo
        ) else {
            return false
        }

        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = src
        return true
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
    }

    func reset() {
        lock.lock()
        resetLocked()
        lock.unlock()
    }

    private func flushPendingWordLocked() {
        if inWord {
            stats?.recordWord(1)
            inWord = false
        }
    }

    private func resetLocked() {
        flushPendingWordLocked()
        for i in 0..<keyDownAt.count { keyDownAt[i] = 0.0 }
        charHead = 0; charCount = 0
        wordHead = 0; wordCount = 0
        burstTotalChars = 0; burstTotalWords = 0
        inWord = false; currentWordStart = 0.0
        sentenceCharCount = 0; sentenceStartTime = 0.0; sentenceLastCharTime = 0.0; sentenceCompleted = false
        smoothedWpm = 0.0; hasShownInBurst = false; _isActivelyTyping = false
        lastKeyTime = -100.0; lastActivityTime = -100.0
    }

    private func pushCharLocked(_ ts: Double) {
        if charCount == Self.charRingCap {
            charRing[charHead] = ts
            charHead = (charHead + 1) & Self.charRingMask
        } else {
            charRing[(charHead + charCount) & Self.charRingMask] = ts
            charCount += 1
        }
    }

    private func pushWordLocked(start: Double, end: Double) {
        let ws = WordSpan(startTime: start, endTime: end)
        if wordCount == Self.wordRingCap {
            wordRing[wordHead] = ws
            wordHead = (wordHead + 1) & Self.wordRingMask
        } else {
            wordRing[(wordHead + wordCount) & Self.wordRingMask] = ws
            wordCount += 1
        }
    }

    func recordKeyEvent(at now: Double, kind: KeyKind) {
        let bubbleDur = settings.bubbleDurationSeconds
        let sessionReset = max(bubbleDur + 0.6, Self.burstBreakSeconds)

        lock.lock()
        let gap = now - lastActivityTime
        if gap > sessionReset {
            flushPendingWordLocked()
            charHead = 0; charCount = 0
            wordHead = 0; wordCount = 0
            burstTotalChars = 0; burstTotalWords = 0
            inWord = false
            sentenceCharCount = 0; sentenceCompleted = false
            hasShownInBurst = false; smoothedWpm = 0.0
        } else if gap > Self.burstBreakSeconds {
            flushPendingWordLocked()
            charHead = 0; charCount = 0
            wordHead = 0; wordCount = 0
            burstTotalChars = 0; burstTotalWords = 0
            inWord = false
            if sentenceCompleted {
                sentenceCharCount = 0
                sentenceCompleted = false
            }
        }

        // 1. Characters ring push — O(1)
        if kind != .sentenceEnd || sentenceCharCount > 0 {
            pushCharLocked(now)
            burstTotalChars += 1
            stats?.recordChar(1)
        }

        // 2. Words ring push — O(1)
        if kind == .wordChar {
            if !inWord {
                inWord = true
                currentWordStart = now
            }
        } else if inWord {
            pushWordLocked(start: currentWordStart, end: now)
            burstTotalWords += 1
            stats?.recordWord(1)
            inWord = false
        }

        // 3. Sentence accumulator — O(1)
        if kind == .sentenceEnd {
            if sentenceCharCount > 0 && !sentenceCompleted {
                sentenceCharCount += 1
                sentenceLastCharTime = now
                sentenceCompleted = true
            }
        } else {
            if sentenceCompleted || sentenceCharCount == 0 || (now - sentenceStartTime) > Self.maxSentenceAgeSeconds {
                if kind == .wordChar {
                    sentenceStartTime = now
                    sentenceLastCharTime = now
                    sentenceCharCount = 1
                    sentenceCompleted = false
                }
            } else {
                sentenceCharCount += 1
                sentenceLastCharTime = now
            }
        }

        lastKeyTime = now
        lastActivityTime = now
        lock.unlock()
    }

    func sample(dtSeconds: Double) -> (shouldShow: Bool, displayWpm: Int) {
        sample(at: CACurrentMediaTime(), dtSeconds: dtSeconds)
    }

    func sample(at now: Double, dtSeconds: Double) -> (shouldShow: Bool, displayWpm: Int) {
        let mode = settings.measureBy
        let windowSec = settings.windowSeconds
        let bubbleDur = settings.bubbleDurationSeconds
        let sessionReset = max(bubbleDur + 0.6, Self.burstBreakSeconds)
        let charsPerWord = max(1, settings.charsPerWord)
        let minChars = max(2, settings.minCharsToShow)
        let minWords = max(1, settings.minWordsToShow)
        let minWpm = max(0, settings.minWpmToShow)
        let maxWpm = max(50, settings.maxWpmCap)
        let holdOnLinger = settings.holdWpmWhileLingering

        lock.lock()
        defer { lock.unlock() }

        if _paused {
            _isActivelyTyping = false
            return (false, 0)
        }

        let idle = now - lastActivityTime
        if idle > sessionReset {
            flushPendingWordLocked()
            charHead = 0; charCount = 0
            wordHead = 0; wordCount = 0
            burstTotalChars = 0; burstTotalWords = 0
            inWord = false
            sentenceCharCount = 0; sentenceCompleted = false
            smoothedWpm = 0.0; hasShownInBurst = false; _isActivelyTyping = false
            return (false, 0)
        }

        _isActivelyTyping = idle < Self.lingerFreezeSeconds
        let isLingering = holdOnLinger && hasShownInBurst && idle >= Self.lingerFreezeSeconds

        if !isLingering {
            var hasRaw = false
            var rawWpm = 0.0

            switch mode {
            case .characters:
                let cutoff = now - windowSec
                while charCount > 0 && charRing[charHead] < cutoff {
                    charHead = (charHead + 1) & Self.charRingMask
                    charCount -= 1
                }
                if charCount >= 2 && (burstTotalChars >= minChars || hasShownInBurst) {
                    let oldest = charRing[charHead]
                    let span = max(0.0, lastKeyTime - oldest)
                    let age = max(0.0, now - oldest)
                    let denom = holdOnLinger ? max(span, 0.45) : max(max(span, age), 0.45)
                    rawWpm = (Double(charCount - 1) * (60.0 / Double(charsPerWord))) / denom
                    hasRaw = true
                }

            case .words:
                let cutoff = now - windowSec
                while wordCount > 0 && wordRing[wordHead].endTime < cutoff {
                    wordHead = (wordHead + 1) & Self.wordRingMask
                    wordCount -= 1
                }
                if wordCount >= 1 && (burstTotalWords >= minWords || hasShownInBurst) {
                    let oldestStart = wordRing[wordHead].startTime
                    let latestEnd = wordRing[(wordHead + wordCount - 1) & Self.wordRingMask].endTime
                    let span = max(0.0, latestEnd - oldestStart)
                    let age = max(0.0, now - oldestStart)
                    let denom = holdOnLinger ? max(span, 0.45) : max(max(span, age), 0.45)
                    rawWpm = (Double(wordCount) * 60.0) / denom
                    hasRaw = true
                }

            case .sentence:
                if sentenceCharCount >= 2 && (sentenceCharCount >= minChars || sentenceCompleted || hasShownInBurst) {
                    let span = max(0.0, sentenceLastCharTime - sentenceStartTime)
                    let age = max(0.0, now - sentenceStartTime)
                    let denom = (holdOnLinger || sentenceCompleted) ? max(span, 0.45) : max(max(span, age), 0.45)
                    rawWpm = (Double(sentenceCharCount - 1) * (60.0 / Double(charsPerWord))) / denom
                    hasRaw = true
                }
            }

            if hasRaw {
                rawWpm = max(0.0, min(Double(maxWpm), rawWpm))
                if !hasShownInBurst {
                    smoothedWpm = rawWpm
                    hasShownInBurst = true
                } else {
                    let alpha = min(1.0, 1.0 - exp(-max(0.001, dtSeconds) / 0.18))
                    smoothedWpm += (rawWpm - smoothedWpm) * alpha
                }
            }
        }

        let displayWpm = max(0, min(maxWpm, Int(round(smoothedWpm))))
        let shouldShow = hasShownInBurst && idle < bubbleDur && displayWpm >= max(1, minWpm)
        return (shouldShow, displayWpm)
    }

    private func handleEvent(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return
        }

        let vk = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp {
            if vk >= 0 && vk < 256 {
                lock.lock()
                keyDownAt[Int(vk)] = 0.0
                lock.unlock()
            }
            return
        }

        guard type == .keyDown else { return }
        if paused { return }

        // Ignore OS auto-repeat events and shortcut chords (Cmd, Ctrl, Option)
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }
        let flags = event.flags
        if flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskAlternate) {
            return
        }

        let now = CACurrentMediaTime()
        var isFirstPress = true
        if vk >= 0 && vk < 256 {
            let idx = Int(vk)
            let stamp = now + 1.0
            lock.lock()
            let prev = keyDownAt[idx]
            isFirstPress = (prev <= 0.0) || ((stamp - prev) > Self.repeatStaleSeconds)
            keyDownAt[idx] = stamp
            lock.unlock()
        }
        guard isFirstPress else { return }

        if let gate = canRecordTyping, !gate() {
            return
        }

        if vk == Self.vkBackspace {
            var wasActive = false
            lock.lock()
            wasActive = hasShownInBurst && (now - lastActivityTime) < settings.bubbleDurationSeconds
            if wasActive { lastActivityTime = now }
            lock.unlock()
            if wasActive {
                if Thread.isMainThread {
                    onTypingActivity?()
                } else {
                    DispatchQueue.main.async { [weak self] in self?.onTypingActivity?() }
                }
            }
            return
        }

        let shift = flags.contains(.maskShift)
        if let kind = classifyKey(vk: vk, shift: shift, event: event) {
            recordKeyEvent(at: now, kind: kind)
            if Thread.isMainThread {
                onTypingActivity?()
            } else {
                DispatchQueue.main.async { [weak self] in self?.onTypingActivity?() }
            }
        }
    }

    private func classifyKey(vk: Int64, shift: Bool, event: CGEvent) -> KeyKind? {
        if vk == Self.vkReturn || vk == Self.vkEnter { return .sentenceEnd }
        if vk == Self.vkPeriod && !shift { return .sentenceEnd }
        if (vk == Self.vk1 || vk == Self.vkSlash) && shift { return .sentenceEnd }
        if vk == Self.vkSpace || vk == Self.vkComma || vk == Self.vkSemicolon { return .wordDelimiter }

        // Check if this key produces a printable character (supports all keyboard layouts cleanly)
        var length = 0
        var uniChar: UniChar = 0
        event.keyboardGetUnicodeString(maxStringLength: 1, actualStringLength: &length, unicodeString: &uniChar)
        if length > 0 {
            if uniChar == 0x20 || uniChar == 0x2C || uniChar == 0x3B { return .wordDelimiter }
            if uniChar == 0x2E || uniChar == 0x21 || uniChar == 0x3F { return .sentenceEnd }
            if uniChar >= 0x21 && uniChar != 0x7F { return .wordChar }
        }
        return nil
    }
}
