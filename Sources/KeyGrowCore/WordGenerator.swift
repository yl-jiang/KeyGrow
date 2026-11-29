import Foundation

/// 词表内容选项。默认 `.plain` 保持全小写纯单词。
public struct WordOptions: Hashable, Sendable {
    /// 约 20-25% 的英文单词首字母大写
    public var allowCapitals: Bool
    /// 约 10% 的非目标单词替换为 0...999 的数字 token
    public var allowNumbers: Bool
    /// 约 20% 的英文单词添加常见标点或引号/括号装饰
    public var allowSymbols: Bool

    public init(allowCapitals: Bool = false, allowNumbers: Bool = false, allowSymbols: Bool = false) {
        self.allowCapitals = allowCapitals
        self.allowNumbers = allowNumbers
        self.allowSymbols = allowSymbols
    }

    public static let plain = WordOptions()
}

/// 真实英文常用词表（小写、仅字母），覆盖 a-z 全部字符。
public struct WordGenerator: Sendable {
    /// 等级对应的词长范围：短高频词 → 更长常见词。
    public static let levelRanges: [WordLevel: ClosedRange<Int>] = [
        .beginner: 2...4,
        .intermediate: 5...6,
        .advanced: 7...10,
    ]

    private static let symbolSuffixes: [Character] = [".", ",", "!", "?", ";", ":"]
    private static let wrapPairs: [(Character, Character)] = [("'", "'"), ("\"", "\""), ("(", ")")]
    private static let capitalRatio = 0.23
    private static let symbolRatio = 0.20
    private static let numberRatio = 0.10

    private static let allWords: [String] = [
        // 高频短词
        "of", "to", "in", "it", "is", "be", "as", "at", "so", "we", "he", "by", "or", "on", "do", "up", "an", "my", "no", "us", "am", "me", "go",
        "the", "and", "for", "are", "but", "not", "you", "all", "can", "had", "her", "was", "one", "our", "out", "has", "have", "what", "when", "your", "with", "this", "that", "from", "they", "them", "then", "than", "will", "each", "about", "would", "there", "their", "could", "other", "which", "time", "year", "work", "life", "home", "part", "over", "such", "make", "like", "know", "take", "into", "some", "see", "use", "find", "give", "tell", "ask", "need", "feel", "want", "back", "good", "much", "many", "long", "very", "well", "down", "only", "just", "new", "way", "day", "get", "man", "world", "school", "still", "great", "place", "young", "never", "under", "water", "people", "friend", "family", "house", "start", "again", "every", "between", "story", "money", "leave", "put", "mean", "same", "right", "help", "line", "show", "play", "move", "live", "believe", "hold", "bring", "happen", "must", "big", "small", "hand", "say", "too", "any", "thought", "come", "did", "three", "yes", "air", "also", "land", "animal", "point", "page", "letter", "mother", "answer", "found", "study", "learn",
        // 覆盖 q/x/z/j/k/v 等低频字符的常见词
        "quick", "queen", "quit", "quiz", "quite", "question", "box", "fox", "fix", "mix", "six", "zoo", "zip", "zero", "zone", "jump", "jam", "jet", "job", "join", "joy", "key", "keep", "kind", "king", "kid", "kick", "kiss", "very", "every", "love", "voice", "van", "vet",
        // 常见名词/动词，补充词频与长度分布
        "ship", "shop", "fish", "wish", "cat", "dog", "sun", "sky", "run", "fun", "top", "map", "pen", "red", "car", "bus", "egg", "ice", "owl", "rain", "snow", "wind", "tree", "leaf", "star", "moon", "night", "light", "book", "read", "write", "word", "list", "apple", "grape", "lemon", "mango", "peach", "table", "chair", "window", "door", "garden", "river", "mountain", "forest", "flower", "grass", "cloud", "storm", "summer", "winter", "spring", "morning", "evening", "hour", "minute", "second", "week", "month", "happy", "strong", "bright", "quiet", "simple", "open", "close", "build", "break", "think", "speak", "listen", "watch", "walk", "sleep", "drink", "eat", "cook", "clean", "wash", "drive", "ride", "swim", "dance", "sing", "count", "add", "subtract", "measure", "carry", "push", "pull", "throw", "catch", "sit", "stand", "smile", "laugh", "cry", "grow", "change", "follow", "remember", "forget", "wait", "stop", "turn", "fall", "rise", "dream", "hope", "plan", "try", "call", "send", "meet", "stay", "arrive", "return", "bottle", "market", "doctor", "teacher", "student", "driver", "farmer", "worker", "writer", "player", "member", "person", "child", "baby", "parent", "brother", "sister", "uncle", "aunt", "cousin",
        // 较长常见词（advanced 等级）
        "computer", "keyboard", "practice", "language", "sentence", "hospital", "interest", "tomorrow", "together", "children", "umbrella", "elephant", "butterfly", "chocolate", "adventure", "wonderful", "breakfast", "beautiful", "different", "important", "something", "sometimes", "anything", "everyone", "personal", "possible", "suddenly", "thousand", "yourself", "complete", "continue", "describe", "favorite", "friendly", "midnight", "rainbow", "sunshine", "teaspoon", "weekend"
    ]

