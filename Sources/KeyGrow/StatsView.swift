import Charts
import SwiftData
import SwiftUI
import KeyGrowCore

// MARK: - 统计总览

struct StatsView: View {
    @Query(sort: \PracticeSession.startedAt, order: .reverse) private var sessions: [PracticeSession]
    var onBackToPractice: () -> Void

    /// 最近最多 20 场，按时间正序，用于趋势图
    private var recentChronological: [PracticeSession] {
        Array(sessions.prefix(20).reversed())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if sessions.isEmpty {
                    emptyState
                } else {
                    LazyVStack(alignment: .leading, spacing: 28) {
                        overviewSection
                        trendSection
                        sessionListSection
                    }
                    .padding(.horizontal, 32)
                    .padding(.vertical, 24)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle("统计")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 40))
                .foregroundColor(Theme.textSecondary)
            Text("完成第一场练习后，这里会显示趋势和场次记录")
                .foregroundColor(Theme.textSecondary)
            Button("去练习") { onBackToPractice() }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .foregroundColor(Theme.accentForeground)
        }
        .frame(maxWidth: .infinity, minHeight: 400)
    }

    private var overviewSection: some View {
        let totalElapsed = sessions.reduce(0) { $0 + $1.elapsedSeconds }
        let averageAccuracy = sessions.isEmpty ? 0 : sessions.reduce(0) { $0 + $1.accuracy } / Double(sessions.count)
        return VStack(alignment: .leading, spacing: 12) {
            Text("总览")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
            HStack(spacing: 32) {
                overviewItem(title: "累计场次", value: "\(sessions.count)")
                overviewItem(title: "总有效时长", value: formatDuration(totalElapsed))
                if let latest = sessions.first {
                    overviewItem(title: "最近 WPM", value: String(format: "%.0f", latest.wpm))
                }
                overviewItem(title: "平均准确率", value: String(format: "%.1f%%", averageAccuracy * 100))
            }
        }
    }

    private func overviewItem(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(Theme.mono(22, weight: .semibold))
                .foregroundColor(Theme.accent)
                .monospacedDigit()
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
        }
    }

    private var trendSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("最近趋势（最多 20 场）")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
            if !recentChronological.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("WPM")
                        .font(.subheadline)
                        .foregroundColor(Theme.textSecondary)
                    Chart(recentChronological, id: \.id) { session in
                        LineMark(
                            x: .value("时间", session.startedAt),
                            y: .value("WPM", session.wpm)
                        )
                        .interpolationMethod(.linear)
                        .foregroundStyle(Theme.accent)
                    }
                    .chartYAxisLabel("WPM")
                    .frame(height: 140)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("准确率")
                        .font(.subheadline)
                        .foregroundColor(Theme.textSecondary)
                    Chart(recentChronological, id: \.id) { session in
                        LineMark(
                            x: .value("时间", session.startedAt),
                            y: .value("准确率", session.accuracy * 100)
                        )
                        .interpolationMethod(.linear)
                        .foregroundStyle(Theme.textPrimary)
                    }
                    .chartYAxisLabel("%")
                    .frame(height: 140)
                }
            }
        }
    }

    private var sessionListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("场次记录")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
            LazyVStack(spacing: 8) {
                ForEach(sessions) { session in
                    NavigationLink(destination: SessionDetailView(session: session)) {
                        sessionRow(session)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func sessionRow(_ session: PracticeSession) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                    .foregroundColor(Theme.textPrimary)
                Spacer()
                Text(session.mode.title)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.accent)
                Text("\(Int(session.timeLimitSeconds)) 秒")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
            }
            HStack(spacing: 20) {
                statText("WPM", String(format: "%.0f", session.wpm))
                statText("Raw", String(format: "%.0f", session.rawWPM))
                statText("准确率", String(format: "%.1f%%", session.accuracy * 100))
                statText("稳定性", String(format: "%.0f", session.consistency))
            }
            Text("正确 \(session.correctCharacters) · 错误 \(session.errorKeystrokes) · 修正 \(session.correctedErrors)")
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    private func statText(_ title: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
            Text(value)
                .font(Theme.mono(13))
                .foregroundColor(Theme.textPrimary)
                .monospacedDigit()
        }
    }

    private func formatDuration(_ seconds: Double) -> String {
        if seconds < 90 {
            return String(format: "%.0f 秒", seconds.rounded())
        }
        if seconds >= 3600 {
            let hours = Int(seconds / 3600)
            let minutes = Int((seconds.truncatingRemainder(dividingBy: 3600)) / 60)
            return "\(hours) 小时 \(minutes) 分"
        }
        return String(format: "%.0f 分钟", (seconds / 60).rounded())
    }
}

