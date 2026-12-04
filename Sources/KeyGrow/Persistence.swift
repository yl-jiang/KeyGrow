import Foundation
import SwiftData
import KeyGrowCore

enum PracticeMode: String, Codable, CaseIterable, Sendable {
    case smart
    case free
    var title: String { self == .smart ? "智能练习" : "自由练习" }
}

@Model
final class PracticeSession {
    @Attribute(.unique) var id: UUID
    var startedAt: Date
    var modeRaw: String
    var timeLimitSeconds: Double
    var finishReasonRaw: String
    var wpm: Double
    var rawWPM: Double
    var accuracy: Double
    var consistency: Double
    var correctCharacters: Int
    var totalKeystrokes: Int
    var errorKeystrokes: Int
    var correctedErrors: Int
    var remainingErrors: Int
    var elapsedSeconds: Double
    /// 本场使用的训练计划（JSON 编码的 TrainingPlan），自由练习为 nil
    var targetData: Data?

    @Relationship(deleteRule: .cascade) var keyStats: [SessionKeyStat]?
    @Relationship(deleteRule: .cascade) var speedSamples: [SpeedSample]?

    init(
        id: UUID = UUID(),
        startedAt: Date,
        mode: PracticeMode,
        timeLimit: Duration,
        result: SessionResult,
        targetData: Data?
    ) {
        self.id = id
        self.startedAt = startedAt
        self.modeRaw = mode.rawValue
        self.timeLimitSeconds = Self.seconds(timeLimit)
        self.finishReasonRaw = result.reason.rawValue
        self.wpm = result.metrics.wpm
        self.rawWPM = result.metrics.rawWPM
        self.accuracy = result.metrics.accuracy
        self.consistency = result.metrics.consistency
        self.correctCharacters = result.metrics.correctCharacters
        self.totalKeystrokes = result.metrics.totalKeystrokes
        self.errorKeystrokes = result.metrics.errorKeystrokes
        self.correctedErrors = result.metrics.correctedErrors
        self.remainingErrors = result.metrics.remainingErrors
        self.elapsedSeconds = Self.seconds(result.metrics.elapsed)
        self.targetData = targetData
    }

    static func seconds(_ duration: Duration) -> Double {
        let c = duration.components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }
}

@Model
final class SessionKeyStat {
    var character: String
    var attempts: Int
    var errors: Int
    var correctedErrors: Int
    var medianIntervalMilliseconds: Double
    var session: PracticeSession?

    init(stat: KeyStatSummary) {
        self.character = stat.character
        self.attempts = stat.attempts
        self.errors = stat.errors
        self.correctedErrors = stat.correctedErrors
        if let interval = stat.medianInterval {
            let c = interval.components
            self.medianIntervalMilliseconds = (Double(c.seconds) * 1000) + Double(c.attoseconds) / 1e15
        } else {
            self.medianIntervalMilliseconds = 0
        }
    }

    var keyStatSummary: KeyStatSummary {
        KeyStatSummary(
            character: character,
            attempts: attempts,
            errors: errors,
            correctedErrors: correctedErrors,
            medianInterval: medianIntervalMilliseconds > 0 ? .milliseconds(Int(medianIntervalMilliseconds.rounded())) : nil
        )
    }
}

@Model
final class SpeedSample {
    var second: Int
    var rawWPM: Double
    var correctWPM: Double
    var session: PracticeSession?

    init(sample: SecondSample) {
        self.second = sample.second
        self.rawWPM = sample.rawWPM
        self.correctWPM = sample.correctWPM
    }
}

struct StoreError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

extension PracticeSession {
    var mode: PracticeMode { PracticeMode(rawValue: modeRaw) ?? .free }
    var finishReason: FinishReason { FinishReason(rawValue: finishReasonRaw) ?? .manual }

    var finishReasonTitle: String {
        switch finishReason {
        case .completed: return "完成"
        case .timeout: return "超时"
        case .manual: return "手动结束"
        }
    }

