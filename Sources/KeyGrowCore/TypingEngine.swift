import Foundation

/// 打字引擎：纯状态机，不自带定时器。
/// 所有输入事件由调用方附带 ContinuousClock.Instant，时钟从首个有效字符开始，暂停时间不计入有效用时。
/// 每个可打印字符都记录为该位置的实际输入并前进 cursor，错误也前进；
/// 一次会话只允许结算一次（completed / timeout / manual 共享同一份结果）。
public final class TypingEngine {
    public enum State: Equatable, Sendable {
        case ready
        case running
        case paused
        case finished
    }

    private let characters: [Character]
    private let timeLimit: Duration?
    private let onSecondSample: ((SecondSample) -> Void)?

    public let targetText: String
    public private(set) var state: State = .ready
    /// 已输入位置数（actuals.count），UI 用它分割已输入/待输入
    public private(set) var cursor: Int = 0
    public private(set) var finishReason: FinishReason?
    public private(set) var result: SessionResult?

    private var startInstant: ContinuousClock.Instant?
    private var pauseStart: ContinuousClock.Instant?
    private var accumulatedPause: Duration = .zero

    private var lastKeystroke: ContinuousClock.Instant?
    private var currentSecond: Int = 0
    private var secondRaw: Int = 0
    private var secondCorrect: Int = 0

    /// 每个已输入位置的实际字符，与目标逐位置对照判定正确/错误
    private var actuals: [Character] = []
    private var keyAttempts: [String: Int] = [:]
    private var keyErrors: [String: Int] = [:]
    private var keyCorrected: [String: Int] = [:]
    private var keyIntervals: [String: [Duration]] = [:]

    /// 历史击键计数（正确击键在输入时刻判定，退格不回退）
    private var correctKeystrokes = 0
    private var totalKeystrokes = 0
    private var correctedErrors = 0
    private var samples: [SecondSample] = []

    public init(targetText: String, timeLimit: Duration? = nil, onSecondSample: ((SecondSample) -> Void)? = nil) {
        self.targetText = targetText
        self.characters = Array(targetText)
        self.timeLimit = timeLimit
        self.onSecondSample = onSecondSample
    }

    /// 该位置的错误数（0 或 1）：实际字符与目标不一致即为错误。
    public func errorCount(at position: Int) -> Int {
        guard position >= 0, position < actuals.count, position < characters.count else { return 0 }
        return actuals[position] == characters[position] ? 0 : 1
    }

    /// 该位置实际输入的字符；未输入位置返回 nil。
    public func actualCharacter(at position: Int) -> Character? {
        guard position >= 0, position < actuals.count else { return nil }
        return actuals[position]
    }

    /// UI 实时指标所需的只读访问：total 为历史全部击键，correct 为历史正确击键，errors = total - correct。
    public var liveCounts: (total: Int, correct: Int, errors: Int) {
        (totalKeystrokes, correctKeystrokes, totalKeystrokes - correctKeystrokes)
    }

    public func effectiveElapsed(at instant: ContinuousClock.Instant) -> Duration {
        guard let startInstant else { return .zero }
        var elapsed = instant - startInstant - accumulatedPause
        if let pauseStart {
            elapsed -= instant - pauseStart
        }
        return elapsed < .zero ? .zero : elapsed
    }

    /// 处理一段插入文本（外部已从 NSEvent/输入法取到可打印内容）。
    /// 错误也前进 cursor；达到文本末尾即完成。
    public func insert(_ text: String, at instant: ContinuousClock.Instant) {
        guard state == .ready || state == .running else { return }
        for ch in text {
            guard isPrintable(ch) else { continue }
            if state == .ready {
                state = .running
                startInstant = instant
                currentSecond = 0
            }
            if let timeLimit, effectiveElapsed(at: instant) >= timeLimit {
                finish(at: instant, reason: .timeout)
                return
            }
            rollSeconds(upTo: instant)
            guard cursor < characters.count else {
                finish(at: instant, reason: .completed)
                return
            }
            let expected = characters[cursor]
            if let lastKeystroke {
                keyIntervals[String(expected), default: []].append(instant - lastKeystroke)
            }
            lastKeystroke = instant
            totalKeystrokes += 1
            secondRaw += 1
            keyAttempts[String(expected), default: 0] += 1
            if ch == expected {
                correctKeystrokes += 1
                secondCorrect += 1
            } else {
                keyErrors[String(expected), default: 0] += 1
            }
            actuals.append(ch)
            cursor += 1
            if cursor == characters.count {
                finish(at: instant, reason: .completed)
                return
            }
        }
    }

    /// 退格：仅 running 且 cursor > 0 时回退一格并移除最后一个实际字符；
    /// 若删的是错误则记一次已修正（+1），历史击键计数不回退。
    public func deleteBackward(at instant: ContinuousClock.Instant) {
        guard state == .running, cursor > 0, !actuals.isEmpty else { return }
        let position = cursor - 1
        let removed = actuals.removeLast()
        cursor = position
        if removed != characters[position] {
            correctedErrors += 1
            keyCorrected[String(characters[position]), default: 0] += 1
        }
    }

