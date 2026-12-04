import Foundation

/// 一次 LLM 练习文本生成的完整提示词与生成参数。
public struct LLMPrompt: Hashable, Sendable {
    public var systemPrompt: String
    public var userPrompt: String
    public var maxTokens: Int

    public init(systemPrompt: String, userPrompt: String, maxTokens: Int) {
        self.systemPrompt = systemPrompt
        self.userPrompt = userPrompt
        self.maxTokens = maxTokens
    }
}

/// 根据最近练习表现与训练计划构造 LLM 提示词；长度规则与目标字符过滤被解析校验共用。
public struct LLMPracticePromptBuilder: Sendable {
    public static let sessionWindow = TrainingPlanner.sessionWindow
    public static let halfLifeSessions = TrainingPlanner.halfLifeSessions
    /// 60 秒场次的目标词数；更长时长按每分钟等比增加
    public static let wordsPerMinute = 160.0
    public static let minimumWords = 120

    public init() {}

    /// 提示词目标词数与解析长度校验共用的基准。
    public static func targetWordCount(duration: Int) -> Int {
        max(minimumWords, Int((Double(duration) * wordsPerMinute / 60).rounded()))
    }

    /// 与 WordGenerator 一致的目标字符过滤：字母总是启用，数字/符号随选项开关；字母归一小写并去重。
    static func enabledTargetCharacters(_ targets: [String], options: WordOptions) -> [String] {
        var seen = Set<Character>()
        var result: [String] = []
        for character in targets.flatMap({ $0 }) where character.isASCII {
            let normalized = character.isLetter ? Character(String(character).lowercased()) : character
            if normalized.isNumber, !options.allowNumbers { continue }
            if !normalized.isLetter, !normalized.isNumber, !options.allowSymbols { continue }
            if seen.insert(normalized).inserted {
                result.append(String(normalized))
            }
        }
        return result
    }