    var targetPlan: TrainingPlan? {
        guard let targetData else { return nil }
        return try? JSONDecoder().decode(TrainingPlan.self, from: targetData)
    }
}

/// SwiftData 持久化与训练计划派生。自适应从最近 50 场按 10 场半衰期派生，不维护重复的全局进度表。
@MainActor
final class SessionStore: ObservableObject {
    private var context: ModelContext?
    @Published private(set) var latestPlan: TrainingPlan?

    func attach(_ context: ModelContext) {
        if self.context == nil {
            self.context = context
            // 重启后恢复最近智能计划，保证弱键 streak 延续
            latestPlan = loadLatestPlan()
        }
    }

    /// 保存一场结算结果并派生下一轮计划。自由练习也进入历史分析，但不会清空既有智能 streak。
    /// - Parameter plan: 本场实际使用的计划（自由练习为 nil）。
    func save(
        result: SessionResult,
        plan: TrainingPlan?,
        mode: PracticeMode,
        timeLimit: Duration,
        startedAt: Date
    ) throws {
        guard let context else { throw StoreError(message: "数据存储尚未就绪") }
        let targetData: Data?
        if let plan {
            targetData = try JSONEncoder().encode(plan)
        } else {
            targetData = nil
        }
        let session = PracticeSession(
            startedAt: startedAt,
            mode: mode,
            timeLimit: timeLimit,
            result: result,
            targetData: targetData
        )
        session.keyStats = result.keyStats.map { SessionKeyStat(stat: $0) }
        session.speedSamples = result.samples.map { SpeedSample(sample: $0) }
        context.insert(session)
        try context.save()
        // previous 必须是"上一场实际计划"：智能场用本场 plan，自由场用最近智能计划
        let previous = mode == .smart ? (plan ?? latestPlan) : latestPlan
        latestPlan = TrainingPlanner().makePlan(recent: try recentSnapshots(limit: TrainingPlanner.sessionWindow), previous: previous)
    }

    /// 最近 limit 场（按时间升序，供权重计算：最旧 → 最新）。
    /// 调用方用于计划派生时必须感知失败，不能静默当空历史。
    func recentSnapshots(limit: Int = 5) throws -> [SessionSnapshot] {
        guard let context else { throw StoreError(message: "数据存储尚未就绪") }
        var descriptor = FetchDescriptor<PracticeSession>(
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        let sessions = try context.fetch(descriptor)
        return sessions.reversed().map { session in
            SessionSnapshot(
                startedAt: session.startedAt,
                keyStats: (session.keyStats ?? []).map { $0.keyStatSummary },
                metrics: TypingMetrics(
                    wpm: session.wpm,
                    rawWPM: session.rawWPM,
                    accuracy: session.accuracy,
                    consistency: session.consistency,
                    correctCharacters: session.correctCharacters,
                    remainingErrors: session.remainingErrors,
                    correctedErrors: session.correctedErrors,
                    totalKeystrokes: session.totalKeystrokes,
                    errorKeystrokes: session.errorKeystrokes,
                    elapsed: .seconds(session.elapsedSeconds)
                )
            )
        }
    }

    /// 最近一次智能练习使用的计划，作为重启后的 streak 延续依据。
    func loadLatestPlan() -> TrainingPlan? {
        guard let context else { return nil }
        let smartMode = PracticeMode.smart.rawValue
        var descriptor = FetchDescriptor<PracticeSession>(
            predicate: #Predicate { $0.modeRaw == smartMode },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        guard let session = try? context.fetch(descriptor).first,
              let data = session.targetData else { return nil }
        return try? JSONDecoder().decode(TrainingPlan.self, from: data)
    }

    func clearAll() throws {
        guard let context else { throw StoreError(message: "数据存储尚未就绪") }
        try context.delete(model: PracticeSession.self)
        try context.save()
        latestPlan = nil
    }
}
