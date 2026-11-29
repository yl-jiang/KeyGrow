import Charts
import SwiftUI

struct DailySessionStatsView: View {
    let sessions: [PracticeSession]

    private var chronological: [PracticeSession] {
        sessions.sorted { $0.startedAt < $1.startedAt }
    }

    private var averageWPM: Double {
        sessions.reduce(0) { $0 + $1.wpm } / Double(sessions.count)
    }

    private var averageAccuracy: Double {
        let keystrokes = sessions.reduce(0) { $0 + $1.totalKeystrokes }
        guard keystrokes > 0 else {
            return sessions.reduce(0) { $0 + $1.accuracy } / Double(sessions.count)
        }
        return sessions.reduce(0) { $0 + $1.accuracy * Double($1.totalKeystrokes) } / Double(keystrokes)
    }

    private var keyErrors: [CharacterErrorSummary] {
        var grouped: [String: (errors: Int, attempts: Int)] = [:]
        for stat in sessions.flatMap({ $0.keyStats ?? [] }) {
            let current = grouped[stat.character] ?? (0, 0)
            grouped[stat.character] = (current.errors + stat.errors, current.attempts + stat.attempts)
        }
        return grouped.compactMap { character, value in
            value.errors > 0 ? CharacterErrorSummary(character: character, errors: value.errors, attempts: value.attempts) : nil
        }
        .sorted {
            if $0.errors != $1.errors { return $0.errors > $1.errors }
            return $0.character < $1.character
        }
        .prefix(6)
        .map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                summaryItem("平均 WPM", String(format: "%.0f", averageWPM), emphasized: true)
                summaryItem("最佳 WPM", String(format: "%.0f", sessions.map(\.wpm).max() ?? 0))
                summaryItem("平均准确率", String(format: "%.1f%%", averageAccuracy * 100))
                summaryItem("有效时长", formatDuration(sessions.reduce(0) { $0 + $1.elapsedSeconds }))
            }
            divider
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 24) {
                    speedChart
                    accuracyChart
                }
                VStack(spacing: 20) {
                    speedChart
                    accuracyChart
                }
            }
            if !keyErrors.isEmpty {
                divider
                keyErrorChart
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
    }

    private func summaryItem(_ title: String, _ value: String, emphasized: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(Theme.mono(20, weight: .semibold))
                .foregroundColor(emphasized ? Theme.accent : Theme.textPrimary)
                .monospacedDigit()
            Text(title)
                .font(.system(size: 11))
                .foregroundColor(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.textSecondary.opacity(0.14))
            .frame(height: 1)
    }

    private var speedChart: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("逐场速度")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
            Chart {
                ForEach(chronological) { session in
                    LineMark(
                        x: .value("时间", session.startedAt),
                        y: .value("WPM", session.wpm),
                        series: .value("系列", "WPM")
                    )
                    .foregroundStyle(Theme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    PointMark(
                        x: .value("时间", session.startedAt),
                        y: .value("WPM", session.wpm)
                    )
                    .foregroundStyle(Theme.accent)
                    .symbolSize(24)
                }
                ForEach(chronological) { session in
                    LineMark(
                        x: .value("时间", session.startedAt),
                        y: .value("Raw", session.rawWPM),
                        series: .value("系列", "Raw")
                    )
                    .foregroundStyle(Theme.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                }
                RuleMark(y: .value("平均", averageWPM))
                    .foregroundStyle(Theme.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .chartYScale(domain: 0...max((chronological.map(\.rawWPM).max() ?? 0) * 1.15, 10))
            .chartLegend(position: .bottom, alignment: .leading)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: .dateTime.hour().minute())
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Theme.textSecondary.opacity(0.2))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel()
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Theme.textSecondary.opacity(0.2))
                }
            }
            .frame(height: 150)
        }
        .frame(minWidth: 280, maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("当日逐场 WPM 与 Raw 速度")
    }

    private var accuracyChart: some View {
        let values = chronological.map { $0.accuracy * 100 }
        let lower = max(0, (values.min() ?? 100) - 2)
        let upper = min(100, (values.max() ?? 100) + 2)
        return VStack(alignment: .leading, spacing: 10) {
            Text("逐场准确率")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
            Chart {
                ForEach(chronological) { session in
                    LineMark(
                        x: .value("时间", session.startedAt),
                        y: .value("准确率", session.accuracy * 100)
                    )
                    .foregroundStyle(Theme.textPrimary)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    PointMark(
                        x: .value("时间", session.startedAt),
                        y: .value("准确率", session.accuracy * 100)
                    )
                    .foregroundStyle(Theme.textPrimary)
                    .symbolSize(24)
                }
                RuleMark(y: .value("平均", averageAccuracy * 100))
                    .foregroundStyle(Theme.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .chartYScale(domain: lower...max(upper, lower + 1))
            .chartYAxisLabel("%")
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: .dateTime.hour().minute())
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Theme.textSecondary.opacity(0.2))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel()
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Theme.textSecondary.opacity(0.2))
                }
            }
            .frame(height: 150)
        }
        .frame(minWidth: 280, maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("当日逐场准确率")
    }

    private var keyErrorChart: some View {
        let maximum = keyErrors.map(\.errors).max() ?? 1
        return VStack(alignment: .leading, spacing: 12) {
            Text("错误较多的字符 · 错误 / 尝试")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
            ForEach(keyErrors) { item in
                HStack(spacing: 12) {
                    Text(item.displayCharacter)
                        .font(Theme.mono(12, weight: .medium))
                        .foregroundColor(Theme.textPrimary)
                        .frame(width: 36, alignment: .leading)
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.textSecondary.opacity(0.12))
                            Capsule()
                                .fill(Theme.error.opacity(0.8))
                                .frame(width: geometry.size.width * Double(item.errors) / Double(maximum))
                        }
                    }
                    .frame(height: 8)
                    Text("\(item.errors) / \(item.attempts)")
                        .font(Theme.mono(10))
                        .foregroundColor(Theme.textSecondary)
                        .frame(width: 54, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.displayCharacter)，错误 \(item.errors) 次，尝试 \(item.attempts) 次")
            }
        }
    }

    private func formatDuration(_ seconds: Double) -> String {
        if seconds < 90 { return String(format: "%.0f 秒", seconds.rounded()) }
        return String(format: "%.0f 分钟", (seconds / 60).rounded())
    }
}

private struct CharacterErrorSummary: Identifiable {
    let character: String
    let errors: Int
    let attempts: Int

    var id: String { character }
    var displayCharacter: String {
        if character == " " { return "空格" }
        return character.isEmpty ? "—" : character
    }
}
