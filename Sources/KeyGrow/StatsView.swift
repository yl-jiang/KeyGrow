import Charts
import SwiftData
import SwiftUI
import KeyGrowCore

// MARK: - 统计总览

struct StatsView: View {
    @Query(sort: \PracticeSession.startedAt, order: .reverse) private var sessions: [PracticeSession]
    var onBackToPractice: () -> Void

    @State private var selectedDay: Date?
    @State private var selectedSession: PracticeSession?
    @State private var heatmapWeeks: Int = 52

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
                        heatmapSection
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
        .overlay {
            if let session = selectedSession {
                GeometryReader { geometry in
                    ZStack {
                        Button {
                            selectedSession = nil
                        } label: {
                            Color.black.opacity(0.12)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("关闭详情")
                        NavigationStack {
                            SessionDetailView(session: session)
                                .toolbar {
                                    ToolbarItem(placement: .cancellationAction) {
                                        Button("关闭") { selectedSession = nil }
                                            .keyboardShortcut(.cancelAction)
                                    }
                                }
                        }
                        .frame(
                            width: min(1080, geometry.size.width - 48),
                            height: min(700, geometry.size.height - 48)
                        )
                        .background(Theme.background)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
                        .contentShape(Rectangle())
                        .onTapGesture {}
                    }
                }
            }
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

    /// 本周周一 0 点，与热力图同一套周起始约定
    private var weekStart: Date {
        let calendar = Calendar.current
        let today = PracticeHeatmapView.dayStart(for: Date.now)
        let weekday = calendar.component(.weekday, from: today) // 1 = 周日
        let daysSinceMonday = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -daysSinceMonday, to: today) ?? today
    }

    private var overviewSection: some View {
        let totalElapsed = sessions.reduce(0) { $0 + $1.elapsedSeconds }
        let averageAccuracy = sessions.isEmpty ? 0 : sessions.reduce(0) { $0 + $1.accuracy } / Double(sessions.count)
        let weekSeconds = sessions.filter { $0.startedAt >= weekStart }.reduce(0) { $0 + $1.elapsedSeconds }
        let activeDays = Set(sessions.map { PracticeHeatmapView.dayStart(for: $0.startedAt) }).count
        let bestWPM = sessions.map(\.wpm).max() ?? 0
        let totalKeystrokes = sessions.reduce(0) { $0 + $1.totalKeystrokes }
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
                Spacer()
            }
            HStack(spacing: 0) {
                secondaryItem(title: "本周有效时长", value: formatDuration(weekSeconds))
                secondaryDivider()
                secondaryItem(title: "活跃天数", value: "\(activeDays) 天")
                secondaryDivider()
                secondaryItem(title: "最佳 WPM", value: String(format: "%.0f", bestWPM))
                secondaryDivider()
                secondaryItem(title: "累计击键", value: "\(totalKeystrokes)")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func secondaryItem(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(Theme.mono(15, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
                .monospacedDigit()
            Text(title)
                .font(.system(size: 11))
                .foregroundColor(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func secondaryDivider() -> some View {
        Rectangle()
            .fill(Theme.textSecondary.opacity(0.2))
            .frame(width: 1, height: 26)
            .padding(.horizontal, 12)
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
                let wpmValues = recentChronological.map { (session: $0, value: $0.wpm) }
                let accuracyValues = recentChronological.map { (session: $0, value: $0.accuracy * 100) }
                SessionTrendChart(title: "WPM", values: wpmValues, color: Theme.accent, unit: "WPM")
                SessionTrendChart(title: "准确率", values: accuracyValues, color: Theme.textPrimary, unit: "%")
            }
        }
    }

    private var heatmapSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("练习日历")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.textPrimary)
                Spacer()
                Picker("周数", selection: $heatmapWeeks) {
                    Text("12 周").tag(12)
                    Text("24 周").tag(24)
                    Text("52 周").tag(52)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 200)
            }
            // 大单元格会扩大日历滚动层；标题必须优先命中，避免周数选择被滚动层拦截。
            .zIndex(1)
            PracticeHeatmapView(
                entries: PracticeHeatmapView.makeEntries(from: sessions),
                weeks: heatmapWeeks,
                selectedDay: $selectedDay
            )
        }
        .onChange(of: heatmapWeeks) {
            guard let selectedDay else { return }
            if PracticeHeatmapView.dayStart(for: selectedDay) < PracticeHeatmapView.rangeStart(weeks: heatmapWeeks) {
                self.selectedDay = nil
            }
        }
    }