// MARK: - 场次详情

struct SessionDetailView: View {
    let session: PracticeSession

    private var sortedKeyStats: [SessionKeyStat] {
        (session.keyStats ?? []).sorted {
            if $0.errors != $1.errors { return $0.errors > $1.errors }
            return $0.medianIntervalMilliseconds > $1.medianIntervalMilliseconds
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                metricsGrid
                infoSection
                speedChartSection
                keyStatsSection
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .navigationTitle(session.startedAt.formatted(date: .abbreviated, time: .shortened))
    }

    private var metricsGrid: some View {
        HStack(spacing: 32) {
            detailMetric("WPM", String(format: "%.0f", session.wpm), emphasized: true)
            detailMetric("Raw", String(format: "%.0f", session.rawWPM))
            detailMetric("准确率", String(format: "%.1f%%", session.accuracy * 100))
            detailMetric("稳定性", String(format: "%.0f", session.consistency))
        }
    }

    private func detailMetric(_ title: String, _ value: String, emphasized: Bool = false) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(Theme.mono(emphasized ? 34 : 22, weight: emphasized ? .bold : .medium))
                .foregroundColor(emphasized ? Theme.accent : Theme.textPrimary)
                .monospacedDigit()
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
        }
    }

    private var infoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            infoRow("开始时间", session.startedAt.formatted(date: .long, time: .standard))
            infoRow("有效时长", String(format: "%.1f 秒", session.elapsedSeconds))
            infoRow("结束原因", session.finishReasonTitle)
            infoRow("模式", "\(session.mode.title) · \(Int(session.timeLimitSeconds)) 秒")
            infoRow("正确 / 错误 / 修正", "\(session.correctCharacters) / \(session.errorKeystrokes) / \(session.correctedErrors)")
            infoRow("总击键 / 未修正", "\(session.totalKeystrokes) / \(session.remainingErrors)")
            if let plan = session.targetPlan, !plan.targetCharacters.isEmpty {
                infoRow(
                    "训练目标",
                    "\(plan.targetCharacters.map(Self.characterDisplayName).joined(separator: " ")) · 占比 \(Int(plan.targetRatio * 100))% · \(Self.levelTitle(plan.level))"
                )
            } else {
                infoRow("训练目标", "无（综合练习）")
            }
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.system(size: 13))
                .foregroundColor(Theme.textPrimary)
                .monospacedDigit()
            Spacer()
        }
    }

    private var speedChartSection: some View {
        let samples = (session.speedSamples ?? []).sorted { $0.second < $1.second }
        return Group {
            if !samples.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("逐秒速度")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Theme.textPrimary)
                    Chart {
                        ForEach(samples, id: \.second) { sample in
                            LineMark(
                                x: .value("秒", sample.second),
                                y: .value("WPM", sample.rawWPM),
                                series: .value("系列", "Raw")
                            )
                            .interpolationMethod(.linear)
                            .foregroundStyle(Theme.textSecondary)
                            LineMark(
                                x: .value("秒", sample.second),
                                y: .value("WPM", sample.correctWPM),
                                series: .value("系列", "正确")
                            )
                            .interpolationMethod(.linear)
                            .foregroundStyle(Theme.accent)
                        }
                    }
                    .chartYAxisLabel("WPM")
                    .chartXAxisLabel("秒")
                    .frame(height: 180)
                }
            }
        }
    }

    private var keyStatsSection: some View {
        Group {
            if !sortedKeyStats.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("逐键统计")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Theme.textPrimary)
                    LazyVStack(spacing: 4) {
                        ForEach(sortedKeyStats, id: \.character) { stat in
                            NavigationLink(destination: CharacterHistoryView(character: stat.character)) {
                                keyStatRow(stat)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func keyStatRow(_ stat: SessionKeyStat) -> some View {
        HStack(spacing: 20) {
            Text(Self.characterDisplayName(stat.character))
                .font(Theme.mono(18, weight: .semibold))
                .foregroundColor(stat.errors > 0 ? Theme.error : Theme.textPrimary)
                .frame(width: 44, alignment: .center)
            Group {
                statText("尝试", "\(stat.attempts)")
                statText("错误", "\(stat.errors)")
                statText("修正", "\(stat.correctedErrors)")
                statText("准确率", stat.attempts > 0
                    ? String(format: "%.1f%%", (1 - Double(stat.errors) / Double(stat.attempts)) * 100)
                    : "—")
                statText("间隔", stat.medianIntervalMilliseconds > 0
                    ? String(format: "%.0f ms", stat.medianIntervalMilliseconds)
                    : "—")
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    private func statText(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11))
                .foregroundColor(Theme.textSecondary)
            Text(value)
                .font(Theme.mono(13))
                .foregroundColor(Theme.textPrimary)
                .monospacedDigit()
        }
    }

    static func characterDisplayName(_ character: String) -> String {
        if character == " " { return "空格" }
        if character.isEmpty { return "—" }
        return character
    }

    static func levelTitle(_ level: WordLevel) -> String {
        switch level {
        case .beginner: return "入门"
        case .intermediate: return "进阶"
        case .advanced: return "高级"
        }
    }
}

// MARK: - 字符跨场历史

struct CharacterHistoryView: View {
    let character: String
    @Query(sort: \PracticeSession.startedAt, order: .forward) private var sessions: [PracticeSession]

    /// 所有场次中该字符的逐键记录，按时间正序
    private var records: [(session: PracticeSession, stat: SessionKeyStat)] {
        sessions.flatMap { session in
            (session.keyStats ?? [])
                .filter { $0.character == character }
                .map { (session, $0) }
        }
    }

    private var totalAttempts: Int { records.reduce(0) { $0 + $1.stat.attempts } }
    private var totalErrors: Int { records.reduce(0) { $0 + $1.stat.errors } }
    private var totalCorrected: Int { records.reduce(0) { $0 + $1.stat.correctedErrors } }

    var body: some View {
        ScrollView {
            if records.isEmpty {
                Text("该字符暂无任何练习记录")
                    .foregroundColor(Theme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 300)
            } else {
                LazyVStack(alignment: .leading, spacing: 24) {
                    totalsSection
                    accuracyTrendSection
                    intervalTrendSection
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .navigationTitle("字符 \(SessionDetailView.characterDisplayName(character))")
    }

    private var totalsSection: some View {
        HStack(spacing: 32) {
            totalItem("总尝试", "\(totalAttempts)")
            totalItem("总错误", "\(totalErrors)")
            totalItem("总修正", "\(totalCorrected)")
        }
    }

    private func totalItem(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(Theme.mono(24, weight: .semibold))
                .foregroundColor(Theme.accent)
                .monospacedDigit()
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
        }
    }

    private var accuracyTrendSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("准确率趋势")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
            Chart(records, id: \.session.id) { record in
                LineMark(
                    x: .value("时间", record.session.startedAt),
                    y: .value("准确率", record.stat.attempts > 0
                        ? (1 - Double(record.stat.errors) / Double(record.stat.attempts)) * 100
                        : 0)
                )
                .interpolationMethod(.linear)
                .foregroundStyle(Theme.accent)
            }
            .chartYAxisLabel("%")
            .frame(height: 150)
        }
    }

    private var intervalTrendSection: some View {
        let intervalRecords = records.filter { $0.stat.medianIntervalMilliseconds > 0 }
        return Group {
            if !intervalRecords.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("击键间隔趋势")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Theme.textPrimary)
                    Chart(intervalRecords, id: \.session.id) { record in
                        LineMark(
                            x: .value("时间", record.session.startedAt),
                            y: .value("间隔", record.stat.medianIntervalMilliseconds)
                        )
                        .interpolationMethod(.linear)
                        .foregroundStyle(Theme.textPrimary)
                    }
                    .chartYAxisLabel("ms")
                    .frame(height: 150)
                }
            }
        }
    }
}
