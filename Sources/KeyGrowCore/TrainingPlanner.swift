import Foundation

/// 自适应训练规划：最近 50 场滑动窗口，10 场半衰期指数衰减，不维护重复的全局进度表。
public struct TrainingPlanner: Sendable {
    public static let sessionWindow = 50
    public static let halfLifeSessions = 10.0
    /// 触发弱键所需的最少样本与最少错误（单次一个错误不能触发）
    public static let minimumTotalAttempts = 20
    public static let minimumKeyAttempts = 20
    public static let minimumKeyErrors = 2
    /// 击键间隔超过整体中位数该倍数视为"明显缓慢"
    public static let slowThreshold = 1.5
    /// 连续两场该键准确率不低于此值且不再缓慢 → 退出针对训练
    public static let graduateAccuracy = 0.97

    public init() {}

    public func makePlan(recent sessions: [SessionSnapshot], previous: TrainingPlan?) -> TrainingPlan {
        let sessions = Array(sessions.suffix(Self.sessionWindow))
        let flat = sessions.flatMap(\.keyStats)
        let totalAttempts = flat.reduce(0) { $0 + $1.attempts }
        guard totalAttempts >= Self.minimumTotalAttempts else {
            return TrainingPlan(
                targetCharacters: [],
                targetRatio: 0.1,
                level: .beginner,
                streaks: [:],
                explanation: "近期击键样本还不足 \(Self.minimumTotalAttempts) 次，先完成几场智能练习后再生成弱键目标。"
            )
        }

        var attempts: [String: Int] = [:]
        var errors: [String: Int] = [:]
        var weightedAttempts: [String: Double] = [:]
        var weightedErrors: [String: Double] = [:]
        var intervalSamples: [String: [(duration: Duration, weight: Double)]] = [:]
        var allIntervalSamples: [(duration: Duration, weight: Double)] = []
        for (index, session) in sessions.enumerated() {
            // 最新场次 age = 0，每向前 10 场权重减半；窗口内较早记录仍有贡献
            let age = Double(sessions.count - index - 1)
            let weight = pow(0.5, age / Self.halfLifeSessions)
            for stat in session.keyStats where stat.attempts > 0 {
                // 英文字母按键大小写归一，E/e 作为同一物理键参与弱键训练
                let character = Self.normalizedKey(stat.character)
                attempts[character, default: 0] += stat.attempts
                errors[character, default: 0] += stat.errors
                weightedAttempts[character, default: 0] += weight * Double(stat.attempts)
                weightedErrors[character, default: 0] += weight * Double(stat.errors)
                if let median = stat.medianInterval {
                    let sample = (duration: median, weight: weight)
                    intervalSamples[character, default: []].append(sample)
                    allIntervalSamples.append(sample)
                }
            }
        }
        let globalMedian = Self.weightedMedian(allIntervalSamples)

        struct Candidate {
            let character: String
            let errorRate: Double
            let relativeInterval: Double
            let slow: Bool
        }
        var candidates: [Candidate] = []
        for (character, count) in attempts where count >= Self.minimumKeyAttempts {
            let errorCount = errors[character] ?? 0
            guard errorCount >= Self.minimumKeyErrors else { continue }
            let weightedTotal = weightedAttempts[character] ?? 0
            let errorRate = weightedTotal > 0 ? (weightedErrors[character] ?? 0) / weightedTotal : 0
            let median = Self.weightedMedian(intervalSamples[character] ?? [])
            let relative: Double
            if let median, let globalMedian, Self.seconds(globalMedian) > 0 {
                relative = Self.seconds(median) / Self.seconds(globalMedian)
            } else {
                relative = 1
            }
            candidates.append(Candidate(
                character: character,
                errorRate: errorRate,
                relativeInterval: relative,
                slow: relative > Self.slowThreshold
            ))
        }
        candidates.sort {
            if $0.errorRate != $1.errorRate { return $0.errorRate > $1.errorRate }
            if $0.relativeInterval != $1.relativeInterval { return $0.relativeInterval > $1.relativeInterval }
            return $0.character < $1.character
        }

        // 连续两场准确率达标且不再明显缓慢的旧目标退出针对训练
        var graduated = Set<String>()
        if let previous {
            for character in previous.targetCharacters {
                var passes = true
                for session in sessions.suffix(2) {
                    guard let stat = session.keyStats.first(where: { Self.normalizedKey($0.character) == character }), stat.attempts > 0 else {
                        passes = false
                        break
                    }
                    let accuracy = Double(stat.attempts - stat.errors) / Double(stat.attempts)
                    guard accuracy >= Self.graduateAccuracy else {
                        passes = false
                        break
                    }
                    if let median = stat.medianInterval {
                        let sessionMedian = Self.median(session.keyStats.compactMap(\.medianInterval))
                        if let sessionMedian, Self.seconds(sessionMedian) > 0,
                           Self.seconds(median) > Self.slowThreshold * Self.seconds(sessionMedian) {
                            passes = false
                            break
                        }
                    }
                }
                if passes { graduated.insert(character) }
            }
        }

        let chosen = candidates.filter { !graduated.contains($0.character) }

        guard !chosen.isEmpty else {
            let message = graduated.isEmpty
                ? "近期没有明显弱键（单次失误不计入），保持综合练习即可。"
                : "此前的目标键已连续两场达到 \(Int(Self.graduateAccuracy * 100))% 以上准确率，退出针对训练。"
            return TrainingPlan(
                targetCharacters: [],
                targetRatio: 0.1,
                level: level(forAccuracy: overallAccuracy(attempts: weightedAttempts, errors: weightedErrors)),
                streaks: [:],
                explanation: message
            )
        }

        let picked = Array(chosen.prefix(2))
        var streaks: [String: Int] = [:]
        for candidate in picked {
            let wasTarget = previous?.targetCharacters.contains(candidate.character) ?? false
            let previousStreak = previous?.streaks[candidate.character] ?? 0
            streaks[candidate.character] = wasTarget ? previousStreak + 1 : 1
        }
        let maxStreak = streaks.values.max() ?? 1
        let ratio = min(0.30, 0.10 * Double(maxStreak))

        var parts: [String] = []
        for candidate in picked {
            let total = attempts[candidate.character] ?? 0
            let errorCount = errors[candidate.character] ?? 0
            var text = "「\(candidate.character)」近期错误率 \(Self.percent(candidate.errorRate))（\(errorCount)/\(total)）"
            if candidate.slow {
                text += "，击键间隔约为整体中位数的 \(String(format: "%.1f", candidate.relativeInterval)) 倍"
            }
            if let streak = streaks[candidate.character], streak > 1 {
                text += "；已连续 \(streak) 轮偏弱，目标词占比提升至 \(Int(ratio * 100))%"
            }
            parts.append(text)
        }
        let accuracy = overallAccuracy(attempts: weightedAttempts, errors: weightedErrors)
        var explanation = "建议重点练习：" + parts.joined(separator: "；") + "。"
        switch level(forAccuracy: accuracy) {
        case .advanced:
            explanation += " 近期整体准确率高，升级为更长常见词。"
        case .intermediate:
            explanation += " 当前使用中等长度常见词。"
        case .beginner:
            explanation += " 当前从短高频词开始巩固。"
        }

        return TrainingPlan(
            targetCharacters: picked.map(\.character),
            targetRatio: ratio,
            level: level(forAccuracy: accuracy),
            streaks: streaks,
            explanation: explanation
        )
    }