    private var filteredSessions: [PracticeSession] {
        guard let selectedDay else { return sessions }
        let day = PracticeHeatmapView.dayStart(for: selectedDay)
        return sessions.filter { PracticeHeatmapView.dayStart(for: $0.startedAt) == day }
    }

    private var sessionListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("场次记录")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.textPrimary)
                if let selectedDay {
                    Text("· \(selectedDay.formatted(date: .abbreviated, time: .omitted)) · \(filteredSessions.count) 场")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.textSecondary)
                }
                Spacer()
                if selectedDay != nil {
                    Button("全部记录") { selectedDay = nil }
                        .font(.system(size: 12))
                }
            }
            if filteredSessions.isEmpty {
                Text("该日期暂无练习记录")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            } else {
                if selectedDay != nil {
                    DailySessionStatsView(sessions: filteredSessions)
                }
                SessionCardsView(
                    sessions: filteredSessions,
                    showsDate: selectedDay == nil
                ) { session in
                    selectedSession = session
                }
            }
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

private struct SessionTrendChart: View {
    private struct Point: Identifiable {
        let number: Int
        let session: PracticeSession
        let value: Double
        var id: UUID { session.id }
    }

    let title: String
    let color: Color
    let unit: String
    private let points: [Point]
    @State private var hoveredPointID: Point.ID?

    init(
        title: String,
        values: [(session: PracticeSession, value: Double)],
        color: Color,
        unit: String
    ) {
        self.title = title
        self.color = color
        self.unit = unit
        points = values.enumerated().map {
            Point(number: $0.offset + 1, session: $0.element.session, value: $0.element.value)
        }
    }

    private var average: Double {
        points.reduce(0) { $0 + $1.value } / Double(points.count)
    }

    private var hoveredPoint: Point? {
        points.first { $0.id == hoveredPointID }
    }