    private let seed: UInt64

    public init(seed: UInt64) {
        self.seed = seed
    }

    /// 生成 count 个词。保证约 targetRatio 比例的词包含目标字符；
    /// 同一 seed + 同一参数结果完全一致。目标池不足时允许重复取词。
    /// 字母目标大小写不敏感；启用对应选项时才生成数字/符号内容。
    public func makeWords(
        count: Int,
        targetCharacters: [String],
        targetRatio: Double,
        level: WordLevel = .beginner,
        options: WordOptions = .plain
    ) -> [String] {
        guard count > 0 else { return [] }
        var rng = SplitMix64(seed: seed)
        let rawTargets = targetCharacters.map { $0.lowercased() }.flatMap { $0 }
        let letterTargets = Set(rawTargets.filter { $0.isASCII && $0.isLetter })
        let digitTargets = Set(rawTargets.filter { $0.isASCII && $0.isNumber })
        let symbolTargets = Set(rawTargets).subtracting(letterTargets).subtracting(digitTargets)

        let pool = Self.words(for: level)
        var targetPool: [String] = []
        if !letterTargets.isEmpty {
            targetPool = pool.filter { $0.contains { letterTargets.contains($0) } }
            if targetPool.isEmpty {
                targetPool = Self.allWords.filter { $0.contains { letterTargets.contains($0) } }
            }
        }
        if options.allowNumbers, !digitTargets.isEmpty {
            targetPool += Self.numberTokens(containingAnyOf: digitTargets)
        }
        if options.allowSymbols, !symbolTargets.isEmpty {
            let base = pool.isEmpty ? Self.allWords : pool
            for symbol in symbolTargets.sorted() {
                targetPool += base.prefix(24).map { Self.decorateWithSymbol($0, symbol) }
            }
        }
        if targetPool.isEmpty, !rawTargets.isEmpty {
            targetPool = Self.allWords.filter { $0.contains { rawTargets.contains($0) } }
        }
        let others = pool.filter { !$0.contains { letterTargets.contains($0) } }

        var targetCount = Int((Double(count) * targetRatio).rounded())
        if targetPool.isEmpty { targetCount = 0 }
        targetCount = max(0, min(count, targetCount))

        var words: [String] = []
        words.append(contentsOf: sample(targetPool, count: targetCount, rng: &rng))

        var othersSampled = sample(others, count: count - targetCount, rng: &rng)
        if options.allowNumbers {
            // 约 10% 的非目标词替换为独立数字 token；替换的数字不含目标数字，避免稀释目标比例
            let replacementCount = Int((Double(othersSampled.count) * Self.numberRatio).rounded())
            if replacementCount > 0 {
                let tokens = sample(
                    Self.numberTokens(containingAnyOf: [], excluding: digitTargets),
                    count: replacementCount,
                    rng: &rng
                )
                for index in 0..<min(replacementCount, othersSampled.count) where index < tokens.count {
                    othersSampled[index] = tokens[index]
                }
            }
        }
        words.append(contentsOf: othersSampled)

        if options.allowSymbols {
            // 约 20% 英文单词加标点/引号/括号；不会添加属于目标符号的装饰，避免稀释目标比例
            words = Self.decorate(words, rng: &rng, excluding: symbolTargets)
        }
        if options.allowCapitals {
            // 约 23% 英文单词首字母大写
            words = Self.capitalize(words, rng: &rng)
        }
        words.shuffle(using: &rng)
        return Array(words.prefix(count))
    }

