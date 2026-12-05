import Charts
import SwiftUI
import KeyGrowCore

/// 共享速度图：correctWPM 琥珀主线 + rawWPM 灰色参考线 + 平均值虚线 + 末样本点标记，
/// 顶部附 最终/平均/峰值 摘要。ResultView 与 SessionDetailView 共用的自包含组件。
struct SpeedChartView: View {
    let samples: [SecondSample]
    private let resultWPM: Double?

    init(samples: [SecondSample], finalWPM: Double? = nil) {
        self.samples = samples
        self.resultWPM = finalWPM
    }

    private var finalWPM: Double { resultWPM ?? samples.last?.correctWPM ?? 0 }

    private var averageWPM: Double {
        guard !samples.isEmpty else { return 0 }
        return samples.reduce(0) { $0 + $1.correctWPM } / Double(samples.count)
    }

    private var peakRawWPM: Double { samples.map(\.rawWPM).max() ?? 0 }

    private var yDomainUpper: Double {
        let peak = max(peakRawWPM, finalWPM, averageWPM)
        return max(peak * 1.15, 10)
    }

    private var xDomainUpper: Double {
        Double(samples.map(\.second).max() ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("速度曲线")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.textPrimary)
                Spacer()
                HStack(spacing: 18) {
                    summaryItem(title: "最终", value: finalWPM)
                    summaryItem(title: "平均", value: averageWPM)
                    summaryItem(title: "峰值", value: peakRawWPM)
                }
            }

            if samples.isEmpty {
                Text("暂无速度样本")
                    .font(.callout)
                    .foregroundColor(Theme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                chart
                    .frame(height: 180)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
    }

    private func summaryItem(title: String, value: Double) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundColor(Theme.textSecondary)
            Text(String(format: "%.0f", value))
                .font(Theme.mono(15, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
                .monospacedDigit()
        }
    }

    private var chart: some View {
        Chart {
            ForEach(samples, id: \.second) { sample in
                AreaMark(
                    x: .value("秒", sample.second),
                    y: .value("WPM", sample.correctWPM)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    .linearGradient(
                        colors: [Theme.accent.opacity(0.16), Theme.accent.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                LineMark(
                    x: .value("秒", sample.second),
                    y: .value("WPM", sample.rawWPM),
                    series: .value("系列", "Raw")
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 1))
                .foregroundStyle(Theme.textSecondary)
                LineMark(
                    x: .value("秒", sample.second),
                    y: .value("WPM", sample.correctWPM),
                    series: .value("系列", "正确")
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2))
                .foregroundStyle(Theme.accent)
            }
            RuleMark(y: .value("平均", averageWPM))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(Theme.textSecondary)
            if let last = samples.last {
                PointMark(
                    x: .value("秒", last.second),
                    y: .value("WPM", last.correctWPM)
                )
                .symbolSize(36)
                .foregroundStyle(Theme.accent)
            }
        }
        .chartXScale(domain: 0 ... max(xDomainUpper, 1))
        .chartYScale(domain: 0 ... yDomainUpper)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) { _ in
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
        .chartLegend(.hidden)
    }
}
