import Foundation

/// 一场练习结算后由 LLM 生成的训练建议。
public struct SessionCoaching: Hashable, Sendable, Decodable {
    public var summary: String
    public var strength: String
    public var suggestions: [String]
    public var nextFocus: String

    public init(summary: String, strength: String, suggestions: [String], nextFocus: String) {
        self.summary = summary
        self.strength = strength
        self.suggestions = suggestions
        self.nextFocus = nextFocus
    }

    private enum CodingKeys: String, CodingKey {
        case summary, strength, suggestions
        case nextFocus = "next_focus"
    }
}

/// 根据当前结算、近期历史与下一场训练计划构造教练建议的 LLM 提示词；只提供指标数据，不包含练习正文或原始击键流。
public struct LLMCoachingPromptBuilder: Sendable {
    public static let maxTokens = 700

    public init() {}

    public func makePrompt(currentResult: SessionResult, recentSessions: [SessionSnapshot], nextPlan: TrainingPlan?) -> LLMPrompt {
        let sessions = Array(recentSessions.suffix(LLMPracticePromptBuilder.sessionWindow))
        let halfLife = LLMPracticePromptBuilder.halfLifeSessions

        let system = """
        You are an experienced touch-typing coach reviewing a student's latest practice session. \
        Summarize the session honestly, name one genuine strength grounded in the numbers, give 1-3 concrete and actionable suggestions, \
        and state the single focus for the next session. \
        Base every statement strictly on the provided metrics — never invent numbers, and never pass off generic typing tips as advice. \
        Where the data supports it, address: the gap between WPM and raw WPM, accuracy, consistency, corrections, error-prone characters, \
        keystroke intervals, and the recent trend. \
        If the data is insufficient to judge something, say so honestly instead of guessing. \
        Respond with exactly one JSON object of the form {"summary":"...","strength":"...","suggestions":["...","..."],"next_focus":"..."} \
        and nothing else: no Markdown, no code fences, no explanation, no chain-of-thought. \
        Write every JSON string value in Simplified Chinese.
        """

        var lines: [String] = []
        let m = currentResult.metrics
        lines.append(String(
            format: "Current session: WPM %.1f, raw WPM %.1f, accuracy %.1f%%, consistency %.1f, elapsed %.1f s, correct characters %d, total keystrokes %d, error keystrokes %d, corrections %d, remaining errors %d.",
            m.wpm, m.rawWPM, m.accuracy * 100, m.consistency, Self.seconds(m.elapsed), m.correctCharacters, m.totalKeystrokes, m.errorKeystrokes, m.correctedErrors, m.remainingErrors
        ))
        let weakNow = currentResult.keyStats.filter { $0.errors > 0 }.sorted {
            Double($0.errors) / Double(max(1, $0.attempts)) > Double($1.errors) / Double(max(1, $1.attempts))
        }.prefix(5)
        if !weakNow.isEmpty {
            lines.append("Weak keys in the current session: " + weakNow.map(Self.describe).joined(separator: "; ") + ".")
        }

        var weightedWPM = 0.0, weightedRaw = 0.0, weightedAccuracy = 0.0, weightedConsistency = 0.0, metricWeight = 0.0
        var weightedAttempts = 0.0, weightedErrors = 0.0
        for (index, session) in sessions.enumerated() {
            // 与 TrainingPlanner 相同：最新场次 age 为 0，每向前 10 场权重减半
            let age = Double(sessions.count - index - 1)
            let weight = pow(0.5, age / halfLife)
            if let metrics = session.metrics {
                weightedWPM += weight * metrics.wpm
                weightedRaw += weight * metrics.rawWPM
                weightedAccuracy += weight * metrics.accuracy
                weightedConsistency += weight * metrics.consistency
                metricWeight += weight
            }
            for stat in session.keyStats {
                weightedAttempts += weight * Double(stat.attempts)
                weightedErrors += weight * Double(stat.errors)
            }
        }
        if metricWeight > 0 {
            lines.append(String(
                format: "Weighted typing history (last %d sessions, 10-session half-life): WPM %.1f, raw WPM %.1f, accuracy %.1f%%, consistency %.1f.",
                sessions.count, weightedWPM / metricWeight, weightedRaw / metricWeight,
                weightedAccuracy / metricWeight * 100, weightedConsistency / metricWeight
            ))
        }
        if weightedAttempts > 0 {
            let accuracy = 1 - weightedErrors / weightedAttempts
            lines.append(String(format: "Weighted historical keystroke accuracy: %.1f%%.", accuracy * 100))
        }

        let trend = sessions.suffix(8).compactMap(\.metrics)
        if !trend.isEmpty {
            let entries = trend.map {
                String(format: "WPM %.0f / raw %.0f / acc %.0f%% / consistency %.0f", $0.wpm, $0.rawWPM, $0.accuracy * 100, $0.consistency)
            }
            lines.append("Recent session trend (oldest to newest): " + entries.joined(separator: "; ") + ".")
        }

        if let nextPlan {
            let targets = nextPlan.targetCharacters
            let streaks = nextPlan.streaks.sorted { $0.key < $1.key }.map { "'\($0.key)': \($0.value)" }.joined(separator: ", ")
            lines.append("Planned next session: level \(String(describing: nextPlan.level)), target characters: \(targets.isEmpty ? "none" : targets.joined(separator: " ")), target-word ratio \(Int((nextPlan.targetRatio * 100).rounded()))%, streaks [\(streaks)], rationale: \(nextPlan.explanation)")
        }
        lines.append("Return only the JSON object.")

        return LLMPrompt(
            systemPrompt: system,
            userPrompt: lines.joined(separator: "\n"),
            maxTokens: Self.maxTokens
        )
    }