    public static func words(for level: WordLevel) -> [String] {
        let range = levelRanges[level] ?? 2...4
        return allWords.filter { range.contains($0.count) }
    }

    /// 0...999 中含任一目标数字的 token（或不含任一排除数字），顺序确定。
    static func numberTokens(containingAnyOf digits: Set<Character>, excluding: Set<Character> = []) -> [String] {
        (0...999).map { String($0) }.filter { token in
            let tokenDigits = Set(token)
            if !digits.isEmpty { return !tokenDigits.isDisjoint(with: digits) }
            return tokenDigits.isDisjoint(with: excluding)
        }
    }

    /// 用指定符号装饰单词：引号/圆括号包裹，其余作后缀。
    static func decorateWithSymbol(_ word: String, _ symbol: Character) -> String {
        switch symbol {
        case "'", "\"": return "\(symbol)\(word)\(symbol)"
        case "(", ")": return "(\(word))"
        default: return word + String(symbol)
        }
    }

    /// 约 symbolRatio 的英文单词添加随机标点/引号/括号装饰；
    /// 已含目标符号的词（目标词）与 excluded 中的符号都不会被触碰，避免稀释目标比例。
    static func decorate(_ words: [String], rng: inout SplitMix64, excluding excluded: Set<Character>) -> [String] {
        words.map { word in
            guard let first = word.first, first.isLetter else { return word }
            guard !word.contains(where: { excluded.contains($0) }) else { return word }
            if Double(rng.next() % 1000) / 1000.0 >= symbolRatio { return word }
            if (rng.next() & 1) == 0, !wrapPairs.isEmpty {
                let pair = wrapPairs[Int(rng.next() % UInt64(wrapPairs.count))]
                guard !excluded.contains(pair.0), !excluded.contains(pair.1) else { return word }
                return "\(pair.0)\(word)\(pair.1)"
            }
            let symbol = symbolSuffixes[Int(rng.next() % UInt64(symbolSuffixes.count))]
            guard !excluded.contains(symbol) else { return word }
            return word + String(symbol)
        }
    }

    /// 约 capitalRatio 的英文单词首字母大写。
    static func capitalize(_ words: [String], rng: inout SplitMix64) -> [String] {
        words.map { word in
            guard let first = word.first, first.isLetter else { return word }
            if Double(rng.next() % 1000) / 1000.0 < capitalRatio {
                return first.uppercased() + String(word.dropFirst())
            }
            return word
        }
    }

    private func sample(_ items: [String], count: Int, rng: inout SplitMix64) -> [String] {
        guard !items.isEmpty, count > 0 else { return [] }
        var out: [String] = []
        var pool = items
        while out.count < count {
            if pool.isEmpty { pool = items }
            let index = Int(rng.next() % UInt64(pool.count))
            out.append(pool.remove(at: index))
        }
        return out
    }
}

/// 固定 seed 的确定性随机数发生器，保证 WordGenerator 可重复。
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