    private var yDomain: ClosedRange<Double> {
        let values = points.map(\.value)
        let minimum = values.min() ?? 0
        let maximum = values.max() ?? 0
        let padding = maximum > minimum
            ? max((maximum - minimum) * 0.18, unit == "%" ? 0.5 : 1)
            : (unit == "%" ? 2 : max(maximum * 0.1, 1))
        let lower = max(0, minimum - padding)
        let upper = unit == "%" ? min(100, maximum + padding) : maximum + padding
        return lower...upper
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline)
                    .foregroundColor(Theme.textSecondary)
                Spacer()
                HStack(spacing: 18) {
                    summaryItem(name: "最近", value: points.last?.value ?? 0)
                    summaryItem(name: "平均", value: average)
                    summaryItem(name: "最高", value: points.map(\.value).max() ?? 0)
                }
            }
            Chart {
                ForEach(points) { point in
                    LineMark(
                        x: .value("场次", point.number),
                        y: .value(unit, point.value)
                    )
                    .interpolationMethod(.linear)
                    .lineStyle(StrokeStyle(lineWidth: 1.8))
                    .foregroundStyle(color)
                    PointMark(
                        x: .value("场次", point.number),
                        y: .value(unit, point.value)
                    )
                    .symbolSize(point.id == hoveredPointID ? 100 : 30)
                    .foregroundStyle(color)
                }
                RuleMark(y: .value("平均", average))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Theme.textSecondary)
                if let hoveredPoint {
                    RuleMark(x: .value("场次", hoveredPoint.number))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(Theme.textSecondary.opacity(0.45))
                }
            }
            .chartXScale(domain: 0.5...(Double(points.count) + 0.5))
            .chartYScale(domain: yDomain)
            .chartYAxisLabel(unit)
            .chartXAxisLabel("场次（由早到晚）")
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                    AxisValueLabel()
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Theme.textSecondary.opacity(0.25))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel()
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Theme.textSecondary.opacity(0.25))
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let plotFrame = proxy.plotFrame {
                        let plotOrigin = geometry[plotFrame].origin
                        ZStack {
                            Color.clear
                                .contentShape(Rectangle())
                                .onContinuousHover { phase in
                                    switch phase {
                                    case .active(let location):
                                        updateHover(at: location, proxy: proxy, plotOrigin: plotOrigin)
                                    case .ended:
                                        hoveredPointID = nil
                                    }
                                }
                            if let hoveredPoint,
                               let x = proxy.position(forX: hoveredPoint.number),
                               let y = proxy.position(forY: hoveredPoint.value) {
                                tooltip(for: hoveredPoint)
                                    .position(
                                        x: min(max(plotOrigin.x + x, 128), geometry.size.width - 128),
                                        y: min(max(plotOrigin.y + y - 76, 64), geometry.size.height - 64)
                                    )
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }
            }
            .frame(height: 150)
            .accessibilityLabel("最近 \(points.count) 场\(title)趋势，按场次由早到晚排列")
        }
    }

    private func updateHover(at location: CGPoint, proxy: ChartProxy, plotOrigin: CGPoint) {
        guard let xValue = proxy.value(atX: location.x - plotOrigin.x, as: Double.self),
              let point = points.first(where: { $0.number == Int(xValue.rounded()) }),
              let x = proxy.position(forX: point.number),
              let y = proxy.position(forY: point.value),
              hypot(location.x - plotOrigin.x - x, location.y - plotOrigin.y - y) <= 22 else {
            hoveredPointID = nil
            return
        }
        hoveredPointID = point.id
    }

    private func tooltip(for point: Point) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text("第 \(point.number) 场")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textPrimary)
                Spacer()
                Text(point.session.startedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 11))
                    .foregroundColor(Theme.textSecondary)
            }
            HStack(spacing: 20) {
                tooltipMetric("WPM", String(format: "%.0f", point.session.wpm))
                tooltipMetric("Raw", String(format: "%.0f", point.session.rawWPM))
                tooltipMetric("准确率", String(format: "%.1f%%", point.session.accuracy * 100))
            }
            Text(String(
                format: "有效 %.1f 秒 · 击键 %d · 错误 %d",
                point.session.elapsedSeconds,
                point.session.totalKeystrokes,
                point.session.errorKeystrokes
            ))
            .font(.system(size: 11))
            .foregroundColor(Theme.textSecondary)
        }
        .padding(12)
        .frame(width: 256)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(Theme.textSecondary.opacity(0.18), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.14), radius: 12, y: 5)
    }

    private func tooltipMetric(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.system(size: 10))
                .foregroundColor(Theme.textSecondary)
            Text(value)
                .font(Theme.mono(13, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
                .monospacedDigit()
        }
    }

    private func summaryItem(name: String, value: Double) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(name)
                .font(.caption)
                .foregroundColor(Theme.textSecondary)
            Text(String(format: unit == "%" ? "%.1f" : "%.0f", value))
                .font(Theme.mono(13, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
                .monospacedDigit()
        }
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
        let samples = (session.speedSamples ?? [])
            .sorted { $0.second < $1.second }
            .map { SecondSample(second: $0.second, rawWPM: $0.rawWPM, correctWPM: $0.correctWPM) }
        return Group {
            if !samples.isEmpty {
                SpeedChartView(samples: samples, finalWPM: session.wpm)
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