    public func pause(at instant: ContinuousClock.Instant) {
        guard state == .running else { return }
        state = .paused
        pauseStart = instant
    }

    public func resume(at instant: ContinuousClock.Instant) {
        guard state == .paused, let pauseStart else { return }
        let pauseDuration = instant - pauseStart
        accumulatedPause += pauseDuration
        self.pauseStart = nil
        // 间隔基准同步后移，resume 后的首个击键间隔不含暂停时长
        lastKeystroke = lastKeystroke.map { $0 + pauseDuration }
        state = .running
    }

    /// UI 定时器驱动：到达时限则结算超时并返回 true。
    @discardableResult
    public func timeoutIfNeeded(at instant: ContinuousClock.Instant) -> Bool {
        guard state == .running, let timeLimit else { return false }
        guard effectiveElapsed(at: instant) >= timeLimit else { return false }
        finish(at: instant, reason: .timeout)
        return true
    }

    /// 结算（幂等）。reason 缺省时按是否输完判定 completed / manual。
    @discardableResult
    public func finish(at instant: ContinuousClock.Instant, reason: FinishReason? = nil) -> SessionResult {
        if let result { return result }
        let resolved = reason ?? (cursor >= characters.count ? .completed : .manual)
        let elapsed = effectiveElapsed(at: instant)
        // 空闲期间经过的整秒桶先补齐（含零击键秒），保证逐秒样本连续
        if startInstant != nil {
            rollSeconds(upTo: instant)
        }
        // 最终部分桶：有击键时必补；从未产生过样本时补一个零桶；否则不重复空桶
        if secondRaw > 0 || secondCorrect > 0 || samples.isEmpty {
            emitSecond(currentSecond)
        }
        // 最终保留的正确/错误字符：以实际输入与目标逐位置对照
        let retainedCorrect = actuals.indices.reduce(0) { $0 + (actuals[$1] == characters[$1] ? 1 : 0) }
        let minutes = Self.seconds(elapsed) / 60
        let wpm = minutes > 0 ? Double(retainedCorrect) / 5 / minutes : 0
        let raw = minutes > 0 ? Double(totalKeystrokes) / 5 / minutes : 0
        let accuracy = totalKeystrokes > 0 ? Double(correctKeystrokes) / Double(totalKeystrokes) : 0
        let metrics = TypingMetrics(
            wpm: wpm,
            rawWPM: raw,
            accuracy: accuracy,
            consistency: Self.consistency(of: samples),
            correctCharacters: retainedCorrect,
            remainingErrors: actuals.count - retainedCorrect,
            correctedErrors: correctedErrors,
            totalKeystrokes: totalKeystrokes,
            errorKeystrokes: totalKeystrokes - correctKeystrokes,
            elapsed: elapsed
        )
        let stats = keyAttempts.keys.sorted().map {
            KeyStatSummary(
                character: $0,
                attempts: keyAttempts[$0] ?? 0,
                errors: keyErrors[$0] ?? 0,
                correctedErrors: keyCorrected[$0] ?? 0,
                medianInterval: Self.median(keyIntervals[$0] ?? [])
            )
        }
        let resolvedResult = SessionResult(
            reason: resolved,
            text: targetText,
            metrics: metrics,
            keyStats: stats,
            samples: samples
        )
        result = resolvedResult
        finishReason = resolved
        state = .finished
        return resolvedResult
    }

    private func rollSeconds(upTo instant: ContinuousClock.Instant) {
        let elapsed = effectiveElapsed(at: instant)
        let second = max(0, Int(Self.seconds(elapsed)))
        while currentSecond < second {
            emitSecond(currentSecond)
            currentSecond += 1
            secondRaw = 0
            secondCorrect = 0
        }
    }

    private func emitSecond(_ second: Int) {
        // 一秒桶折算 WPM：字符数 / 5 * 60
        let sample = SecondSample(
            second: second,
            rawWPM: Double(secondRaw) * 12,
            correctWPM: Double(secondCorrect) * 12
        )
        samples.append(sample)
        onSecondSample?(sample)
    }

    private func isPrintable(_ ch: Character) -> Bool {
        ch.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
    }

    static func seconds(_ duration: Duration) -> Double {
        let c = duration.components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }

    static func median(_ values: [Duration]) -> Duration? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let n = sorted.count
        if n % 2 == 1 { return sorted[n / 2] }
        return (sorted[n / 2 - 1] + sorted[n / 2]) / 2
    }

    /// 逐秒 raw WPM 的变异系数 → 0...100；样本不足 2 秒视为满分。
    static func consistency(of samples: [SecondSample]) -> Double {
        let values = samples.map(\.rawWPM)
        guard values.count >= 2 else { return 100 }
        let mean = values.reduce(0, +) / Double(values.count)
        guard mean > 0 else { return 100 }
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
        let cv = sqrt(variance) / mean
        return max(0, min(100, 100 * (1 - cv)))
    }
}