    public func makePrompt(
        currentResult: SessionResult?,
        recentSessions: [SessionSnapshot],
        plan: TrainingPlan?,
        duration: Int,
        options: WordOptions
    ) -> LLMPrompt {
        let sessions = Array(recentSessions.suffix(Self.sessionWindow))
        let targetWords = Self.targetWordCount(duration: duration)
        let targets = Self.enabledTargetCharacters(plan?.targetCharacters ?? [], options: options)

        var system = """
        You are a writing assistant that creates English passages for touch-typing practice. \
        Write a single coherent, grammatically correct, naturally flowing English passage — never a collection of random or misspelled words. \
        Respond with exactly one JSON object of the form {"practice_text":"..."} and nothing else: no Markdown, no code fences, no commentary. \
        Use only plain ASCII keyboard characters; never use smart quotes, em dashes, or any non-ASCII characters.
        """
        var rules: [String] = []
        if !options.allowCapitals {
            rules.append("Write everything in lowercase, including the first letter of every sentence.")
        }
        if !options.allowNumbers {
            rules.append("Do not use any digits.")
        }
        if !options.allowSymbols {
            rules.append("Do not use any punctuation or symbols; produce coherent grammatical text with words separated by single spaces only.")
        }
        if !rules.isEmpty {
            system += "\n" + rules.joined(separator: " ")
        }

        var lines: [String] = []
        lines.append("Write an English typing-practice passage of about \(targetWords) words (at least \(Self.minimumWords) words) for a \(duration)-second session.")
        lines.append("Character options: capitals \(options.allowCapitals ? "on" : "off"), numbers \(options.allowNumbers ? "on" : "off"), symbols \(options.allowSymbols ? "on" : "off").")

        var weightedWPM = 0.0, weightedRaw = 0.0, weightedAccuracy = 0.0, weightedConsistency = 0.0, metricWeight = 0.0
        var weightedAttempts = 0.0, weightedErrors = 0.0
        for (index, session) in sessions.enumerated() {
            // 与 TrainingPlanner 相同：最新场次 age 为 0，每向前 10 场权重减半
            let age = Double(sessions.count - index - 1)
            let weight = pow(0.5, age / Self.halfLifeSessions)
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

        if let currentResult {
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
        }

        var historyAttempts: [String: Int] = [:]
        var historyErrors: [String: Int] = [:]
        var historyCorrected: [String: Int] = [:]
        var historyIntervals: [String: [Duration]] = [:]
        for session in sessions {
            for stat in session.keyStats where stat.attempts > 0 {
                let key = TrainingPlanner.normalizedKey(stat.character)
                historyAttempts[key, default: 0] += stat.attempts
                historyErrors[key, default: 0] += stat.errors
                historyCorrected[key, default: 0] += stat.correctedErrors
                if let median = stat.medianInterval {
                    historyIntervals[key, default: []].append(median)
                }
            }
        }
        let weakHistory = historyAttempts.keys
            .filter { (historyErrors[$0] ?? 0) > 0 }
            .sorted { Double(historyErrors[$0] ?? 0) / Double(historyAttempts[$0] ?? 1) > Double(historyErrors[$1] ?? 0) / Double(historyAttempts[$1] ?? 1) }
            .prefix(5)
        if !weakHistory.isEmpty {
            let described = weakHistory.map { key -> String in
                var text = "'\(key)' attempts \(historyAttempts[key] ?? 0), errors \(historyErrors[key] ?? 0), corrected \(historyCorrected[key] ?? 0)"
                if let median = Self.median(historyIntervals[key] ?? []) {
                    text += String(format: ", median interval %.0f ms", Self.seconds(median) * 1000)
                }
                return text
            }
            lines.append("Weak keys across recent history: " + described.joined(separator: "; ") + ".")
        }

        if let plan {
            let streaks = plan.streaks.sorted { $0.key < $1.key }.map { "'\($0.key)': \($0.value)" }.joined(separator: ", ")
            lines.append("Training plan: level \(String(describing: plan.level)), target characters: \(targets.isEmpty ? "none" : targets.joined(separator: " ")), target-word ratio \(Int((plan.targetRatio * 100).rounded()))%, streaks [\(streaks)], rationale: \(plan.explanation)")
        }
        if !targets.isEmpty {
            lines.append("Weave the target characters (\(targets.joined(separator: " "))) naturally into the passage; the target-word ratio is only a guideline — never force awkward repetitions.")
        }
        lines.append("Return only the JSON object.")

        return LLMPrompt(
            systemPrompt: system,
            userPrompt: lines.joined(separator: "\n"),
            maxTokens: targetWords * 2 + 200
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

    private static func median(_ values: [Duration]) -> Duration? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let n = sorted.count
        if n % 2 == 1 { return sorted[n / 2] }
        return (sorted[n / 2 - 1] + sorted[n / 2]) / 2
    }
}

/// 模型响应校验失败时向用户展示的中文错误。
public enum LLMPracticeTextError: LocalizedError {
    case emptyResponse
    case invalidJSON
    case nonPrintableCharacter(String)
    case disallowedCapital
    case disallowedDigit
    case disallowedSymbol
    case unexpectedLength(actual: Int, expected: ClosedRange<Int>)
    case missingTargetCharacters([String])

    public var errorDescription: String? {
        switch self {
        case .emptyResponse:
            return "模型返回内容为空。"
        case .invalidJSON:
            return "模型返回格式不正确，需要 JSON 对象 {\"practice_text\":\"...\"}。"
        case .nonPrintableCharacter(let character):
            return "模型返回包含不支持的非 ASCII 字符「\(character)」。"
        case .disallowedCapital:
            return "当前设置未开启大写字母，但模型返回包含大写。"
        case .disallowedDigit:
            return "当前设置未开启数字，但模型返回包含数字。"
        case .disallowedSymbol:
            return "当前设置未开启标点符号，但模型返回包含符号。"
        case .unexpectedLength(let actual, let expected):
            return "模型返回长度不合适（\(actual) 词，要求 \(expected.lowerBound)–\(expected.upperBound) 词）。"
        case .missingTargetCharacters(let missing):
            return "模型返回缺少目标字符：\(missing.joined(separator: " "))。"
        }
    }
}

/// 严格解析并校验模型返回的练习文本；只接受 JSON，不改写模型文章。
public enum LLMPracticeTextParser {
    /// 长度校验在 0.75x–1.4x 之外的词数容差
    static let lengthTolerance = 8

    public static func parse(_ content: String, duration: Int, options: WordOptions, targetCharacters: [String]) throws -> String {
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
        guard !payload.isEmpty else { throw LLMPracticeTextError.emptyResponse }

        struct Payload: Decodable {
            var practice_text: String
        }
        guard let data = payload.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(Payload.self, from: data) else {
            throw LLMPracticeTextError.invalidJSON
        }

        let text = decoded.practice_text
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        guard !text.isEmpty else { throw LLMPracticeTextError.emptyResponse }

        for scalar in text.unicodeScalars {
            guard scalar.isASCII, scalar.value >= 0x20, scalar.value <= 0x7E else {
                throw LLMPracticeTextError.nonPrintableCharacter(String(scalar))
            }
        }
        if !options.allowCapitals, text.contains(where: \.isUppercase) {
            throw LLMPracticeTextError.disallowedCapital
        }
        if !options.allowNumbers, text.contains(where: \.isNumber) {
            throw LLMPracticeTextError.disallowedDigit
        }
        if !options.allowSymbols, text.contains(where: { !$0.isLetter && !$0.isNumber && $0 != " " }) {
            throw LLMPracticeTextError.disallowedSymbol
        }

        let wordCount = text.split(separator: " ").count
        let target = LLMPracticePromptBuilder.targetWordCount(duration: duration)
        let lower = max(1, Int((Double(target) * 0.75).rounded(.down)) - lengthTolerance)
        let upper = Int((Double(target) * 1.4).rounded(.up)) + lengthTolerance
        guard (lower...upper).contains(wordCount) else {
            throw LLMPracticeTextError.unexpectedLength(actual: wordCount, expected: lower...upper)
        }

        let enabled = LLMPracticePromptBuilder.enabledTargetCharacters(targetCharacters, options: options)
        let lowered = text.lowercased()
        let missing = enabled.filter { target in
            guard let character = target.first else { return false }
            return character.isLetter ? !lowered.contains(character) : !text.contains(character)
        }
        guard missing.isEmpty else { throw LLMPracticeTextError.missingTargetCharacters(missing) }
        return text
    }
}