    /// 英文字母按键归一为小写（E/e 同一物理键），其他字符原样保留。
    static func normalizedKey(_ character: String) -> String {
        if character.count == 1, let first = character.first, first.isASCII, first.isLetter {
            return String(first).lowercased()
        }
        return character
    }

    private func overallAccuracy(attempts: [String: Double], errors: [String: Double]) -> Double {
        let total = attempts.values.reduce(0, +)
        guard total > 0 else { return 0 }
        let errorTotal = errors.values.reduce(0, +)
        return 1 - Double(errorTotal) / Double(total)
    }

    private func level(forAccuracy accuracy: Double) -> WordLevel {
        if accuracy >= 0.97 { return .advanced }
        if accuracy >= 0.93 { return .intermediate }
        return .beginner
    }

    private static func percent(_ value: Double) -> String {
        String(format: "%.0f%%", value * 100)
    }

    private static func seconds(_ duration: Duration) -> Double {
        let c = duration.components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }

    private static func median(_ values: [Duration]) -> Duration? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let n = sorted.count
        if n % 2 == 1 { return sorted[n / 2] }
        return (sorted[n / 2 - 1] + sorted[n / 2]) / 2
    }

    private static func weightedMedian(_ samples: [(duration: Duration, weight: Double)]) -> Duration? {
        let sorted = samples.sorted { $0.duration < $1.duration }
        let totalWeight = sorted.reduce(0) { $0 + $1.weight }
        guard totalWeight > 0 else { return nil }
        var accumulated = 0.0
        for sample in sorted {
            accumulated += sample.weight
            if accumulated >= totalWeight / 2 {
                return sample.duration
            }
        }
        return sorted.last?.duration
    }
}
