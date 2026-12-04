import Foundation

/// 训练等级：短高频词 → 更长常见词。
public enum WordLevel: Int, Codable, CaseIterable, Hashable, Sendable {
    case beginner
    case intermediate
    case advanced
}

public enum FinishReason: String, Codable, Hashable, Sendable {
    case completed
    case timeout
    case manual
}

/// 单个字符的跨场次汇总（也是保存到 SwiftData 的粒度）。
public struct KeyStatSummary: Codable, Hashable, Sendable {
    public var character: String
    public var attempts: Int
    public var errors: Int
    public var correctedErrors: Int
    public var medianInterval: Duration?

    public init(character: String, attempts: Int = 0, errors: Int = 0, correctedErrors: Int = 0, medianInterval: Duration? = nil) {
        self.character = character
        self.attempts = attempts
        self.errors = errors
        self.correctedErrors = correctedErrors
        self.medianInterval = medianInterval
    }
}

/// 每秒一个样本：raw 为全部可打印击键折算 WPM，correct 为正确击键折算 WPM。
public struct SecondSample: Codable, Hashable, Sendable {
    public var second: Int
    public var rawWPM: Double
    public var correctWPM: Double

    public init(second: Int, rawWPM: Double, correctWPM: Double) {
        self.second = second
        self.rawWPM = rawWPM
        self.correctWPM = correctWPM
    }
}

public struct TypingMetrics: Codable, Hashable, Sendable {
    /// 最终保留的正确字符 / 5 / 有效分钟
    public var wpm: Double
    /// 全部可打印击键 / 5 / 有效分钟
    public var rawWPM: Double
    /// 正确击键 / 全部可打印击键，0...1
    public var accuracy: Double
    /// 由逐秒 raw WPM 的变异系数转换，0...100
    public var consistency: Double
    /// 完成时仍保留在文本中的正确字符数
    public var correctCharacters: Int
    /// 完成时仍未修正的错误字符数
    public var remainingErrors: Int
    /// 已通过继续输入或退格修正的错误数
    public var correctedErrors: Int
    public var totalKeystrokes: Int
    public var errorKeystrokes: Int
    /// 有效用时（扣除暂停），保留亚秒精度
    public var elapsed: Duration

    public init(wpm: Double, rawWPM: Double, accuracy: Double, consistency: Double, correctCharacters: Int, remainingErrors: Int, correctedErrors: Int, totalKeystrokes: Int, errorKeystrokes: Int, elapsed: Duration) {
        self.wpm = wpm
        self.rawWPM = rawWPM
        self.accuracy = accuracy
        self.consistency = consistency
        self.correctCharacters = correctCharacters
        self.remainingErrors = remainingErrors
        self.correctedErrors = correctedErrors
        self.totalKeystrokes = totalKeystrokes
        self.errorKeystrokes = errorKeystrokes
        self.elapsed = elapsed
    }
}

/// 一场练习的完整结算结果，可直接交给 UI 展示和持久化层保存。
public struct SessionResult: Codable, Hashable, Sendable {
    public var reason: FinishReason
    public var text: String
    public var metrics: TypingMetrics
    public var keyStats: [KeyStatSummary]
    public var samples: [SecondSample]
}

/// 训练规划使用的历史场次快照（值对象，不依赖 SwiftData）。
public struct SessionSnapshot: Codable, Hashable, Sendable {
    public var startedAt: Date
    public var keyStats: [KeyStatSummary]
    public var metrics: TypingMetrics?

    public init(startedAt: Date, keyStats: [KeyStatSummary], metrics: TypingMetrics? = nil) {
        self.startedAt = startedAt
        self.keyStats = keyStats
        self.metrics = metrics
    }
}

/// 自适应训练计划。targetCharacters 为空表示数据不足或无弱键，退回普通练习。
public struct TrainingPlan: Codable, Hashable, Sendable {
    public var targetCharacters: [String]
    /// 包含目标字符的词占比，0...1，上限 0.3
    public var targetRatio: Double
    public var level: WordLevel
    /// 每个目标字符已连续偏弱轮数，用于下一轮递增占比
    public var streaks: [String: Int]
    /// 给用户看的推荐理由
    public var explanation: String

    public init(targetCharacters: [String], targetRatio: Double, level: WordLevel, streaks: [String: Int], explanation: String) {
        self.targetCharacters = targetCharacters
        self.targetRatio = targetRatio
        self.level = level
        self.streaks = streaks
        self.explanation = explanation
    }

    private enum CodingKeys: String, CodingKey {
        case targetCharacters, targetRatio, level, streaks, explanation
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        targetCharacters = try c.decodeIfPresent([String].self, forKey: .targetCharacters) ?? []
        targetRatio = try c.decodeIfPresent(Double.self, forKey: .targetRatio) ?? 0.1
        level = try c.decodeIfPresent(WordLevel.self, forKey: .level) ?? .beginner
        streaks = try c.decodeIfPresent([String: Int].self, forKey: .streaks) ?? [:]
        explanation = try c.decodeIfPresent(String.self, forKey: .explanation) ?? ""
    }
}