    private static func describe(_ stat: KeyStatSummary) -> String {
        var text = "'\(stat.character)' attempts \(stat.attempts), errors \(stat.errors), corrected \(stat.correctedErrors)"
        if let median = stat.medianInterval {
            text += String(format: ", median interval %.0f ms", seconds(median) * 1000)
        }
        return text
    }

    private static func seconds(_ duration: Duration) -> Double {
        let c = duration.components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }
}

/// 模型建议响应校验失败时向用户展示的中文错误。
public enum LLMCoachingError: LocalizedError {
    case invalidJSON
    case emptyField(String)

    public var errorDescription: String? {
        switch self {
        case .invalidJSON:
            return "模型返回格式不正确，需要 JSON 对象 {\"summary\":\"...\",\"strength\":\"...\",\"suggestions\":[...],\"next_focus\":\"...\"}。"
        case .emptyField(let field):
            return "模型返回的\(field)为空。"
        }
    }
}

/// 严格解析并校验模型返回的训练建议；只接受 JSON，不改写建议内容。
public enum LLMCoachingParser {
    public static func parse(_ content: String) throws -> SessionCoaching {
        var payload = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if payload.hasPrefix("```") {
            if let newline = payload.firstIndex(of: "\n") {
                payload = String(payload[payload.index(after: newline)...])
            }
            if payload.hasSuffix("```") {
                payload = String(payload.dropLast(3))
            }
            payload = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let data = payload.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(SessionCoaching.self, from: data) else {
            throw LLMCoachingError.invalidJSON
        }

        let summary = try normalized(decoded.summary, field: "总结")
        let strength = try normalized(decoded.strength, field: "优点")
        let nextFocus = try normalized(decoded.nextFocus, field: "下一场重点")
        let suggestions = try decoded.suggestions.map { try normalized($0, field: "建议") }
        return SessionCoaching(summary: summary, strength: strength, suggestions: suggestions, nextFocus: nextFocus)
    }

    private static func normalized(_ text: String, field: String) throws -> String {
        let collapsed = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !collapsed.isEmpty else { throw LLMCoachingError.emptyField(field) }
        return collapsed
    }
}
